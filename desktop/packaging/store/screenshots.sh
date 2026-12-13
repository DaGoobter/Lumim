#!/usr/bin/env bash
# Takes Microsoft Store screenshots of the desktop app against a stand-in server with an invented catalogue and
# original artwork (make_store_mock.py, make_art.py). Runs on Linux under Xvfb at 1920x1080; the app is the same one
# Windows runs, full screen. Usage: screenshots.sh <app folder> <output folder>
set -euo pipefail
APP=$(realpath "$1"); OUT=$(realpath -m "$2"); HERE=$(dirname "$(realpath "$0")"); ROOT=$(realpath "$HERE/../../..")
mkdir -p "$OUT"; WORK=$(mktemp -d)
python3 "$HERE/make_store_mock.py" "$ROOT/webos/tools/mock-server.js" "$WORK/store-mock.js"
node "$WORK/store-mock.js" --dump | python3 "$HERE/make_art.py" "$WORK/art"
head -c 2000000 /dev/urandom > "$WORK/test.webm"
(cd "$WORK" && ART="$WORK/art" node store-mock.js "$WORK/test.webm" > "$OUT/mock.log" 2>&1 &)
Xvfb :99 -screen 0 1920x1080x24 -nolisten tcp & sleep 3
export DISPLAY=:99 HOME="$WORK/home"; mkdir -p "$HOME"
export HUEFIN_DEMO="http://127.0.0.1:8096|Jamie|pw"
# ROUTES can list other pages; "page@style" also picks a navigation style (floating, attached, topbar, compact).
for entry in ${ROUTES:-home item:m0 item:s1 library live search settings}; do
  route=${entry%@*}; navstyle=""; [[ "$entry" == *@* ]] && navstyle=${entry#*@}
  name=${entry//[:\/@]/-}
  HUEFIN_DEMO_NAV="$navstyle" HUEFIN_DEMO_ROUTE="$route" "$APP/bin/Huefin" > "$OUT/app-$name.log" 2>&1 &
  pid=$!
  sleep 20
  xdotool mousemove 1900 700 || true   # pointer out of the way (no hover effects)
  sleep 2
  import -window root "$OUT/$name.png"
  kill $pid || true; sleep 3; kill -9 $pid 2>/dev/null || true
done
grep -h "NOT MOCKED" "$OUT/mock.log" | sort | uniq -c | sort -rn | head -40 || true
ls -la "$OUT"
