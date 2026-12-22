#!/usr/bin/env bash
# Runs inside reactivecircus/android-emulator-runner's script step: adb and the
# built APKs are already there. It photographs the three chat walks and the eight
# control walks, and prints, for each walk, the files it produced, so a frame can
# be named from evidence instead of from a guess. The emulator step never fails on
# its own, so the gate at the end is what turns a red walk into a red job.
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
RUN=com.thomas0maged.relay.test/androidx.test.runner.AndroidJUnitRunner
SHOTS=/sdcard/Android/data/com.thomas0maged.relay/files/shots
mkdir -p frames/shots
mkdir -p frames/video

one() { # class#method, output file
  # A still frame says what the screen looked like; it cannot say what the walk did. Each method is
  # recorded while it runs. A recording that fails - the emulator drops ColorBuffers on a loaded
  # runner - is reported and never fails the walk: the frames and the trees stay the evidence.
  adb shell rm -f /sdcard/walk.mp4 > /dev/null 2>&1 || true
  adb shell screenrecord --time-limit 180 --bit-rate 4000000 /sdcard/walk.mp4 > /dev/null 2>&1 &
  recpid=$!
  adb shell am instrument -w -r -e class "com.thomas0maged.relay.$1" \
    $( [ -n "$LINK" ] && printf -- "-e maqar_link %s -e link %s" "$LINK" "$LINK" ) \
    $RUN > "$2" 2>&1 || true
  # screenrecord writes its file when it is interrupted, not when it is killed: SIGINT, then the pull
  # is tried whatever it says. A partial file still shows the walk up to where it stopped.
  adb shell pkill -INT screenrecord > /dev/null 2>&1 || true
  wait "$recpid" 2>/dev/null || true
  sleep 2
  echo "== $1"
  grep -aE "^Tests run:|^OK \(|FAILURES!!!" "$2" || true
  grep -a -B3 -A6 -E "^[0-9]+\) " "$2" | head -30 || true
  rec="frames/video/$(echo "$1" | tr '#/' '__').mp4"
  if adb pull /sdcard/walk.mp4 "$rec" > /dev/null 2>&1 && [ -s "$rec" ]; then
    echo "RECORDED $rec bytes=$(wc -c < "$rec" | tr -d ' ')"
  else
    echo "RECORD-FAILED $1: screenrecord produced no file on this runner"
  fi
}

list_shots() { adb shell ls "$SHOTS" 2>/dev/null | tr -d '\r' | sort; }

echo "== NewChatFramesTest"
one 'NewChatFramesTest#newChatSurvivesRestart' nc-restart-instrument.txt
adb shell am force-stop com.thomas0maged.relay; sleep 3
one 'NewChatFramesTest#newChatAfterColdStart' nc-cold-instrument.txt
one 'NewChatFramesTest#newChatArabic' nc-ar-instrument.txt

WALKS="tokenCounterShowsOnALongDraft emojiPickerOpensAndSearches slashListsTheTwoCommands messageMenuOffersTheActions theShareRowsBuildTheIntentTheyName theMaqarDrawsItselfAndTheBrowserDoorStillWorks fontsPickerShowsTheFacesAndAMixedLine theLocalModelsPageListsAllSixInBothLanguages"
for m in $WALKS; do
  BEFORE=$(list_shots)
  one "WalkTest#$m" "walk-$m.txt"
  AFTER=$(list_shots)
  echo "PRODUCED-BY $m"
  comm -13 <(echo "$BEFORE") <(echo "$AFTER") | sed 's/^/  /'
done

adb pull "$SHOTS" frames/shots/ || true
adb logcat -d > logcat.txt || true
echo "FRAMES-IN-RUN"
ls -l frames/shots | tail -n +2 | awk '{print $5, $9}'

PASSED=0; FAILED=0
for f in nc-restart-instrument.txt nc-cold-instrument.txt nc-ar-instrument.txt walk-*.txt; do
  [ -f "$f" ] || continue
  if grep -aq "FAILURES!!!" "$f"; then FAILED=$((FAILED+1)); else PASSED=$((PASSED+1)); fi
done
echo "WALK-SUMMARY passed=$PASSED failed=$FAILED"

bad=0
for f in nc-restart-instrument.txt nc-cold-instrument.txt nc-ar-instrument.txt walk-*.txt; do
  [ -f "$f" ] || continue
  if grep -aq "FAILURES!!!" "$f"; then echo "::error::$f FAILURES"; bad=$((bad+1)); fi
done
if [ "$bad" != "0" ]; then echo "::error::$bad walk file(s) failed"; exit 1; fi
echo FRAME-GATE ok
