#!/usr/bin/env bash
# Open the work screen («الشغل») on the emulator and photograph its states, then open the door
# into it from the More sheet and photograph what acting on an agent looks like.
#
# One emulator, one test class: this is not the ten-walk matrix, it is the one screen that was
# added, and it has to show a frame for each state it can be in. The frames land in ./screenshots
# and the numbers the endpoint sent land in ./dash-data.json, so the report can put the two side by
# side instead of asking anyone to trust the picture.
#
# This step fails loudly. A green emulator step that never installed the APK, never ran the test or
# never drew a frame is worse than a red one: on 14 Dec two runs of this workflow were green in 84
# and 95 seconds - shorter than the three 40-second waits inside the test - and there was nothing
# to look at afterwards. So every stage below states what it found and exits non-zero when it did
# not find it.
set -euo pipefail

PKG=com.thomas0maged.relay
TESTER=$PKG.test

fail() { echo "::error title=The walk did not happen::$*"; exit 1; }

# ---- where the two APKs actually are ----------------------------------------
# `actions/upload-artifact` keeps the path it was given, so a download into a subdirectory lands
# them nested (app/build/outputs/apk/app/build/outputs/apk/release/app-release.apk) and a download
# into "." lands them where the build wrote them. Searching for the files instead of trusting one
# layout is the difference between a walk and a green step with nothing in it.
APK=$(find . -type f -name 'app-release.apk' -path '*/outputs/apk/release/*' | head -1)
TESTAPK=$(find . -type f -name '*.apk' -path '*/outputs/apk/androidTest/release/*' | head -1)
[ -n "$APK" ] || fail "no release APK anywhere under this workspace - download-artifact put it somewhere this script does not see"
[ -n "$TESTAPK" ] || fail "no androidTest APK anywhere under this workspace"
echo "APK=$APK ($(stat -c%s "$APK") bytes)"
echo "TESTAPK=$TESTAPK ($(stat -c%s "$TESTAPK") bytes)"

# ---- the emulator ------------------------------------------------------------
adb wait-for-device || fail "adb has no device"
BOOTED=0
for i in $(seq 1 150); do
  if [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; then BOOTED=1; break; fi
  sleep 2
done
[ "$BOOTED" = "1" ] || fail "the emulator never finished booting (300 s)"
echo "BOOT-COMPLETED after $((i * 2))s"
adb shell input keyevent 82 || true
# A busy runner puts the system's own "isn't responding" dialog over the app; the app is what is
# under test here.
adb shell settings put global hide_error_dialogs 1 || true
adb shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS > /dev/null 2>&1 || true
sleep 3

# ---- install, and prove it --------------------------------------------------
echo "installing $APK"
adb install -r -t "$APK" 2>&1 | tee install-app.txt || fail "adb install of the app failed"
grep -q "Success" install-app.txt || fail "adb install of the app did not say Success"
echo "installing $TESTAPK"
adb install -r -t "$TESTAPK" 2>&1 | tee install-test.txt || fail "adb install of the test APK failed"
grep -q "Success" install-test.txt || fail "adb install of the test APK did not say Success"
# The package has to be there before an instrumented run can find it.
adb shell pm list packages | grep -q "^package:$PKG$" || fail "$PKG is not installed on the device after a successful install"

# ---- the walk ---------------------------------------------------------------
rm -rf screenshots && mkdir -p screenshots
adb logcat -c || true

set +e
adb shell am instrument -w -r \
  -e class "$PKG.DashWalkTest,$PKG.DashDoorTest" \
  $( [ -n "${WALK_TOKEN:-}" ] && printf -- '-e relayLink %s' "$WALK_TOKEN" ) \
  -e relayThread "${WALK_THREAD:-walk}" \
  $( [ -n "${DASH_LINK:-}" ] && printf -- '-e dashLink %s' "$DASH_LINK" ) \
  "$TESTER/androidx.test.runner.AndroidJUnitRunner" 2>&1 | tee instrumentation.txt
CODE=${PIPESTATUS[0]}
set -e

adb logcat -d > logcat.txt || true
adb shell dumpsys activity activities > activities.txt || true

# The frames are written to the app's external files dir; the fallback is its internal one.
adb pull "/sdcard/Android/data/$PKG/files/shots" screenshots || true
if [ ! -d screenshots/shots ]; then
  adb exec-out run-as "$PKG" tar -c files/shots 2>/dev/null | tar -x -C screenshots || true
fi

echo "---- what the runner said ----"
grep -E "INSTRUMENTATION_STATUS: class=|INSTRUMENTATION_STATUS_CODE|OK \([0-9]+ tests\)|FAILURES|DASH-TEST|DASH-MATCH|DASH-SHOT|DASH-WAIT|WORK state" instrumentation.txt | head -60 || true
echo "---- the frames ----"
ls -l screenshots/shots 2>/dev/null || true

# ---- the three things that make this a walk and not a green step ------------
[ "$CODE" = "0" ] || fail "the instrumentation exited $CODE (see instrumentation.txt)"
grep -q "INSTRUMENTATION_STATUS: class=" instrumentation.txt || fail "no test class ever started - am instrument ran nothing"
grep -Eq "OK \([6-9][0-9]* tests\)" instrumentation.txt || fail "the runner did not report OK (6 tests) - the states and the door were not all drawn"
# The data frame is 31-work-data when the endpoint answered and 31-work-failed when it did not;
# either is a real result. The other two states are always expected.
FRAMES=$(find screenshots -name '*.png' 2>/dev/null | wc -l)
[ "$FRAMES" -ge 3 ] || fail "only $FRAMES frame(s) came off the device; the walk photographs three states"
{ [ -f screenshots/shots/31-work-data.png ] || [ -f screenshots/shots/31-work-failed.png ]; } \
  || fail "no data-state frame (31-work-data.png or 31-work-failed.png)"
# The door: the More sheet with the row on it, and the screen it opens.
[ -f screenshots/shots/40-door-more.png ] || fail "no frame of the More sheet (40-door-more.png)"
[ -f screenshots/shots/41-door-work.png ] || fail "no frame of the screen the door opened (41-door-work.png)"
# Acting on an agent: the three buttons, and the honest failure when a command cannot be sent.
[ -f screenshots/shots/42-agent-actions.png ] || fail "no frame of the agent's actions (42-agent-actions.png)"
[ -f screenshots/shots/43-command-failed.png ] || fail "no frame of a command that did not go (43-command-failed.png)"
[ -f screenshots/shots/32-work-empty.png ] || fail "no empty-state frame (32-work-empty.png)"
[ -f screenshots/shots/33-work-error.png ] || fail "no error-state frame (33-work-error.png)"

echo "WALK-OK frames=$FRAMES"
exit 0
