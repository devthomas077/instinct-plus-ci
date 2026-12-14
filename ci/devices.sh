#!/usr/bin/env bash
# The device matrix's runner. Same journey as ci/walks.sh, with the three things that run proved
# are missing: it waits until the app is really on screen before it takes the start frame, it can
# boot the phone in another language, and it pulls the app's own shots on Android 11, where adb
# cannot read /sdcard/Android/data as the shell user.
#
#   ci/devices.sh <name> "<WalkTest#method [WalkTest#method ...]>"
#
# LOCALE (optional, e.g. ar-EG) boots the phone in that language first.
set -euo pipefail

NAME=${1:?walk name}
shift
METHODS=${*:?at least one test method}
PKG=com.thomas0maged.relay
TESTER=$PKG.test
APK=$(ls app/build/outputs/apk/release/app-release.apk 2>/dev/null || ls app/build/outputs/apk/release/*.apk | head -1)
TESTAPK=$(ls app/build/outputs/apk/androidTest/release/*.apk | head -1)

wait_boot() {
  adb wait-for-device
  for i in $(seq 1 150); do
    if [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; then return 0; fi
    sleep 2
  done
  echo "::error::the phone never finished booting"
  exit 1
}

wait_boot

# The walk sets the app's own language, but only the system locale mirrors the whole layout, and
# that is where the RTL inset bugs live.
if [ -n "${LOCALE:-}" ]; then
  echo "booting the phone in $LOCALE"
  adb shell "setprop persist.sys.locale '$LOCALE'" || true
  adb shell "settings put system system_locales '$LOCALE'" || true
  adb reboot || true
  sleep 15
  wait_boot
  echo "locale now: $(adb shell getprop persist.sys.locale | tr -d '\r')"
  sleep 5
fi

adb shell input keyevent 82 || true
adb shell settings put global hide_error_dialogs 1 || true
adb shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS > /dev/null 2>&1 || true
sleep 3

echo "device: $(adb shell getprop ro.product.model | tr -d '\r') api $(adb shell getprop ro.build.version.sdk | tr -d '\r') locale $(adb shell getprop persist.sys.locale | tr -d '\r')"
adb shell wm size
adb shell wm density

echo "installing $APK"
adb install -r -t "$APK"
echo "installing $TESTAPK"
adb install -r -t "$TESTAPK"

rm -rf screenshots && mkdir -p screenshots
adb logcat -c || true

# The app has to be the thing on screen before the first frame means anything. On a busy runner
# the link handoff returns while the app is still drawing: the start frame came back white on the
# Pixel 5 and the launcher on the Nexus One (run 48419643243).
wait_for_app() {
  for i in $(seq 1 45); do
    if adb shell dumpsys activity activities 2>/dev/null | grep -q "mResumedActivity.*$PKG"; then
      echo "the app is the resumed activity"
      return 0
    fi
    adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 > /dev/null 2>&1 || true
    sleep 2
  done
  echo "::warning::the app never became the resumed activity, the start frame may not be the app"
  return 0
}

snap() {
  local point="$1"
  adb exec-out screencap -p > "screenshots/${NAME}-${point}.png" || true
  echo "photographed ${NAME}-${point}"
}

# The build carries no link (a published APK must not), so the runner hands it one here.
adb shell am instrument -w -r -e class "$PKG.LinkGateTest#aRightLinkOpensTheChat" \
  -e relayLink "${WALK_TOKEN:?WALK_TOKEN must be set in the environment}" \
  "$TESTER/androidx.test.runner.AndroidJUnitRunner" > link.txt || true
wait_for_app
snap 01-start

set +e
for m in $METHODS; do
  echo "== $m"
  # A class#method that no longer exists runs nothing and still prints "OK (0 tests)", which reads
  # exactly like a pass. A walk that ran no test has not looked at anything.
  one="instrumentation-${NAME}-$(echo "$m" | tr '#/' '__').txt"
  adb shell am instrument -w -r -e class "$PKG.$m" \
    -e relayLink "$WALK_TOKEN" \
    "$TESTER/androidx.test.runner.AndroidJUnitRunner" | tee -a instrumentation.txt | tee "$one"
  if ! grep -qE "OK \(1 test\)|Tests run: 1" "$one"; then
    echo "::error::NO TEST RAN: «$m» matched no test in this build - the walk looked at nothing"
    exit 1
  fi
done
set -e

adb shell am force-stop "$PKG" || true
sleep 2
adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 > /dev/null 2>&1 || true
sleep 8
snap 02-after-path

adb shell settings put system accelerometer_rotation 0 || true
adb shell settings put system user_rotation 1 || true
sleep 4
snap 03-rotated
adb shell settings put system user_rotation 0 || true
sleep 2

adb logcat -d > logcat.txt || true

# What the renderer said about itself, kept beside the frames. The job log cannot be read from
# where the walk is reviewed, so a surface that never presents has to explain itself in a file
# that travels with the pictures: the device's own GLES strings first, then every MaqarProbe,
# Filament, SceneView, EGL or GLES line from the walk, then the same filtered to warnings and
# errors. MaqarProbe is the app's own renderer: "gles fps=" and "gles attached WxH boxes=N".
{ echo "ro.opengles.version: $(adb shell getprop ro.opengles.version | tr -d '\r')"
  adb shell dumpsys SurfaceFlinger 2>/dev/null | grep -iE 'GLES|renderer' | head -5
} > screenshots/gl.txt 2>&1 || true
grep -iE 'maqarprobe|filament|sceneview|swapchain|egl|glgeterror|gles|gralloc|surfaceview' logcat.txt \
  | head -200 > screenshots/gl-logcat.txt || true
grep -E ' (E|W) ' logcat.txt \
  | grep -iE 'egl|gl|surface|filament|sceneview|gralloc|alloc|buffer' | head -120 \
  > screenshots/gl-errors.txt || true
echo "::notice::GLES $(grep -i 'GLES:' screenshots/gl.txt | head -1 || true)"
adb shell dumpsys activity activities > activities.txt || true

# adb cannot read /sdcard/Android/data as the shell user from Android 11 on, which is why the API 30
# failure came back with no picture at all. These are AOSP images, so adb root is available; run-as
# is the fallback for a debuggable build.
pull_shots() {
  local dir="/sdcard/Android/data/$PKG/files/shots"
  adb root > /dev/null 2>&1 || true
  adb wait-for-device
  sleep 3
  if adb pull "$dir/." screenshots/ > /dev/null 2>&1; then
    echo "pulled the app's own shots"
    return 0
  fi
  local names
  names=$(adb shell run-as "$PKG" ls "$dir" 2>/dev/null | tr -d '\r')
  if [ -z "$names" ]; then
    echo "::warning::no app shots could be pulled from $dir"
    return 0
  fi
  for f in $names; do
    case "$f" in
      *.png|*.xml) adb exec-out run-as "$PKG" cat "$dir/$f" > "screenshots/$f" || true ;;
    esac
  done
  echo "pulled the app's own shots with run-as"
}
pull_shots
adb shell rm -rf "/sdcard/Android/data/$PKG/files/shots" 2>/dev/null || true
ls -l screenshots || true

# The numbers behind every pixel assertion, printed into the log and the job summary, so a verdict
# on a frame is readable without opening the picture afterwards.
shopt -s nullglob
for f in screenshots/band-*.txt; do
  echo "::notice::$(basename "$f" .txt): $(cat "$f")"
done
shopt -u nullglob

# A test that failed or errored is a red walk, whatever the OK counts say. The lines that name the
# failing test are printed first, so the log says which assertion went red and not only that one did.
grep -E "^INSTRUMENTATION_STATUS: (class|test|stack)=|Failures: [1-9]|FAILURES!!!" instrumentation.txt | tail -30 || true
if grep -qE "INSTRUMENTATION_STATUS_CODE: -[0-9]|FAILURES!!!|Failures: [1-9]|Process crashed" instrumentation.txt; then
  echo "::error::walk $NAME failed - see instrumentation.txt"
  exit 1
fi
echo "walk $NAME finished"
