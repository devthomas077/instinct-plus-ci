set -euo pipefail
ts() { echo "[$(date -u +%H:%M:%S)] $*"; }
mkdir -p shots
cp /tmp/emu.sh shots/emu.sh
cp /tmp/ui.py shots/ui.py
ts "start apk=$APK"
adb wait-for-device
ts "device ready"
adb shell settings put system system_locales ar-EG || true
adb install -r "$APK" 2>&1 | tee shots/install.txt
ts "install finished"
adb shell pm list packages > shots/pm-default.txt || true
adb shell pm list packages --user 0 > shots/pm-user0.txt || true
adb shell pm list packages -f -u > shots/pm-fu.txt || true
PKG=$(cat shots/pm-default.txt shots/pm-user0.txt shots/pm-fu.txt | grep -io 'me\.rerere\.rikkahub[a-z.]*' | head -1 || true)
echo "package=$PKG"
if [ -z "$PKG" ]; then
  echo "::error::the package is installed according to adb, but no pm listing shows it"
  exit 1
fi
P=""
for i in $(seq 1 10); do
  P=$(adb shell pm path "$PKG" 2>/dev/null | head -1 || true)
  [ -n "$P" ] && break
  sleep 2
done
echo "pm path: $P"
ACT=$(sed -n "s/.*launchable-activity: name='\([^']*\)'.*/\1/p" /tmp/badging.txt | head -1)
echo "activity=$ACT"
if [ -z "$ACT" ]; then
  echo "::error::badging has no launchable activity"
  exit 1
fi
ts "package and activity known"

ts "setting the app locale to ar-EG"
adb shell cmd locale set-app-locales "$PKG" --locales ar-EG 2>&1 | tee shots/locale.txt || true
adb shell cmd locale get-app-locales "$PKG" 2>&1 | tee -a shots/locale.txt || true

dump() {
  adb shell uiautomator dump /sdcard/ui.xml > /dev/null 2>&1 || true
  adb shell cat /sdcard/ui.xml > "shots/$1" || true
  echo "dump shots/$1 bytes=$(wc -c < "shots/$1")"
}
launch() {
  adb logcat -c || true
  adb shell am start -W -n "$PKG/$ACT" 2>&1 | tee shots/start.txt || true
  sleep 10
  adb logcat -d > shots/logcat-after-start.txt || true
  sleep 12
  adb shell dumpsys activity activities | grep -E 'mResumedActivity|topResumedActivity' | tee shots/resumed.txt || true
  if ! grep -q "$PKG" shots/resumed.txt; then
    echo "::error::the app is not the resumed activity - a screenshot here would be the launcher, not the app"
    tail -30 shots/start.txt || true
    grep -A20 'FATAL EXCEPTION' shots/logcat-after-start.txt || echo "no FATAL EXCEPTION in logcat"
    exit 1
  fi
  ts "resumed gate passed"
}
tapfor() {
  local f="shots/$1"; shift
  local xy
  xy=$(python3 /tmp/ui.py "$f" "$@") || return 1
  echo "tap $xy for: $*"
  adb shell input tap $xy
  sleep 2
  return 0
}

ts "starting $PKG/$ACT"
launch
adb exec-out screencap -p > shots/v1-open.png
ts "frame at open: $(wc -c < shots/v1-open.png) bytes"
dump ui-open.xml

# ---- the room link gate: nothing opens before it is typed once and checked once ----
LINK="${RELAY_ROOM_LINK:-}"
if python3 /tmp/ui.py ui-open.xml "لينك الغرفة" "Room link" > /dev/null 2>&1; then
  ts "the app is on the room link screen"
  if [ -z "$LINK" ]; then
    LINK="TESTTOKEN1234"
    ts "no RELAY_ROOM_LINK secret; using a deliberately bad token to prove the check refuses it"
  else
    ts "using the room link from the secret (not printed)"
  fi
  dump ui-link.xml
  tapfor ui-link.xml "اللينك" "Link" || { echo "::error::the room link field was not found"; exit 1; }
  adb shell input text "$LINK"
  sleep 1
  dump ui-link-typed.xml
  echo "--- what the dump shows for the field (must not be the link itself):"
  grep -o 'text="[^"]*"' shots/ui-link-typed.xml | grep -v 'text=""' | head -5 || true
  if grep -q "$LINK" shots/ui-link-typed.xml; then
    echo "::error::the link is visible in the UI dump; the field is not masked"
    exit 1
  fi
  tapfor ui-link-typed.xml "تحقق وافتح" "Connect" || { echo "::error::no connect button on the room link screen"; exit 1; }
  ts "checking the link"
  sleep 12
  adb exec-out screencap -p > shots/v1-room-link.png
  dump ui-after-link.xml
  if python3 /tmp/ui.py ui-after-link.xml "لينك الغرفة" "Room link" > /dev/null 2>&1; then
    echo "--- the screen still shows the room link screen; the message on it:"
    python3 - <<'PY' || true
import xml.etree.ElementTree as ET
t = ET.parse('shots/ui-after-link.xml')
for n in t.iter('node'):
    v = (n.get('text') or '').strip()
    if v:
        print("  " + v)
PY
    echo "::error::the room link was refused; the app stayed on the gate (frame kept)"
    exit 1
  fi
  ts "the room link was accepted; the app moved on"
  adb exec-out screencap -p > shots/v1-arabic.png
else
  ts "the app opened without a room link screen"
  cp shots/v1-open.png shots/v1-arabic.png
fi
dump ui-chat.xml
if ! python3 /tmp/ui.py ar shots/ui-chat.xml | tee shots/arabic-check.txt; then
  echo "::error::the app UI is not Arabic"
  exit 1
fi

# ---- Settings -> colour mode -> Light ----
# The drawer's Settings action sits under a Spacer(weight(1f)) and is clipped on a 320x640 screen,
# so the display is made taller for the taps only and put back before the frame is taken.
adb shell wm size 320x900 > shots/wm-size.txt 2>&1 || true
sleep 3
SETTINGS_OK=no
dump ui-chat-tall.xml
if tapfor ui-chat-tall.xml "قائمة المحادثات" "Conversation list"; then
  dump ui-drawer-tall.xml
  if tapfor ui-drawer-tall.xml "الإعدادات" "Settings"; then SETTINGS_OK=yes; fi
fi
if [ "$SETTINGS_OK" = no ]; then
  echo "::error::could not reach the Settings screen even with a taller display"
  exit 1
fi
sleep 2
dump ui-settings.xml
if ! tapfor ui-settings.xml "فاتح" "Light"; then
  echo "::error::the settings screen has no Light option"
  exit 1
fi
sleep 3
adb shell wm size reset >> shots/wm-size.txt 2>&1 || true
sleep 4
adb shell wm size >> shots/wm-size.txt 2>&1 || true
echo "--- wm size (must show no override):"
cat shots/wm-size.txt || true
adb exec-out screencap -p > shots/v1-arabic-light.png
dump ui-light.xml
adb shell run-as "$PKG" cat shared_prefs/*.xml > shots/prefs.xml 2>/dev/null || true
CM=$(sed -n 's/.*name="colorMode">\([^<]*\)<.*/\1/p' shots/prefs.xml | head -1 || true)
echo "colorMode=${CM:-none}"
if [ "$CM" = "LIGHT" ]; then
  echo "IsDark=false" | tee shots/probe.txt
else
  echo "IsDark=true" | tee shots/probe.txt
  echo "::error::the app did not store LIGHT (colorMode=${CM:-none})"
  exit 1
fi

# ---- one Arabic message, then 60 seconds for the reply ----
MSG="السلام عليكم، عايز أعرف مين معايا على الجيتواي"
ts "sending an Arabic message through ACTION_SEND"
adb shell am start -a android.intent.action.SEND -t text/plain --es android.intent.extra.TEXT "$MSG" -n "$PKG/$ACT" 2>&1 | tee shots/send-intent.txt || true
sleep 6
dump ui-share.xml
if ! tapfor ui-share.xml "المساعد الافتراضي" "الافتراضي" "Default" "Assistant"; then
  echo "::error::the share screen lists no assistant to send to"
  exit 1
fi
adb logcat -c || true
adb exec-out screencap -p > shots/v1-message-sent.png
for i in $(seq 1 12); do
  sleep 5
  dump "ui-reply-$i.xml"
done
adb exec-out screencap -p > shots/v1-arabic-reply.png
ts "reply frame: $(wc -c < shots/v1-arabic-reply.png) bytes"
adb logcat -d > shots/logcat-after-send.txt || true
echo "--- provider traffic / errors (redacted):"
grep -iE "okhttp|https://|workers\.dev|Exception|HTTP [0-9]{3}" shots/logcat-after-send.txt | sed -E 's#(/r/|/b/)[A-Za-z0-9_-]{8,64}#\1...#g' | tail -25 || echo "(nothing matched)"
ts "done"
ls -l shots
