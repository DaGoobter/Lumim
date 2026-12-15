#!/usr/bin/env bash
# Builds Huefin for one Apple platform, signs it for the App Store and uploads it to TestFlight.
# Used by Codemagic (codemagic.yaml); it does the same steps as .github/workflows/testflight.yml.
#
#   scripts/testflight.sh iOS     (iPhone and iPad, scheme Lumen)
#   scripts/testflight.sh tvOS    (Apple TV, scheme HuefinTV)
#
# Needs these environment variables (in Codemagic: the "apple" variable group):
#   APPLE_TEAM_ID  ASC_KEY_ID  ASC_ISSUER_ID  ASC_KEY_P8 (the whole AuthKey_XXXX.p8 file)
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

PLATFORM=${1:?usage: testflight.sh iOS|tvOS}
case "$PLATFORM" in
  iOS) SCHEME=Lumen; ENT=Lumen/Lumen.entitlements; P=ios; T=ios ;;
  tvOS) SCHEME=HuefinTV; ENT=HuefinTV/HuefinTV.entitlements; P=tvos; T=appletvos ;;
  *) echo "Unknown platform $PLATFORM" >&2; exit 2 ;;
esac

# Pasted values can carry stray spaces or line breaks; strip them.
clean() { printf '%s' "$1" | tr -d '[:space:]'; }
missing=""
for v in APPLE_TEAM_ID ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_P8; do [ -n "${!v:-}" ] || missing="$missing $v"; done
[ -z "$missing" ] || { echo "Missing environment variables:$missing" >&2; exit 1; }
TEAM=$(clean "$APPLE_TEAM_ID"); export ASC_KEY_ID=$(clean "$ASC_KEY_ID"); export ASC_ISSUER_ID=$(clean "$ASC_ISSUER_ID")

WORK=$(mktemp -d)
KC="$WORK/huefin.keychain-db"
mkdir -p "$WORK/keys"
export ASC_KEY_PATH="$WORK/keys/AuthKey_$ASC_KEY_ID.p8"
printf '%s\n' "$ASC_KEY_P8" > "$ASC_KEY_PATH"

cleanup() {
  # Revoke the one-off distribution certificate (uploaded builds are unaffected) and remove the keys.
  [ -f "$WORK/sign/signing.json" ] && python3 scripts/asc_sign.py cleanup "$WORK/sign" || true
  security delete-keychain "$KC" 2>/dev/null || true
  rm -rf "$WORK" ~/.appstoreconnect/private_keys
}
trap cleanup EXIT

# Build numbers count commits, so the history must be complete.
git fetch --unshallow --quiet 2>/dev/null || true
BUILD=$(git rev-list --count HEAD)
VERSION=$(scripts/version.sh)
echo "== Huefin $VERSION (build $BUILD) for $PLATFORM"

xcodebuild -version
if [ "$PLATFORM" = tvOS ]; then xcodebuild -showsdks | grep -qi appletvos || xcodebuild -downloadPlatform tvOS; fi

command -v xcodegen >/dev/null || brew install xcodegen
xcodegen generate

echo "== Fetching packages"
for i in 1 2 3; do
  if xcodebuild -resolvePackageDependencies -project Lumen.xcodeproj -scheme "$SCHEME" -derivedDataPath build -quiet; then break; fi
  [ "$i" = 3 ] && exit 1
  rm -rf ~/Library/Caches/org.swift.swiftpm build/SourcePackages; sleep 5
done

echo "== Archiving (unsigned)"
rm -rf build/Huefin.xcarchive build/export
xcodebuild \
  -project Lumen.xcodeproj -scheme "$SCHEME" -configuration Release \
  -destination "generic/platform=$PLATFORM" \
  -archivePath build/Huefin.xcarchive -derivedDataPath build \
  DEVELOPMENT_TEAM="$TEAM" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  CURRENT_PROJECT_VERSION="$BUILD" MARKETING_VERSION="$VERSION" \
  -quiet archive

echo "== Adding entitlements"
ent() {
  local out="$WORK/$(basename "$1")"
  sed "s/\$(AppIdentifierPrefix)/$TEAM./" "$1" > "$out"
  /usr/libexec/PlistBuddy -c "Delete :com.apple.security.application-groups" "$out" >/dev/null 2>&1 || true
  echo "$out"
}
APP=$(ls -d build/Huefin.xcarchive/Products/Applications/*.app)
find "$APP" -maxdepth 3 -path '*/Frameworks/*' \( -name '*.framework' -o -name '*.dylib' \) -exec codesign --force --sign - {} \; 2>/dev/null || true
for X in "$APP"/PlugIns/*.appex; do
  [ -d "$X" ] || continue
  name=$(basename "$X" .appex)
  codesign --force --sign - --entitlements "$(ent "$name/$name.entitlements")" "$X"
done
codesign --force --sign - --entitlements "$(ent "$ENT")" "$APP"

echo "== Signing certificate and profiles"
python3 -c 'import jwt, cryptography' 2>/dev/null || python3 -m pip install --quiet --break-system-packages pyjwt cryptography 2>/dev/null || python3 -m pip install --quiet pyjwt cryptography
python3 scripts/asc_sign.py setup "$P" "$WORK/sign"
security create-keychain -p huefin "$KC"
security set-keychain-settings -lut 3600 "$KC"
security unlock-keychain -p huefin "$KC"
security import "$WORK/sign/dist.p12" -k "$KC" -P huefin -T /usr/bin/codesign -T /usr/bin/security
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k huefin "$KC" >/dev/null
security list-keychains -d user -s "$KC" $(security list-keychains -d user | tr -d '"')

echo "== Signing for the App Store"
python3 - "$WORK/sign/signing.json" "$TEAM" > "$WORK/ExportOptions.plist" <<'PY'
import json, sys, plistlib
sign = json.load(open(sys.argv[1]))
sys.stdout.write(plistlib.dumps({
    "method": "app-store-connect", "destination": "export", "teamID": sys.argv[2],
    "signingStyle": "manual", "signingCertificate": "Apple Distribution",
    "provisioningProfiles": sign["profiles"], "uploadSymbols": True,
    "manageAppVersionAndBuildNumber": False,
}).decode())
PY
xcodebuild -exportArchive -archivePath build/Huefin.xcarchive -exportOptionsPlist "$WORK/ExportOptions.plist" -exportPath build/export

echo "== Uploading to TestFlight"
mkdir -p ~/.appstoreconnect/private_keys
cp "$ASC_KEY_PATH" ~/.appstoreconnect/private_keys/
IPA=$(ls build/export/*.ipa | head -1)
xcrun altool --upload-app -f "$IPA" -t "$T" --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID" --output-format normal 2>&1 | tee "$WORK/altool.log"
if grep -q "UPLOAD FAILED\|ERROR:" "$WORK/altool.log"; then
  if grep -qi "bundle version.*already been used\|ENTITY_ERROR.ATTRIBUTE.INVALID.DUPLICATE" "$WORK/altool.log"; then
    echo "This build number is already on TestFlight (another build service got there first). Nothing to do."
    exit 0
  fi
  echo "Apple refused the upload (see above)" >&2; exit 1
fi
echo "Uploaded Huefin $VERSION ($BUILD) for $PLATFORM. It shows in TestFlight after Apple's processing (5–30 minutes)."
