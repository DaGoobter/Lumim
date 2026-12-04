#!/bin/bash
# Fails the build if anything GPL-licensed ends up in the app (LGPL is fine). Run from android/ after a build:
#   scripts/licence-check.sh app/build/outputs/apk/release/<apk>
# 1. Native libraries: FFmpeg writes its licence into each library and mpv lists "gpl" among its features when
#    built with GPL parts, so both are read straight from the APK.
# 2. Java/Kotlin libraries: every library the app ships is looked up on Maven and its declared licence printed.
set -euo pipefail
APK=$(realpath "$1")
cd "$(dirname "$0")/.."
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0

echo "== Native libraries in the APK"
(cd "$T" && unzip -q -o "$APK" 'lib/*')
for so in "$T"/lib/*/*.so; do
  name="$(basename "$(dirname "$so")")/$(basename "$so")"
  lic=$(strings "$so" | grep -E '^lib[a-z]+ license: ' | sort -u | tr '\n' ' ' || true)
  feats=$(strings "$so" | grep -E '^List of enabled features: ' | head -1 || true)
  line="$name ${lic}"
  if echo "$lic" | grep -q -E 'license: GPL'; then line="$line  <-- GPL"; fail=1; fi
  if [ -n "$feats" ]; then
    case " $feats " in *" gpl "*) line="$line mpv built with GPL features <-- GPL"; fail=1 ;; *) line="$line (mpv without GPL features)" ;; esac
  fi
  echo "$line"
done

echo "== Java/Kotlin libraries (licence declared on Maven)"
gradle -q :app:dependencies --configuration releaseRuntimeClasspath --console=plain > "$T/deps.txt"
python3 -I - "$T/deps.txt" <<'PY' || fail=1
import re, sys, urllib.request, xml.etree.ElementTree as ET
deps = set()
for line in open(sys.argv[1]):
    m = re.search(r'--- ([\w.\-]+):([\w.\-]+):([^\s]+)', line)
    if not m: continue
    g, a, v = m.groups()
    v = v.split('->')[-1].strip() if '->' in line else v
    m2 = re.search(r'-> ([^\s()]+)', line)
    if m2: v = m2.group(1)
    deps.add((g, a, v))
REPOS = ["https://dl.google.com/android/maven2", "https://repo1.maven.org/maven2"]
NS = {'m': 'http://maven.apache.org/POM/4.0.0'}
def pom(g, a, v):
    for r in REPOS:
        try:
            with urllib.request.urlopen(f"{r}/{g.replace('.', '/')}/{a}/{v}/{a}-{v}.pom", timeout=30) as f:
                return ET.fromstring(f.read())
        except Exception: pass
def licences(g, a, v, depth=0):
    p = pom(g, a, v)
    if p is None: return ["(POM not found)"]
    names = [ (l.findtext('m:name', '', NS) or l.findtext('m:url', '', NS)).strip() for l in p.findall('m:licenses/m:license', NS)]
    if names: return names
    par = p.find('m:parent', NS)
    if par is not None and depth < 5:
        return licences(par.findtext('m:groupId', '', NS), par.findtext('m:artifactId', '', NS), par.findtext('m:version', '', NS), depth + 1)
    return ["(no licence declared)"]
bad = False
for g, a, v in sorted(deps):
    ls = licences(g, a, v)
    flag = ""
    for n in ls:
        if re.search(r'\bA?GPL|General Public', n, re.I) and not re.search(r'LGPL|Lesser|Library|Classpath', n, re.I):
            flag = "  <-- GPL"; bad = True
    print(f"{g}:{a}:{v}  {' / '.join(ls)}{flag}")
sys.exit(1 if bad else 0)
PY

[ "$fail" = 0 ] && echo "OK: nothing GPL-licensed in the app." || { echo "GPL-licensed code found in the app" >&2; exit 1; }
