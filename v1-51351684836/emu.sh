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
adb shell input keyevent 111 > /dev/null 2>&1 || true
adb exec-out screencap -p > shots/v1-open.png
ts "frame at open: $(wc -c < shots/v1-open.png) bytes"
dump ui-open.xml

# ---- the room link gate: nothing opens before it is typed once and checked once ----
# Three bad links, each with its own message on the screen. A frame per case.
badcase() {
  local name="$1" link="$2" expect="$3"
  ts "case $name"
  dump "ui-$name-before.xml"
  tapfor "ui-$name-before.xml" "اللينك" "Link" || { echo "::error::[$name] the room link field was not found"; return 1; }
  adb shell input keyevent 123 > /dev/null 2>&1 || true
  for i in $(seq 1 60); do adb shell input keyevent 67 > /dev/null 2>&1 || true; done
  adb shell input text "$link"
  sleep 2
  dump "ui-$name-typed.xml"
  if grep -q "$link" "shots/ui-$name-typed.xml"; then
    echo "::error::[$name] the link is visible in the UI dump; the field is not masked"
    return 1
  fi
  tapfor "ui-$name-typed.xml" "تحقق وافتح" "Connect" || { echo "::error::[$name] no connect button"; return 1; }
  sleep 8
  adb shell input keyevent 111 > /dev/null 2>&1 || true
  sleep 1
  adb exec-out screencap -p > "shots/v1-bad-$name.png"
  dump "ui-$name.xml"
  echo "--- [$name] what the screen says:"
  python3 /tmp/say.py "shots/ui-$name.xml" "$expect"
}

if python3 /tmp/ui.py shots/ui-open.xml "لينك الغرفة" "Room link" > /dev/null 2>&1; then
  ts "the app is on the room link screen"
  FATAL0=$(grep -c 'FATAL EXCEPTION' shots/logcat-after-start.txt || true)
  echo "FATAL EXCEPTION after start = ${FATAL0:-0}"
  if [ "${FATAL0:-0}" != "0" ]; then
    echo "::error::the app logged a fatal exception at start"
    grep -A20 'FATAL EXCEPTION' shots/logcat-after-start.txt || true
    exit 1
  fi
  badcase port "https://relay.thomas0maged.workers.dev:8443/r/TESTTOKEN1234" "بورت" || exit 1
  badcase scheme "http://relay.thomas0maged.workers.dev/r/TESTTOKEN1234" "https" || exit 1
  badcase host "https://example.com/r/TESTTOKEN1234" "مش بتاع سيرفرك" || exit 1
  # A bad token on the right server: the check must actually reach the network and say so.
  # The server answers 401 for an unknown token, and the gate now names that for what it is
  # instead of the old catch-all "cannot connect" - which was the room link fix, measured here.
  badcase retry "https://relay.thomas0maged.workers.dev/r/TESTTOKEN1234" "اللينك انتهى أو مش صالح" || exit 1
  # The harness failure that cost us a run: the gate was on the screen and the script took the
  # "no room link" branch. Two identical frames mean the screen never changed, so fail loudly.
  md5of() { md5sum "$1" | cut -d' ' -f1; }
  OPEN_MD5=$(md5of shots/v1-open.png)
  for f in port scheme host retry; do
    if [ "$(md5of "shots/v1-bad-$f.png")" = "$OPEN_MD5" ]; then
      echo "::error::the frame for case $f is pixel-identical to the opening frame; the case never ran"
      exit 1
    fi
  done
  for a in port scheme host retry; do
    for b in port scheme host retry; do
      [ "$a" = "$b" ] && continue
      if [ "$(md5of "shots/v1-bad-$a.png")" = "$(md5of "shots/v1-bad-$b.png")" ]; then
        echo "::error::cases $a and $b produced the same pixels; one of them never ran"
        exit 1
      fi
    done
  done
  if [ -f shots/v1-arabic.png ] && [ "$(md5of shots/v1-arabic.png)" = "$OPEN_MD5" ]; then
    echo "::error::v1-open.png and v1-arabic.png are identical; the script took the wrong branch"
    exit 1
  fi
  echo "frames differ: open=$OPEN_MD5 port=$(md5of shots/v1-bad-port.png) scheme=$(md5of shots/v1-bad-scheme.png) host=$(md5of shots/v1-bad-host.png) retry=$(md5of shots/v1-bad-retry.png)"
  # Measured, not written: the system night mode, the app's stored colour mode, and the pixels.
  adb shell cmd uimode night yes > /dev/null 2>&1 || true
  sleep 3
  adb exec-out screencap > shots/dark.raw
  adb shell input keyevent 111 > /dev/null 2>&1 || true
  sleep 1
  adb exec-out screencap -p > shots/v1-dark.png
  adb shell cmd uimode night no > /dev/null 2>&1 || true
  sleep 3
  adb exec-out screencap > shots/light.raw
  adb shell input keyevent 111 > /dev/null 2>&1 || true
  sleep 1
  adb exec-out screencap -p > shots/v1-arabic-light.png
  dump ui-light.xml
  {
    echo "--- measured on the device, not written by hand"
    adb shell cmd uimode night 2>&1 || true
    echo "ui_night_mode=$(adb shell settings get secure ui_night_mode 2>&1 | tr -d '\r')"
    adb shell run-as "$PKG" cat shared_prefs/*.xml 2>/dev/null | grep -o 'name="colorMode">[^<]*<' | head -1 || echo "colorMode=(not stored)"
    python3 /tmp/mean.py shots/dark.raw shots/light.raw
  } | tee shots/probe.txt
  DARK=$(python3 /tmp/mean.py shots/dark.raw | sed -n 's/.*mean_luma=\([0-9.]*\).*/\1/p')
  LIGHT=$(python3 /tmp/mean.py shots/light.raw | sed -n 's/.*mean_luma=\([0-9.]*\).*/\1/p')
  echo "luma dark=$DARK light=$LIGHT"
  if [ "$(md5of shots/v1-dark.png)" = "$(md5of shots/v1-arabic-light.png)" ]; then
    echo "::error::the dark frame and the light frame are the same pixels; night mode did not reach the app"
    exit 1
  fi
  echo "dark frame md5=$(md5of shots/v1-dark.png) light frame md5=$(md5of shots/v1-arabic-light.png)"
  python3 - "$DARK" "$LIGHT" <<'PYCHK'
import sys
dark, light = float(sys.argv[1]), float(sys.argv[2])
if light - dark < 60:
    print("::error::night mode did not change the pixels: dark=%.1f light=%.1f" % (dark, light))
    sys.exit(1)
if light < 170:
    print("::error::the light frame is not light: mean luma %.1f" % light)
    sys.exit(1)
print("OK: the screen follows night mode and the light frame is light (dark=%.1f light=%.1f)" % (dark, light))
PYCHK
  if ! python3 /tmp/ui.py ar shots/ui-light.xml | tee shots/arabic-check.txt; then
    echo "::error::the gate screen is not Arabic"
    exit 1
  fi
  FATAL1=$(grep -c 'FATAL EXCEPTION' shots/logcat-after-start.txt || true)
  echo "--- summary: four refusals shown, FATAL EXCEPTION=${FATAL1:-0}"
  ls -l shots/v1-open.png shots/v1-dark.png shots/v1-bad-port.png shots/v1-bad-scheme.png shots/v1-bad-host.png shots/v1-bad-retry.png shots/v1-arabic-light.png
  ON_GATE=1
fi
if [ "${ON_GATE:-0}" = "1" ]; then
  ts "the gate is still up after four refusals - the chat, the drawer and the settings sit behind it"
  dump ui-after-gate.xml
  echo "--- what the screen says now:"
  python3 /tmp/say.py shots/ui-after-gate.xml "لينك الغرفة" || true
  echo "::warning::the drawer, the settings and the chat need a valid room link; this run proves the gate, not those screens"
  adb shell input keyevent 111 > /dev/null 2>&1 || true
  adb exec-out screencap -p > shots/v1-final.png
  ts "done"
  exit 0
fi
ts "the app opened without a room link screen"
cp shots/v1-open.png shots/v1-arabic.png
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
adb exec-out screencap > shots/light.raw
{
  echo "--- measured on the device, not written by hand"
  adb shell cmd uimode night 2>&1 || true
  echo "ui_night_mode=$(adb shell settings get secure ui_night_mode 2>&1 | tr -d '\r')"
  echo "colorMode=${CM:-none}"
  python3 /tmp/mean.py shots/light.raw
} | tee shots/probe.txt
if [ "$CM" != "LIGHT" ]; then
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
