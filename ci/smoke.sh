#!/usr/bin/env bash
# The smallest thing that can fail: boot, install, open the app, photograph it, leave.
#
# Four runs tonight died in the harness, not in the app, and every one of them was found after a
# full build and a full matrix. This is the target that has to be green before anything is measured
# again: no methods beyond the one that opens the app on the look it ships with, no notices, no
# counters, no optional environment a caller can forget.
set -euo pipefail

# `am instrument -w` exits 0 even when the test fails: the failure is in the stream, not in the
# exit code, so a script that trusts $? reports a green run over a red assert (run 49009717949).
# This is the same rule ci/walks.sh has used since the beginning.
smoke_failed() {
  grep -qE "INSTRUMENTATION_STATUS_CODE: -([0-2]|[5-9])|FAILURES!!!" "$1"
}

# Proof that the detector fails when it should, so "green" means something: two synthetic streams,
# one failed and one clean, and the exit status of the check itself.
if [ "${1:-}" = "--self-test" ]; then
  d=$(mktemp -d)
  printf 'INSTRUMENTATION_STATUS_CODE: -2\n' > "$d/fail.txt"
  printf 'INSTRUMENTATION_STATUS_CODE: 0\nOK (1 test)\n' > "$d/ok.txt"
  printf 'FAILURES!!!\nTests run: 1,  Failures: 1\n' > "$d/fail2.txt"
  smoke_failed "$d/fail.txt" && echo "self-test: a -2 status is a failure" || { echo "self-test: MISSED -2"; exit 1; }
  smoke_failed "$d/fail2.txt" && echo "self-test: FAILURES!!! is a failure" || { echo "self-test: MISSED FAILURES!!!"; exit 1; }
  if smoke_failed "$d/ok.txt"; then echo "self-test: a passing stream was called a failure"; exit 1; fi
  echo "self-test: ok - two failures caught, one pass left alone"
  exit 0
fi

NAME=${1:?a name for the frames}
PKG=com.thomas0maged.relay
RUNNER=com.thomas0maged.relay.test/androidx.test.runner.AndroidJUnitRunner

APK=$(ls app/build/outputs/apk/release/*.apk | head -1)
TESTAPK=$(ls app/build/outputs/apk/androidTest/release/*.apk | head -1)

rm -rf screenshots && mkdir -p screenshots
adb wait-for-device
for i in $(seq 1 120); do
  if [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; then break; fi
  sleep 2
done
adb shell input keyevent 82 || true
adb shell settings put global hide_error_dialogs 1 || true
sleep 2

echo "installing $APK"
adb install -r -t "$APK"
echo "installing $TESTAPK"
adb install -r -t "$TESTAPK"

adb logcat -c || true
adb shell am start -n "$PKG/.MainActivity" || true
sleep 8
adb exec-out screencap -p > "screenshots/${NAME}-01-start.png" || true

# The one method: it clears the stored skin and asserts the app opens on Muse, and it photographs
# what it found. The link comes from the secret the same way the walks get it.
set +e
adb shell am instrument -w -e class com.thomas0maged.relay.WalkTest#aFreshInstallOpensOnTheMuseLook \
  $( [ -n "${WALK_TOKEN:-}" ] && printf -- '-e relayLink %s' "$WALK_TOKEN" ) "$RUNNER" > instrumentation.txt 2>&1
code=$?
set -e
sleep 2
adb exec-out screencap -p > "screenshots/${NAME}-02-chat.png" || true
# The third frame has to be a different screen or it is the second one again with a new name (run
# 49009717949 shipped two 1310009-byte files). Leaving the app is a change the camera can see.
adb shell input keyevent KEYCODE_HOME || true
sleep 3
adb exec-out screencap -p > "screenshots/${NAME}-03-home.png" || true

adb pull "/sdcard/Android/data/$PKG/files/shots/." screenshots/ || true
adb root > /dev/null 2>&1 || true
sleep 1
adb pull "/data/data/$PKG/files/shots/." screenshots/ || true
ls -l screenshots || true
grep -E "OK \(1 test\)|FAILURES|AssertionError" instrumentation.txt || true
# Both ways of failing count: the stream says a test failed, or the command itself failed.
if smoke_failed instrumentation.txt; then
  echo "smoke $NAME failed on the device - see instrumentation.txt"
  grep -m 3 -E "AssertionError|INSTRUMENTATION_STATUS: stack=" instrumentation.txt || true
  exit 1
fi
if [ "$code" != "0" ]; then
  echo "smoke $NAME: am instrument exited $code"
  exit 1
fi
# A green stream that ran nothing is a false green: `am instrument` prints "OK (0 tests)" when the
# method name does not match, and every check above passes on it. The one method has to have run.
if ! grep -q "OK (1 test)" instrumentation.txt; then
  echo "smoke $NAME: the stream does not say OK (1 test), so the method may not have run"
  grep -E "Tests run|OK \(|INSTRUMENTATION_CODE" instrumentation.txt || true
  exit 1
fi
# Two frames of the same screen are one frame and a copy; the hashes say which happened.
md5sum screenshots/*.png || true
exit 0
