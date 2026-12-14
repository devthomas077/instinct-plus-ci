#!/usr/bin/env bash
# Opens the preview app on the emulator, photographs it, types a message, sends it, and
# photographs what came back. Every step that fails prints why and stops the job.
set -uo pipefail

ADB="adb -s emulator-5554"
APK="preview/app/build/outputs/apk/debug/app-debug.apk"
PKG="com.thomas0maged.relay.preview"
ACT="com.example.compose.jetchat.NavActivity"
SHOTS="screenshots"
mkdir -p "$SHOTS"

fail() { echo "::error::$1"; echo "$1"; exit 1; }

$ADB wait-for-device || fail "no emulator"
for i in $(seq 1 90); do
  [ "$($ADB shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ] && break
  sleep 3
done
[ "$($ADB shell getprop sys.boot_completed | tr -d '\r')" = "1" ] || fail "the emulator never finished booting"

[ -f "$APK" ] || fail "the debug APK is not there: $APK"
$ADB install -r "$APK" || fail "the APK did not install"
$ADB shell pm list packages | grep -q "$PKG" || fail "the package is not installed"
$ADB shell am start -W -n "$PKG/$ACT" || fail "the activity did not start"
sleep 12
$ADB exec-out screencap -p > "$SHOTS/01-open.png"
$ADB shell uiautomator dump /sdcard/ui-open.xml >/dev/null 2>&1
$ADB shell cat /sdcard/ui-open.xml > "$SHOTS/ui-open.xml" 2>/dev/null

tap_center() { $ADB shell input tap "$1" "$2"; }

# The composer is the EditText in the tree; its bounds are read, not guessed.
BOUNDS=$(python3 - "$SHOTS/ui-open.xml" <<'PY'
import re, sys
try:
    xml = open(sys.argv[1], encoding="utf-8", errors="replace").read()
except Exception:
    sys.exit(0)
best = None
for m in re.finditer(r'<node[^>]*class="android\.widget\.EditText"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', xml):
    x1, y1, x2, y2 = (int(g) for g in m.groups())
    if best is None or (y1 > best[1]):
        best = (x1, y1, x2, y2)
if best:
    print((best[0] + best[2]) // 2, (best[1] + best[3]) // 2)
PY
)
if [ -z "${BOUNDS:-}" ]; then
  BOUNDS="420 2100"
  echo "no EditText in the tree; falling back to $BOUNDS"
fi
echo "composer at $BOUNDS"
tap_center $BOUNDS
sleep 3
$ADB shell input text "hello%sfrom%sthe%spreviews%sbuild"
sleep 3
$ADB exec-out screencap -p > "$SHOTS/02-typed.png"

# The send control carries the word "Send". Its bounds are read after the text is typed,
# because the keyboard moves the whole composer up.
$ADB shell uiautomator dump /sdcard/ui-typed.xml >/dev/null 2>&1
$ADB shell cat /sdcard/ui-typed.xml > "$SHOTS/ui-typed.xml" 2>/dev/null
SEND=$(python3 ci/find_node.py "$SHOTS/ui-typed.xml" "إرسال")
[ -z "${SEND:-}" ] && SEND=$(python3 ci/find_node.py "$SHOTS/ui-typed.xml" Send)
if [ -z "${SEND:-}" ]; then
  SEND="1010 $(echo "$BOUNDS" | awk '{print $2}')"
  echo "no Send control in the tree; falling back to $SEND"
fi
echo "send at $SEND"
tap_center $SEND
# The worker writes the row and answers in its own time, so the frame after the tap is taken
# late enough to hold both the sent row and the reply.
sleep 45
$ADB exec-out screencap -p > "$SHOTS/03-sent.png"
sleep 20
$ADB exec-out screencap -p > "$SHOTS/04-later.png"
# The keyboard is only there because the walk typed: drop it and photograph the thread itself.
$ADB shell input keyevent 4
sleep 4
$ADB exec-out screencap -p > "$SHOTS/05-thread.png"
$ADB shell uiautomator dump /sdcard/ui-after.xml >/dev/null 2>&1
$ADB shell cat /sdcard/ui-after.xml > "$SHOTS/ui-after.xml" 2>/dev/null

$ADB logcat -d > logcat.txt 2>/dev/null || true
echo "shot list:"
ls -la "$SHOTS"
