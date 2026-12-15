#!/usr/bin/env bash
# The three design-system skins in both languages, photographed off the running app.
#
# $1 = app APK, $2 = androidTest APK. The demo room link comes in $DEMO_LINK and is never a
# literal: it is written into the app's own prefs by the test, so the app leaves the setup screen
# and draws the chat the skins are made of.
#
# Before anything is uploaded, every text file this script writes is scrubbed of that link and the
# job fails if a copy survives. A public artifact holding a room token is the leak we closed in
# c6aabb9 wearing a different coat.
set +e

APK="${1:-}"
TEST_APK="${2:-}"
LINK="${DEMO_LINK:-}"
mkdir -p shots
{
  echo "APP=$APK"
  echo "TEST=$TEST_APK"
  echo "LINK_SET=$([ -n "$LINK" ] && echo yes || echo no)"
} | tee shots/summary.txt

if [ -z "$LINK" ]; then
  echo "NO-LINK: DEMO_LINK is empty; there is nothing to photograph" | tee -a shots/summary.txt
  exit 1
fi
if [ -z "$APK" ] || [ ! -f "$APK" ] || [ ! -f "$TEST_APK" ]; then
  echo "NO-APK: app='$APK' test='$TEST_APK'" | tee -a shots/summary.txt
  exit 1
fi

# 432dp: 1080 px at 400 dpi, which is what the design was drawn for.
adb shell wm size 1080x2340
adb shell wm density 400
adb shell settings put global window_animation_scale 0
adb shell settings put global transition_animation_scale 0
adb shell settings put global animator_duration_scale 0

adb install -r -t "$APK" > shots/install-app.txt 2>&1
grep -q "Success" shots/install-app.txt && echo "APP_INSTALLED=yes" | tee -a shots/summary.txt \
  || { echo "APP_INSTALLED=no" | tee -a shots/summary.txt; exit 1; }

adb install -r -t "$TEST_APK" > shots/install-test.txt 2>&1
grep -q "Success" shots/install-test.txt && echo "TEST_INSTALLED=yes" | tee -a shots/summary.txt \
  || { echo "TEST_INSTALLED=no" | tee -a shots/summary.txt; exit 1; }

# No -r: the raw status bundle is what echoes the instrumentation arguments back into a file that
# gets published. The human-readable summary carries the result and the count.
adb shell am instrument -w \
  -e link "$LINK" \
  -e class com.thomas0maged.relay.DsSkinsTest \
  com.thomas0maged.relay.test/androidx.test.runner.AndroidJUnitRunner \
  > shots/instrumentation.txt 2>&1
echo "INSTRUMENT_EXIT=$?" | tee -a shots/summary.txt
tail -12 shots/instrumentation.txt | tee -a shots/summary.txt

adb logcat -d > shots/logcat.txt 2>&1
adb pull /sdcard/Android/data/com.thomas0maged.relay/files/shots shots/pulled > shots/pull.txt 2>&1
tail -5 shots/pull.txt | tee -a shots/summary.txt

COUNT=$(find shots -name 'ds-*.png' | wc -l)
echo "FRAMES=$COUNT" | tee -a shots/summary.txt

# Scrub before the artifact exists. Anything left over fails the job rather than being published.
LEAKED=0
for f in $(find shots -type f -name '*.txt'); do
  if grep -qF "$LINK" "$f" 2>/dev/null; then
    sed -i "s|$LINK|<link-redacted>|g" "$f"
    if grep -qF "$LINK" "$f" 2>/dev/null; then
      echo "SCRUB-FAILED: $f still holds the link" | tee -a shots/summary.txt
      LEAKED=1
    else
      echo "SCRUBBED: $f" | tee -a shots/summary.txt
    fi
  fi
done
if [ "$LEAKED" -ne 0 ]; then exit 1; fi

if [ "$COUNT" -ge 6 ]; then exit 0; fi
echo "TOO-FEW-FRAMES: expected 6, found $COUNT" | tee -a shots/summary.txt
exit 1
