#!/usr/bin/env bash
# One APK, one emulator: install it, launch it, and write down what the process said.
#
# $1 = path to the APK, $2 = a label for the row (an API level, or "single").
# Everything lands in out/ so the job can keep it whether the app lived or died.
#
# Deliberately no `set -e`: a failing adb command is a result to record, not a reason to stop
# before the screenshot.
set +e

APK="${1:-}"
LABEL="${2:-single}"
if [ -z "$APK" ]; then
  # His exact file first, then the release variant this run built, then anything else.
  if [ -f dist/exact.apk ]; then
    APK=dist/exact.apk
  elif ls apk/dist/*release*.apk >/dev/null 2>&1; then
    APK=$(ls apk/dist/*release*.apk | head -1)
  else
    APK=$(ls apk/*.apk 2>/dev/null | head -1)
  fi
fi

mkdir -p out
if [ -z "$APK" ] || [ ! -f "$APK" ]; then
  echo "NO-APK: nothing to install (path='$APK')" | tee out/summary.txt
  exit 1
fi
{
  echo "LABEL=$LABEL"
  echo "APK=$APK"
  sha256sum "$APK" 2>/dev/null
} | tee out/summary.txt

adb logcat -c

adb install -r -t "$APK" > out/install.txt 2>&1
if grep -q "Success" out/install.txt; then
  echo "INSTALLED=yes" | tee -a out/summary.txt
else
  echo "INSTALLED=no" | tee -a out/summary.txt
  head -3 out/install.txt | tee -a out/summary.txt
fi

# Three cold starts, not one. A single `am start -W` on a shared runner is one sample of a number
# that moves with the machine: two builds compared on one sample each read as a 400 ms regression
# once, and there was no way to tell it from the runner (main, 16 Dec). The first start stays the
# file the rest of this script reads; all three go to starts.txt so a comparison has a spread.
for i in 1 2 3; do
  adb shell am force-stop com.thomas0maged.relay > /dev/null 2>&1
  sleep 2
  adb shell am start -W -n com.thomas0maged.relay/.MainActivity > "out/start-$i.txt" 2>&1
  printf 'start-%s ' "$i" >> out/starts.txt
  grep -E 'LaunchState|TotalTime|WaitTime' "out/start-$i.txt" | tr '\n' ' ' >> out/starts.txt
  echo >> out/starts.txt
done
cp out/start-1.txt out/start.txt
sleep 15

PID=$(adb shell pidof com.thomas0maged.relay 2>/dev/null | tr -d '\r')
if [ -n "$PID" ]; then
  echo "ALIVE=yes pid=$PID" | tee -a out/summary.txt
else
  echo "ALIVE=no" | tee -a out/summary.txt
fi

adb logcat -b crash -d > out/crash.txt 2>&1
head -5 out/crash.txt | tee -a out/summary.txt

adb logcat -d > out/logcat.txt 2>&1

# A kill by the low-memory killer leaves no Java trace and no crash buffer: the process is simply
# gone. On a 3.5 GB phone with a 119 MB APK that is a real candidate, so it is recorded by name.
adb shell dumpsys meminfo com.thomas0maged.relay > out/meminfo.txt 2>&1
head -10 out/meminfo.txt | tee -a out/summary.txt
grep -iE 'am_kill|lowmemorykiller|Killing [0-9]+:com\.thomas0maged' out/logcat.txt \
  | tail -10 > out/kill.txt
head -3 out/kill.txt | tee -a out/summary.txt

adb shell dumpsys activity activities 2>/dev/null \
  | grep -E 'mResumedActivity|topResumedActivity' > out/top.txt
head -2 out/top.txt | tee -a out/summary.txt

adb exec-out screencap -p > out/first.png
ls -l out/first.png

cat out/summary.txt

# A green job that installed nothing is how a void result got read as a working app once tonight.
if grep -q "INSTALLED=yes" out/summary.txt && grep -q "ALIVE=yes" out/summary.txt; then
  echo "RESULT=alive" | tee -a out/summary.txt
  exit 0
fi
echo "RESULT=dead" | tee -a out/summary.txt
exit 1
