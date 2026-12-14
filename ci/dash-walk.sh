#!/usr/bin/env bash
# Open the work screen («الشغل») on the emulator and photograph its three states.
#
# One emulator, one test class: this is not the ten-walk matrix, it is the one screen that was
# added, and it has to show a frame for each state it can be in. The frames land in ./screenshots
# and the numbers the endpoint sent land in ./dash-data.json, so the report can put the two side by
# side instead of asking anyone to trust the picture.
set -euo pipefail

PKG=com.thomas0maged.relay
TESTER=$PKG.test
APK=app/build/outputs/apk/release/app-release.apk
TESTAPK=$(ls app/build/outputs/apk/androidTest/release/*.apk | head -1)

adb wait-for-device
for i in $(seq 1 120); do
  if [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; then break; fi
  sleep 2
done
adb shell input keyevent 82 || true
# A busy runner puts the system's own "isn't responding" dialog over the app; the app is what is
# under test here.
adb shell settings put global hide_error_dialogs 1 || true
adb shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS > /dev/null 2>&1 || true
sleep 3

echo "installing $APK"
adb install -r -t "$APK"
echo "installing $TESTAPK"
adb install -r -t "$TESTAPK"

rm -rf screenshots && mkdir -p screenshots
adb logcat -c || true

set +e
adb shell am instrument -w -r \
  -e class "$PKG.DashWalkTest" \
  -e relayLink "${WALK_TOKEN:-}" \
  -e relayThread "${WALK_THREAD:-walk}" \
  -e dashLink "${DASH_LINK:-}" \
  "$TESTER/androidx.test.runner.AndroidJUnitRunner" | tee instrumentation.txt
CODE=${PIPESTATUS[0]}
set -e

# The frames are written to the app's external files dir; the fallback is its internal one.
adb pull "/sdcard/Android/data/$PKG/files/shots" screenshots || true
if [ ! -d screenshots/shots ]; then
  adb exec-out run-as "$PKG" tar -c files/shots 2>/dev/null | tar -x -C screenshots || true
fi
adb logcat -d > logcat.txt || true
adb shell dumpsys activity activities > activities.txt || true

echo "---- the frames ----"
ls -l screenshots/shots 2>/dev/null | head -40 || echo "no frames were pulled"
echo "---- what the screen said ----"
grep -E "DASH-TEST|DASH-MATCH|WORK state|WORK-MATCH|DASH-SHOT|DASH-WAIT" instrumentation.txt logcat.txt 2>/dev/null | head -40 || true

exit "$CODE"
