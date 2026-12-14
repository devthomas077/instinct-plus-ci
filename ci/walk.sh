#!/usr/bin/env bash
# Install the built APK on the emulator, open every screen, keep a picture of each.
set -euo pipefail

PKG=com.thomas0maged.relay
TESTER=$PKG.test
APK=$(ls app/build/outputs/apk/release/app-release.apk 2>/dev/null || ls app/build/outputs/apk/release/*.apk | head -1)
TESTAPK=$(ls app/build/outputs/apk/androidTest/release/*.apk | head -1)

adb wait-for-device
for i in $(seq 1 120); do
  if [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; then break; fi
  sleep 2
done
adb shell input keyevent 82 || true
# A loaded runner makes System UI and the launcher ANR, and their dialog covers the app.
# The app is what is under test here, so the system's own error dialogs stay away.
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
# The three states of the relay link, photographed. The build carries no token: the right link is
# handed to the runner here, from the walk token, so nothing about it lands in the APK.
adb shell am instrument -w -r \
  -e class "$PKG.LinkGateTest" \
  -e relayLink "${WALK_TOKEN:?WALK_TOKEN must be set in the environment}" \
  "$TESTER/androidx.test.runner.AndroidJUnitRunner" | tee instrumentation.txt
# The walk itself needs the same link, or every screen would open on the link gate.
adb shell am instrument -w -r \
  -e class "$PKG.WalkTest" \
  -e relayLink "${WALK_TOKEN:?WALK_TOKEN must be set in the environment}" \
  "$TESTER/androidx.test.runner.AndroidJUnitRunner" | tee -a instrumentation.txt
set -e

# Offline phase: network off, app killed, then the passes that only have the phone to read
# from and write to. Each pass is its own instrumentation run because force-stop would kill
# a runner living inside the app process.
echo "offline phase"
adb shell cmd connectivity airplane-mode enable || adb shell svc wifi disable || true
sleep 6
# Prove the phone really is off the network before the passes that depend on it.
if adb shell ping -c 1 -W 2 8.8.8.8 > /dev/null 2>&1; then
  echo "WARNING: the emulator still answers pings with airplane mode on"
else
  echo "network is off: ping fails"
fi
adb shell am force-stop "$PKG"
sleep 2

run_one() {
  adb shell am instrument -w -r \
    -e class "$PKG.WalkTest#$1" \
    "$TESTER/androidx.test.runner.AndroidJUnitRunner" | tee -a instrumentation.txt
}

set +e
run_one offlineStillShowsTheConversation
run_one offlineQueuesWhileTheNetworkIsOff
# The app dies with the rows still queued; they have to survive that.
adb shell am force-stop "$PKG"
sleep 2
adb shell cmd connectivity airplane-mode disable || adb shell svc wifi enable || true
sleep 8
run_one queuedMessagesGoOutWhenTheNetworkReturns
set -e

# The offline passes send real messages to the relay. They are found by their marker and
# hard-deleted, then the list is read back to prove nothing of theirs is left.
# The same thread the app in this build writes to: the walk token, never his own conversation.
# The walk token comes from the environment (a CI secret), never from this file.
RELAY="https://relay.thomas0maged.workers.dev/r/${WALK_TOKEN:?WALK_TOKEN must be set in the environment}/"
if command -v curl > /dev/null; then
  for id in $(curl -s "$RELAY/api/messages" | python3 -c "import sys,json;print(' '.join(m['id'] for m in json.load(sys.stdin).get('messages',[]) if any(k in (m.get('body') or '') for k in ('فحص أوفلاين','Reply in English only'))))" 2>/dev/null); do
    curl -s -X POST "$RELAY/api/delete" -H "content-type: application/json" -d "{\"id\":\"$id\"}" > /dev/null || true
  done
  left=$(curl -s "$RELAY/api/messages" | python3 -c "import sys,json;print(sum(1 for m in json.load(sys.stdin).get('messages',[]) if any(k in (m.get('body') or '') for k in ('فحص أوفلاين','Reply in English only'))))" 2>/dev/null || echo "?")
  echo "offline test rows left on the relay: $left"
fi

adb logcat -d > logcat.txt || true
adb shell dumpsys activity activities > activities.txt || true
adb shell dumpsys window windows > windows.txt || true
adb pull "/sdcard/Android/data/$PKG/files/shots/." screenshots/ || true
adb shell rm -rf "/sdcard/Android/data/$PKG/files/shots" || true
ls -l screenshots || true

# A test that failed or errored is a red build, whatever the OK counts say.
if grep -qE "INSTRUMENTATION_STATUS_CODE: -|FAILURES!!!" instrumentation.txt; then
  echo "a walk step failed - see instrumentation.txt"
  exit 1
fi
ok_lines=$(grep -cE "^OK \([0-9]+ test" instrumentation.txt || true)
if [ "${ok_lines:-0}" -lt 5 ]; then
  echo "the walk failed on the emulator - see instrumentation.txt"
  exit 1
fi
