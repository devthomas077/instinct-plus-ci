#!/usr/bin/env bash
# Runs inside reactivecircus/android-emulator-runner's script step: adb and the
# built APKs are already there. It photographs the restart walk, the cold start
# and the Arabic walk, then reads the instrumentation output and fails on a
# FAILURES!!! line. The emulator step never fails on its own, so this gate is the
# only thing standing between a red walk and a green job.
set -u
adb shell wm size 720x1600
adb shell wm density 320
adb install -r app/build/outputs/apk/debug/app-debug.apk
adb install -r app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk
setsid nohup python3 ci/chat-fixture.py > fixture.txt 2>&1 &
sleep 2
adb reverse tcp:18971 tcp:18971
LINK="${DEMO_LINK:-}"
echo "LINK-LEN ${#LINK}"
printf '%s' "$LINK" > link.txt
one() {
  adb shell am instrument -w -r -e class "com.thomas0maged.relay.NewChatFramesTest#$1" \
    $( [ -n "$LINK" ] && printf -- "-e maqar_link %s -e link %s" "$LINK" "$LINK" ) \
    com.thomas0maged.relay.test/androidx.test.runner.AndroidJUnitRunner > "$2" 2>&1 || true
}
one newChatSurvivesRestart nc-restart-instrument.txt
adb shell am force-stop com.thomas0maged.relay
sleep 3
one newChatAfterColdStart nc-cold-instrument.txt
one newChatArabic nc-ar-instrument.txt
cat nc-restart-instrument.txt nc-ar-instrument.txt
mkdir -p frames
adb pull /sdcard/Android/data/com.thomas0maged.relay/files/shots frames/ || true
adb logcat -d > logcat.txt || true
ls -l frames
bad=0
for f in nc-restart-instrument.txt nc-cold-instrument.txt nc-ar-instrument.txt; do
  if [ ! -f "$f" ]; then echo "::error::$f missing"; bad=$((bad+1)); continue; fi
  grep -aE "^Tests run:|^OK \(" "$f" || true
  if grep -aq "FAILURES!!!" "$f"; then echo "::error::$f FAILURES"; bad=$((bad+1)); fi
done
if [ "$bad" != "0" ]; then echo "::error::$bad walk file(s) failed"; exit 1; fi
echo FRAME-GATE ok
