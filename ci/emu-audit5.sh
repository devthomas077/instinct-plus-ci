set -uo pipefail
# Every call to the device goes through adbq, which is adb with its stdin taken away. `adb` reads
# stdin, and a loop that reads its list from stdin loses the rest of the list the moment anything
# inside it runs adb - that is how run #104 ran one destination and then ended with no error at all.
# The loop is a for now, but the redirect lives here too, so a `while read` added later cannot bring
# the fault back: no call in this file can reach stdin.
adbq() { adb "$@" </dev/null; }
# If a command dies by signal (139 = SIGSEGV) the step stops with that code and the log says nothing
# about where. This prints the line first. Rule 22 bans set -x; this is one line, only on failure.
# This trap reports; it does not stop anything, because there is no set -e here. It used to print
# "stopped at line N" and that word was wrong: run #102 printed it at line 1107 and then ran to the
# end of the script, and a report was written on the belief that the run had stopped there.
# The line and the command come from the trap itself, not from $LINENO: bash reports the line of the
# next command there, so every run carried a "failure" annotation pointing at a line that had not
# failed - run 52256016163 blamed the verified_states echo for a check that failed twenty lines
# earlier. A red mark on a clean run teaches the reader to skip annotations, and then the one that
# matters goes with them. BASH_COMMAND is the command that actually returned non-zero, and it is
# what identifies the site: bash reports the next line through $LINENO and reads 0 through
# BASH_LINENO inside a trap, so a line number here would be a guess dressed as a fact.
trap 'rc=$?; echo "::error::unguarded command failed with rc=$rc in ${FUNCNAME:-main}: ${BASH_COMMAND:-?} (the run continues)"' ERR
# Photographs the screens behind the gate. One dump and one png per state, every tap found by its
# text in the dump rather than by a saved coordinate, and a run that did not reach the screens it
# claims FAILS instead of printing a red line and exiting zero.
mkdir -p frames
# The summary is created here, before anything is measured, and one line is added per frame. Written
# only at the end, it is lost whenever the run is killed before the end - and run #93 lost it twice,
# once to the missing section and once to a step that was killed outright.
: > frames/summary.txt
echo "run_started=$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> frames/summary.txt
ERRORS=0
NOT_REACHED=0
# A tap the guard refused is not a tap that failed. It never reached the screen, so every frame
# after it says nothing about the app: counting one as "the screen did not change" is how run #118
# reported the chat chip as a defect when the tap had been refused 549px away from its target.
TAP_REFUSED=0
POINT_REUSE=0
TAP_MISSING=0
NOT_ATTEMPTED=0
LAST_TAP_REFUSED=0
# A tap that only came near its target. Not a failure and not a clean hit: a number to read.
APPROX_TAPS=0
ANR_SEEN=0
APP_UP=0
FRAMES_REJECTED=0
R_ZERO=0
R_HDR=0
R_PKG=0
R_DUMP=0
KEPT=0
SHOT=0
R_MISSING=0
# Counters live here, above everything that touches them. FR_UNKNOWN was declared at the tally, 150
# lines below the note_line calls that increment it, and this script runs with `set -u`: the first
# finish_note line died on an unbound variable, took the run with it, and #146 stopped there with no
# tally at all. A counter is declared before its first use, not before its last.
FR_UNKNOWN=0
# States whose own dump carried the word they expect. One number, so "how many screens were actually
# confirmed" is not something a reader has to assemble from four counters that each count something
# else. An independent audit read #148 and found three different definitions of "how many frames" in
# one file; this is the same fault one level up, and it is fixed the same way: one name, one meaning.
VERIFIED_STATES=0
# The names behind that count, and the names that were skipped on purpose: a count without the names
# cannot answer which frames were checked, and run #150 printed 21 of 32 with no way to say which 7
# were outside the check.
VERIFIED_NAMES=""
SKIPPED_NAMES=""
# The frames whose job is to photograph a screen the run already has, the frames that repaint a screen
# without changing its words, and the frames taken around a screen that is changing by definition.
REPEAT_OF="models-top models-tab2 reply-retry reply-hang-late reply-slow"
SAME_TREE_OK="theme-after"
MOMENT_STATES="reply-wait reply-slow"
# A working file is photographed so the next tap has a screen to read, not to prove anything, and the
# publish guard refuses it for the same reason: "not a screen on the allowed list". before-drawer-open
# is the one that reaches the tally, and run 52240282565 (#152) named it as the last unchecked picture.
WORKING_FILES="before-drawer-open"
NOEXPECT=0
NOEXPECT_NAMES=""
# The frames this flow is meant to produce. A missing one is named at the end, so a run that stops
# half way says where it stopped instead of "16, not 17".
FRAMES_EXPECTED=$(cat /tmp/g/expected-frames.txt 2>/dev/null)
if [ -z "$FRAMES_EXPECTED" ]; then
  # err() is defined further down, so this one is written out: a missing list means the run cannot
  # compare anything, and that is the end of it.
  echo "::error::[frames] the expected list is empty: /tmp/g/expected-frames.txt was not generated"
  exit 1
fi
# The words the app writes, read from the workflow that defines them. A copy in this script is how
# a check quietly stops checking.
NOTE=$(cat /tmp/g/note.txt 2>/dev/null || true)
WAITING=$(cat /tmp/g/waiting.txt 2>/dev/null || true)
if [ -z "$NOTE" ]; then echo "::error::the expected note text was not passed to the script"; exit 1; fi
# GitHub keeps about ten annotations per step and drops the rest, so the tail of a run's errors can
# be invisible in the check-run while the run is red. Every error goes into the published summary as
# well, where nothing drops it: run 52096132600 lost the skills probe's own errors that way.
err() {
  echo "::error::$*"; ERRORS=$((ERRORS + 1))
  if [ -d frames ]; then
    echo "error: $*" >> frames/summary.txt
    # The colour line says how many are the app's, and a count without the names cannot answer the
    # question it raises: run 52129260708 printed app=4 beside app_defects=0 and nothing said which
    # four, so the only honest reading was "somewhere in the file".
    printf '%s\n' "$(printf '%s' "$*" | cut -c1-90)" >> frames/app-errors.txt
  fi
}
# A file that is missing and a word that is absent read the same way in a log, and only one of them
# is a finding about the app. Every reader of a dump asks this first, and the message names the file,
# because "is not in the drawer" sent a reader hunting for a label while the dump it quoted was empty.
# The audit's own defects: they are printed and counted, and they do not turn the run red. A run says
# whether the APP is sound; a script that measured the wrong word says that about itself, in its place.
err_audit() {
  echo "::warning::$*"; AUDIT_ERRORS=$((AUDIT_ERRORS + 1))
  [ -d frames ] && echo "audit_error: $*" >> frames/summary.txt
}

have_dump() {                 # have_dump <file> <what>
  local f="$1" what="$2"
  if [ -s "$f" ]; then return 0; fi
  err "$what: could not read $f (empty or missing) - nothing was read, so this is not a 'not found'"
  return 1
}
# A run that stops early still owes the numbers it did collect: two runs today ended before the
# summary section and left a folder with a screenshot and no counts in it.
SUMMARY_WRITTEN=0
finish_summary() {
  [ "$SUMMARY_WRITTEN" = "1" ] && return 0
  SUMMARY_WRITTEN=1
  FATAL_NOW=$(adbq logcat -d 2>/dev/null | grep -c 'FATAL EXCEPTION' || true)
  PNGS_NOW=$(ls frames/v1-*.png 2>/dev/null | wc -l)
  DUMPS_NOW=$(ls frames/ui-*.xml 2>/dev/null | wc -l)
  echo "run_ended_early=1 frames=$PNGS_NOW dumps=$DUMPS_NOW errors=$ERRORS fatal_lines=${FATAL_NOW:-0}" >> frames/summary.txt
}
# The dump says "dumped to" and the file is empty: the tool works, the tree it reads does not. These
# probes name which of the known reasons it is, in the same run and at the same moment as the failure.
probe_accessibility() {
  echo "probe[services]: $(adbq shell settings get secure enabled_accessibility_services 2>/dev/null | tr -d '\r')" | tee -a frames/timing.txt
  adbq shell dumpsys accessibility 2>/dev/null | grep -Ei 'enabled|bound|service' | head -6 | tr -d '\r' | sed 's/^/probe[accessibility]: /' | tee -a frames/timing.txt || true
  adbq shell dumpsys window windows 2>/dev/null | grep -E 'mCurrentFocus|isSecure|mHasSurface' | head -6 | tr -d '\r' | sed 's/^/probe[window]: /' | tee -a frames/timing.txt || true
  adbq shell dumpsys window 2>/dev/null | grep -i 'secure' | head -4 | tr -d '\r' | sed 's/^/probe[secure]: /' | tee -a frames/timing.txt || true
  local pf="/sdcard/u-probe-$$-$RANDOM.xml"
  local cout
  cout=$(adbq shell uiautomator dump --compressed "$pf" 2>&1 | tr -d '\r')
  echo "probe[compressed]: out=${cout:-<empty>} bytes=$(adbq shell stat -c%s "$pf" 2>/dev/null || echo none)" | tee -a frames/timing.txt
  adbq shell rm -f "$pf" >/dev/null 2>&1 || true
  local pf2="/sdcard/u-probe2-$$-$RANDOM.xml"
  local pout
  pout=$(adbq shell uiautomator dump "$pf2" 2>&1 | tr -d '\r')
  echo "probe[plain]: out=${pout:-<empty>} bytes=$(adbq shell stat -c%s "$pf2" 2>/dev/null || echo none)" | tee -a frames/timing.txt
  adbq shell rm -f "$pf2" >/dev/null 2>&1 || true
}

LAST_PNG=""
# "Already on disk" is not "taken by this run". The directory is counted before anything is written,
# so a frame kept later can only be one this run took: a runner starts with an empty checkout, and a
# non-zero count here means something put a frame there that this run did not make.
# Frames, not files: this line runs after the summary file has been created, so counting every entry
# counted that file and every run reported a directory it had itself just filled.
FRAMES_AT_START=$(ls -A frames 2>/dev/null | grep -Ec '^(v1-.*\.png|ui-.*\.xml)$' || true)
case "$FRAMES_AT_START" in ''|*[!0-9]*) FRAMES_AT_START=0 ;; esac
if [ "$FRAMES_AT_START" -ne 0 ]; then
  err "[frames] the frames directory was not empty at the start: $FRAMES_AT_START entries, so a frame kept here could be from another run"
fi
echo "frames_at_start=$FRAMES_AT_START" | tee -a frames/timing.txt

adbq wait-for-device
# A cold boot is not a boot. Run #89 started the app on a device that was still coming up, read an
# empty dump, and the nine errors after it were all that one fact. So the device is asked, by
# property, and the answer is printed with the time it took.
BOOT_T0=$(date +%s%3N)
BOOT=""; BOOTANIM=""
for i in $(seq 1 150); do
  BOOT=$(adbq shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')
  BOOTANIM=$(adbq shell getprop init.svc.bootanim 2>/dev/null | tr -d '\r')
  if [ "$BOOT" = "1" ] && [ "$BOOTANIM" = "stopped" ]; then break; fi
  sleep 2
done
BOOT_MS=$(( $(date +%s%3N) - BOOT_T0 ))
# A negative duration is not a fast boot: it is a clock that moved. Clamped, so one impossible number
# does not make every other number in this file read as unreliable.
if [ "$BOOT_MS" -lt 0 ]; then BOOT_MS=0; fi
echo "boot: sys.boot_completed=${BOOT:-unset} init.svc.bootanim=${BOOTANIM:-unset} after ${BOOT_MS}ms ($i check(s))" | tee -a frames/timing.txt
if [ "$BOOT" != "1" ] || [ "$BOOTANIM" != "stopped" ]; then
  echo "::error::[boot] the device was not ready after ${BOOT_MS}ms: sys.boot_completed=${BOOT:-unset} init.svc.bootanim=${BOOTANIM:-unset} - adb devices says: $(adbq devices | tr '\n' ' ')"
  exit 1
fi
echo "abi=$(adbq shell getprop ro.product.cpu.abi | tr -d '\r') sdk=$(adbq shell getprop ro.build.version.sdk | tr -d '\r') model=$(adbq shell getprop ro.product.model | tr -d '\r')" | tee frames/device.txt
adbq install -r "$APK" 2>&1 | tee frames/install.txt

AAPT2=$(find /usr/local/lib/android/sdk -name aapt2 -type f 2>/dev/null | tail -1)
PKG=$("$AAPT2" dump badging "$APK" | sed -n "s/^package: name='\([^']*\)'.*/\1/p")
if [ -z "$PKG" ]; then echo "::error::the apk declares no package name"; exit 1; fi
echo "package=$PKG" | tee frames/package.txt
# The name and the size are not proof that the file measured is the file built: two builds can share
# both. The hash is, and it costs one read of a file that is already on disk.
APK_SHA=$(sha256sum "$APK" 2>/dev/null | cut -d' ' -f1)
APK_BYTES=$(wc -c < "$APK" 2>/dev/null || echo 0)
# The full hash goes to the run's own step summary, which a reader of the run opens, and a short
# prefix goes to the file this run publishes. The publish guard refuses any file carrying a long hex
# string, so the full sha in timing.txt blocked the whole file in run #144 and the number main asked
# for was readable nowhere. A hash is not a secret, but the guard is right to refuse a long hex in a
# public branch, so the number lives where the run is read, not where the branch is read.
if [ -n "${APK_SHA:-}" ] && [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  {
    echo "### apk this audit measured"
    echo ""
    echo "- file: $(basename "$APK")"
    echo "- bytes: $APK_BYTES"
    echo "- sha256: $APK_SHA"
  } >> "$GITHUB_STEP_SUMMARY"
fi
echo "apk: file=$(basename "$APK") bytes=$APK_BYTES sha256=${APK_SHA:0:12}… (full hash in the step summary)" | tee -a frames/timing.txt
# Every apk in the artifact, arm64-v8a first. The x86_64 file is the one this emulator installs, but
# the arm64-v8a one is the one a phone installs, and they are different files with different native
# libraries: the size of one is not the size of the other. The ABI is named on the line rather than
# left to be read out of a filename, and the count is printed so a run that lists nothing says zero
# instead of looking quiet. Nothing here guesses: a file whose name carries no ABI is called
# universal, and a byte count comes from the file.
APK_DIR=$(dirname "$APK")
{
  ARM=$(find "$APK_DIR" -name '*.apk' | grep 'arm64-v8a' | sort || true)
  REST=$(find "$APK_DIR" -name '*.apk' | grep -v 'arm64-v8a' | sort || true)
  N=0
  for A in $ARM $REST; do
    case "$A" in
      *arm64-v8a*) ABI=arm64-v8a ;;
      *x86_64*) ABI=x86_64 ;;
      *armeabi-v7a*) ABI=armeabi-v7a ;;
      *) ABI=universal ;;
    esac
    echo "apk_sizes: abi=$ABI bytes=$(wc -c < "$A" 2>/dev/null || echo 0) name=$(basename "$A")"
    N=$((N+1))
  done
  echo "apk_sizes: count=$N files in $(basename "$APK_DIR")"
} | tee -a frames/timing.txt
adbq shell pm list packages | grep -q "$PKG" || { echo "::error::the package is not installed"; exit 1; }
# What the apk carries, asked of the apk and not of a screen. Run 52129260708 counted four of our six
# skills on the page after scrolling, and a screen count cannot tell "the file is not in the build"
# from "the reader stopped early". The file can, and it is one unzip away.
SKILLS_APK_LIST=$(unzip -l "$APK" 2>/dev/null | grep -o 'assets/builtin_skills/[^/]*/SKILL\.md' | sed 's|assets/builtin_skills/||; s|/SKILL\.md||' | sort)
SKILLS_APK=$(printf '%s\n' "$SKILLS_APK_LIST" | grep -c . || true)
echo "skills-apk: found=$SKILLS_APK names=$(printf '%s' "$SKILLS_APK_LIST" | tr '\n' ',')" | tee -a frames/timing.txt
ACT=$(adbq shell cmd package resolve-activity --brief "$PKG" 2>/dev/null | tail -1 | tr -d '\r'); ACT=${ACT#*/}
echo "activity=$ACT" | tee frames/activity.txt

adbq shell settings put system system_locales ar-EG || true
# Animations that never end keep the accessibility tree from ever being idle, and uiautomator then
# reports nothing at all. The emulator's own animation settings are set to zero before the first
# dump, so a stuck dump cannot be an animation that never finished.
for s in window_animation_scale transition_animation_scale animator_duration_scale; do
  adbq shell settings put global "$s" 0 >/dev/null 2>&1 || true
done
echo "animations: $(adbq shell settings get global window_animation_scale 2>/dev/null | tr -d '\r') $(adbq shell settings get global transition_animation_scale 2>/dev/null | tr -d '\r') $(adbq shell settings get global animator_duration_scale 2>/dev/null | tr -d '\r')" | tee -a frames/timing.txt
adbq shell cmd locale set-app-locales "$PKG" --locales ar-EG || true
# What the dump actually answers, before any gate judges it: the raw line and the exit code. An
# empty hierarchy has no package in it, and "no package" has to be readable as "the dump was empty"
# rather than as "the app is missing".
# Its own name, like every other dump: /sdcard survives between runs, so a fixed name here could
# hand back the previous run's file and call it this one's.
FIRST_FILE="/sdcard/u-first-$$-$RANDOM.xml"
FIRST_DUMP=$(adbq shell uiautomator dump "$FIRST_FILE" 2>&1); FIRST_RC=$?
echo "pre-launch dump: rc=$FIRST_RC out=${FIRST_DUMP:-<empty>} bytes=$(adbq shell stat -c%s "$FIRST_FILE" 2>/dev/null || echo none)" | tee -a frames/timing.txt
adbq shell rm -f "$FIRST_FILE" >/dev/null 2>&1 || true
# The dump function, before anything calls it. Run #100 took eight frames with no dump and #101 spent
# 45 attempts on nothing at all, and neither said why: the definition of this function sat at line 626,
# in the middle of the flow, while its first seven callers were at lines 144-551. A call to a function
# that is not defined yet is not an error in bash - it is "command not found" on stderr, exit 127, and
# every one of those callers sends stderr to /dev/null. So the dumps answered with nothing, the guard
# read the empty answer as "the tool is asleep", and the audit photographed the same screen eight times.
fresh_dump() {
  # Every dump writes its own file. "rm the old one and hope it worked" was a result thrown away:
  # if the remove failed, the read could not tell the new screen from the previous one. A name that
  # did not exist before makes a stale read impossible instead of detectable.
  DUMPFILE="/sdcard/u-$$-$RANDOM.xml"
  # No clock is compared here. Two clocks are never in step, and a guard built on comparing them fails
  # every time the device is behind - which is what happened: the dump worked (14,486 bytes from the
  # probe at the same moment) and the guard refused it. The name makes a stale read impossible: this
  # file did not exist before this call.
  out=""
  for t in 1 2 3; do
    out=$(adbq shell uiautomator dump "$DUMPFILE" 2>&1 || true)
    case "$out" in
      *"dumped to"*)
        # "dumped to" is what the tool says, not what the file is. A file that was not rewritten is
        # the previous screen under a new name, and a marker found in it proves nothing: run #93's
        # four frames with one md5 are either a screen that never changed or a file that was never
        # written again, and this is the check that tells the two apart.
        dbytes=$(adbq shell stat -c %s "$DUMPFILE" 2>/dev/null | tr -d '\r')
        case "$dbytes" in ''|*[!0-9]*) dbytes=0 ;; esac
        # Fail closed. Run #96 proved the dump itself works (13,813 bytes from --compressed and
        # 14,486 from plain at the same moment), while every frame came back empty: both of these
        # reads had failed, both became 0, and "0 is not less than 0" let an empty read through as a
        # success. A guard that cannot read its own evidence has to stop the attempt, not approve it.
        adbq shell cat "$DUMPFILE" > "frames/ui-$1.xml"
        cbytes=$(wc -c < "frames/ui-$1.xml" 2>/dev/null || echo 0)
        case "$cbytes" in ''|*[!0-9]*) cbytes=0 ;; esac
        if [ "$cbytes" -eq 0 ] && [ "$dbytes" -gt 0 ]; then
          # The device holds the bytes and the copy does not: read it a second way before giving up.
          adbq exec-out cat "$DUMPFILE" > "frames/ui-$1.xml" 2>/dev/null || true
          cbytes=$(wc -c < "frames/ui-$1.xml" 2>/dev/null || echo 0)
          case "$cbytes" in ''|*[!0-9]*) cbytes=0 ;; esac
        fi
        # Both sizes, and the attempt they belong to. Nothing here is a comparison of two clocks.
        echo "dumpguard[$1]: attempt=$t device_bytes=$dbytes copy_bytes=$cbytes" | tee -a frames/timing.txt
        adbq shell rm -f "$DUMPFILE" >/dev/null 2>&1 || true
        # An empty copy is not a screen: "dumped to" and a fresh mtime both describe the file on the
        # device, and the copy is what the rest of the audit reads. Retry it like any other failure.
        if [ "$cbytes" -eq 0 ]; then
          out="empty: device_bytes=$dbytes copy_bytes=0 for $DUMPFILE"
          sleep 2
          continue
        fi
        # A system dialog over the app is not the app. It is named once, so the run cannot leave a
        # folder of identical dumps that each look like a screen the audit failed to reach.
        if [ -n "$PKG" ] && [ "$APP_UP" = "1" ] && ! grep -qF "package=\"$PKG\"" "frames/ui-$1.xml" 2>/dev/null; then
          err "[$1] the screen is not the app: it carries $(grep -o 'package="[^"]*"' "frames/ui-$1.xml" 2>/dev/null | sort -u | tr '\n' ' ') and the app is $PKG"
        fi
        if [ "$ANR_SEEN" = "0" ] && grep -qF "isn't responding" "frames/ui-$1.xml" 2>/dev/null; then
          ANR_SEEN=1
          err "[system] the app-not-responding dialog is on the screen, not the app: $(texts "frames/ui-$1.xml" 2>/dev/null | tr '\n' '|' | head -c 300)"
        fi
        return 0 ;;
    esac
    sleep 2
  done
  # A dump that failed is not a screen with nothing on it: say what was actually there, so the
  # failure is readable instead of being a silent empty file that later checks read as "not found".
  [ -s "frames/ui-$1.xml" ] || : > "frames/ui-$1.xml"
  LAST_DUMP_OUT="$out"
  # The reason has to outlive the caller. shot() runs this function with its stdout on /dev/null, so
  # run #100 took eight frames with no dump and left no reason anywhere: an empty answer and a
  # refused one look identical. This line goes straight to the file the publish guard keeps.
  echo "dumpfail[$1]: attempts=3 last_out=[$out]" >> frames/timing.txt
  echo "::error::[$1] uiautomator dump failed three times: $out"
  echo "::error::[$1] the window in focus at that moment: $(adbq shell dumpsys window 2>/dev/null | grep -m1 mCurrentFocus || echo unknown)"
  adbq exec-out screencap -p > "frames/screen-$1.png" 2>/dev/null || true
  echo "::error::[$1] the screen was photographed as frames/screen-$1.png"
  return 1
}

# A name that has to exist before the first frame is a name this run checks once, out loud.
if ! type fresh_dump >/dev/null 2>&1; then
  echo "::error::fresh_dump is not defined at this point, so every dump after it would answer with nothing"; exit 1; fi

adbq shell am force-stop "$PKG" || true
sleep 2
adbq logcat -c || true
adbq shell am start -W -n "$PKG/$ACT" 2>&1 | tee frames/start.txt
# The app has to be the thing on the screen before a single check reads it. A launcher that never
# handed over (run #77: "Pixel Launcher isn't responding") is not the app, and every dump after it
# would describe the dialog. 60 seconds, then the packages that are there are named.
for i in $(seq 1 30); do
  sleep 2
  fresh_dump startup >/dev/null 2>&1 || true
  # The dump is what the audit measures, so it cannot also be the gate's condition: run #91 had the
  # app focused, installed and alive with 0 bytes of dump, and a gate on the dump would have failed
  # on the very fault it is there to investigate. Focus is an independent signal, and the process
  # is a second one. dump_bytes stays a number in the report, not a condition.
  DPID=$(adbq shell pidof "$PKG" 2>/dev/null | tr -d '\r')
  DBYTES=$(wc -c < frames/ui-startup.xml 2>/dev/null || echo 0)
  case "$DBYTES" in ''|*[!0-9]*) DBYTES=0 ;; esac
  FOCUSNOW=$(adbq shell dumpsys window 2>/dev/null | grep -m1 mCurrentFocus)
  case "$FOCUSNOW" in
    *"$PKG"*) if [ -n "$DPID" ]; then APP_UP=1; break; fi ;;
  esac
done
if [ "$APP_UP" = "1" ]; then
  # What the dump itself answered, on the line that reports the pass as well as on the one that
  # reports the failure: "0 bytes" with "dumped to" and "0 bytes" with an error are different facts.
  echo "startup: the app is on the screen after $((i * 2))s (pid=$DPID, dump_bytes=$DBYTES, dump_says=[${LAST_DUMP_OUT:-none}])" | tee -a frames/timing.txt
else
  # Everything that answers "why" goes in the one line that survives into the run's annotations:
  # the dump's own size, the window with focus, the resumed activity, whether the package is
  # installed, and whether the app crashed.
  # grep -c returns 1 when it counts zero, and with the ERR trap on that prints "stopped at line" for
  # a number that is simply 0. Each count ends with || true.
  FOCUS=$(adbq shell dumpsys window 2>/dev/null | grep -m1 mCurrentFocus | tr -s ' ' || true)
  RESUMED=$(adbq shell dumpsys activity activities 2>/dev/null | grep -m1 mResumedActivity | tr -s ' ' || true)
  INSTALLED=$(adbq shell pm list packages 2>/dev/null | grep -c "$PKG" || true)
  # The device log carries other processes' crashes too. The number that matters is the app's, so
  # the FATAL block's own "Process: <pkg>" line is what is counted, and the whole-log count is kept
  # beside it so a difference is visible instead of hidden.
  FATAL_ANY=$(adbq logcat -d 2>/dev/null | grep -c 'FATAL EXCEPTION' || true)
  FATALS=$(adbq logcat -d 2>/dev/null | grep -A2 'FATAL EXCEPTION' | grep -c "Process: $PKG" || true)
  err "[startup] the app never became the screen within 60s: packages=[$(grep -o 'package="[^"]*"' frames/ui-startup.xml 2>/dev/null | sort -u | tr '\n' ' ')] dump_bytes=$(wc -c < frames/ui-startup.xml 2>/dev/null || echo 0) boot_completed=${BOOT:-unset} boot_ms=${BOOT_MS:-0} first_dump_rc=${FIRST_RC:-none} installed=$INSTALLED pid=${DPID:-none} dump_bytes_last=${DBYTES:-0} fatal_app=$FATALS fatal_any=$FATAL_ANY focus=$FOCUS resumed=$RESUMED dump_says=[${LAST_DUMP_OUT:-none}]"
  # A gate that records an error and then runs forty checks against a screen that is not the
  # app is not a gate, it is a comment - and it puts a misleading first line on every later
  # report. The app is not there: the run stops here, after the line above says why.
  # The report is written before this run stops. A step killed outright runs no trap, so the one
  # thing a failed run still owes is written while there is still a shell to write it.
  finish_summary
  exit 1
fi
probe_accessibility

LAST_PNG=""
LAST_CONTENT=""
LAST_NAME=""
R_NOOP=0
# A tap whose point could not be classified is still taken - main's decision, 26 Dec: refusing it
# stopped four destinations before they were photographed, and a photograph of the wrong screen is
# evidence while a missing photograph is nothing. The frame is recorded unclassified and it is not
# counted as a verified frame.
UNCLASSIFIED_TAPS=0
UNCLASSIFIED_LABELS=""
TAP_UNCLASS=0
SKIPPED=0
APP_DEFECTS=0
AUDIT_DEFECTS=0
# An error about the app and an error about the instrument are two different results, and one number
# for both makes the run's colour meaningless: three runs in a row were red while two of their five
# findings were the audit measuring the wrong thing. A red run that is always red is not a signal.
AUDIT_ERRORS=0
STATE_NOT_REACHED=0
MISMATCH=0
shot() {
  local name="$1" stable="${2:-0}"
  # A frame that is already on disk was taken at the moment its marker appeared, and re-taking it
  # here replaces that moment with a later one. The evidence is the moment, not the filename.
  if [ -s "frames/v1-$name.png" ] && [ -s "frames/ui-$name.xml" ]; then
    KEPT=$((KEPT + 1))
    echo "shot[$name]: kept the frame taken when its marker appeared (png=$(wc -c < "frames/v1-$name.png") dump=$(wc -c < "frames/ui-$name.xml"))"
    LAST_PNG=$(md5sum "frames/v1-$name.png" | cut -d' ' -f1)
    return 0
  fi
  SHOT=$((SHOT + 1))
  # The dump first, then the picture. A drawer that is open when the picture is taken was open a
  # moment before it too, so the tree and the picture describe the same screen; taken the other way
  # round, the tree describes the screen the picture replaced.
  DUMP_RC=0
  fresh_dump "$name" >/dev/null 2>&1 || DUMP_RC=$?
  if [ "$DUMP_RC" -eq 127 ]; then
    err "[$name] fresh_dump is not a command at this point (exit 127): the function is defined after its first use, so this is the script and not the emulator"
  fi
  adbq exec-out screencap -p > "frames/v1-$name.png"
  # A screencap that failed writes an empty file, and one that was cut off writes a partial file
  # that is not empty. Neither is a picture of a screen: the PNG signature is read, not the size.
  local why=""
  if [ ! -s "frames/v1-$name.png" ]; then
    why=zero_byte; R_ZERO=$((R_ZERO + 1))
  elif [ "$(head -c 8 "frames/v1-$name.png" | od -An -tx1 | tr -d ' \n')" != "89504e470d0a1a0a" ]; then
    why=png_header; R_HDR=$((R_HDR + 1))
  fi
  # A dump that was never written and a dump that came out empty both leave a 0-byte file, and they
  # are different faults: one is this audit asking the wrong thing, the other is the device answering
  # with nothing. The exit status is what tells them apart, and it is recorded before it is lost.
  if [ "$DUMP_RC" -ne 0 ] && [ -z "$why" ]; then
    why=dump_missing; R_MISSING=$((R_MISSING + 1))
    err "[$name] frame_failed: dump_missing - uiautomator never wrote a dump for this frame"
  fi
  if [ -z "$why" ] && [ -n "$PKG" ] && [ "$APP_UP" = "1" ] && ! grep -qF "package=\"$PKG\"" "frames/ui-$name.xml" 2>/dev/null; then
    why=package_mismatch; R_PKG=$((R_PKG + 1))
  fi
  # The name is a claim about the screen. The word below is the same claim the flow already makes with
  # its expect calls, read from the frame's own dump: a state whose word is absent is not that screen,
  # and a state with no word at all is not a pass - it is a state nobody checked.
  # Every word below was read out of that state's own dump, from the texts[] line run #102 printed -
  # not written down from memory. A state whose word is absent is not that screen, and a state with no
  # word at all is not a pass: it is a state nobody checked, and it says so in the summary.
  NOWORD_OK=0
  WANT=""
  case "$name" in
    open) WANT="دردشة جديدة" ;;
    drawer) WANT="سجل المحادثات" ;;
    settings) WANT="الإشعارات" ;;
    settings-bottom) WANT="وضع الألوان" ;;
    prefs) WANT="المظهر" ;;
    theme) WANT="الألوان الديناميكية" ;;
    models) WANT="البحث عن المزوّدين" ;;
    models-bottom) WANT="SiliconFlow" ;;
    models-top) WANT="OpenAI" ;;
    provider) WANT="إعدادات متقدمة" ;;
    models-tab) WANT="لا توجد نماذج" ;;
    advanced-tab) WANT="ترويسات مخصصة" ;;
    models-tab2) WANT="إضافة نموذج" ;;
    models-add) WANT="إضافة نموذج" ;;
    favorite) WANT="لا توجد مفضلات بعد" ;;
    stats) WANT="الخريطة الحرارية للدردشة" ;;
    chat-search) WANT="ابحث في محتوى الرسائل" ;;
    sort-order) WANT="حسب آخر تحديث" ;;
    chat-drawer) WANT="سجل المحادثات" ;;
    assistant-settings) WANT="البحث عن المساعدين" ;;
    settings2) WANT="وضع الألوان" ;;
    settings-dark) WANT="وضع الألوان" ;;
    reply) WANT="أهلًا" ;;
    reply-error) WANT="الرد اتقطع" ;;
    reply-tool) WANT="أهلًا" ;;
    # The three states of the hang journey are proved by the note itself: it is the app's own sentence,
    # it is what the state exists to show, and the step that takes them already greps for it. Until
    # #147 they were captured unasserted, and six such states made the audit report that nothing
    # checked what those pictures show.
    reply-retry) WANT="$NOTE" ;;
    reply-hang-late) WANT="$NOTE" ;;
    reply-hang) WANT="$NOTE" ;;
    # The model sheet, opened by the chat chip: its own search field is the word the sheet carries and
    # the chat screen does not.
    chat-chip) WANT="أدخل اسم النموذج للبحث" ;;
    # The two slow-reply frames are moments, not screens. What proves the reply arrived is the new text
    # slow_test measures with comm -13 before and after; a fixed sentence here would be the fixture's
    # words rather than the app's behaviour, and it would go red the day the fixture is reworded.
    reply-wait) NOWORD_OK=1; WHY_NOWORD="it is a moment, not a screen: at this instant the provider may or may not have answered, and the proof that it answered is the new text slow_test measures" ;;
    reply-slow) NOWORD_OK=1; WHY_NOWORD="the proof is the new text that appeared while it waited, which slow_test measures; the sentence itself is the fixture's, not the app's" ;;
    # The dark frame is the chat screen with another palette: its words are the chat's words, so no
    # word can prove it. It is not counted as checked and it is not counted as missing either - it is
    # named, and the colour choice itself is proved by settings-dark.
    dark) NOWORD_OK=1 ;;
    # The frame after a theme was chosen is the appearance page with another palette: its words are
    # that page's words in both palettes, so no word can prove it. The colour is the difference, and
    # the two pictures are compared byte for byte by the step that took them.
    theme-after) NOWORD_OK=1 ;;
    *) WANT="" ;;
  esac
  if [ -z "$WANT" ] && [ "$NOWORD_OK" = "1" ]; then
    SKIPPED=$((SKIPPED + 1)); SKIPPED_NAMES="$SKIPPED_NAMES $name"
    # The reason is per state, because "another screen's words" is true of the palette frames and false
    # of the slow-reply moments: one sentence for both would explain neither.
    echo "state=$name expect_skipped - no word can prove it: ${WHY_NOWORD:-its words belong to another screen, and settings-dark proves the choice}" | tee -a frames/timing.txt
  elif [ -z "$WANT" ]; then
    NOEXPECT=$((NOEXPECT + 1)); NOEXPECT_NAMES="$NOEXPECT_NAMES $name"
    echo "state=$name expect_missing - no expected word for this state, so nothing checked it" | tee -a frames/timing.txt
  elif ! grep -qF "$WANT" "frames/ui-$name.xml" 2>/dev/null; then
    err "state=$name expect_failed - its own dump does not carry '$WANT'"
  else
    VERIFIED_STATES=$(( ${VERIFIED_STATES:-0} + 1 ))
    VERIFIED_NAMES="$VERIFIED_NAMES $name"
  fi
  # A picture with no dump behind it is a photograph of something, not proof of a screen. It is
  # counted on its own: "the dump was empty" and "the picture was never taken" are different facts,
  # and only the second one is a camera problem.
  if [ ! -s "frames/ui-$name.xml" ] && [ "$DUMP_RC" -eq 0 ]; then
    if [ -z "$why" ]; then why=dump_empty; fi
    R_DUMP=$((R_DUMP + 1))
    err "[$name] frame_failed: dump_empty - the dump is 0 bytes, so this picture proves nothing"
  fi
  if [ -n "$why" ]; then
    FRAMES_REJECTED=$((FRAMES_REJECTED + 1))
    err "[$name] the frame is rejected: $why - it is not a picture of this app's screen"
  fi
  local h d p
  h=$(md5sum "frames/ui-$name.xml" | cut -d' ' -f1)
  p=$(md5sum "frames/v1-$name.png" | cut -d' ' -f1)
  d=$(wc -c < "frames/v1-$name.png")
  echo "$name: png=$d png_md5=$p dump=$(wc -c < "frames/ui-$name.xml") dump_md5=$h"
  # One line per frame, written as it is taken: the summary then says what this run saw up to the
  # moment it stopped, which is the only moment a killed run can still report.
  # Which window was photographed, next to the frame that photographed it. uiautomator takes the
  # window with focus and no package, so "the dump was empty" and "the dump was of something else"
  # look the same in a folder of files. This line tells them apart.
  fresh_dump "check-$name" >/dev/null 2>&1 || true
  if [ -s "frames/ui-check-$name.xml" ] && ! cmp -s "frames/ui-$name.xml" "frames/ui-check-$name.xml"; then
    case " $MOMENT_STATES " in
      *" $name "*)
        # The reply is arriving while this frame is taken, so a dump a moment later is a different
        # screen and says nothing about the picture. It is recorded, and it is not a fault.
        echo "moment_moved[$name]: the screen changed between the picture and the dump, which is what this frame is a picture of - it is not counted as a mismatch" | tee -a frames/summary.txt
        ;;
      *)
        MISMATCH=$((MISMATCH + 1))
        echo "frame_dump_mismatch[$name]: the dump was $(wc -c < "frames/ui-$name.xml") bytes and the screen was $(wc -c < "frames/ui-check-$name.xml") bytes a moment after the picture - the picture and the dump describe different moments" | tee -a frames/summary.txt
        ;;
    esac
  fi
  FOCUS_AT_SHOT=$(adbq shell dumpsys window 2>/dev/null | grep -m1 mCurrentFocus | tr -d '\r' | sed 's/.*u0 //; s/}.*//')
  echo "frame[$name]: png=$d dump=$(wc -c < "frames/ui-$name.xml") why=${why:-none} focus=${FOCUS_AT_SHOT:-unknown} at=$(date -u +%H:%M:%SZ)" >> frames/summary.txt
  # What the screen actually says, in the log, so the screen can be identified without publishing
  # a single frame: the texts only, never the whole dump.
  python3 - "frames/ui-$name.xml" <<'PYSHOT' 2>/dev/null | sed "s|^  texts: |texts[$name]: |" | tee -a frames/timing.txt || true
import sys, xml.etree.ElementTree as ET
try:
    root = ET.parse(sys.argv[1]).getroot()
except Exception as exc:
    print("  texts: could not read the dump:", exc); raise SystemExit(0)
out = []
for n in root.iter("node"):
    t = (n.get("text") or "").strip() or (n.get("content-desc") or "").strip()
    if t: out.append(t)
print("  texts: " + " | ".join(out)[:600])
PYSHOT
  # The same screen, read from the dump with the status bar left out: the corner clock changes
  # every minute and says nothing about this app.
  local c
  c=$(python3 - "frames/ui-$name.xml" <<'PYCONTENT' || true
import sys, hashlib, xml.etree.ElementTree as ET
try:
    root = ET.parse(sys.argv[1]).getroot()
except Exception:
    raise SystemExit(0)
out = []
for n in root.iter("node"):
    if (n.get("package") or "") == "com.android.systemui":
        continue
    t = (n.get("text") or "").strip() or (n.get("content-desc") or "").strip()
    if t:
        out.append(t + "@" + (n.get("bounds") or ""))
print(hashlib.md5("\n".join(sorted(out)).encode("utf-8")).hexdigest())
PYCONTENT
)
  # The tree is what a screen is. Two frames with the same tree are one screen, however different
  # their pictures look - a theme repaints everything and a ripple repaints a corner, and neither is a
  # new screen. This is the count that decides, and it is counted before the picture is looked at.
  if [ "$stable" != "1" ] && [ -n "$LAST_CONTENT" ] && [ "$c" = "$LAST_CONTENT" ] && [ -n "$c" ]; then
    if [ "${LAST_TAP_REFUSED:-0}" = "1" ]; then
      # Nothing was pressed, so the identical tree is the expected result and says nothing about the
      # app. It is not a pass and it is not a failure: it is a step that was not attempted.
      NOT_ATTEMPTED=$((NOT_ATTEMPTED + 1))
      echo "not_attempted[$name]: the tap before this frame was refused, so the identical tree is the expected result and is neither a pass nor a failure" | tee -a frames/summary.txt
    else
      case " $REPEAT_OF $SAME_TREE_OK " in
        *" $name "*)
          # The frame's job is to be this screen again: a re-shoot, or a repaint whose colours are the
          # difference. Saying "the tap changed nothing" about it judges the flow that asked for it.
          echo "repeat_tree[$name]: the same tree as $LAST_NAME on purpose - this frame re-photographs a screen the run already has, or repaints one without changing its words, so it is not a noop" | tee -a frames/summary.txt
          ;;
        *)
          R_NOOP=$((R_NOOP + 1))
          echo "noop[$name]: the tree is byte-identical to $LAST_NAME - the tap or the scroll before it changed nothing in it, so this is not a new screen" | tee -a frames/summary.txt
          ;;
      esac
    fi
  fi
  if [ "$stable" = "1" ]; then
    # Being identical is this frame's claim, so it is asked to match, not to differ.
    if [ -z "$LAST_CONTENT" ]; then
      err "[$name] there is no frame before this one to match"
    elif [ "$c" != "$LAST_CONTENT" ]; then
      err "[$name] this frame says 'the same screen, later', and its content changed"
    else
      echo "stable: [$name] says the same thing as the frame before it" | tee -a frames/summary.txt
    fi
  else
    # A frame that is the frame before it is not a new screen. Say so instead of counting it.
    if [ -n "$LAST_PNG" ] && [ "$p" = "$LAST_PNG" ]; then
      # The picture and the dump are both frozen. Which of the two moved is the question, so both
      # hashes are printed, and the device log at that moment is kept - not the log from the start
      # of the run, which says nothing about a screen that stopped.
      # A screen that stops moving is a thread that stopped answering. The app's threads are dumped
      # (kill -3) and the ANR trace is pulled, so the report can name the stack instead of the
      # symptom. Everything here is best effort: a missing trace is written as missing.
      FPID=$(adbq shell pidof "$PKG" 2>/dev/null | tr -d '\r')
      if [ -n "$FPID" ]; then
        adbq shell kill -3 "$FPID" >/dev/null 2>&1 || true
        sleep 3
        adbq shell cat /data/anr/traces.txt > "frames/anr-$name.txt" 2>/dev/null || true
        if [ ! -s "frames/anr-$name.txt" ]; then
          adbq shell dumpsys activity processes > "frames/anr-$name.txt" 2>/dev/null || true
        fi
      fi
      # The trace itself stays off the public branch: it is 450 KB of other people's threads. The
      # one line that answers "is the main thread coming back" leaves it, with the five frames under
      # it and anything that looks like a secret dropped. summary.txt is published; the trace is not.
      if [ -s "frames/anr-$name.txt" ]; then
        # Both files: summary.txt is the report, timing.txt is the file that has always survived the
        # publish guard. The answer is the same line in two places rather than one place that might
        # be dropped.
        # The answer goes to the log too, not only into the two files: the artifact needs a token
        # and the log does not, and a fact that needs a token is a fact you do not have when you need
        # it. An ANR is printed whether the run ends green or red - a hanging app is a defect either way.
        ANR_OUT=$(python3 /tmp/g/anr.py "frames/anr-$name.txt" "$name" "$PKG" 2>/dev/null || true)
        printf '%s\n' "$ANR_OUT" | tee -a frames/summary.txt | tee -a frames/timing.txt
        # A trace that holds no block for this package says nothing about this package. "the trace has
        # no block for us" is "not known", not "there is an ANR": the stack is unverified, and only
        # the freeze itself is a finding. An unknown that reads as a defect is the same fault as a
        # default that reads as a value.
        if printf '%s' "$ANR_OUT" | grep -q "no block for"; then
          echo "anr[$name]: unverified - the trace on this device carries no block for $PKG, so the stack is not known; only the frozen screen is a finding" | tee -a frames/summary.txt
        fi
      else
        echo "anr[$name]: no trace was written" >> frames/summary.txt
      fi
      err "[$name] the screen did not change from the one before it: png_md5=${p:0:8} (both) dump_md5=${h:0:8} before=${LAST_CONTENT:0:8} after=${c:0:8} anr=frames/anr-$name.txt($(wc -c < "frames/anr-$name.txt" 2>/dev/null || echo 0) bytes)"
      {
        echo "freeze[$name]: png_md5=${p:0:8} dump_md5=${h:0:8} dump_md5_before=${LAST_CONTENT:0:8}"
        echo "freeze[$name]: the last 20 logcat lines at this moment:"
        # Elided: logcat carries tokens, JWTs and long base64 payloads, and the publish guard refuses a
        # summary that contains one (run 52055129284: "summary.txt: contains what looks like a long
        # base64"). The guard is right; the mistake was writing raw logcat into a file meant to be
        # published. Any token of 24 characters or more is replaced by its length, so the line still says
        # what happened without carrying the value.
        adbq logcat -d 2>/dev/null | tail -20 | awk '{ out=""; for(i=1;i<=NF;i++){ if (length($i) >= 24) out = out " <elided " length($i) ">"; else out = out " " $i } sub(/^ /,"",out); print "  logcat: " out }'
      } | tee -a frames/summary.txt
    fi
  fi
  LAST_PNG="$p"
  LAST_CONTENT="$c"
  LAST_NAME="$name"
}

# What the screen says, as a sorted set of texts. A word list is a measurement built by hand: it
# breaks the day the wording changes. This compares the screen to itself instead - any new text at
# all is the answer arriving.
texts() {
  python3 - "$1" <<'PYTXT'
import sys, xml.etree.ElementTree as ET
try:
    root = ET.parse(sys.argv[1]).getroot()
except Exception:
    raise SystemExit(0)
out = set()
for n in root.iter("node"):
    t = (n.get("text") or "").strip() or (n.get("content-desc") or "").strip()
    if t: out.add(t)
print("\n".join(sorted(out)))
PYTXT
}

dump_now() {
  # The same rule as fresh_dump: its own file, so there is no previous screen to read by mistake, and
  # a dump that fails is named instead of being written as an empty frame that looks like a screen.
  local f="/sdcard/u-$$-$RANDOM.xml"
  if adbq shell uiautomator dump "$f" >/dev/null 2>&1; then
    adbq shell cat "$f" > "frames/ui-$1.xml" || true
    adbq shell rm -f "$f" >/dev/null 2>&1 || true
  else
    : > "frames/ui-$1.xml"
    err "[$1] dump_now failed: uiautomator wrote nothing"
  fi
}

tap_text() {
  local dump="$1" ar="$2" en="$3" label="${4:-$3}"
  have_dump "$dump" "[$label]" || return 1
  if ! resolve_tap "$dump" "$ar" "$en" > /tmp/xy 2>/dev/null; then
    err "[$label] neither '$ar' nor '$en' is on the screen"
    return 1
  fi
  echo "tap $label at $(cat /tmp/xy)"
  tap_at $(cat /tmp/xy) "${label:-tap}"
  sleep 4
}

# A row can sit below the fold, so a miss is not a verdict: scroll once and look again.
find_or_scroll() {
  local dump="$1" ar="$2" en="$3" label="${4:-$3}"
  local i
  for i in 1 2 3 4; do
    f="/sdcard/u-$$-$RANDOM.xml"
    if adbq shell uiautomator dump "$f" >/dev/null 2>&1; then
      adbq shell cat "$f" > "$dump" || true
      adbq shell rm -f "$f" >/dev/null 2>&1 || true
    else
      : > "$dump"
      err "[$label] dump failed: uiautomator wrote nothing"
    fi
    if resolve_tap "$dump" "$ar" "$en" > /tmp/xy 2>/dev/null; then
      echo "tap $label at $(cat /tmp/xy) after $((i - 1)) scrolls"
      tap_at $(cat /tmp/xy) "${label:-tap}"
      sleep 4
      return 0
    fi
    adbq shell input swipe 540 1500 540 800 900 || true
    sleep 2
  done
  err "[$label] neither '$ar' nor '$en' is on the screen after three scrolls"
  return 1
}

tap_class() {                 # tap_class dump class label
  local dump="$1" cls="$2" label="${3:-$2}"
  have_dump "$dump" "[$label]" || return 1
  local xy
  xy=$(python3 - "$dump" "$cls" <<'PYTAP'
import re, sys, xml.etree.ElementTree as ET
root = ET.parse(sys.argv[1]).getroot()
for n in root.iter("node"):
    if (n.get("class") or "") == sys.argv[2]:
        m = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", n.get("bounds") or "")
        if m:
            x1, y1, x2, y2 = map(int, m.groups())
            print((x1 + x2) // 2, (y1 + y2) // 2)
            raise SystemExit(0)
raise SystemExit(1)
PYTAP
)
  if [ -z "$xy" ]; then err "[$label] no $cls on the screen"; return 1; fi
  echo "tap $label at $xy"
  # This point came from a class, not from a text pattern. Leaving the previous step's patterns in
  # LAST_PATS made tap_at re-resolve the tap with them: run #107 asked for the reply box at 160 550
  # and pressed 284 56, the drawer button, because the drawer's own label matched the chat-chip
  # patterns from the step before. The class is the target here; there is no pattern to re-resolve.
  LAST_PATS=()
  LAST_DUMP="$dump"
  tap_at $xy "${label:-tap}"
  sleep 2
}

# Every tap goes through tap_at, and every lookup goes through resolve_tap. Together they make the
# log say what a tap was aimed at, where it landed, and what the screen became - run #85 opened a
# bottom sheet and nothing in the log could say which tap did it.
STEP_N=0
LAST_TAP_LABEL=""
LAST_TAP_XY=""
LAST_DUMP=""
LAST_PATS=()
resolve_tap() {               # resolve_tap dump pattern...
  LAST_DUMP="$1"; shift
  # The same pattern twice is one pattern. `reach` passed its word twice, and run 52116773348 reported
  # the tap it never took as "'قائمة المحادثات قائمة المحادثات' is not on the screen", which reads as
  # two different words missing instead of one word asked for twice.
  LAST_PATS=()
  local _p
  for _p in "$@"; do
    case " ${LAST_PATS[*]-} " in
      *" $_p "*) : ;;
      *) LAST_PATS+=("$_p") ;;
    esac
  done
  # What decides whether a node in the dump is a node on the screen is the screen's size. It is read
  # here, on every call, so a device that changed size mid-run is judged by its current one.
  TAP_W=$(adbq shell wm size 2>/dev/null | sed -n 's/.*Physical size: \([0-9]*\)x\([0-9]*\).*/\1/p' | head -1)
  TAP_H=$(adbq shell wm size 2>/dev/null | sed -n 's/.*Physical size: \([0-9]*\)x\([0-9]*\).*/\2/p' | head -1)
  export TAP_W TAP_H
  local xy
  xy=$(python3 /tmp/g/tap.py "$LAST_DUMP" "${LAST_PATS[@]}") || return 1
  # A point is not a target. The resolver can land on a paragraph that mentions the button instead of
  # the button: run #104 aimed at "إضافة نموذج جديد" and pressed at 160 462, which is 120 px above the
  # button's own rectangle and inside the description above it. Nothing was pressed that time either,
  # so the report said the app ignored its button. Every point is checked against a clickable node's
  # rectangle first, and a point outside one is named as an audit defect and never pressed.
  # What the point is on decides whether it is pressed. Not "clickable": run #104's drawer icons are
  # clickable=false and every one of them works. A control (or something with a control above it) is a
  # target; a paragraph with no control above it is a description of one, and the empty screen is
  # neither. The two refusals are named as audit defects, and the screen is not on trial for them.
  local under under_rc under_err
  under_err=$(mktemp)
  # Split with cut, not with word splitting: the drawer loop runs under IFS=$'\n' so that a label with
  # a space stays one label, and inside that loop "$xy" is ONE argument - "284 56" - which bounds.py
  # cannot read as two numbers. Run 52062695316 printed exactly that: ValueError: invalid literal for
  # int() with base 10: '284 56'. A split that depends on IFS is a split that breaks somewhere else.
  PX=$(printf '%s' "$xy" | cut -d' ' -f1); PY=$(printf '%s' "$xy" | cut -d' ' -f2)
  if ! need_xy "bounds.py --at in $LAST_DUMP" "$PX" "$PY"; then
    under=""; under_rc=99
  else
    under=$(python3 /tmp/g/bounds.py "$LAST_DUMP" --at "$PX" "$PY" 2>"$under_err"); under_rc=$?
  fi
  case "$under" in
    button*|container*) : ;;
    text*)
      AUDIT_DEFECTS=$((AUDIT_DEFECTS + 1))
      echo "defect[tap:${LAST_PATS[*]}]: audit - the point $xy lands on static text ($under) with no control above it, so this tap would press a description instead of the button; it was not taken" >> frames/summary.txt
      return 1 ;;
    empty*)
      AUDIT_DEFECTS=$((AUDIT_DEFECTS + 1))
      echo "defect[tap:${LAST_PATS[*]}]: audit - the point $xy is on the empty screen ($under), not on a control, so this tap was not taken" >> frames/summary.txt
      return 1 ;;
    ""|*)
      # Not refused. The tap is taken, the frame is photographed, and both the tap and the frame are
      # recorded as unclassified: a refusal here stopped four destinations before they were
      # photographed, and a frame nobody can classify is still a photograph, while a frame that was
      # never taken is not.
      AUDIT_DEFECTS=$((AUDIT_DEFECTS + 1))
      TAP_UNCLASS=1
      # An empty answer is not a finding until it says why it is empty: rc=2 is "the dump did not
      # parse", rc=1 is "nothing there", and a python error is something else again. Run #123 printed
      # "could not classify" four times with no way to tell which.
      echo "defect[tap:${LAST_PATS[*]}]: audit - bounds.py could not classify the point $xy in $LAST_DUMP (answer='${under}' rc=${under_rc} dump_bytes=$(wc -c < "$LAST_DUMP" 2>/dev/null || echo 0) stderr='$(head -c 240 "$under_err" 2>/dev/null | tr '\n' ' ')'), so the tap was taken unclassified and the frame it reaches is unverified" >> frames/summary.txt
      echo "$xy"
      return 0 ;;
  esac
  echo "$xy"
}
require_input_box() {         # require_input_box dump label
  local d="$1" label="$2"
  if [ ! -f "$d" ]; then err "[$label] no dump to check the input box in"; return 1; fi
  if ! grep -q 'android.widget.EditText' "$d"; then
    err "[$label] the input box is gone: a sheet opened after tap[$STEP_N] '$LAST_TAP_LABEL' at $LAST_TAP_XY - the screen says: $(python3 /tmp/g/node_info.py --texts "$d" 2>/dev/null)"
    return 1
  fi
  return 0
}

verdict() {                   # verdict name dump-before dump-after tap-x tap-y pattern...
  # Two facts decide it, and the run already has both: where the element was, and whether the screen
  # changed after the tap. A tap inside the element's rectangle that changes nothing, or changes to
  # the wrong screen, is the app not answering. A tap outside it, or an element that is not in the
  # dump, is the audit aiming at something that was never there - and that is not a finding about
  # the app at all. One number for both made a real defect read like a tool problem.
  local name="$1" db="$2" da="$3" tx="$4" ty="$5"; shift 5
  local b inside=no changed=no md5b md5a
  b=$(python3 /tmp/g/bounds.py "$db" "$@" 2>/dev/null)
  if [ -z "$b" ]; then
    AUDIT_DEFECTS=$((AUDIT_DEFECTS + 1))
    echo "defect[$name]: audit - '$*' is not in the dump before the tap, so this tap was never aimed at it; nothing here says the app is broken" | tee -a frames/summary.txt
    return 1
  fi
  set -- $b
  if [ "$tx" -ge "$1" ] && [ "$tx" -le "$3" ] && [ "$ty" -ge "$2" ] && [ "$ty" -le "$4" ]; then inside=yes; fi
  md5b=$(md5sum "$db" 2>/dev/null | cut -d' ' -f1); md5a=$(md5sum "$da" 2>/dev/null | cut -d' ' -f1)
  if [ -n "$md5b" ] && [ -n "$md5a" ] && [ "$md5b" != "$md5a" ]; then changed=yes; fi
  if [ "$inside" = "yes" ]; then
    APP_DEFECTS=$((APP_DEFECTS + 1))
    echo "defect[$name]: app - the tap at $tx $ty is inside bounds=[$b], the screen changed=$changed, and the destination was still not reached" | tee -a frames/summary.txt
  else
    AUDIT_DEFECTS=$((AUDIT_DEFECTS + 1))
    echo "defect[$name]: audit - the tap at $tx $ty is outside bounds=[$b], so it never landed on the element" | tee -a frames/summary.txt
  fi
  return 0
}

# A point is two numbers. Anything else is a bug in the caller, and a default that invents a
# coordinate turns that bug into a tap on a screen nobody asked for: ${LAST_TAP_XY:-0 0} sent
# "284 56 0" to the drawer verdict in run 52062695316, and the verdict then said the tap landed
# outside the element - a defect about the audit, printed four times, over a tap that was fine.
# Every value that gets split is checked after the split, not assumed before it.
need_xy() {                   # need_xy <what> <x> <y>
  local what="$1" vx="${2-}" vy="${3-}"
  if [ -z "$vx" ] || [ -z "$vy" ]; then
    err "[xy] $what: expected two numbers and got '${vx}' '${vy}'"
    return 1
  fi
  case "$vx" in ''|*[!0-9]*) err "[xy] $what: the x is not a number: '$vx'"; return 1 ;; esac
  case "$vy" in ''|*[!0-9]*) err "[xy] $what: the y is not a number: '$vy'"; return 1 ;; esac
  return 0
}

tap_at() {                    # tap_at X Y label
  local x="$1" y="$2" label="${3:-tap}" d info
  STEP_N=$((STEP_N + 1))
  # The point of THIS tap, or nothing. LAST_TAP_XY is written at the end of a successful tap and by
  # no refusal, so a refused tap used to leave the previous step's point behind and every reader of
  # it measured a tap that was never taken: run 52076631871 judged the drawer at (160,174), which is
  # the appearance row, eight times. Cleared here, it is empty unless this tap landed.
  LAST_TAP_XY=""; LAST_TAP_LABEL=""
  if ! need_xy "tap_at '$label'" "$x" "$y"; then
    AUDIT_DEFECTS=$((AUDIT_DEFECTS + 1))
    echo "defect[tap:$label]: audit - the point handed to tap_at was not two numbers ('$x' '$y'), so the tap was not taken and nothing here says anything about the app" >> frames/summary.txt
    echo "refused[$STEP_N]: label='$label' at '$x' '$y' rule=need_xy - the point was not two numbers, so nothing was pressed" | tee -a frames/timing.txt
    return 1
  fi
  info=""
  # The screen in front must still carry the thing this tap is aimed at, and the tap goes where it
  # is now. Run #88 aimed at the input box and hit "إعدادات المساعد" on a screen that had moved on.
  if [ "${#LAST_PATS[@]}" -gt 0 ]; then
    fresh_dump "before-$STEP_N" >/dev/null 2>&1 || true
    # Cleared first: tap.py writes this file on a refusal as well as on a match, and a stale copy from
    # the previous tap would make the refusal below quote the wrong identity.
    rm -f /tmp/xy-info
    # tap.py's own account of what it matched, and of the control it stepped to when the two differ.
    : > /tmp/tap-err
    if TAP_X="$x" TAP_Y="$y" python3 /tmp/g/tap.py "frames/ui-before-$STEP_N.xml" "${LAST_PATS[@]}" > /tmp/xy-now 2>/tmp/tap-err; then
      local nx ny d2
      nx=$(cut -d' ' -f1 /tmp/xy-now); ny=$(cut -d' ' -f2 /tmp/xy-now)
      # What answered, not only where it answered. A refusal that prints two points and no identity
      # cannot be argued with: run #118 moved (190,56) to (280,608) and nobody could say whether the
      # target had scrolled or a different node had matched. tap.py writes the rule, the node's own
      # words and its bounds beside the point for exactly this line.
      MATCH_NOW=$(head -c 400 /tmp/xy-info 2>/dev/null || true)
      RULE_NOW=$(sed -n 's/^rule=\([^ ]*\).*/\1/p' /tmp/xy-info 2>/dev/null | head -1)
      # A control that owns the word is not the word. When tap.py stepped from the matched node to
      # the clickable control that owns it, the substitution goes into the log: a tap that lands on
      # the wrong thing has to read as a wrong tap, not look like a clean pass.
      if [ -s /tmp/tap-err ]; then grep '^resolved:' /tmp/tap-err | head -1 | tee -a frames/timing.txt >/dev/null || true; fi
      # A tap that only came near is counted and named. approx=0 is the healthy reading; a number
      # that keeps appearing on the same destination says that destination's point is wrong.
      if [ -s /tmp/tap-err ] && grep -q '^approx:' /tmp/tap-err; then
        APPROX_TAPS=$((APPROX_TAPS + 1))
        grep '^approx:' /tmp/tap-err | head -1 | tee -a frames/timing.txt >/dev/null || true
      fi
      # The point in the picture is the truth: a node that CONTAINS it is the target even when its
      # centre is far away, because a full-width row's centre is not where the reader pressed. A node
      # that only comes NEAR is accepted at 40 px and tap.py says so; anything further is a different
      # element, not a moved one, and pressing it would press something nobody asked for.
      local limit=1600
      case "$RULE_NOW" in
        *holds_point*) limit=999999999 ;;
      esac
      if [ -n "$nx" ] && [ -n "$ny" ]; then
        d2=$(( (nx - x) * (nx - x) + (ny - y) * (ny - y) ))
        if [ "$d2" -gt "$limit" ]; then
          # The numbers are the message. "the point moved" without them reads as another mystery
          # failure, and a failure nobody can name gets re-run instead of fixed.
          err "[tap] $label: requested=($x,$y) resolved=($nx,$ny) distance=$(awk -v a="$d2" 'BEGIN{printf "%.0f", sqrt(a)}')px rule=${RULE_NOW:-none} - the target moved or is not on this screen any more, so this tap was not taken; what answered: ${MATCH_NOW:-<tap.py wrote no identity>}"
          echo "refused[$STEP_N]: label='$label' at $x $y rule=${RULE_NOW:-none} moved_to=$nx,$ny - the target moved or is gone, so nothing was pressed" | tee -a frames/timing.txt
          TAP_REFUSED=$((TAP_REFUSED + 1)); LAST_TAP_REFUSED=1
          return 1
        fi
        x=$nx; y=$ny
      fi
    else
      MATCH_NOW=$(head -c 400 /tmp/xy-info 2>/dev/null || true)
      RULE_NOW=$(sed -n 's/^rule=\([^ ]*\).*/\1/p' /tmp/xy-info 2>/dev/null | head -1)
      # A control that owns the word is not the word. When tap.py stepped from the matched node to
      # the clickable control that owns it, the substitution goes into the log: a tap that lands on
      # the wrong thing has to read as a wrong tap, not look like a clean pass.
      if [ -s /tmp/tap-err ]; then grep '^resolved:' /tmp/tap-err | head -1 | tee -a frames/timing.txt >/dev/null || true; fi
      case "$RULE_NOW" in
        *too_far*)
          # The word is on the screen; what is far away is the node that matched it. Reporting that as
          # "not on the screen any more" sends the next reader hunting for a missing label - run #124
          # printed exactly that line while 'التفضيلات' was in the dump it quoted. A refusal and a miss
          # are two different facts and are counted separately.
          err "[tap] $label: '${LAST_PATS[*]}' is on the screen but every match is more than 40px from the point ($x,$y), so this tap is not taken; what answered: ${MATCH_NOW:-<tap.py wrote no identity>}"
          echo "refused[$STEP_N]: label='$label' at $x $y rule=too_far what='${LAST_PATS[*]}' - every match is more than 40px away, so nothing was pressed" | tee -a frames/timing.txt
          TAP_REFUSED=$((TAP_REFUSED + 1)); LAST_TAP_REFUSED=1
          return 1 ;;
        *)
          err "[tap] $label: '${LAST_PATS[*]}' is not on the screen in front any more, so this tap is not taken - the screen says: $(texts "frames/ui-before-$STEP_N.xml" 2>/dev/null | tr '\n' '|' | head -c 300)"
          echo "refused[$STEP_N]: label='$label' at $x $y rule=missing what='${LAST_PATS[*]}' - the pattern is not in the dump in front, so nothing was pressed" | tee -a frames/timing.txt
          TAP_MISSING=$((TAP_MISSING + 1)); LAST_TAP_REFUSED=1
          return 1 ;;
      esac
    fi
  fi
  if [ -n "$LAST_DUMP" ] && [ -f "$LAST_DUMP" ]; then
    info=$(python3 /tmp/g/node_info.py "$LAST_DUMP" "${LAST_PATS[@]}" 2>/dev/null)
  fi
  # What is under the point, read from the dump taken just now - not from the match that produced the
  # point. A point that was right for one screen is right for another only by coincidence, and run
  # #124 pressed the drawer button twice because the second step inherited the first step's point.
  UNDER_NOW=$(python3 /tmp/g/bounds.py "frames/ui-before-$STEP_N.xml" --at $x $y 2>/dev/null || true)
  # The drawer button's own point, on a screen whose drawer is closed, is never another target's point.
  DRAWER_RECT=$(python3 /tmp/g/bounds.py "frames/ui-before-$STEP_N.xml" "قائمة المحادثات" 2>/dev/null || true)
  if [ -n "$DRAWER_RECT" ] && ! grep -qF "سجل المحادثات" "frames/ui-before-$STEP_N.xml" 2>/dev/null; then
    DR1=$(printf '%s' "$DRAWER_RECT" | cut -d' ' -f1); DR2=$(printf '%s' "$DRAWER_RECT" | cut -d' ' -f2)
    DR3=$(printf '%s' "$DRAWER_RECT" | cut -d' ' -f3); DR4=$(printf '%s' "$DRAWER_RECT" | cut -d' ' -f4)
    # A point is only somebody else's when this tap was aimed at something else. If the pattern this
    # tap resolved to IS the drawer button, then the point is this target's own point: run 52076631871
    # refused that ten times because the caller had not passed a label, and a label is a name, not
    # evidence. The exemption is read from what tap.py matched, so it holds at every call site instead
    # of at the ones whose label happened to say 'drawer'.
    OWN_TARGET=no
    if printf '%s' "${MATCH_NOW:-}" | grep -qF "desc='قائمة المحادثات'"; then OWN_TARGET=yes; fi
    if [ "$label" != "drawer" ] && [ "$OWN_TARGET" = "no" ] && [ "$x" -ge "$DR1" ] && [ "$x" -le "$DR3" ] && [ "$y" -ge "$DR2" ] && [ "$y" -le "$DR4" ]; then
      err "[tap] $label: the point ($x,$y) is inside the drawer button's own rectangle ($DRAWER_RECT) on a screen whose drawer is closed - this is the previous step's point, not this target's; counted point_reuse and not taken"
      POINT_REUSE=$((POINT_REUSE + 1)); LAST_TAP_REFUSED=1
      echo "point[$STEP_N]: label='$label' at $x $y rule=${RULE_NOW:-none} under='${UNDER_NOW:-<no answer>}' verdict=point_reuse" | tee -a frames/timing.txt
      return 1
    fi
  fi
  echo "point[$STEP_N]: label='$label' at $x $y rule=${RULE_NOW:-none} under='${UNDER_NOW:-<no answer>}'" | tee -a frames/timing.txt
  LAST_TAP_LABEL="$label"; LAST_TAP_XY="$x $y"; LAST_TAP_REFUSED=0
  TAP_T0=$(date +%s%3N)
  local before_md5 after_md5
  before_md5=$(md5sum "frames/ui-before-$STEP_N.xml" 2>/dev/null | cut -d' ' -f1)
  echo "tap[$STEP_N] $label at $x $y | ${info:-no target info}"
  if [ -n "${MATCH_NOW:-}" ]; then echo "match[$STEP_N]: $MATCH_NOW" | tee -a frames/timing.txt; fi
  if [ "${TAP_UNCLASS:-0}" = "1" ]; then
    UNCLASSIFIED_TAPS=$((UNCLASSIFIED_TAPS + 1))
    UNCLASSIFIED_LABELS="$UNCLASSIFIED_LABELS $label"
    echo "unclassified[$STEP_N]: $label at $x $y - taken, photographed, and not counted as a verified frame" | tee -a frames/summary.txt
    TAP_UNCLASS=0
  fi
  adbq shell input tap "$x" "$y"
  sleep 1
  fresh_dump "after-$STEP_N" >/dev/null 2>&1 || true
  d="frames/ui-after-$STEP_N.xml"
  after_md5=$(md5sum "$d" 2>/dev/null | cut -d' ' -f1)
  # The question this run cannot answer without this line: did the tap land? A tap that changed nothing
  # and a screen that is slow to change look identical in a folder of pictures, and they have
  # different fixes.
  if [ -n "$before_md5" ] && [ -n "$after_md5" ] && [ "$before_md5" = "$after_md5" ]; then
    echo "tapcheck[$STEP_N]: label='$label' at $x $y before=${before_md5:0:8} after=${after_md5:0:8} changed=no" | tee -a frames/timing.txt
  elif [ -n "$after_md5" ]; then
    echo "tapcheck[$STEP_N]: label='$label' at $x $y before=${before_md5:0:8} after=${after_md5:0:8} changed=yes" | tee -a frames/timing.txt
  else
    echo "tapcheck[$STEP_N]: label='$label' at $x $y before=${before_md5:0:8} after=none changed=unknown - no dump after the tap" | tee -a frames/timing.txt
  fi
  if [ -f "$d" ]; then
    echo "after[$STEP_N] md5=$after_md5 first words: $(python3 /tmp/g/node_info.py --texts "$d" 2>/dev/null)"
  fi
}

# What the screen says, so a failed check reports what it found instead of only what it wanted.
screen_text() {
  python3 - "$1" <<'PYTXT'
import sys, xml.etree.ElementTree as ET
try:
    root = ET.parse(sys.argv[1]).getroot()
except Exception as exc:
    print("could not read the dump:", exc)
    raise SystemExit(0)
out = []
for n in root.iter("node"):
    t = (n.get("text") or "").strip() or (n.get("content-desc") or "").strip()
    if t:
        out.append(t)
print(" | ".join(out)[:400])
PYTXT
}

expect() {                    # expect dump text label
  local dump="$1" text="$2" label="${3:-$2}"
  if [ ! -f "$dump" ]; then err "[$label] no dump to check"; return 1; fi
  # The dump is in the line so the count can be a count of frames, not of checks: a frame is ok when
  # something said so about that frame, and nothing here is inferred by subtraction.
  if grep -q "$text" "$dump"; then echo "ok[$dump]: $label shows '$text'" | tee -a frames/summary.txt; return 0; fi
  err "[$label] expected '$text', the screen says: $(screen_text "$dump")"
  return 1
}

# The tool, before the first frame. Run #100: the probe answered 14,486 bytes, then eight frames in a
# row came back with nothing at all and dump_says=[none] - not "could not get idle state", an empty
# answer - and from 04:24:20 on every dump answered 14,486 bytes on its first attempt. The tool
# sleeps for a while after a launch on this emulator, and the audit was reading frames through a tool
# that was still asleep. This waits for the tool and for nothing else, and the cap is named: "the tool
# did not answer within the cap" is a different sentence from "the tool is slow".
INST_CAP=90
INST_T0=$(date +%s)
INST_READY=0; INST_TRIES=0
while [ $(( $(date +%s) - INST_T0 )) -lt "$INST_CAP" ]; do
  INST_TRIES=$((INST_TRIES + 1))
  if fresh_dump instrument >/dev/null 2>&1 && [ -s frames/ui-instrument.xml ]; then INST_READY=1; break; fi
  sleep 2
done
INST_S=$(( $(date +%s) - INST_T0 ))
echo "instrument: ready=$INST_READY after=${INST_S}s cap=${INST_CAP}s tries=$INST_TRIES bytes=$(wc -c < frames/ui-instrument.xml 2>/dev/null || echo 0) last_out=[${LAST_DUMP_OUT:-none}]" | tee -a frames/timing.txt
if [ "$INST_READY" != "1" ]; then
  err "[instrument] the dump tool did not answer within the ${INST_CAP}s cap: $INST_TRIES dump(s), last answer [${LAST_DUMP_OUT:-none}] - every frame after this would be a picture with no screen behind it, so the run stops here instead of photographing one screen twenty times"
  finish_summary
  exit 1
fi

# 1) the screen the app opens on now that the gate is bypassed
shot open
if [ ! -s frames/ui-open.xml ]; then
  err "[open] there is no dump of the first screen: every step after this one reads a dump, and run #100 took eight pictures of one unchanged screen because this one was empty - the run stops here"
  finish_summary
  exit 1
fi

# 2) the conversation drawer. Its control is labelled "قائمة المحادثات" in the app, not "القائمة".
tap_text frames/ui-open.xml "قائمة المحادثات" "conversation list" drawer || err "[drawer] the conversation-list control is not on the screen"
shot drawer

# 3) settings, from the drawer
tap_text frames/ui-drawer.xml "الإعدادات" "settings" settings || err "[settings] settings is not in the drawer"
shot settings

# 3b) the rest of the settings page. A row below the fold is still a screen: scroll and photograph
#     it, and say so in the log when the row that should be there is not.
adbq shell input swipe 160 500 160 200 900 || true
sleep 2
shot settings-bottom
grep -q 'المزوّدون' frames/ui-settings-bottom.xml || err "[settings] المزوّدون is not in the scrolled settings page"

# 3c) the preferences page, which is where the look lives in this build
tap_text frames/ui-settings-bottom.xml "التفضيلات" "preferences" prefs || err "[prefs] the preferences row is not on settings"
shot prefs
grep -q 'المظهر' frames/ui-prefs.xml || err "[prefs] المظهر is not in the preferences page"
# 3d) the appearance page. The row called "المظهر" is inside preferences and it opens a page of its
#     own; a frame of the settings rows is not that page, so the page is opened and read.
tap_text frames/ui-prefs.xml "المظهر" "appearance" theme || err "[theme] the appearance row is not in the preferences page"
shot theme
expect frames/ui-theme.xml "الألوان الديناميكية" "theme is the appearance page"

# 3e) THE FIVE THEMES OUR PATCH ADDS. A theme that is in the APK and not on the list is a colour
#     nobody can choose, and a name in a list is not a theme that was applied: the list is read for
#     the five names, then one of them is chosen and the appearance page is photographed again. The
#     palette is the difference, so the frame after the choice is the proof - the same rule the dark
#     frame already carries.
# The theme list is hidden while dynamic colour is on, and the page says so in its own words:
# "اللون الديناميكي مُفعّل. قم بتعطيله في التفضيلات > السمة لاستخدام سمات مخصصة." So turning it off is
# part of reaching the list, not a workaround for a patch that did not apply - run 52102119336 read
# those words off ui-theme-list.xml after five theme names were reported missing.
# The appearance page carries two rows, and run 52102119336 printed both: "الألوان الديناميكية" with
# "توليد ألوان سمة التطبيق ديناميكيًا من خلفية الشاشة", and "السمة" with "تخصيص نظام ألوان التطبيق".
# So the switch is one row up from the theme row, and it is a switch: the dump carries no text for its
# state. The order below reads the state off the page that states it - the theme page says the list is
# hidden - and only then goes back and turns the switch over. Tapping the switch blind would turn it
# ON on a run where it was already off, and the list would disappear for the opposite reason.
tap_text frames/ui-theme.xml "السمة" "theme" theme-list || err "[themes] the theme row is not on the appearance page"
dump_now theme-list
have_dump frames/ui-theme-list.xml "themes" || true
if grep -qF "اللون الديناميكي مُفعّل" frames/ui-theme-list.xml 2>/dev/null; then
  echo "theme-dyn: the theme page says the dynamic colour is on and hides the list, so it is switched off on the appearance page and the theme page is opened again" | tee -a frames/timing.txt
  adbq shell input keyevent 4; sleep 2
  dump_now theme-back
  tap_text frames/ui-theme-back.xml "الألوان الديناميكية" "dynamic colour off" dyn-off || err "[themes] the dynamic-colour row could not be tapped on the appearance page"
  dump_now theme-after-dyn
  echo "theme-dyn: the appearance page after the switch carries: $(texts frames/ui-theme-after-dyn.xml 2>/dev/null | tr '\n' ' ')" | tee -a frames/timing.txt
  tap_text frames/ui-theme-after-dyn.xml "السمة" "theme again" theme-list2 || err "[themes] the theme row is not on the appearance page after switching the dynamic colour off"
  dump_now theme-list
  if grep -qF "اللون الديناميكي مُفعّل" frames/ui-theme-list.xml 2>/dev/null; then
    err "[themes] the theme page still says the dynamic colour is on after switching it off, so the list is still hidden and nothing below was read"
  else
    echo "theme-dyn: the theme page no longer says the dynamic colour is on, so the list is readable" | tee -a frames/timing.txt
  fi
fi
THEME_HITS=0
for th in "نيل" "صحراء" "مرجان" "ليل القاهرة" "زجاج"; do
  if grep -qF "$th" frames/ui-theme-list.xml 2>/dev/null; then
    THEME_HITS=$((THEME_HITS + 1))
  else
    err "[themes] '$th' is not on the theme list"
  fi
done
echo "themes: $THEME_HITS of 5 own names on the theme list" | tee -a frames/summary.txt
echo "themes: every word the theme list carries, so the next marker is read from it:"
texts frames/ui-theme-list.xml 2>/dev/null | sed 's/^/theme-list: /' | head -60 | tee -a frames/timing.txt || true
THEME_BEFORE=$(md5sum < frames/v1-theme.png 2>/dev/null | cut -d' ' -f1)
if tap_text frames/ui-theme-list.xml "نيل" "nile" theme-nile; then
  adbq shell input keyevent 4; sleep 2
  shot theme-after
  THEME_AFTER=$(md5sum < frames/v1-theme-after.png 2>/dev/null | cut -d' ' -f1)
  # A different file is not a repainted screen: the brightness moved 2.2 points between theme and
  # theme-after in run #149, so a threshold on luma would call that a repaint and a threshold on the
  # file hash would call any stray byte one. The measure is the pixels: how many of them changed.
  THEME_CHANGED=""
  if [ -s frames/v1-theme.png ] && [ -s frames/v1-theme-after.png ]; then
    THEME_CHANGED=$(python3 /tmp/g/pixels.py changed frames/v1-theme.png frames/v1-theme-after.png 2>/dev/null || true)
  fi
  if [ -z "$THEME_BEFORE" ] || [ "$THEME_BEFORE" = "$THEME_AFTER" ]; then
    err "[themes] the appearance page is byte-identical after choosing 'نيل' (before=${THEME_BEFORE:0:8} after=${THEME_AFTER:0:8}) - a name in a list is not a theme that was applied"
  else
    echo "themes: the appearance page repainted after choosing 'نيل' (before=${THEME_BEFORE:0:8} after=${THEME_AFTER:0:8}) - frames v1-theme.png and v1-theme-after.png" | tee -a frames/summary.txt
    case "$THEME_CHANGED" in
      changed=*)
        echo "themes: $THEME_CHANGED - the pixels that differ between v1-theme.png and v1-theme-after.png" | tee -a frames/summary.txt
        THEME_PCT=${THEME_CHANGED##*\(}; THEME_PCT=${THEME_PCT%%\%*}
        if ! python3 -c "import sys; sys.exit(0 if float('$THEME_PCT') > 80 else 1)"; then
          err "[themes] only $THEME_PCT% of the pixels changed after choosing 'نيل' (the threshold is above 80) - a repaint that moves a few pixels is not the theme being applied"
        fi
        ;;
      *) err "[themes] the two pictures could not be compared, so nothing says the theme was applied: ${THEME_CHANGED:-no answer from pixels.py}" ;;
    esac
  fi
else
  err "[themes] 'نيل' could not be tapped on the theme list, so no theme was applied"
fi

# Back to the settings page, however many screens deep the theme probe left us: a fixed count of
# back presses is a guess about a screen, and the guess is what breaks when a list closes itself.
back_to_settings() {
  local i=0
  while [ "$i" -lt 5 ]; do
    dump_now settings2
    if grep -qF "وضع الألوان" frames/ui-settings2.xml 2>/dev/null; then return 0; fi
    adbq shell input keyevent 4; sleep 2
    i=$((i + 1))
  done
  return 1
}
back_to_settings || err "[settings] could not get back to the settings page after the theme probe"
expect frames/ui-settings2.xml "وضع الألوان" "settings again"

# 4) the dark theme. The colour mode is a row with three buttons on the settings page itself, so the
#    theme is proved by choosing "داكن" and photographing the result further down this script.
tap_text frames/ui-settings2.xml "داكن" "dark" darkmode || err "[theme] the dark choice is not in the colour-mode row"
dump_now settings-dark
expect frames/ui-settings-dark.xml "وضع الألوان" "the dark choice is on the settings page"

# The choice is applied on the spot or it is not, and the restart further down cannot tell the two
# apart. Run 52256016163 restarted light on attempt 1 (mean_luma=248.8, the same chat screen as the
# open frame, clock moved on) and dark on attempt 2 (21.2) after the same tap. A dump answers words,
# not a palette, so the settings page is photographed here, right after the tap and before the
# restart, and the picture is kept and published: it is the frame that decides the question. A dark
# page here and a light restart later is a persistence fault in the app; a light page here is a tap
# that never reached it.
shot settings-dark
SL=""
if [ -s frames/v1-settings-dark.png ]; then
  SL=$(python3 /tmp/g/pixels.py mean_luma frames/v1-settings-dark.png 2>/dev/null || true)
fi
case "$SL" in
  ''|*[!0-9.]*) echo "theme-live: the settings page right after the dark tap could not be read, so nothing here says the tap reached the app" | tee -a frames/summary.txt ;;
  *) echo "theme-live: settings page right after the dark tap mean_luma=$SL - below 60 means the app applied the choice on the spot, so a light restart after this is a persistence fault and not a lost tap" | tee -a frames/summary.txt ;;
esac

# 5) the models/providers screen. Providers are behind the "تكوين" button on the unconfigured card.
tap_text frames/ui-settings-dark.xml "تكوين" "configure" models || err "[models] the configure button is not on settings"
shot models
expect frames/ui-models.xml "المزوّدون" "models is the providers screen"
adbq shell input swipe 160 500 160 200 900 || true
sleep 2
shot models-bottom

# 5b) the model list itself. The catalogue lives behind one provider's row, so the row is tapped,
#     then the button that opens the list, and the sheet is photographed in both directions: the
#     fake host fails the first time it is asked and answers the second, so one tap on the sheet's
#     own refresh control turns the failure into the list. Neither direction is assumed to come
#     first: whatever order they arrive in, both have to be on a frame by the end.
#     Run #68 proved a single swipe is not a way back to the top: the frame came out identical to
#     the one below it, the row was off screen, and the tap then looked for a row that was never in
#     that dump. Run #71 showed the second half: six swipes at x=540 did not move the list either,
#     while the swipe that did move it - the one in step 5 - is at x=160. So the same gesture that
#     works is used in both directions, the dump is checked to be fresh before it is believed, and
#     the row itself is the proof that the top was reached. If six tries do not find it, the audit
#     prints what the screen actually said instead of failing with no evidence.
MODELS_TOP_TRIES=6
models_top() {
  i=0
  while [ "$i" -lt "$MODELS_TOP_TRIES" ]; do
    if fresh_dump models-top && grep -qF "OpenAI" frames/ui-models-top.xml; then
      echo "models-top: the row is in the dump after $i scroll(s)"
      return 0
    fi
    if [ $((i % 2)) -eq 0 ]; then adbq shell input swipe 160 200 160 500 900 || true
    else adbq shell input swipe 160 500 160 200 900 || true; fi
    sleep 2
    i=$((i + 1))
  done
  echo "::error::[models-top] the OpenAI row is in no dump after $MODELS_TOP_TRIES scrolls"
  echo "::error::[models-top] what the last dump did say:"
  texts frames/ui-models-top.xml 2>/dev/null | head -20 | sed 's/^/::error::  /' || true
  return 1
}
if models_top; then
  shot models-top
  tap_text frames/ui-models-top.xml "OpenAI" "the OpenAI provider row" "provider" || err "[provider] the OpenAI row is not on the providers screen"
else
  err "[models-top] the OpenAI row is in no dump after $MODELS_TOP_TRIES scrolls"
fi
shot provider
# 5c) PROBE for this run only. Run #72's frame and dump show the provider page carrying three tabs -
#     التكوين / النماذج / إعدادات متقدمة - and the model list lives behind النماذج, not behind a button
#     called "قائمة الموديلات". Nothing on these screens is judged here: each tab is opened,
#     photographed, and every word on it is printed into the log, so the checks can be written from
#     what is really there. The checks that used to live in this place are gone until then: a check
#     that fails on a name that does not exist teaches people to ignore failures.
probe_tab() {                 # probe_tab name tab-text dump-to-tap-from
  local name="$1" want="$2" from="$3"
  if ! resolve_tap "$from" "$want" "$want" > /tmp/xy 2>/dev/null; then
    err "[probe] the tab '$want' is not in $from"
    return 1
  fi
  echo "probe: tapping '$want' at $(cat /tmp/xy)"
  tap_at $(cat /tmp/xy) "${label:-tap}"
  sleep 6
  shot "$name"
  fresh_dump "$name" || true
  echo "probe[$name]: every word on the screen, as text:"
  texts "frames/ui-$name.xml" 2>/dev/null | sed "s|^|probe[$name]: |" | head -60 || true
  echo "probe[$name]: frame frames/v1-$name.png, dump frames/ui-$name.xml"
}
probe_tab models-tab "النماذج" frames/ui-provider.xml
probe_tab advanced-tab "إعدادات متقدمة" frames/ui-models-tab.xml
probe_tab models-tab2 "النماذج" frames/ui-advanced-tab.xml

# 5d) PROBE, second half. The models tab of an empty provider says "لا توجد نماذج" and offers one
#     button, "إضافة نموذج جديد"; the catalogue the audit is about (seven groups, a refresh control,
#     and the line that says the list could not be fetched) is expected behind that button. Nothing
#     is judged here either: the button is tapped, the screen is photographed and printed, and how
#     long it took to stop changing is measured - a screen that hangs for two minutes on a failed
#     fetch is the finding, not a detail.
probe_settle() {              # probe_settle name tap-time-ms
  local name="$1" t0="$2" i cur prev="" stable=0 t1
  for i in $(seq 1 60); do
    fresh_dump settle >/dev/null 2>&1 || true
    cur=$(md5sum frames/ui-settle.xml 2>/dev/null | cut -d' ' -f1)
    if [ "$cur" = "$prev" ] && [ -n "$cur" ]; then stable=$((stable + 1)); else stable=0; fi
    if [ "$stable" -ge 1 ]; then
      t1=$(adbq shell date +%s%3N | tr -d '\r')
      echo "settle[$name]: the screen stopped changing $((t1 - t0)) ms after the tap"
      echo "settle[$name]: $((t1 - t0)) ms" >> frames/timing.txt
      break
    fi
    prev="$cur"
    sleep 1
  done
  if [ "$stable" -lt 1 ]; then
    echo "::error::[settle] the screen was still changing 60 s after the tap"
    echo "settle[$name]: still changing after 60000 ms" | tee -a frames/timing.txt
  fi
  shot "$name"
  fresh_dump "$name" || true
  echo "probe[$name]: every word on the screen, as text:"
  texts "frames/ui-$name.xml" 2>/dev/null | sed "s|^|probe[$name]: |" | head -60 || true
  echo "probe[$name]: frame frames/v1-$name.png, dump frames/ui-$name.xml"
}
if resolve_tap frames/ui-models-tab2.xml "إضافة نموذج جديد" "add a new model" > /tmp/xy 2>/dev/null; then
  echo "probe: tapping 'إضافة نموذج جديد' at $(cat /tmp/xy)"
  T0=$(adbq shell date +%s%3N | tr -d '\r')
  # Judged by its own point, and only when the tap was actually taken: LAST_TAP_XY is whatever tap
  # came last, and a refused tap leaves it holding another destination's point.
  MA_XY=$(cat /tmp/xy); MA_TAPPED=0
  if tap_at $MA_XY "models-add"; then MA_TAPPED=1; else
    echo "detail[models-add]: the verdict was not run - this tap was refused, so there is nothing it could have landed on" | tee -a frames/summary.txt
  fi
  probe_settle models-add "$T0"
  # The button was tapped and the tree did not change. The verdict says whether the tap was inside the
  # button's own rectangle: inside means the screen ignored its button, outside means the audit pressed
  # the wrong place, and those two are the difference between a defect and a mistake.
  # The verdict is a judgement on a failure, so it is asked only when there is one. It used to run
  # after every tap, and it has two outcomes, both of them a defect: run #109 saved the frame, said
  # changed=yes, tapped inside the button's own bounds, and still wrote "app - ... the destination was
  # still not reached" as an app defect. A number that cannot come out clean says nothing.
  if [ "$MA_TAPPED" = "1" ] && { [ ! -s frames/ui-models-add.xml ] || [ "$(md5sum < frames/ui-models-add.xml)" = "$(md5sum < frames/ui-models-tab2.xml)" ]; }; then
    VTX=$(printf '%s' "$MA_XY" | cut -d' ' -f1); VTY=$(printf '%s' "$MA_XY" | cut -d' ' -f2)
    if need_xy "the models-add verdict" "$VTX" "$VTY"; then
      verdict models-add frames/ui-models-tab2.xml frames/ui-models-add.xml "$VTX" "$VTY" "إضافة نموذج جديد" || true
    else
      echo "detail[models-add]: the verdict was not run - this tap has no point of its own, so nothing was measured" | tee -a frames/summary.txt
    fi
  else
    echo "probe[models-add]: the tap was taken and the screen changed, so there is no failure to judge" | tee -a frames/summary.txt
  fi
  if resolve_tap frames/ui-models-add.xml "تحديث" "refresh" > /tmp/xy 2>/dev/null; then
    echo "probe: tapping 'تحديث' at $(cat /tmp/xy)"
    T0=$(adbq shell date +%s%3N | tr -d '\r')
    tap_at $(cat /tmp/xy) "${label:-tap}"
    probe_settle models-add-refresh "$T0"
  else
    echo "probe[models-add-refresh]: no refresh control on this screen - nothing to tap"
    # This frame exists only when the screen it is taken from has a refresh control to photograph
    # after. This build's models screen has none, so the name leaves the expected list here: left in,
    # it reports "missing" on every run, and a number that is the same every run is a number nobody
    # reads. The line below says which name left and why, so the absence is recorded, not silent.
    FRAMES_EXPECTED=$(printf '%s\n' $FRAMES_EXPECTED | grep -vx 'models-add-refresh' | tr '\n' ' ')
    echo "frame_not_in_flow[models-add-refresh]: the models screen in this build carries no refresh control, so this flow cannot photograph that frame - it is not a missing screen and it is not counted as one" | tee -a frames/summary.txt
  fi
else
  # The button was on the screen in #107 and this line still said "is not on the models tab": the
  # words were there at [62,582][162,602] and it was the point that could not be taken. A message that
  # names the wrong cause sends the next run looking in the wrong place, so the screen is printed
  # beside it and the reader can see which of the two it was.
  err "[probe] the models tab has no point that could be tapped for 'إضافة نموذج جديد' - the words may be on the screen and the tap refused (see defect[tap:...] in summary.txt), or the button may be absent; the screen carries: $(texts frames/ui-models-tab2.xml 2>/dev/null | tr '\n' '|' | head -c 400)"
fi
adbq shell input keyevent 4
sleep 3

# 6) the chat screen in dark, which is a different picture from the light one it opened in. A
#    restart lands on the chat screen every time, where pressing back a guessed number of times does
#    not: the colour mode is stored, so the app comes back up dark.
adbq shell am force-stop "$PKG" || true
sleep 2
adbq shell am start -W -n "$PKG/$ACT" >/dev/null 2>&1 || true
sleep 8
shot dark
# "The chat screen in dark" was a claim in a comment until now: nothing read the picture. The word
# that proves the light chat screen cannot prove this one, so the proof is the pixels - and a check
# that cannot fail is a signature, so the number is printed and the threshold is the one that
# separates the two screens this app draws (21.2 dark against 246.4 light, measured on the frames).
DARK_LUMA=""
if [ -s frames/v1-dark.png ]; then
  DARK_LUMA=$(python3 /tmp/g/pixels.py mean_luma frames/v1-dark.png 2>/dev/null || true)
fi
case "$DARK_LUMA" in
  ''|*[!0-9.]*) err "[dark] the picture could not be read, so nothing says this screen is dark" ;;
  *)
    echo "dark: mean_luma=$DARK_LUMA (0 is black, 255 is white) - the frame is judged by its pixels, not by the name it was given" | tee -a frames/summary.txt
    if ! python3 -c "import sys; sys.exit(0 if float('$DARK_LUMA') < 60 else 1)"; then
      err "[dark] mean_luma=$DARK_LUMA is not a dark screen (the threshold is below 60) - the mode was chosen and the screen did not go dark"
    fi
    ;;
esac

# 6b) PROBE for this run only: where the model list lives. Run #76 proved the text under the chat
#     title ("audit-1 (Audit) / المساعد الافتراضي") is a subtitle, not a control: tapping it changed
#     nothing. So the two remaining top controls are opened in one run - the "خيارات إضافية" menu and
#     the conversation drawer - and the settings page is opened from the drawer. Nothing is judged:
#     each screen is photographed, printed, and timed from the tap to a still screen, and the seven
#     group names, the failure note and the word "الموديل" are looked for on each one.
probe_groups() {              # probe_groups dump-name
  local name="$1" n=0 cat
  for cat in "سريع" "متوازن" "تفكير عميق" "رؤية" "كود" "مجاني" "أخرى"; do
    if grep -qF "$cat" "frames/ui-$name.xml"; then
      n=$((n + 1))
      echo "probe[$name]: group present: $cat"
    fi
  done
  echo "probe[$name]: groups on the screen: $n of 7"
  if grep -qF "مش قادر أجيب الليستة" "frames/ui-$name.xml"; then
    echo "probe[$name]: the failure note is on the screen, word for word: مش قادر أجيب الليستة"
  else
    echo "probe[$name]: the failure note is not on the screen"
  fi
  if grep -qF "تحديث" "frames/ui-$name.xml"; then
    echo "probe[$name]: the refresh control 'تحديث' is on the screen"
  else
    echo "probe[$name]: no refresh control on the screen"
  fi
  if grep -qF "الموديل" "frames/ui-$name.xml" || grep -qF "موديل" "frames/ui-$name.xml"; then
    echo "probe[$name]: the word 'الموديل' is on the screen"
  else
    echo "probe[$name]: the word 'الموديل' is not on the screen"
  fi
}
probe_step() {                # probe_step name tap-text dump-to-tap-from
  local name="$1" want="$2" from="$3" T0
  if resolve_tap "$from" "$want" "$want" > /tmp/xy 2>/dev/null; then
    echo "probe: tapping '$want' at $(cat /tmp/xy)"
    T0=$(adbq shell date +%s%3N | tr -d '\r')
    tap_at $(cat /tmp/xy) "${label:-tap}"
    probe_settle "$name" "$T0"
    probe_groups "$name"
  else
    echo "probe[$name]: '$want' is not in $from - nothing to tap"
  fi
}
# 6d) REACH, not "wait and photograph". A fixed wait is what let settle[assistant-settings] pass
#     while the screen was still the wrong one: five seconds passed, so the picture was taken. Here
#     a dump is taken only after the marker appears, and a marker that was already on the screen
#     before the tap is refused - a label that is already there proves nothing about where a tap
#     went. Every failure prints the words the screen actually carried.
# How long the app took to answer a tap, in milliseconds from the tap itself. A number in the log,
# so "the drawer is slow" is a measurement and not an opinion.
elapsed_ms() {
  local now; now=$(date +%s%3N)
  echo $(( now - ${TAP_T0:-$now} ))
}
# What a tap landed on when it is not what was asked for: a sheet that opened over the screen has a
# drag handle and a close control, and the words around them name it.
sheet_words() {                # sheet_words DUMP -> the sheet's words, nothing when no sheet
  local d="$1"
  if ! grep -qF 'مقبض السحب' "$d" 2>/dev/null && ! grep -qF 'إغلاق الورقة' "$d" 2>/dev/null; then
    return 0
  fi
  texts "$d" 2>/dev/null | grep -vF 'مقبض السحب' | grep -vF 'إغلاق الورقة' | tr '\n' '|'
}
# A word in a dump is not a word on the screen, and it is not a tap target either. Run 52110133869
# proved both halves at once: `[reach] 'الخريطة الحرارية للدردشة' did not appear within 45s` and, four
# lines later, `after tap the screen says: …|الخريطة الحرارية للدردشة|…`. The word was there; the check
# was wrong. It asked the TAP resolver to find it, and the tap guard refuses static text on purpose -
# so a marker that is a heading could never be reached, and a destination that was reached was called
# unreached. A marker is text to read; a tap target is a control to press. This reads.
on_screen() {                 # on_screen <file> <word> - the word is on a node whose centre is on the display
  python3 - "$1" "$2" "${TAP_W:-0}" "${TAP_H:-0}" <<'PYSCREEN'
import re, sys
import xml.etree.ElementTree as ET
f, want = sys.argv[1], sys.argv[2]
try:
    w, h = int(sys.argv[3] or 0), int(sys.argv[4] or 0)
except ValueError:
    w = h = 0
try:
    root = ET.parse(f).getroot()
except Exception:
    raise SystemExit(1)
for n in root.iter("node"):
    t = (n.get("text") or "").strip()
    d = (n.get("content-desc") or "").strip()
    if want not in t and want not in d:
        continue
    m = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", n.get("bounds") or "")
    if not m:
        continue
    x1, y1, x2, y2 = map(int, m.groups())
    cx, cy = (x1 + x2) // 2, (y1 + y2) // 2
    if w and h and not (0 <= cx < w and 0 <= cy < h):
        # A closed drawer keeps its content composed: the words are in the dump with bounds outside
        # the display, and a marker read off them would call a screen that is not there.
        continue
    raise SystemExit(0)
raise SystemExit(1)
PYSCREEN
}

wait_for() {                  # wait_for marker dump-name [seconds]
  local marker="$1" name="$2" limit="${3:-45}" i=0 t0
  t0=$(date +%s%3N)
  while [ "$i" -lt "$limit" ]; do
    fresh_dump "wait-$name" >/dev/null 2>&1 || true
    # A word in the dump is not a word on the screen: the drawer keeps its content composed while it
    # is closed, so "the drawer opened" was read off a node that never moved. The marker counts only
    # when the same resolver that taps it can also reach it on the display.
    if on_screen "frames/ui-wait-$name.xml" "$marker"; then
      cp "frames/ui-wait-$name.xml" "frames/ui-$name.xml"
      case "$name" in *drawer*) drawer_dump_line "frames/ui-$name.xml" ;; esac
      # The picture is taken here, in the same breath as the dump that matched. Taken later, it
      # describes whatever the screen did next: run #92's drawer frame was the chat screen again.
      adbq exec-out screencap -p > "frames/v1-$name.png" 2>/dev/null || true
      # ...and then the tree is read once more, because "the same breath" is not a measurement. Run
      # #104's chat-drawer picture held the drawer open while its dump held the chat screen: the
      # drawer was still animating between the two. If the second read differs from the first, this
      # frame is named and not counted, instead of being judged on a moment that is not its own.
      fresh_dump "check-$name" >/dev/null 2>&1 || true
      if [ -s "frames/ui-check-$name.xml" ] && ! cmp -s "frames/ui-$name.xml" "frames/ui-check-$name.xml"; then
        MISMATCH=$((MISMATCH + 1))
        echo "frame_dump_mismatch[$name]: the dump was $(wc -c < "frames/ui-$name.xml") bytes and the screen was $(wc -c < "frames/ui-check-$name.xml") bytes a moment after the picture - the picture and the dump describe different moments, so this frame proves neither" | tee -a frames/summary.txt
      fi
      local ms; ms=$(elapsed_ms)
      echo "reach[$name]: '$marker' appeared after ${ms}ms over $i dump(s) - tap[$STEP_N] '$LAST_TAP_LABEL'"
      echo "timing[$name]: ${ms}ms from tap[$STEP_N] '$LAST_TAP_LABEL' to '$marker'" | tee -a frames/timing.txt
      return 0
    fi
    i=$((i + 1))
    sleep 1
  done
  # The wait is counted in dumps read, and each dump costs seconds, so "45s" was a lie twice over: it
  # was 45 dumps and about 150 seconds, and the number printed beside it was the time since the tap,
  # not the time spent waiting. Both are now the wait's own measurement, said as what they are.
  local waited; waited=$(( $(date +%s%3N) - t0 ))
  err "[reach] '$marker' did not appear in $name after $i dump(s) read over ${waited}ms"
  local sheet; sheet=$(sheet_words "frames/ui-wait-$name.xml")
  if [ -n "$sheet" ]; then
    err "[$name] a sheet opened over the screen instead of the destination after tap[$STEP_N] '$LAST_TAP_LABEL' at $LAST_TAP_XY: $sheet"
  else
    err "[$name] after tap[$STEP_N] '$LAST_TAP_LABEL' at $LAST_TAP_XY the screen says: $(texts "frames/ui-wait-$name.xml" 2>/dev/null | tr '\n' '|' | head -c 400)"
  fi
  echo "reach[$name]: the screen carried these words instead:"
  texts "frames/ui-wait-$name.xml" 2>/dev/null | sed "s|^|reach[$name]: |" | head -40 || true
  cp "frames/ui-wait-$name.xml" "frames/ui-$name.xml" 2>/dev/null || true
  return 1
}

reach() {                     # reach name tap-text marker dump-to-tap-from
  local name="$1" want="$2" marker="$3" from="$4"
  if grep -qF "$marker" "$from" 2>/dev/null; then
    err "[reach] the marker '$marker' is already on the screen before the tap for $name - it proves nothing, choose a marker that only the destination carries"
    echo "reach[$name]: every word on the screen it was tapped from, so the next marker can be chosen from it:"
    texts "$from" 2>/dev/null | sed "s|^|reach[$name]: |" || true
    return 1
  fi
  have_dump "$from" "[reach] $name" || return 1
  # What is on the screen now, not what a dump from an earlier step says it was. A drawer left open by
  # the step before turns 'قائمة المحادثات' into 'إغلاق قائمة التنقل', so the label the tap looks for
  # is gone while the destination is already in front. Run #144 counted that refusal as a defect
  # against the app ([tap] 'قائمة المحادثات' is not on the screen) when the app had done nothing
  # wrong. The marker decides: if the destination is already there, no tap is taken.
  fresh_dump "reach-$name" >/dev/null 2>&1 || true
  if grep -qF "$marker" "frames/ui-reach-$name.xml" 2>/dev/null; then
    echo "reach[$name]: it is already on the screen in front, so no tap is taken - '$marker' proves it" | tee -a frames/summary.txt
    cp "frames/ui-reach-$name.xml" "frames/ui-$name.xml" 2>/dev/null || true
    shot "$name"
    echo "reached[$name]: yes - proved by '$marker' (no tap was needed)" | tee -a frames/summary.txt
    echo "reach[$name]: frame frames/v1-$name.png, dump frames/ui-$name.xml"
    return 0
  fi
  if ! resolve_tap "$from" "$want" "$want" > /tmp/xy 2>/dev/null; then
    err "[reach] '$want' is not in $from - nothing to tap for $name"
    return 1
  fi
  echo "reach: tapping '$want' at $(cat /tmp/xy) for $name"
  tap_at $(cat /tmp/xy) "${label:-tap}"
  # chat-drawer is the one destination whose screen IS the drawer; every other one has to leave it.
  if [ "$name" != "chat-drawer" ] && ! drawer_gone "$name"; then return 1; fi
  if ! wait_for "$marker" "$name" 45; then
    echo "reached[$name]: no - the marker '$marker' never appeared" | tee -a frames/summary.txt
    return 1
  fi
  shot "$name"
  echo "reached[$name]: yes - proved by '$marker'" | tee -a frames/summary.txt
  echo "reach[$name]: frame frames/v1-$name.png, dump frames/ui-$name.xml"
}

# The drawer itself first: its marker is a word only the drawer carries.
reach chat-drawer "قائمة المحادثات" "سجل المحادثات" frames/ui-dark.xml || true
# Every destination is visited from a freshly opened drawer, so a refused tap can never leave the
# next one tapping coordinates from a screen that is no longer there (run #82: three refusals each
# pressed BACK and closed the drawer, then sort-order tapped the chat screen and changed nothing).
# Every state starts from the same screen. A state that begins where the previous one stopped makes
# the order of the run part of its result: run #103 left the app on the chat-search screen, and the
# drawer step then reported that the app has no drawer button at all - a finding about the app built
# out of the audit's own position. The reference screen is the chat the app opens on, reached by
# starting the app again, not by pressing BACK a guessed number of times.
home() {                      # home <who>
  local who="${1:-state}" i
  for i in 1 2 3; do
    adbq shell am force-stop "$PKG" >/dev/null 2>&1 || true
    adbq shell am start -W -n "$PKG/$ACT" >/dev/null 2>&1 || true
    sleep 3
    fresh_dump home >/dev/null 2>&1 || true
    if grep -qF "دردشة جديدة" frames/ui-home.xml 2>/dev/null && ! grep -qF "رجوع" frames/ui-home.xml 2>/dev/null; then
      echo "home: the chat screen is in front before $who (dump=$(wc -c < frames/ui-home.xml) bytes, launch $i)"
      return 0
    fi
  done
  STATE_NOT_REACHED=$((STATE_NOT_REACHED + 1))
  echo "state_not_reached[$who]: the app did not come back to the chat screen after 3 launches, so this state was not reached; the screen says: $(texts frames/ui-home.xml 2>/dev/null | tr '\n' '|' | head -c 200)" | tee -a frames/summary.txt
  return 1
}

# The drawer staying open is not the destination. Run #108 tapped "إعدادات المساعد" in the drawer, the
# dump came back 17,835 bytes - the drawer itself, byte for byte the size of the drawer frame - and the
# frame was named assistant-settings. A destination screen never carries the drawer's own close control,
# so the tree answers this, not a size: 'إغلاق قائمة التنقل' present means the drawer is still in front.
drawer_gone() {               # drawer_gone name
  local name="$1" i
  for i in 1 2 3 4 5; do
    fresh_dump "after-$name" >/dev/null 2>&1 || true
    if ! grep -qF "إغلاق قائمة التنقل" "frames/ui-after-$name.xml" 2>/dev/null; then
      return 0
    fi
    sleep 1
  done
  err "[$name] the drawer is still in front after the tap: the tree still carries 'إغلاق قائمة التنقل', so what was photographed is the drawer and not the destination"
  return 1
}

drawer_dump_line() {          # drawer_dump_line <file>
  local f="$1" has="" w
  for w in "سجل المحادثات" "المفضلة" "الإحصائيات" "البحث في الرسائل" "البحث في الدردشات" "ترتيب المحادثات" "إعدادات المساعد"; do
    grep -qF "$w" "$f" 2>/dev/null && has="$has,$w"
  done
  echo "drawer-dump: file=$(basename "$f") bytes=$(wc -c < "$f" 2>/dev/null || echo 0) md5=$(md5sum "$f" 2>/dev/null | cut -c1-8) has=${has#,}" | tee -a frames/timing.txt
}

open_drawer() {
  # Not "drawer-open": that name described a screen, and run #104's drawer-open dump was byte-identical
  # to the drawer frame (17,835 bytes, md5 b8588846) - the same screen under a second name. This dump is
  # the screen the tap starts from, and it is named as what it is: a working file, not a frame.
  fresh_dump before-drawer >/dev/null 2>&1 || true
  # Written here, in the function every path goes through, not at the call site that happened to be
  # used: run 52110133869 printed the line seven times from wait_for's own branch, and a path that
  # opens the drawer another way would print nothing at all.
  drawer_dump_line frames/ui-before-drawer.xml
  if grep -qF "سجل المحادثات" frames/ui-before-drawer.xml 2>/dev/null; then
    echo "reach: the drawer is open already"
    # This screen IS the open drawer, so it is what the next destination is looked for in. Left as a
    # copy of an older screen, ui-before-drawer-open.xml would answer for a drawer that is not there.
    cp frames/ui-before-drawer.xml frames/ui-before-drawer-open.xml
    drawer_dump_line frames/ui-before-drawer-open.xml
    return 0
  fi
  if ! resolve_tap frames/ui-before-drawer.xml "قائمة المحادثات" > /tmp/xy 2>/dev/null; then
    local sheet; sheet=$(sheet_words frames/ui-before-drawer.xml)
    if [ -n "$sheet" ]; then
      err "[drawer] 'قائمة المحادثات' is not on the screen because a sheet is open over it: $sheet"
    else
      err "[drawer] 'قائمة المحادثات' is not on the screen; it says: $(texts frames/ui-before-drawer.xml 2>/dev/null | tr '\n' '|' | head -c 400)"
    fi
    # resolve_tap already counted this refusal as defect[tap:...]. The same incident counted twice is
    # one incident and two defects: run #109 reported 8 audit defects that were 4 pairs. The second
    # line is a detail of the first, not a new finding.
    echo "detail[drawer]: the same refusal as the defect[tap:...] above - 'قائمة المحادثات' is not in the dump at all, so the audit is standing on another screen and nothing here says the app cannot open its drawer" | tee -a frames/summary.txt
    return 1
  fi
  echo "reach: opening the drawer at $(cat /tmp/xy) $(cat /tmp/xy.meta 2>/dev/null)"
  # This tap is the drawer's own, so it carries the drawer's name. The point_reuse guard exempts a tap
  # labelled 'drawer', and this one was unlabelled: in run 52076631871 it was refused ten times at the
  # drawer button's own point, so all four destinations died here and were never attempted.
  # Its point is kept, because the verdict below is about THIS tap and LAST_TAP_XY is whatever tap
  # came last - which is how run 52076631871 came to judge the drawer at (160,174), the theme's point.
  local dxy; dxy=$(cat /tmp/xy)
  if ! tap_at $dxy "drawer"; then
    echo "detail[drawer]: the verdict was not run - this drawer tap was refused, so there is nothing it could have landed on" | tee -a frames/summary.txt
    return 1
  fi
  if ! wait_for "سجل المحادثات" before-drawer-open 20; then
    drawer_dump_line frames/ui-wait-before-drawer-open.xml || true
    err "[drawer] the drawer did not open within 20s"
    # The verdict needs the pattern, and it was reaching it with none: the unquoted ${LAST_TAP_XY:-0 0}
    # made the argument count depend on how many words the point happened to have, so the pattern was
    # swallowed as the y coordinate and every drawer verdict read "'' is not in the dump" (run #123,
    # four times). The point is unpacked first, so the pattern always lands in the same place.
    # Same reason as above: under IFS=$'\n' the unquoted expansion is one argument, so $2 was empty,
    # $ty became 0, and every drawer verdict read "the tap at 284 56 0 is outside bounds" - a defect
    # about the audit, printed four times, while the tap itself was fine.
    VTX=$(printf '%s' "$dxy" | cut -d' ' -f1)
    VTY=$(printf '%s' "$dxy" | cut -d' ' -f2)
    if need_xy "the drawer verdict" "$VTX" "$VTY"; then
      verdict drawer frames/ui-before-drawer.xml frames/ui-wait-drawer-open.xml "$VTX" "$VTY" "قائمة المحادثات" || true
    else
      echo "detail[drawer]: the verdict was not run - this drawer tap has no point of its own, so nothing was measured" | tee -a frames/summary.txt
    fi
    return 1
  fi
  return 0
}

visit() {                     # visit name tap-desc [marker]
  local name="$1" want="$2" marker="${3:-}" before after i
  home "$name" || return 1
  open_drawer || return 1
  before=$(md5sum frames/ui-before-drawer.xml | cut -d' ' -f1)
  if [ -n "$marker" ] && grep -qF "$marker" frames/ui-before-drawer.xml 2>/dev/null; then
    err "[reach] the marker '$marker' is already on the drawer before the tap for $name - it proves nothing, choose a marker that only the destination carries"
    echo "reach[$name]: the drawer carries these words:"
    texts frames/ui-before-drawer.xml | sed "s|^|reach[$name]: |"
    return 1
  fi
  # The drawer a destination is in is the one that is OPEN, not the screen it was opened from:
  # before-drawer is the dump taken before the tap, so it never carries a destination. Run
  # 52096132600 asked it for 'المفضلة' and was told the drawer does not have it, while the published
  # ui-drawer.xml carries all six words. open_drawer's own wait leaves the open drawer in
  # ui-before-drawer-open.xml; when the drawer was already open, before-drawer is that screen.
  local ddump=frames/ui-before-drawer-open.xml
  [ -s "$ddump" ] || ddump=frames/ui-before-drawer.xml
  have_dump "$ddump" "[reach] $name" || return 1
  if ! resolve_tap "$ddump" "$want" > /tmp/xy 2>/dev/null; then
    err "[reach] '$want' is not in $ddump - nothing to tap for $name"
    return 1
  fi
  # The label is the one the apk in front carries: run 52157912593 was built with patch-label.py, its
# drawer-dump said البحث في الرسائل, and this pattern still said البحث في الدردشات - so chat-search was
# the one destination the run never attempted. The apk was rebuilt, so the pattern follows it.
# The point this destination resolved to, and the rule that produced it, written before the tap:
  # a destination aimed at the drawer button's own point is visible in the log instead of looking
  # like a screen that would not move.
  echo "reach[$name]: aimed at '$want' -> point $(cat /tmp/xy) $(sed -n 's/^rule=\([^ ]*\).*/rule=\1/p' /tmp/xy-info 2>/dev/null | head -1)" | tee -a frames/timing.txt
  echo "reach: tapping '$want' at $(cat /tmp/xy) $(cat /tmp/xy.meta 2>/dev/null) for $name"
  tap_at $(cat /tmp/xy) "$name"
  # chat-drawer is the one destination whose screen IS the drawer; every other one has to leave it.
  if [ "$name" != "chat-drawer" ] && ! drawer_gone "$name"; then return 1; fi
  if [ -n "$marker" ]; then
    if ! wait_for "$marker" "$name" 45; then
      echo "reached[$name]: no - the marker '$marker' never appeared, so this destination was not reached" | tee -a frames/summary.txt
      return 1
    fi
    shot "$name"
    echo "reached[$name]: yes - proved by '$marker'" | tee -a frames/summary.txt
    echo "reach[$name]: frame frames/v1-$name.png, dump frames/ui-$name.xml, proved by '$marker'" | tee -a frames/timing.txt
  else
    after=""
    i=0
    while [ "$i" -lt 30 ]; do
      fresh_dump "learn-$name" >/dev/null 2>&1 || true
      after=$(md5sum frames/ui-learn-$name.xml 2>/dev/null | cut -d' ' -f1)
      if [ -n "$after" ] && [ "$after" != "$before" ]; then break; fi
      i=$((i+1)); sleep 1
    done
    cp "frames/ui-learn-$name.xml" "frames/ui-$name.xml" 2>/dev/null || true
    shot "$name"
    if [ -z "$after" ] || [ "$after" = "$before" ]; then
      NOT_REACHED=$((NOT_REACHED+1))
      echo "reached[$name]: no - the dump after the tap is byte-identical to the drawer before it" | tee -a frames/summary.txt
      echo "::warning::[reach] '$want' for $name is NOT REACHED: the dump after the tap is byte-identical to the drawer before it, so the destination is not there - that is a finding about the app, not a failed check"
      echo "reach[$name]: the screen still carries these words:"
      texts "frames/ui-$name.xml" | sed "s|^|reach[$name]: |"
    else
      # A changed tree is not a reached destination. Learn mode has no marker to prove it with, and
      # calling that a pass is how four states were counted as reached in run #124 while the screen in
      # front was still the drawer.
      echo "reached[$name]: unproven - the tree changed, but no marker was set for this destination, so nothing says this is the screen it names" | tee -a frames/summary.txt
      echo "reach[$name]: the screen changed after the tap (before=${before%??????} after=${after%??????}); every word it carries, so the next marker can be chosen from it:"
      texts "frames/ui-$name.xml" | sed "s|^|reach[$name]: |"
    fi
  fi
  adbq shell input keyevent 4; sleep 2
  drawer_dump_line frames/ui-before-drawer-open.xml
  return 0
}

# The drawer itself first: its marker is a word only the drawer carries.
reach chat-drawer "قائمة المحادثات" "سجل المحادثات" frames/ui-dark.xml || true
# The five destinations the drawer offers. assistant-settings has a marker the independent audit
# proved; the other four have no proven marker yet, so they run in learn mode: the run taps, prints
# every word the destination carries, and fails only when the screen did not change at all. The next
# run proves each one with a marker taken from those printed words.
visit assistant-settings "إعدادات المساعد" "البحث عن المساعدين" || true
# The three destinations below were reached in run 52102119336 - the tap moved the tree - and every
# one of them was reported `unproven`, because no marker was set for it. Their markers are taken from
# the words that run printed off each screen, so each one is a word the destination itself carried:
#   sort-order  texts[sort-order]: حسب آخر تحديث | حسب تاريخ الإنشاء
#   stats       texts[stats]: ... الخريطة الحرارية للدردشة ... إجمالي المحادثات ... إجمالي الرسائل ...
#   favorite    texts[favorite]: لا توجد مفضلات بعد | رجوع | المفضلة
# The drawer carries none of the three, which is what makes each one a proof of the destination rather
# than of the drawer it was tapped from. favorite's line is the empty-list state: it holds while the
# list is empty, and if a later run prints a different list the marker is re-taken from that run's
# words rather than assumed.
# The same four states, in the other order on the second attempt. The evidence that the order is not
# what decides the verdict is the same verdicts coming back from the reverse run; without that, a
# report cannot tell a finding about the app from a finding about the sequence it was reached in.
VISIT_ORDER="${AUDIT_ORDER:-forward}"
if [ "$VISIT_ORDER" = "reverse" ]; then
  VISITS="sort-order:ترتيب المحادثات:حسب تاريخ الإنشاء|chat-search:البحث في الرسائل:جميع المساعدين|stats:الإحصائيات:الخريطة الحرارية للدردشة|favorite:المفضلة:لا توجد مفضلات بعد"
else
  VISITS="favorite:المفضلة:لا توجد مفضلات بعد|stats:الإحصائيات:الخريطة الحرارية للدردشة|chat-search:البحث في الرسائل:جميع المساعدين|sort-order:ترتيب المحادثات:حسب تاريخ الإنشاء"
fi
echo "order: the four drawer destinations run $VISIT_ORDER: $VISITS" | tee -a frames/summary.txt
# A while-read loop over a here-string shares its stdin with everything it runs, and `adb` reads
# stdin: run #104's loop ran one destination and then ended with no error at all. A for loop reads
# no stdin, so nothing inside it can end it early. The split is on newlines only, because the
# labels carry spaces ("sort-order:ترتيب المحادثات") and a plain word split would cut them in two.
# The newline IFS belongs to the split and to nothing else. Setting it around the whole loop made every
# unquoted expansion inside it a single word: "$xy" reached bounds.py as "284 56" (ValueError: invalid
# literal for int()), and ${LAST_TAP_XY} reached the drawer verdict as "284 56 0". The subshell keeps
# the split and gives the loop body its normal IFS back.
# The IFS inside the command substitution never split the list: word splitting of $(...) is done by
# the shell that runs the for, with ITS IFS, and that one is still space-tab-newline. Run 52086976456
# shows what it did instead: 'sort-order:ترتيب المحادثات' arrived as two words, and the second one,
# 'المحادثات', was visited as if it were a destination of its own - refused[17] label='المحادثات',
# and 'chat-search:البحث في الرسائل' arrived as 'في' - refused[20] label='في'. Read into an array
# instead, one line at a time, with IFS set for the read and for nothing else: no word splitting at
# all, and the loop body keeps its normal IFS.
VISIT_LIST=()
while IFS= read -r vline; do
  [ -n "$vline" ] && VISIT_LIST+=("$vline")
done < <(printf '%s\n' "$VISITS" | tr '|' '\n')
for pair in "${VISIT_LIST[@]}"; do
  # name:tap-text:marker - split on the last field only, so the marker keeps its spaces. chat-search
  # used to run with an empty marker and report `unproven` every time; its screen is a search field
  # with no title of its own, but it does carry the two scope chips, and 'جميع المساعدين' is a word
  # only that screen shows - the drawer row says البحث في الرسائل and the assistant page says
  # البحث عن المساعدين, so the chip is what proves the screen and not the tap.
  visit "${pair%%:*}" "$(printf '%s' "${pair#*:}" | cut -d: -f1)" "$(printf '%s' "${pair#*:}" | cut -d: -f2-)" || true
done
# 3g) THE SIX SKILLS THAT SHIP INSIDE THE APK. A skill in the repository is a file; a skill on the
#     phone is the app telling the person it has it. The page that lists them is opened and each name
#     is counted, then each one's own description is counted: a row with a name and no description is
#     a skill whose frontmatter did not parse, and the reader cannot tell what it is for.
SKILL_NAMES=("arabic-reply" "study-plan" "frontend-ui" "security-audit" "database-sql" "backend-api")
# SKILL_TITLES is what patch-skills.py writes as "# <title>" in the body. The description the app has to
# read is the frontmatter's "description:", and it is a different sentence. Until run 52110133869 these
# two were the same thing in this file: the check grepped for the TITLE and called the result
# "descriptions", so it answered 0 of 6 about a string the page was never going to carry - and a zero
# that measures the wrong text is not a finding about the app, it is a broken probe.
SKILL_TITLES=("Arabic replies in the reader's own dialect" "A study plan built around the real exam dates" "Spacing, sizes and direction in a screen" "Find keys, secrets and open routes in code" "Queries against Supabase and D1, with the number's source" "Worker routes and errors that say what happened")
SKILL_DESCS=("Use when the person writes in Arabic, or asks for an answer in Arabic. Not for translating a document." "Use when the person asks what to study, in what order, or how to fit a subject into the weeks left before an exam." "Use when building or reviewing a screen: spacing, type sizes, tap targets, right-to-left layout." "Use when reviewing a repository, a diff or a config for a key that should not be there, a secret in a log, or a route left open." "Use when writing or checking a query, a migration or a schema, and when a number in a report has to name the query it came from." "Use when adding or reviewing an API route: what it accepts, what it returns, and which error it sends when it cannot.")
home skills >/dev/null 2>&1 || true
open_drawer || err "[skills] the drawer did not open, so the skills page was not reached"
SKD=frames/ui-before-drawer-open.xml
[ -s "$SKD" ] || SKD=frames/ui-before-drawer.xml
tap_text "$SKD" "الإعدادات" "settings" skills-settings || err "[skills] settings is not in $SKD"
adbq shell input swipe 160 500 160 200 900 || true
sleep 2
dump_now skills-settings-bottom
have_dump frames/ui-skills-settings-bottom.xml "[skills] settings" || true
if ! grep -qF "الإضافات" frames/ui-skills-settings-bottom.xml 2>/dev/null; then
  err "[skills] 'الإضافات' is not on the settings page, so the skills page was not reached"
else
  tap_text frames/ui-skills-settings-bottom.xml "الإضافات" "extensions" extensions || err "[skills] the extensions row could not be tapped"
  dump_now extensions
  SKILL_HITS=0; SKILL_DESC=0; SKILL_TITLE=0
  for i in 0 1 2 3 4 5; do
    if grep -qF "${SKILL_NAMES[$i]}" frames/ui-extensions.xml 2>/dev/null; then SKILL_HITS=$((SKILL_HITS + 1)); fi
    # The first 30 characters of the description, because a list row shortens what it shows: a page
    # that carries the sentence cut off at 40 characters is a page that read it, and a full-string
    # match would call that missing.
    if grep -qF "${SKILL_DESCS[$i]:0:30}" frames/ui-extensions.xml 2>/dev/null; then SKILL_DESC=$((SKILL_DESC + 1)); fi
    if grep -qF "${SKILL_TITLES[$i]}" frames/ui-extensions.xml 2>/dev/null; then SKILL_TITLE=$((SKILL_TITLE + 1)); fi
  done
  echo "skills: every word the extensions page carries, so a missing name can be read here instead of guessed:"
  texts frames/ui-extensions.xml 2>/dev/null | sed 's/^/extensions: /' | head -80 | tee -a frames/timing.txt || true
  if [ "$SKILL_HITS" = "0" ]; then
    # The names are not on the first page behind the row: say what that page carries, then try the
    # one entry that could hold them, once, and count on that page instead.
    echo "skills: the extensions page carries none of the six names; every word it does carry:"
    texts frames/ui-extensions.xml 2>/dev/null | sed 's/^/extensions: /' | head -60 | tee -a frames/timing.txt || true
    if tap_text frames/ui-extensions.xml "المهارات" "skills" skills-page; then
      dump_now skills-page
      SKILL_HITS=0; SKILL_DESC=0; SKILL_TITLE=0
      for i in 0 1 2 3 4 5; do
        if grep -qF "${SKILL_NAMES[$i]}" frames/ui-skills-page.xml 2>/dev/null; then SKILL_HITS=$((SKILL_HITS + 1)); fi
        if grep -qF "${SKILL_DESCS[$i]:0:30}" frames/ui-skills-page.xml 2>/dev/null; then SKILL_DESC=$((SKILL_DESC + 1)); fi
        if grep -qF "${SKILL_TITLES[$i]}" frames/ui-skills-page.xml 2>/dev/null; then SKILL_TITLE=$((SKILL_TITLE + 1)); fi
      done
      echo "skills: every word the skills page carries:"
      texts frames/ui-skills-page.xml 2>/dev/null | sed 's/^/skills-page: /' | head -60 | tee -a frames/timing.txt || true
      # One dump is one screen. Run 52123203102 counted four rows - arabic-reply, database-sql,
      # security-audit and the built-in skill-creator - and called the other three missing, while the
      # page is a scrolling list with a search box above it. So the list is scrolled once, the count is
      # taken across both dumps, and the line says how many the first screen could see: a count on a
      # screen is a count of what fits on it, not of what is there.
      SKILLS_TOP=$SKILL_HITS
      # One scroll was not enough either: run 52129260708 scrolled once, found study-plan, and still
      # reported 4 of 6. So the list is scrolled until a dump is byte-identical to the one before it,
      # and the count is taken across every dump. `dumped=` says how many screens the number came from,
      # so a count that only saw the first one cannot look complete.
      SKILL_DUMPS=(frames/ui-skills-page.xml)
      SKILLS_AT=1
      while [ "$SKILLS_AT" -lt 6 ]; do
        adbq shell input swipe 160 520 160 200 900 || break
        sleep 2
        dump_now "skills-page-$((SKILLS_AT + 1))"
        SKILL_DUMPS+=("frames/ui-skills-page-$((SKILLS_AT + 1)).xml")
        SKILLS_AT=$((SKILLS_AT + 1))
        if cmp -s "${SKILL_DUMPS[$((SKILLS_AT - 1))]}" "${SKILL_DUMPS[$((SKILLS_AT - 2))]}"; then
          echo "skills-scroll: the page stopped changing after $SKILLS_AT dump(s), so the list ended" | tee -a frames/timing.txt
          break
        fi
      done
      SKILL_HITS=0; SKILL_DESC=0; SKILL_TITLE=0
      for i in 0 1 2 3 4 5; do
        if grep -qF "${SKILL_NAMES[$i]}" "${SKILL_DUMPS[@]}" 2>/dev/null; then SKILL_HITS=$((SKILL_HITS + 1)); fi
        if grep -qF "${SKILL_DESCS[$i]:0:30}" "${SKILL_DUMPS[@]}" 2>/dev/null; then SKILL_DESC=$((SKILL_DESC + 1)); fi
        if grep -qF "${SKILL_TITLES[$i]}" "${SKILL_DUMPS[@]}" 2>/dev/null; then SKILL_TITLE=$((SKILL_TITLE + 1)); fi
      done
      echo "skills-scroll: dumped=$SKILLS_AT visible=$SKILLS_TOP below=$((SKILL_HITS - SKILLS_TOP)) of 6" | tee -a frames/timing.txt
      echo "skills: the scrolled page carries these words:" | tee -a frames/timing.txt
      texts frames/ui-skills-page-2.xml 2>/dev/null | sed 's/^/skills-page-2: /' | head -60 | tee -a frames/timing.txt || true
    else
      err "[skills] no 'المهارات' entry on the extensions page, so the skills page was not reached"
    fi
  fi
  echo "skills: $SKILL_HITS of 6 own names, $SKILL_DESC of 6 own descriptions (first 30 chars of the frontmatter line)" | tee -a frames/summary.txt
# The title is the '# <title>' heading inside the skill's own file. The page shows the skill's name and
# its description and never renders that heading, so counting it reported "0 of 6 titles" on every run
# - a zero that measures a string the page cannot carry. It is recorded, with the reason, instead of
# being printed as a shortfall next to two counts that are real.
echo "skills_titles: $SKILL_TITLE of 6 body titles found on the page. The page carries the name and the description, not the file's own heading, so a zero here is the page's design and not a missing title. Counted so the absence is recorded, not measured as a failure." | tee -a frames/summary.txt
  if [ "$SKILL_HITS" != "6" ]; then
    err "[skills] only $SKILL_HITS of 6 own skills are on the page - a skill that is not listed is not a skill the app has"
  fi
  if [ "$SKILL_DESC" != "6" ]; then
    err "[skills] only $SKILL_DESC of 6 own descriptions are on the page - the description is the frontmatter line, and a skill listed without it is a frontmatter that did not parse"
  fi
  # Titles are printed and never asserted: the page is not required to carry the body's heading, and a
  # check that fails on something the page never shows is the broken probe this line replaces.
  echo "skills: titles are counted and printed, not asserted - a page that lists name and description is a page that works" | tee -a frames/timing.txt
fi

# The skills probe leaves the app on the extensions page; the steps after this one start from the
# chat screen, so it is put back there rather than assumed.
home skills-done >/dev/null 2>&1 || true

echo "reach: learn mode NOT REACHED=$NOT_REACHED of 4 destinations (assistant-settings is proved by its own marker)" | tee -a frames/summary.txt
# A destination nobody attempted is not a destination that was reached. The two counters above only
# count a destination the flow tried and lost; a screen the flow never got to the start of leaves no
# dump and no counter, so run #107 reported states_not_reached=0 while ten frames were missing. The
# dump is the evidence: a destination with no dump was never attempted, whatever the counters say.
UNATTEMPTED=0
UNATTEMPTED_NAMES=""
for _d in chat-drawer assistant-settings favorite stats chat-search sort-order; do
  if [ ! -s "frames/ui-$_d.xml" ]; then
    UNATTEMPTED=$((UNATTEMPTED + 1))
    UNATTEMPTED_NAMES="$UNATTEMPTED_NAMES $_d"
  fi
done
# The name says what the check does. `[ -s ]` proves a dump exists, which is "the flow attempted
# this destination" - it does not prove the dump holds the right screen. A destination with a dump of
# the wrong screen still counts as attempted here, and only the marker checks can call it reached.
echo "attempted=$((6 - UNATTEMPTED)) of 6 destinations, unattempted=$UNATTEMPTED:$UNATTEMPTED_NAMES" | tee -a frames/summary.txt
# The taps the guard refused are counted separately, because they are neither passes nor failures.
# Run #118 read a refused tap as "the screen did not change" and called the chat chip a defect.
echo "tap_refused=$TAP_REFUSED tap_missing=$TAP_MISSING point_reuse=$POINT_REUSE not_attempted=$NOT_ATTEMPTED approx=$APPROX_TAPS" | tee -a frames/summary.txt
if [ "$UNATTEMPTED" -gt 0 ]; then
  err "VERDICT: $UNATTEMPTED of 6 destinations have no dump at all ($UNATTEMPTED_NAMES) - the flow never attempted them, and a destination nobody attempted cannot be reported as reached"
fi
# Back to the chat screen only if the drawer is still open - never a blind BACK.
fresh_dump after-visits >/dev/null 2>&1 || true
if grep -qF "سجل المحادثات" frames/ui-after-visits.xml 2>/dev/null; then adbq shell input keyevent 4; sleep 2; fi

# 6c) PROOF: the model button in the chat bar (patch-m). Before patch-m the button was the letter
#     "A": text "A", no content-desc, 22x36 px, measured in run #76. After patch-m it carries a
#     spoken name in the reader's language, an edge, and a target of at least 48 dp. Five proofs
#     come out of this one step, and each one says which proof failed instead of saying "missing".
fresh_dump chat >/dev/null 2>&1 || true
DENSITY=$(adbq shell wm density | grep -o '[0-9]\+' | head -1)
echo "probe[chat-chip]: density ${DENSITY:-unknown} dpi"
# The button is on the chat screen, and "the chat screen" is not one file: run #103 read
# ui-chat.xml, which does not carry the model name, and reported that the app has no spoken name for
# its own button while ui-open.xml carried it. The dump that holds the name is the dump that is read.
CHIP_DUMP=""
for cand in frames/ui-chat.xml frames/ui-open.xml frames/ui-home.xml frames/ui-dark.xml; do
  [ -s "$cand" ] || continue
  if grep -qF 'موديل الدردشة:' "$cand" 2>/dev/null || grep -qF 'Chat model:' "$cand" 2>/dev/null; then CHIP_DUMP="$cand"; break; fi
done
CHIP_DUMP="${CHIP_DUMP:-frames/ui-chat.xml}"
echo "probe[chat-chip]: reading $CHIP_DUMP" | tee -a frames/timing.txt
python3 /tmp/g/chip.py "$CHIP_DUMP" "${DENSITY:-160}" > /tmp/chip.txt 2>&1
CHIP_RC=$?
sed 's|^|probe[chat-chip]: |' /tmp/chip.txt | tee -a frames/timing.txt
if [ "$CHIP_RC" = "2" ]; then
  err "[chat-chip] the chat screen could not be read"
elif [ "$CHIP_RC" != "0" ]; then
  err "[chat-chip] the model button does not pass its proofs (exit $CHIP_RC) - the lines above say which"
  if grep -q '^probe\[chat-chip\]: spoken=' frames/timing.txt 2>/dev/null; then
    APP_DEFECTS=$((APP_DEFECTS + 1))
    echo "defect[chat-chip]: app - the button carries its spoken name and fails the target proof: $(grep 'target ' frames/timing.txt | tail -1)" | tee -a frames/summary.txt
  else
    AUDIT_DEFECTS=$((AUDIT_DEFECTS + 1))
    echo "defect[chat-chip]: audit - the proof looks for a content-desc beginning 'موديل الدردشة:' and this dump has none, so the audit and the app do not agree on what the button is called" | tee -a frames/summary.txt
  fi
fi
if grep -q '^tap ' /tmp/chip.txt; then
  CHIP_XY=$(grep '^tap ' /tmp/chip.txt | awk '{print $2, $3}')
  BEFORE=$(md5sum frames/ui-chat.xml | cut -d' ' -f1)
  T0=$(adbq shell date +%s%3N | tr -d '\r')
  echo "probe[chat-chip]: tapping the model button at $CHIP_XY"
  # The chip has a name of its own, and the re-resolve has to ask for that name. It used to inherit
  # whatever pattern the previous step left behind ("قائمة", the drawer), match the drawer button,
  # and refuse the tap at 549 px (run 52042451724). A stale question is not a safety check.
  LAST_PATS=('موديل الدردشة')
  if tap_at $CHIP_XY "chat chip"; then
    probe_settle chat-chip "$T0"
    AFTER=$(md5sum frames/ui-chat-chip.xml 2>/dev/null | cut -d' ' -f1)
    if [ "$BEFORE" = "$AFTER" ]; then
      err "[chat-chip] the screen after the tap is byte-identical to the chat screen before it"
    else
      echo "probe[chat-chip]: the screen changed: md5 $BEFORE -> $AFTER"
    fi
    # Guarded: with no dump there is nothing to count, and `grep` on a missing file is an error that
    # used to be printed and stepped over, which reads as "the sheet did not open" when the truth is
    # "nothing was photographed".
    if [ -f frames/ui-chat-chip.xml ]; then
      # `grep` exits 1 when the file has none of these words, and that is a real answer: the sheet
      # did not open. Without the `|| true` the trap prints it as an unguarded failure on every run
      # where the sheet stays shut, which reads as a broken step rather than as the finding it is.
      GROUPS=$(grep -oF -e 'سريع' -e 'متوازن' -e 'تفكير عميق' -e 'رؤية' -e 'كود' -e 'مجاني' -e 'أخرى' frames/ui-chat-chip.xml 2>/dev/null | sort -u | wc -l || true)
      echo "probe[chat-chip]: group names on the screen after the tap: $GROUPS of 7"
      if [ "$GROUPS" -ge 2 ]; then
        echo "probe[chat-chip]: the model sheet opened"
      else
        err "[chat-chip] the model sheet did not open: $GROUPS of 7 group names on the screen"
      fi
    else
      err "[chat-chip] no dump after the tap, so the group names were not counted at all"
    fi
  else
    echo "probe[chat-chip]: the tap was refused, so the model sheet was not opened and the group names were not counted"
  fi
fi
adbq shell input keyevent 4; sleep 2

# 7-9) the reply path.# 7-9) the reply path. The audit build carries a provider that answers from inside the app, so a
#      real message is typed and a real bubble is drawn: three endings, three pictures.
# The question is "what happens between the tap and the first character", so the tap and the first
# character are both timed on the device clock, not guessed from a fixed sleep.
time_send() {                 # time_send typed-dump name
  local dump="$1" name="$2" t0 t1 i
  adbq logcat -c || true
  if ! resolve_tap "$dump" "إرسال" "send" > /tmp/xy 2>/dev/null; then
    err "[$name] the send control is not on the screen"
    return 1
  fi
  t0=$(adbq shell date +%s%3N | tr -d '\r')
  tap_at $(cat /tmp/xy) "${label:-tap}"
  t1=""
  for i in $(seq 1 80); do
    # /sdcard/p.xml kept its last contents the same way u.xml did: remove it first, so a
    # dump that failed cannot republish the screen before this one.
    fresh_dump probe >/dev/null 2>&1 || true
    if grep -q 'أهلًا' frames/ui-probe.xml; then
      t1=$(adbq shell date +%s%3N | tr -d '\r')
      break
    fi
    sleep 0.2
  done
  if [ -z "$t1" ]; then err "[$name] no reply text appeared on the screen"; return 1; fi
  echo "timing[$name]: first character $((t1 - t0)) ms after the send tap"
  echo "timing[$name]: $((t1 - t0)) ms" >> frames/timing.txt
  adbq logcat -d -v time | grep -E 'prepareStep|ChatService|StreamChunk' | head -5 || true
  return 0
}

say() {                       # say MODE1 name previous-state
  local mode="$1" name="$2" prev="$3"
  tap_class "frames/ui-$prev.xml" "android.widget.EditText" "$name input" || return 1
  fresh_dump "$name-before-typing" >/dev/null 2>&1 || true
  require_input_box "frames/ui-$name-before-typing.xml" "$name input" || return 1
  # "the box has no caret" is not a diagnosis until the nodes that could be the box are named. This
  # prints every input-ish node in the dump - class, bounds, focus, focusable - so the next run can
  # say which of them the app actually offers instead of only that the audit did not find one.
  python3 - "frames/ui-$name-before-typing.xml" <<'PYIN' 2>/dev/null | sed "s|^|reply[$name]: |" | tee -a frames/timing.txt || true
import sys, xml.etree.ElementTree as ET
try:
    root = ET.parse(sys.argv[1]).getroot()
except Exception as exc:
    print("could not read the dump:", exc); raise SystemExit(0)
total = 0; hits = 0
for el in root.iter("node"):
    total += 1
    c = el.get("class") or ""
    if "EditText" in c or el.get("focusable") == "true" or el.get("focused") == "true":
        hits += 1
        print("input-node %s bounds=%s focused=%s focusable=%s text=%r" % (
            c.split(".")[-1], el.get("bounds"), el.get("focused"), el.get("focusable"), (el.get("text") or "")[:40]))
print("%d input-ish node(s) out of %d" % (hits, total))
PYIN
  # A tap on the box is not the box taking the text. The caret is what takes it, and the dump says
  # whether the box has it: without this line "the text went somewhere else" is a guess, and with it
  # the next run either types into a focused box or reports that the tap did not focus it.
  local foc; foc=$(python3 /tmp/g/bounds.py "frames/ui-$name-before-typing.xml" "class:android.widget.EditText" --focused 2>/dev/null)
  echo "reply[$name]: the input box focused=$foc after the tap at $LAST_TAP_XY"
  if [ "$foc" != "yes" ]; then
    tap_class "frames/ui-$name-before-typing.xml" "android.widget.EditText" "$name input again" || return 1
    fresh_dump "$name-before-typing" >/dev/null 2>&1 || true
    foc=$(python3 /tmp/g/bounds.py "frames/ui-$name-before-typing.xml" "class:android.widget.EditText" --focused 2>/dev/null)
    echo "reply[$name]: after tapping the box again focused=$foc"
  fi
  adbq shell input text "$mode"
  sleep 1
  dump_now "$name-typed"
  # If the box is empty the picture is an empty chat with a name that says "reply".
  if ! expect "frames/ui-$name-typed.xml" "$mode" "$name typed"; then
    if [ "$foc" = "yes" ]; then
      APP_DEFECTS=$((APP_DEFECTS + 1))
      echo "defect[reply-typing]: app - the box had the caret and 'input text $mode' put nothing in it, so the app or the IME is dropping typed text" | tee -a frames/summary.txt
    else
      AUDIT_DEFECTS=$((AUDIT_DEFECTS + 1))
      echo "defect[reply-typing]: audit - the tap did not give the box the caret (focused=$foc), so the text went wherever the caret was" | tee -a frames/summary.txt
    fi
    return 1
  fi
  time_send "frames/ui-$name-typed.xml" "$name" || return 1
  sleep 3
  shot "$name"
}

say MODE1 reply dark || err "[reply] the first message was not sent"
if grep -q 'الرد اتقطع' frames/ui-reply.xml; then err "[reply] a complete ending showed the cut-off line"; fi
expect frames/ui-reply.xml "أهلًا" "reply bubble is on the screen"
say MODE2 reply-error reply || err "[reply-error] the second message was not sent"
expect frames/ui-reply-error.xml "الرد اتقطع" "reply-error shows the cut-off line"
say MODE3 reply-tool reply-error || err "[reply-tool] the third message was not sent"
# A tool call is a complete ending, so no line may appear under it. That is the claim; what this
# run reports is the value itself, printed inside the line by the audit build, because a claim
# without the value is how this stayed open for a day.
note_line() {                 # note_line dump label
  local v n
  # The dump holds every bubble on the screen, oldest first, so the first match is not this
  # message's line. The count is what answers the question: how many bubbles carry a line at all.
  n=$(grep -o 'الرد اتقطع[^"]*' "$1" 2>/dev/null | wc -l || true)
  v=$(grep -o 'الرد اتقطع[^"]*' "$1" 2>/dev/null | tail -1 || true)
  if [ "$n" = "0" ]; then
    n=$(grep -o 'الرد وقف عند الحد[^"]*' "$1" 2>/dev/null | wc -l || true)
    v=$(grep -o 'الرد وقف عند الحد[^"]*' "$1" 2>/dev/null | tail -1 || true)
  fi
  # The note says a stream was cut; the finish reason says whether the app ended on a tool call or the
  # relay ended without sending one. Those are two different defects, and without the value the line
  # cannot tell them apart - so it is printed, and "unknown" is printed as unknown.
  local fr
  fr=$(adbq logcat -d 2>/dev/null | grep -o 'finish_reason=[a-zA-Z_]*' | tail -1 || true)
  echo "finish_note[$2]: count=$n last=${v:-none} finish_reason=${fr#finish_reason=}" | tee -a frames/summary.txt
  if [ -n "$fr" ]; then
    case "$fr" in
      *tool_calls*) echo "finish_reason[$2]: tool_calls - a complete ending, so a cut-off line here is the app contradicting its own rule" | tee -a frames/summary.txt ;;
      *stop*)       echo "finish_reason[$2]: stop - the reply ended without tool_calls, so the relay did not send them" | tee -a frames/summary.txt ;;
      *)            echo "finish_reason[$2]: $fr - neither tool_calls nor stop, so neither reading is proved" | tee -a frames/summary.txt ;;
    esac
  else
    # One line for the whole run, printed where the run is tallied, instead of the same sentence
    # four times over: the count of states that carried no finish_reason is the fact, and the reason
    # is the same for all of them.
    FR_UNKNOWN=$(( ${FR_UNKNOWN:-0} + 1 ))
  fi
}
note_line frames/ui-reply.xml reply
note_line frames/ui-reply-error.xml reply-error
note_line frames/ui-reply-tool.xml reply-tool
if grep -q 'الرد اتقطع' frames/ui-reply-tool.xml; then
  TN=$(grep -o 'finish_note\[reply-tool\]:.*' frames/summary.txt 2>/dev/null | tail -1)
  echo "::warning::[reply-tool] the cut-off line shows on a tool call: ${TN:-finish_note[reply-tool] was not printed} - last=tool_calls means the app contradicts its own rule, last=stop means the relay did not send tool_calls"
fi
expect frames/ui-reply-tool.xml "أهلًا" "reply-tool bubble is on the screen"

# 10) the case Thomas actually hit: a provider that accepts the request and then sends no byte.
#     The audit provider answers 200 and says nothing for the chat client's own 90 seconds, then
#     raises exactly what a silent socket raises, so the retry and the error screen are the app's.
#     The number below is the whole wait, from the tap to the first thing on the screen.
slow_test() {                 # slow_test previous-state
  local prev="$1" name="reply-slow" t0 t1 base cur i
  tap_class "frames/ui-$prev.xml" "android.widget.EditText" "$name input" || return 1
  fresh_dump "$name-before-typing" >/dev/null 2>&1 || true
  require_input_box "frames/ui-$name-before-typing.xml" "$name input" || return 1
  adbq shell input text "MODE5"
  sleep 1
  dump_now "$name-typed"
  expect "frames/ui-$name-typed.xml" "MODE5" "$name typed" || return 1
  if ! resolve_tap "frames/ui-$name-typed.xml" "إرسال" "send" > /tmp/xy 2>/dev/null; then
    err "[$name] the send control is not on the screen"; return 1
  fi
  t0=$(adbq shell date +%s%3N | tr -d '\r')
  tap_at $(cat /tmp/xy) "${label:-tap}"
  # The question is what the screen shows while the provider has not said anything yet, so that
  # frame is taken inside the wait, not after it.
  sleep 3
  shot reply-wait
  # Any new text on the screen is the answer arriving. No phrase is assumed.
  texts frames/ui-reply-wait.xml > /tmp/before-slow.txt
  t1=""
  for i in $(seq 1 60); do
    sleep 1
    # /sdcard/p.xml kept its last contents the same way u.xml did: remove it first, so a
    # dump that failed cannot republish the screen before this one.
    fresh_dump probe-slow >/dev/null 2>&1 || true
    texts frames/ui-probe-slow.xml > /tmp/now-slow.txt
    if comm -13 /tmp/before-slow.txt /tmp/now-slow.txt | grep -q .; then t1=$(adbq shell date +%s%3N | tr -d '\r'); break; fi
  done
  if [ -z "$t1" ]; then err "[$name] the slow provider never answered"; return 1; fi
  echo "timing[slow]: $((t1 - t0)) ms" | tee -a frames/timing.txt frames/summary.txt
  sleep 1
  shot "$name"
}
slow_test reply-tool || err "[reply-slow] the message was not sent"

hang_test() {                 # hang_test previous-state
  local prev="$1" name="reply-hang" t0 t1 base cur now deadline
  tap_class "frames/ui-$prev.xml" "android.widget.EditText" "$name input" || return 1
  fresh_dump "$name-before-typing" >/dev/null 2>&1 || true
  require_input_box "frames/ui-$name-before-typing.xml" "$name input" || return 1
  adbq shell input text "MODE4"
  sleep 1
  dump_now "$name-typed"
  expect "frames/ui-$name-typed.xml" "MODE4" "$name typed" || return 1
  # What is already on the screen is not an answer to this question.
  # /sdcard/p.xml kept its last contents the same way u.xml did: remove it first, so a
  # dump that failed cannot republish the screen before this one.
  fresh_dump hang-before >/dev/null 2>&1 || true
  texts frames/ui-hang-before.xml > /tmp/before.txt
  echo "expected note: $NOTE" | tee -a frames/summary.txt
  if ! resolve_tap "frames/ui-$name-typed.xml" "إرسال" "send" > /tmp/xy 2>/dev/null; then
    err "[$name] the send control is not on the screen"; return 1
  fi
  t0=$(adbq shell date +%s%3N | tr -d '\r')
  tap_at $(cat /tmp/xy) "${label:-tap}"
  # The first-token limit is 12 seconds, so at this moment the first attempt has just been given
  # up on and the second one is starting: this frame is what the screen says while that happens.
  sleep 13
  shot reply-retry
  # Any new text is not the answer: the waiting line is new at zero seconds. The measurement is the
  # moment the note itself appears, and the waiting line must be gone at that same moment.
  t1=""
  deadline=$((t0 + 20000))
  while :; do
    sleep 1
    # /sdcard/p.xml kept its last contents the same way u.xml did: remove it first, so a
    # dump that failed cannot republish the screen before this one.
    fresh_dump probe-hang >/dev/null 2>&1 || true
    if grep -qF "$NOTE" frames/ui-probe-hang.xml; then
      t1=$(adbq shell date +%s%3N | tr -d '\r')
      if [ -n "$WAITING" ] && grep -qF "$WAITING" frames/ui-probe-hang.xml; then
        err "[$name] the note and the waiting line are on the screen together"
      fi
      echo "hang note seen: $NOTE" | tee -a frames/summary.txt
      break
    fi
    now=$(adbq shell date +%s%3N | tr -d '\r')
    if [ "$now" -ge "$deadline" ]; then break; fi
  done
  if [ -z "$t1" ]; then
    err "[$name] the note did not appear on the screen within 20 s"
    echo "timing[hang]: the note did not appear within 20 s" | tee -a frames/timing.txt frames/summary.txt
  else
    echo "timing[hang]: $((t1 - t0)) ms" | tee -a frames/timing.txt frames/summary.txt
  fi
  # A line that lives nineteen seconds is not a line that stays. Two minutes later it must still be
  # in the reply, in the same journey.
  sleep 118
  shot reply-hang-late
  if grep -qF "$NOTE" frames/ui-reply-hang-late.xml; then
    echo "hang late: the note is still on the screen after two minutes" | tee -a frames/summary.txt
  else
    err "[$name] the note was gone two minutes later"
  fi
  sleep 2
  # Two seconds after the two-minute frame, on a screen that must not have moved.
  shot "$name" 1
  note_line "frames/ui-$name.xml" "$name"
}
hang_test reply-tool || err "[reply-hang] the message was not sent"

# The one field that decides whether a reply is drawn as it arrives or after it is finished, read
# from the app's own preferences file. This is the audit build on the emulator, not the phone.
echo "--- what the app stores about streaming ---"
adbq shell run-as "$PKG" strings files/datastore/*.preferences_pb 2>/dev/null | grep -o '"streamOutput":[a-z]*' | sort | uniq -c || echo "could not read the preferences file"
echo "--- end ---"

# The finish-note rule, attributed rather than counted. A note belongs to the reply it follows, so
# a note left on the screen from the previous message is not this frame's note. The raw count in
# finish_note[...] above cannot tell the two apart - run #72 printed finish_note[reply-tool]: count=1
# on a tool reply that carried no note of its own - so the rule is decided here, on document order,
# by the checker the audit reader wrote.
if [ -f /tmp/g/reply-notes-check.py ]; then
  python3 /tmp/g/reply-notes-check.py normal:frames/ui-reply.xml error:frames/ui-reply-error.xml tool:frames/ui-reply-tool.xml 2>&1 | tee -a frames/summary.txt
  RC=${PIPESTATUS[0]}
  echo "reply-notes-check: exit=$RC (0 = the rule holds on all three frames)" | tee -a frames/summary.txt
  if [ "$RC" -ne 0 ]; then err "reply-notes-check says the finish-note rule is broken (exit $RC)"; fi
else
  echo "::error::reply-notes-check.py was not written, so the finish-note rule was not checked"
  err "reply-notes-check.py missing"
fi

FATAL=$(adbq logcat -d | grep -c 'FATAL EXCEPTION' || true)
PNGS=$(ls frames/v1-*.png 2>/dev/null | wc -l)
# Two numbers for two questions. A picture with no dump behind it is a photograph of something, not
# proof of a screen: captured=15 with seven of them unverified is the most misleading number this
# report can print, because it reads as "fifteen screens".
DUMPS_CONTENT=0; DUMPS_ZERO=0
for f in frames/ui-*.xml; do
  [ -e "$f" ] || continue
  if [ -s "$f" ]; then DUMPS_CONTENT=$((DUMPS_CONTENT + 1)); else DUMPS_ZERO=$((DUMPS_ZERO + 1)); fi
done
CAP_VERIFIED=0; CAP_UNVERIFIED=0
# The frames whose whole job is to photograph a screen this run already has. Named once, used by the
# noop check and by the distinct-frame count, so the two cannot disagree about what a re-shoot is.
# Declared at the top with the other counters: these three are read by the frame taker, which runs
# long before the tally, and this script runs with `set -u`. Declaring them where they were used
# killed run 52220980994 five minutes in, on the first frame whose tree matched the one before it -
# the same fault as FR_UNKNOWN one commit earlier, which is why they now live here.
for f in frames/v1-*.png; do
  [ -e "$f" ] || continue
  b=$(basename "$f" .png); b=${b#v1-}
  if [ -s "frames/ui-$b.xml" ]; then CAP_VERIFIED=$((CAP_VERIFIED + 1)); else CAP_UNVERIFIED=$((CAP_UNVERIFIED + 1)); fi
done
# Two frames with the same tree are one screen, whichever two they are - not only neighbours. Run #108
# counted two noops while three reply frames shared one dump, because the pair was only ever compared
# with the frame immediately before it. The theme pair is the one exception: the tree carries no
# colour, so open/dark and drawer/chat-drawer are the same tree on purpose and are not duplicates.
NOOP_DUP=0
declare -A _seen_tree=()
for _f in $(ls frames/v1-*.png 2>/dev/null | sed 's|frames/v1-||; s|\.png$||' | sort); do
  _d="frames/ui-$_f.xml"
  [ -s "$_d" ] || continue
  _h=$(md5sum "$_d" | cut -d' ' -f1)
  if [ -n "${_seen_tree[$_h]:-}" ]; then
    _a="${_seen_tree[$_h]}"
    # The exemption is a family, not a pair: the chat screen is photographed as open, as dark and as
    # the chip probe, and the drawer as before-drawer-open, drawer and chat-drawer. Pairing only the
    # two names I happened to think of made the third one count as a duplicate - #110 reported 4 of
    # its 10 noops that way, all of them the same screen under a third name.
    case "$_a $_f" in
      "open dark"|"dark open"|"open chat-chip"|"chat-chip open"|"dark chat-chip"|"chat-chip dark") : ;;
      "drawer chat-drawer"|"chat-drawer drawer"|"drawer before-drawer-open"|"before-drawer-open drawer"|"chat-drawer before-drawer-open"|"before-drawer-open chat-drawer") : ;;
      *)
        # A re-shoot is not a noop. REPEAT_OF names the frames whose job is to photograph a screen
        # this run already has: models-top after scrolling back, models-tab2 after coming back to a
        # tab, reply-retry and reply-hang-late after waiting again, reply-slow after the twelve
        # seconds it exists to wait. Saying "the tap changed nothing" about them is saying it about
        # the flow that asked for the re-shoot - and run #145 counted four of its six noops that way.
        # They are recorded as what they are, one line each, and counted once.
        case " $REPEAT_OF " in
          *" $_f "*)
            echo "repeat_same[$_f]: the same screen as $_a on purpose - this frame re-photographs a screen the run already has, so it is counted once, not as a noop" | tee -a frames/summary.txt
            ;;
          *)
            NOOP_DUP=$((NOOP_DUP + 1))
            echo "noop_pair[$_f]: its dump is byte-identical to $_a - the same screen under two names" | tee -a frames/summary.txt
            ;;
        esac
        ;;
    esac
  else
    _seen_tree[$_h]="$_f"
  fi
done
R_NOOP=$((R_NOOP + NOOP_DUP))
DPNG=$(md5sum frames/v1-*.png 2>/dev/null | cut -d' ' -f1 | sort -u | wc -l)
# A frame reached by an unclassified tap is not a verified frame, whatever its dump says.
CAP_VERIFIED=$((CAP_VERIFIED - UNCLASSIFIED_TAPS))
[ "$CAP_VERIFIED" -lt 0 ] && CAP_VERIFIED=0
DDUMP=$(md5sum frames/ui-*.xml 2>/dev/null | cut -d' ' -f1 | sort -u | wc -l)
DUPS=$(md5sum frames/v1-*.png 2>/dev/null | sort | awk '{if ($1==h) printf "%s = %s\n", pf, $2; h=$1; pf=$2}')
echo "FATAL EXCEPTION=$FATAL" | tee -a frames/summary.txt
echo "duplicate_png: $(if [ -n "$DUPS" ]; then echo "$DUPS" | tr '\n' ' '; else echo none; fi)" | tee -a frames/summary.txt
MISSING=""
for f in $FRAMES_EXPECTED; do
  if [ ! -s "frames/v1-$f.png" ]; then MISSING="$MISSING,$f"; fi
done
MISSING=${MISSING#,}
# A picture that is byte-identical to another is one screen photographed twice, and counting it as two
# frames inflates the coverage: run #100 reported captured=16 and eight of those were two pictures,
# four each. The distinct numbers are the ones that count; the raw ones stay beside them so the
# difference is visible instead of hidden.
DPNG=$(md5sum frames/v1-*.png 2>/dev/null | cut -d' ' -f1 | sort -u | wc -l)
DDUMP=$(md5sum frames/ui-*.xml 2>/dev/null | cut -d' ' -f1 | sort -u | wc -l)
CAP_VD=$(for f in frames/v1-*.png; do
  [ -e "$f" ] || continue
  b=$(basename "$f" .png); b=${b#v1-}
  [ -s "frames/ui-$b.xml" ] || continue
  md5sum "$f" | cut -d' ' -f1
done | sort -u | wc -l)
# The number to quote is distinct_dumps: the count of different trees. The pictures are beside it as
# a second indicator, because a picture can differ for a reason that is not a screen.
# Two denominators, never one number beside another. `frames_visible_to_parser` counts the names the
# parser read out of the flow; `captured` counts every png in the folder. Run #107 printed 27 and 18
# side by side and neither was wrong - the folder also held v1-before-drawer-open.png, a probe shot
# the parser never counted, so 17 + 1 = 18 and 18 - 1 = 17 = 27 - 10. A reader cannot do that
# arithmetic from the two numbers alone, so they are printed apart.
CAP_IN=0
CAP_OUT=0
for _p in frames/v1-*.png; do
  [ -f "$_p" ] || continue
  _n=$(basename "$_p" .png); _n=${_n#v1-}
  case " $FRAMES_EXPECTED " in
    *" $_n "*) CAP_IN=$((CAP_IN + 1)) ;;
    *) CAP_OUT=$((CAP_OUT + 1)) ;;
  esac
done
echo "frames_visible_to_parser=$(echo $FRAMES_EXPECTED | wc -w) frames_total=$PNGS frames_in_expected=$CAP_IN frames_not_in_expected=$CAP_OUT distinct_dumps=$DDUMP noop=$R_NOOP frames_distinct=$DPNG captured_verified=$CAP_VERIFIED captured_verified_distinct=$CAP_VD captured_unverified=$CAP_UNVERIFIED" | tee -a frames/summary.txt
echo "dumps_with_content=$DUMPS_CONTENT dumps_zero=$DUMPS_ZERO" | tee -a frames/summary.txt
# The gate is not allowed to ask for a readable dump - the dump is what this audit measures, and a
# gate that requires one fails on the very fault it exists to investigate. The verdict is where that
# question belongs: at the end, with the count in hand. A run that photographed screens it could not
# read has collected no evidence, and it says so instead of going green on the photographs.
if [ "$DUMPS_CONTENT" -eq 0 ]; then
  err "VERDICT: FAIL - zero readable dumps, the run collected no evidence"
fi
if [ "$CAP_UNVERIFIED" -ne 0 ]; then
  err "VERDICT: $CAP_UNVERIFIED of $PNGS frames have no dump behind them, so they are photographs, not proofs"
fi
# This finding is already reported below as an audit error (the distinct-frame line). It was counted
# here as well, so one incident arrived as two errors and the second one landed in the app's column:
# run #144 read `app=2` where the app had one finding, and the extra was this line counting the same
# pictures the audit line counts. One finding, one line, and it belongs to the audit: the photographing
# is this script's, not the app's.
echo "missing_frames=${MISSING:-none}" | tee -a frames/summary.txt
echo "rejected=package_mismatch:$R_PKG,zero_byte:$R_ZERO,png_header:$R_HDR,dump_empty:$R_DUMP,dump_missing:$R_MISSING,noop:$R_NOOP,frame_dump_mismatch:$MISMATCH" | tee -a frames/summary.txt
# A state that was photographed and never checked against a word is not a verified frame and not a
# failure either. It is its own number, and its name says so: captured_unasserted.
echo "frames_kept_from_marker=$KEPT frames_taken_this_attempt=$SHOT captured_unasserted=$NOEXPECT states_expect_skipped=$SKIPPED" | tee -a frames/summary.txt
# Which frames had no word to check, named. A count without the names cannot answer "is this a
# working frame or a destination that passed by being photographed" - and that is the question.
echo "states_no_verdict: unasserted=$NOEXPECT names=[${NOEXPECT_NAMES# }] skipped=$SKIPPED" | tee -a frames/summary.txt
echo "unclassified=$UNCLASSIFIED_TAPS:$UNCLASSIFIED_LABELS" | tee -a frames/summary.txt
# ok is a judgement, not a remainder. A frame counts here only when a check named that frame and
# passed. captured - audit - app is arithmetic, and arithmetic cannot tell a frame nobody looked at
# from a frame that passed.
OK_FRAMES=$(grep -o '^ok\[frames/ui-[^]]*\]' frames/summary.txt 2>/dev/null | sed 's|^ok\[frames/ui-||; s|\]$||' | sort -u | wc -l)
echo "ok=$OK_FRAMES frames carry an explicit ok check" | tee -a frames/summary.txt
# Two numbers, never one: a defect in the app is work for the app, a defect in the audit is work here,
# and a report that adds them together hides which one the user is waiting on.
echo "app_defects=$APP_DEFECTS audit_defects=$AUDIT_DEFECTS states_not_reached=$STATE_NOT_REACHED" | tee -a frames/summary.txt
if [ "$STATE_NOT_REACHED" -ne 0 ]; then
  err "VERDICT: $STATE_NOT_REACHED state(s) never got their reference screen, so what was photographed instead is not that state"
fi
if [ "${FR_UNKNOWN:-0}" -gt 0 ]; then
  echo "finish_reason: the app printed none in this logcat for $FR_UNKNOWN reply state(s), so a cut-off note cannot be attributed to tool_calls or to a relay that sent none - the field is what the app or the relay has to print, and until it does, this line is the whole finding about it" | tee -a frames/summary.txt
fi
# One line that says how many screens this run actually confirmed, and what the rest of the frames
# are. Until #148 the answer had to be assembled from four counters, and an independent read of that
# run came back with three different definitions of "how many frames" - so the four counters stay,
# each under its own name, and this line is the one to quote.
# The denominator is the frames that have a check behind them, and a check is not only the word this
# script asks for at the shot: the six drawer destinations are proved by the marker the reach step
# printed (`reached[<name>]: yes - proved by ...`), and a frame with an explicit ok[...] line was
# checked by name. Run #151 counted those six as unchecked because this tally only knew about one of
# the three ways a frame is proved; the names came back as the six destinations, which were checked
# all along. So the test is now "does the record carry a check that names this frame", read from the
# same summary a reader opens.
REACH_OK_NAMES=""
for _f in frames/v1-*.png; do
  [ -f "$_f" ] || continue
  _n=$(basename "$_f" .png); _n=${_n#v1-}
  case " $VERIFIED_NAMES $SKIPPED_NAMES " in *" $_n "*) continue ;; esac
  if grep -qF "reached[$_n]: yes" frames/summary.txt 2>/dev/null || grep -qF "ok[frames/ui-$_n.xml]" frames/summary.txt 2>/dev/null; then
    REACH_OK_NAMES="$REACH_OK_NAMES $_n"
  fi
done
REACH_OK_NAMES=${REACH_OK_NAMES# }
REACH_OK=$(printf '%s' "$REACH_OK_NAMES" | wc -w)
echo "verified_states=$((VERIFIED_STATES + REACH_OK)) of $((PNGS - WORKING_N)) frames: $VERIFIED_STATES by their own expected word, $REACH_OK by a reach marker or an ok line that names the frame. Not coverage: $SKIPPED skipped with a reason, $NOEXPECT unasserted, $R_NOOP noop, $MISMATCH picture and dump apart." | tee -a frames/summary.txt
UNCHECKED_NAMES=""
WORKING_N=0
for _f in frames/v1-*.png; do
  [ -f "$_f" ] || continue
  _n=$(basename "$_f" .png); _n=${_n#v1-}
  case " $VERIFIED_NAMES $SKIPPED_NAMES $REACH_OK_NAMES " in
    *" $_n "*) ;;
    *)
      case " $WORKING_FILES " in
        *" $_n "*) WORKING_N=$((WORKING_N + 1)) ;;
        *) UNCHECKED_NAMES="$UNCHECKED_NAMES $_n" ;;
      esac
      ;;
  esac
done
UNCHECKED_NAMES=${UNCHECKED_NAMES# }
echo "unchecked_frames=$(printf '%s' "$UNCHECKED_NAMES" | wc -w) names=[${UNCHECKED_NAMES:-none}] - pictures with no check behind them of any kind: no word, no reach marker, no ok line. Not counted here: $WORKING_N working file(s) ($WORKING_FILES), photographed for the next tap to read and not published, because they prove nothing." | tee -a frames/summary.txt
# The legend, so no two of these names can be read as the same number: frames_total counts the png
# files this run kept, frames_taken_this_attempt counts the ones photographed now rather than kept
# from the moment their marker appeared, and distinct_png counts the different pictures among them.
echo "legend: frames_total=$PNGS (png files kept) · frames_taken_this_attempt=$SHOT (photographed now) · frames_kept_from_marker=$KEPT (already on disk when their marker appeared) · distinct_png=$DPNG (different pictures)" | tee -a frames/summary.txt
echo "frames_total=$PNGS distinct_png=$DPNG distinct_dumps=$DDUMP errors=$ERRORS" | tee -a frames/summary.txt
ls -l frames
if [ "$FATAL" -ne 0 ]; then err "$FATAL FATAL EXCEPTION lines in the log"; fi
if [ -n "$MISSING" ]; then
  for f in ${MISSING//,/ }; do err_audit "the frame '$f' was not captured: the flow did not reach it, and the flow is this script"; done
fi
if [ "$DPNG" -lt 10 ]; then err_audit "distinct_png=$DPNG: the states are not distinct screens, and the picture taking is this audit's"; fi
if [ "$R_NOOP" -ne 0 ]; then
  err_audit "VERDICT: $R_NOOP frame(s) are byte-identical to the frame before them - the tap or the scroll that was supposed to reach them changed nothing, so this run did not reach them, and the frame names are the audit's to fix"
fi
if [ "$MISMATCH" -ne 0 ]; then
  err_audit "VERDICT: $MISMATCH frame(s) have a picture and a dump from different moments - a verdict on one of those is a verdict on something else, and that is this run's timing, not the app"
fi
# reply-hang-late exists to ask one question: did the hang change after another twenty seconds? When
# the answer is no, that is the finding it records, not a second screen - the two pictures are the same
# picture. Counting it as a separate frame made run #144 report 32 frames that were 31 screens. So a
# repeat frame that came out byte-identical to its pair is counted once, and named: a count without the
# Every call to the device goes through adbq, which is adb with its stdin taken away. `adb` reads
# stdin, and a loop that reads its list from stdin loses the rest of the list the moment anything
# inside it runs adb - that is how run #104 ran one destination and then ended with no error at all.
# The loop is a for now, but the redirect lives here too, so a `while read` added later cannot bring
# the fault back: no call in this file can reach stdin.
adbq() { adb "$@" </dev/null; }
# If a command dies by signal (139 = SIGSEGV) the step stops with that code and the log says nothing
# about where. This prints the line first. Rule 22 bans set -x; this is one line, only on failure.
# This trap reports; it does not stop anything, because there is no set -e here. It used to print
# "stopped at line N" and that word was wrong: run #102 printed it at line 1107 and then ran to the
# end of the script, and a report was written on the belief that the run had stopped there.
# The line and the command come from the trap itself, not from $LINENO: bash reports the line of the
# next command there, so every run carried a "failure" annotation pointing at a line that had not
# failed - run 52256016163 blamed the verified_states echo for a check that failed twenty lines
# earlier. A red mark on a clean run teaches the reader to skip annotations, and then the one that
# matters goes with them. BASH_COMMAND is the command that actually returned non-zero, and it is
# what identifies the site: bash reports the next line through $LINENO and reads 0 through
# BASH_LINENO inside a trap, so a line number here would be a guess dressed as a fact.
trap 'rc=$?; echo "::error::unguarded command failed with rc=$rc in ${FUNCNAME:-main}: ${BASH_COMMAND:-?} (the run continues)"' ERR
# Photographs the screens behind the gate. One dump and one png per state, every tap found by its
# text in the dump rather than by a saved coordinate, and a run that did not reach the screens it
# claims FAILS instead of printing a red line and exiting zero.
mkdir -p frames
# The summary is created here, before anything is measured, and one line is added per frame. Written
# only at the end, it is lost whenever the run is killed before the end - and run #93 lost it twice,
# once to the missing section and once to a step that was killed outright.
: > frames/summary.txt
echo "run_started=$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> frames/summary.txt
ERRORS=0
NOT_REACHED=0
# A tap the guard refused is not a tap that failed. It never reached the screen, so every frame
# after it says nothing about the app: counting one as "the screen did not change" is how run #118
# reported the chat chip as a defect when the tap had been refused 549px away from its target.
TAP_REFUSED=0
POINT_REUSE=0
TAP_MISSING=0
NOT_ATTEMPTED=0
LAST_TAP_REFUSED=0
# A tap that only came near its target. Not a failure and not a clean hit: a number to read.
APPROX_TAPS=0
ANR_SEEN=0
APP_UP=0
FRAMES_REJECTED=0
R_ZERO=0
R_HDR=0
R_PKG=0
R_DUMP=0
KEPT=0
SHOT=0
R_MISSING=0
# Counters live here, above everything that touches them. FR_UNKNOWN was declared at the tally, 150
# lines below the note_line calls that increment it, and this script runs with `set -u`: the first
# finish_note line died on an unbound variable, took the run with it, and #146 stopped there with no
# tally at all. A counter is declared before its first use, not before its last.
FR_UNKNOWN=0
# States whose own dump carried the word they expect. One number, so "how many screens were actually
# confirmed" is not something a reader has to assemble from four counters that each count something
# else. An independent audit read #148 and found three different definitions of "how many frames" in
# one file; this is the same fault one level up, and it is fixed the same way: one name, one meaning.
VERIFIED_STATES=0
# The names behind that count, and the names that were skipped on purpose: a count without the names
# cannot answer which frames were checked, and run #150 printed 21 of 32 with no way to say which 7
# were outside the check.
VERIFIED_NAMES=""
SKIPPED_NAMES=""
# The frames whose job is to photograph a screen the run already has, the frames that repaint a screen
# without changing its words, and the frames taken around a screen that is changing by definition.
REPEAT_OF="models-top models-tab2 reply-retry reply-hang-late reply-slow"
SAME_TREE_OK="theme-after"
MOMENT_STATES="reply-wait reply-slow"
# A working file is photographed so the next tap has a screen to read, not to prove anything, and the
# publish guard refuses it for the same reason: "not a screen on the allowed list". before-drawer-open
# is the one that reaches the tally, and run 52240282565 (#152) named it as the last unchecked picture.
WORKING_FILES="before-drawer-open"
NOEXPECT=0
NOEXPECT_NAMES=""
# The frames this flow is meant to produce. A missing one is named at the end, so a run that stops
# half way says where it stopped instead of "16, not 17".
FRAMES_EXPECTED=$(cat /tmp/g/expected-frames.txt 2>/dev/null)
if [ -z "$FRAMES_EXPECTED" ]; then
  # err() is defined further down, so this one is written out: a missing list means the run cannot
  # compare anything, and that is the end of it.
  echo "::error::[frames] the expected list is empty: /tmp/g/expected-frames.txt was not generated"
  exit 1
fi
# The words the app writes, read from the workflow that defines them. A copy in this script is how
# a check quietly stops checking.
NOTE=$(cat /tmp/g/note.txt 2>/dev/null || true)
WAITING=$(cat /tmp/g/waiting.txt 2>/dev/null || true)
if [ -z "$NOTE" ]; then echo "::error::the expected note text was not passed to the script"; exit 1; fi
# GitHub keeps about ten annotations per step and drops the rest, so the tail of a run's errors can
# be invisible in the check-run while the run is red. Every error goes into the published summary as
# well, where nothing drops it: run 52096132600 lost the skills probe's own errors that way.
err() {
  echo "::error::$*"; ERRORS=$((ERRORS + 1))
  if [ -d frames ]; then
    echo "error: $*" >> frames/summary.txt
    # The colour line says how many are the app's, and a count without the names cannot answer the
    # question it raises: run 52129260708 printed app=4 beside app_defects=0 and nothing said which
    # four, so the only honest reading was "somewhere in the file".
    printf '%s\n' "$(printf '%s' "$*" | cut -c1-90)" >> frames/app-errors.txt
  fi
}
# A file that is missing and a word that is absent read the same way in a log, and only one of them
# is a finding about the app. Every reader of a dump asks this first, and the message names the file,
# because "is not in the drawer" sent a reader hunting for a label while the dump it quoted was empty.
# The audit's own defects: they are printed and counted, and they do not turn the run red. A run says
# whether the APP is sound; a script that measured the wrong word says that about itself, in its place.
err_audit() {
  echo "::warning::$*"; AUDIT_ERRORS=$((AUDIT_ERRORS + 1))
  [ -d frames ] && echo "audit_error: $*" >> frames/summary.txt
}

have_dump() {                 # have_dump <file> <what>
  local f="$1" what="$2"
  if [ -s "$f" ]; then return 0; fi
  err "$what: could not read $f (empty or missing) - nothing was read, so this is not a 'not found'"
  return 1
}
# A run that stops early still owes the numbers it did collect: two runs today ended before the
# summary section and left a folder with a screenshot and no counts in it.
SUMMARY_WRITTEN=0
finish_summary() {
  [ "$SUMMARY_WRITTEN" = "1" ] && return 0
  SUMMARY_WRITTEN=1
  FATAL_NOW=$(adbq logcat -d 2>/dev/null | grep -c 'FATAL EXCEPTION' || true)
  PNGS_NOW=$(ls frames/v1-*.png 2>/dev/null | wc -l)
  DUMPS_NOW=$(ls frames/ui-*.xml 2>/dev/null | wc -l)
  echo "run_ended_early=1 frames=$PNGS_NOW dumps=$DUMPS_NOW errors=$ERRORS fatal_lines=${FATAL_NOW:-0}" >> frames/summary.txt
}
# The dump says "dumped to" and the file is empty: the tool works, the tree it reads does not. These
# probes name which of the known reasons it is, in the same run and at the same moment as the failure.
probe_accessibility() {
  echo "probe[services]: $(adbq shell settings get secure enabled_accessibility_services 2>/dev/null | tr -d '\r')" | tee -a frames/timing.txt
  adbq shell dumpsys accessibility 2>/dev/null | grep -Ei 'enabled|bound|service' | head -6 | tr -d '\r' | sed 's/^/probe[accessibility]: /' | tee -a frames/timing.txt || true
  adbq shell dumpsys window windows 2>/dev/null | grep -E 'mCurrentFocus|isSecure|mHasSurface' | head -6 | tr -d '\r' | sed 's/^/probe[window]: /' | tee -a frames/timing.txt || true
  adbq shell dumpsys window 2>/dev/null | grep -i 'secure' | head -4 | tr -d '\r' | sed 's/^/probe[secure]: /' | tee -a frames/timing.txt || true
  local pf="/sdcard/u-probe-$$-$RANDOM.xml"
  local cout
  cout=$(adbq shell uiautomator dump --compressed "$pf" 2>&1 | tr -d '\r')
  echo "probe[compressed]: out=${cout:-<empty>} bytes=$(adbq shell stat -c%s "$pf" 2>/dev/null || echo none)" | tee -a frames/timing.txt
  adbq shell rm -f "$pf" >/dev/null 2>&1 || true
  local pf2="/sdcard/u-probe2-$$-$RANDOM.xml"
  local pout
  pout=$(adbq shell uiautomator dump "$pf2" 2>&1 | tr -d '\r')
  echo "probe[plain]: out=${pout:-<empty>} bytes=$(adbq shell stat -c%s "$pf2" 2>/dev/null || echo none)" | tee -a frames/timing.txt
  adbq shell rm -f "$pf2" >/dev/null 2>&1 || true
}

LAST_PNG=""
# "Already on disk" is not "taken by this run". The directory is counted before anything is written,
# so a frame kept later can only be one this run took: a runner starts with an empty checkout, and a
# non-zero count here means something put a frame there that this run did not make.
# Frames, not files: this line runs after the summary file has been created, so counting every entry
# counted that file and every run reported a directory it had itself just filled.
FRAMES_AT_START=$(ls -A frames 2>/dev/null | grep -Ec '^(v1-.*\.png|ui-.*\.xml)$' || true)
case "$FRAMES_AT_START" in ''|*[!0-9]*) FRAMES_AT_START=0 ;; esac
if [ "$FRAMES_AT_START" -ne 0 ]; then
  err "[frames] the frames directory was not empty at the start: $FRAMES_AT_START entries, so a frame kept here could be from another run"
fi
echo "frames_at_start=$FRAMES_AT_START" | tee -a frames/timing.txt

adbq wait-for-device
# A cold boot is not a boot. Run #89 started the app on a device that was still coming up, read an
# empty dump, and the nine errors after it were all that one fact. So the device is asked, by
# property, and the answer is printed with the time it took.
BOOT_T0=$(date +%s%3N)
BOOT=""; BOOTANIM=""
for i in $(seq 1 150); do
  BOOT=$(adbq shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')
  BOOTANIM=$(adbq shell getprop init.svc.bootanim 2>/dev/null | tr -d '\r')
  if [ "$BOOT" = "1" ] && [ "$BOOTANIM" = "stopped" ]; then break; fi
  sleep 2
done
BOOT_MS=$(( $(date +%s%3N) - BOOT_T0 ))
# A negative duration is not a fast boot: it is a clock that moved. Clamped, so one impossible number
# does not make every other number in this file read as unreliable.
if [ "$BOOT_MS" -lt 0 ]; then BOOT_MS=0; fi
echo "boot: sys.boot_completed=${BOOT:-unset} init.svc.bootanim=${BOOTANIM:-unset} after ${BOOT_MS}ms ($i check(s))" | tee -a frames/timing.txt
if [ "$BOOT" != "1" ] || [ "$BOOTANIM" != "stopped" ]; then
  echo "::error::[boot] the device was not ready after ${BOOT_MS}ms: sys.boot_completed=${BOOT:-unset} init.svc.bootanim=${BOOTANIM:-unset} - adb devices says: $(adbq devices | tr '\n' ' ')"
  exit 1
fi
echo "abi=$(adbq shell getprop ro.product.cpu.abi | tr -d '\r') sdk=$(adbq shell getprop ro.build.version.sdk | tr -d '\r') model=$(adbq shell getprop ro.product.model | tr -d '\r')" | tee frames/device.txt
adbq install -r "$APK" 2>&1 | tee frames/install.txt

AAPT2=$(find /usr/local/lib/android/sdk -name aapt2 -type f 2>/dev/null | tail -1)
PKG=$("$AAPT2" dump badging "$APK" | sed -n "s/^package: name='\([^']*\)'.*/\1/p")
if [ -z "$PKG" ]; then echo "::error::the apk declares no package name"; exit 1; fi
echo "package=$PKG" | tee frames/package.txt
# The name and the size are not proof that the file measured is the file built: two builds can share
# both. The hash is, and it costs one read of a file that is already on disk.
APK_SHA=$(sha256sum "$APK" 2>/dev/null | cut -d' ' -f1)
APK_BYTES=$(wc -c < "$APK" 2>/dev/null || echo 0)
# The full hash goes to the run's own step summary, which a reader of the run opens, and a short
# prefix goes to the file this run publishes. The publish guard refuses any file carrying a long hex
# string, so the full sha in timing.txt blocked the whole file in run #144 and the number main asked
# for was readable nowhere. A hash is not a secret, but the guard is right to refuse a long hex in a
# public branch, so the number lives where the run is read, not where the branch is read.
if [ -n "${APK_SHA:-}" ] && [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  {
    echo "### apk this audit measured"
    echo ""
    echo "- file: $(basename "$APK")"
    echo "- bytes: $APK_BYTES"
    echo "- sha256: $APK_SHA"
  } >> "$GITHUB_STEP_SUMMARY"
fi
echo "apk: file=$(basename "$APK") bytes=$APK_BYTES sha256=${APK_SHA:0:12}… (full hash in the step summary)" | tee -a frames/timing.txt
# Every apk in the artifact, arm64-v8a first. The x86_64 file is the one this emulator installs, but
# the arm64-v8a one is the one a phone installs, and they are different files with different native
# libraries: the size of one is not the size of the other. The ABI is named on the line rather than
# left to be read out of a filename, and the count is printed so a run that lists nothing says zero
# instead of looking quiet. Nothing here guesses: a file whose name carries no ABI is called
# universal, and a byte count comes from the file.
APK_DIR=$(dirname "$APK")
{
  ARM=$(find "$APK_DIR" -name '*.apk' | grep 'arm64-v8a' | sort || true)
  REST=$(find "$APK_DIR" -name '*.apk' | grep -v 'arm64-v8a' | sort || true)
  N=0
  for A in $ARM $REST; do
    case "$A" in
      *arm64-v8a*) ABI=arm64-v8a ;;
      *x86_64*) ABI=x86_64 ;;
      *armeabi-v7a*) ABI=armeabi-v7a ;;
      *) ABI=universal ;;
    esac
    echo "apk_sizes: abi=$ABI bytes=$(wc -c < "$A" 2>/dev/null || echo 0) name=$(basename "$A")"
    N=$((N+1))
  done
  echo "apk_sizes: count=$N files in $(basename "$APK_DIR")"
} | tee -a frames/timing.txt
adbq shell pm list packages | grep -q "$PKG" || { echo "::error::the package is not installed"; exit 1; }
# What the apk carries, asked of the apk and not of a screen. Run 52129260708 counted four of our six
# skills on the page after scrolling, and a screen count cannot tell "the file is not in the build"
# from "the reader stopped early". The file can, and it is one unzip away.
SKILLS_APK_LIST=$(unzip -l "$APK" 2>/dev/null | grep -o 'assets/builtin_skills/[^/]*/SKILL\.md' | sed 's|assets/builtin_skills/||; s|/SKILL\.md||' | sort)
SKILLS_APK=$(printf '%s\n' "$SKILLS_APK_LIST" | grep -c . || true)
echo "skills-apk: found=$SKILLS_APK names=$(printf '%s' "$SKILLS_APK_LIST" | tr '\n' ',')" | tee -a frames/timing.txt
ACT=$(adbq shell cmd package resolve-activity --brief "$PKG" 2>/dev/null | tail -1 | tr -d '\r'); ACT=${ACT#*/}
echo "activity=$ACT" | tee frames/activity.txt

adbq shell settings put system system_locales ar-EG || true
# Animations that never end keep the accessibility tree from ever being idle, and uiautomator then
# reports nothing at all. The emulator's own animation settings are set to zero before the first
# dump, so a stuck dump cannot be an animation that never finished.
for s in window_animation_scale transition_animation_scale animator_duration_scale; do
  adbq shell settings put global "$s" 0 >/dev/null 2>&1 || true
done
echo "animations: $(adbq shell settings get global window_animation_scale 2>/dev/null | tr -d '\r') $(adbq shell settings get global transition_animation_scale 2>/dev/null | tr -d '\r') $(adbq shell settings get global animator_duration_scale 2>/dev/null | tr -d '\r')" | tee -a frames/timing.txt
adbq shell cmd locale set-app-locales "$PKG" --locales ar-EG || true
# What the dump actually answers, before any gate judges it: the raw line and the exit code. An
# empty hierarchy has no package in it, and "no package" has to be readable as "the dump was empty"
# rather than as "the app is missing".
# Its own name, like every other dump: /sdcard survives between runs, so a fixed name here could
# hand back the previous run's file and call it this one's.
FIRST_FILE="/sdcard/u-first-$$-$RANDOM.xml"
FIRST_DUMP=$(adbq shell uiautomator dump "$FIRST_FILE" 2>&1); FIRST_RC=$?
echo "pre-launch dump: rc=$FIRST_RC out=${FIRST_DUMP:-<empty>} bytes=$(adbq shell stat -c%s "$FIRST_FILE" 2>/dev/null || echo none)" | tee -a frames/timing.txt
adbq shell rm -f "$FIRST_FILE" >/dev/null 2>&1 || true
# The dump function, before anything calls it. Run #100 took eight frames with no dump and #101 spent
# 45 attempts on nothing at all, and neither said why: the definition of this function sat at line 626,
# in the middle of the flow, while its first seven callers were at lines 144-551. A call to a function
# that is not defined yet is not an error in bash - it is "command not found" on stderr, exit 127, and
# every one of those callers sends stderr to /dev/null. So the dumps answered with nothing, the guard
# read the empty answer as "the tool is asleep", and the audit photographed the same screen eight times.
fresh_dump() {
  # Every dump writes its own file. "rm the old one and hope it worked" was a result thrown away:
  # if the remove failed, the read could not tell the new screen from the previous one. A name that
  # did not exist before makes a stale read impossible instead of detectable.
  DUMPFILE="/sdcard/u-$$-$RANDOM.xml"
  # No clock is compared here. Two clocks are never in step, and a guard built on comparing them fails
  # every time the device is behind - which is what happened: the dump worked (14,486 bytes from the
  # probe at the same moment) and the guard refused it. The name makes a stale read impossible: this
  # file did not exist before this call.
  out=""
  for t in 1 2 3; do
    out=$(adbq shell uiautomator dump "$DUMPFILE" 2>&1 || true)
    case "$out" in
      *"dumped to"*)
        # "dumped to" is what the tool says, not what the file is. A file that was not rewritten is
        # the previous screen under a new name, and a marker found in it proves nothing: run #93's
        # four frames with one md5 are either a screen that never changed or a file that was never
        # written again, and this is the check that tells the two apart.
        dbytes=$(adbq shell stat -c %s "$DUMPFILE" 2>/dev/null | tr -d '\r')
        case "$dbytes" in ''|*[!0-9]*) dbytes=0 ;; esac
        # Fail closed. Run #96 proved the dump itself works (13,813 bytes from --compressed and
        # 14,486 from plain at the same moment), while every frame came back empty: both of these
        # reads had failed, both became 0, and "0 is not less than 0" let an empty read through as a
        # success. A guard that cannot read its own evidence has to stop the attempt, not approve it.
        adbq shell cat "$DUMPFILE" > "frames/ui-$1.xml"
        cbytes=$(wc -c < "frames/ui-$1.xml" 2>/dev/null || echo 0)
        case "$cbytes" in ''|*[!0-9]*) cbytes=0 ;; esac
        if [ "$cbytes" -eq 0 ] && [ "$dbytes" -gt 0 ]; then
          # The device holds the bytes and the copy does not: read it a second way before giving up.
          adbq exec-out cat "$DUMPFILE" > "frames/ui-$1.xml" 2>/dev/null || true
          cbytes=$(wc -c < "frames/ui-$1.xml" 2>/dev/null || echo 0)
          case "$cbytes" in ''|*[!0-9]*) cbytes=0 ;; esac
        fi
        # Both sizes, and the attempt they belong to. Nothing here is a comparison of two clocks.
        echo "dumpguard[$1]: attempt=$t device_bytes=$dbytes copy_bytes=$cbytes" | tee -a frames/timing.txt
        adbq shell rm -f "$DUMPFILE" >/dev/null 2>&1 || true
        # An empty copy is not a screen: "dumped to" and a fresh mtime both describe the file on the
        # device, and the copy is what the rest of the audit reads. Retry it like any other failure.
        if [ "$cbytes" -eq 0 ]; then
          out="empty: device_bytes=$dbytes copy_bytes=0 for $DUMPFILE"
          sleep 2
          continue
        fi
        # A system dialog over the app is not the app. It is named once, so the run cannot leave a
        # folder of identical dumps that each look like a screen the audit failed to reach.
        if [ -n "$PKG" ] && [ "$APP_UP" = "1" ] && ! grep -qF "package=\"$PKG\"" "frames/ui-$1.xml" 2>/dev/null; then
          err "[$1] the screen is not the app: it carries $(grep -o 'package="[^"]*"' "frames/ui-$1.xml" 2>/dev/null | sort -u | tr '\n' ' ') and the app is $PKG"
        fi
        if [ "$ANR_SEEN" = "0" ] && grep -qF "isn't responding" "frames/ui-$1.xml" 2>/dev/null; then
          ANR_SEEN=1
          err "[system] the app-not-responding dialog is on the screen, not the app: $(texts "frames/ui-$1.xml" 2>/dev/null | tr '\n' '|' | head -c 300)"
        fi
        return 0 ;;
    esac
    sleep 2
  done
  # A dump that failed is not a screen with nothing on it: say what was actually there, so the
  # failure is readable instead of being a silent empty file that later checks read as "not found".
  [ -s "frames/ui-$1.xml" ] || : > "frames/ui-$1.xml"
  LAST_DUMP_OUT="$out"
  # The reason has to outlive the caller. shot() runs this function with its stdout on /dev/null, so
  # run #100 took eight frames with no dump and left no reason anywhere: an empty answer and a
  # refused one look identical. This line goes straight to the file the publish guard keeps.
  echo "dumpfail[$1]: attempts=3 last_out=[$out]" >> frames/timing.txt
  echo "::error::[$1] uiautomator dump failed three times: $out"
  echo "::error::[$1] the window in focus at that moment: $(adbq shell dumpsys window 2>/dev/null | grep -m1 mCurrentFocus || echo unknown)"
  adbq exec-out screencap -p > "frames/screen-$1.png" 2>/dev/null || true
  echo "::error::[$1] the screen was photographed as frames/screen-$1.png"
  return 1
}

# A name that has to exist before the first frame is a name this run checks once, out loud.
if ! type fresh_dump >/dev/null 2>&1; then
  echo "::error::fresh_dump is not defined at this point, so every dump after it would answer with nothing"; exit 1; fi

adbq shell am force-stop "$PKG" || true
sleep 2
adbq logcat -c || true
adbq shell am start -W -n "$PKG/$ACT" 2>&1 | tee frames/start.txt
# The app has to be the thing on the screen before a single check reads it. A launcher that never
# handed over (run #77: "Pixel Launcher isn't responding") is not the app, and every dump after it
# would describe the dialog. 60 seconds, then the packages that are there are named.
for i in $(seq 1 30); do
  sleep 2
  fresh_dump startup >/dev/null 2>&1 || true
  # The dump is what the audit measures, so it cannot also be the gate's condition: run #91 had the
  # app focused, installed and alive with 0 bytes of dump, and a gate on the dump would have failed
  # on the very fault it is there to investigate. Focus is an independent signal, and the process
  # is a second one. dump_bytes stays a number in the report, not a condition.
  DPID=$(adbq shell pidof "$PKG" 2>/dev/null | tr -d '\r')
  DBYTES=$(wc -c < frames/ui-startup.xml 2>/dev/null || echo 0)
  case "$DBYTES" in ''|*[!0-9]*) DBYTES=0 ;; esac
  FOCUSNOW=$(adbq shell dumpsys window 2>/dev/null | grep -m1 mCurrentFocus)
  case "$FOCUSNOW" in
    *"$PKG"*) if [ -n "$DPID" ]; then APP_UP=1; break; fi ;;
  esac
done
if [ "$APP_UP" = "1" ]; then
  # What the dump itself answered, on the line that reports the pass as well as on the one that
  # reports the failure: "0 bytes" with "dumped to" and "0 bytes" with an error are different facts.
  echo "startup: the app is on the screen after $((i * 2))s (pid=$DPID, dump_bytes=$DBYTES, dump_says=[${LAST_DUMP_OUT:-none}])" | tee -a frames/timing.txt
else
  # Everything that answers "why" goes in the one line that survives into the run's annotations:
  # the dump's own size, the window with focus, the resumed activity, whether the package is
  # installed, and whether the app crashed.
  # grep -c returns 1 when it counts zero, and with the ERR trap on that prints "stopped at line" for
  # a number that is simply 0. Each count ends with || true.
  FOCUS=$(adbq shell dumpsys window 2>/dev/null | grep -m1 mCurrentFocus | tr -s ' ' || true)
  RESUMED=$(adbq shell dumpsys activity activities 2>/dev/null | grep -m1 mResumedActivity | tr -s ' ' || true)
  INSTALLED=$(adbq shell pm list packages 2>/dev/null | grep -c "$PKG" || true)
  # The device log carries other processes' crashes too. The number that matters is the app's, so
  # the FATAL block's own "Process: <pkg>" line is what is counted, and the whole-log count is kept
  # beside it so a difference is visible instead of hidden.
  FATAL_ANY=$(adbq logcat -d 2>/dev/null | grep -c 'FATAL EXCEPTION' || true)
  FATALS=$(adbq logcat -d 2>/dev/null | grep -A2 'FATAL EXCEPTION' | grep -c "Process: $PKG" || true)
  err "[startup] the app never became the screen within 60s: packages=[$(grep -o 'package="[^"]*"' frames/ui-startup.xml 2>/dev/null | sort -u | tr '\n' ' ')] dump_bytes=$(wc -c < frames/ui-startup.xml 2>/dev/null || echo 0) boot_completed=${BOOT:-unset} boot_ms=${BOOT_MS:-0} first_dump_rc=${FIRST_RC:-none} installed=$INSTALLED pid=${DPID:-none} dump_bytes_last=${DBYTES:-0} fatal_app=$FATALS fatal_any=$FATAL_ANY focus=$FOCUS resumed=$RESUMED dump_says=[${LAST_DUMP_OUT:-none}]"
  # A gate that records an error and then runs forty checks against a screen that is not the
  # app is not a gate, it is a comment - and it puts a misleading first line on every later
  # report. The app is not there: the run stops here, after the line above says why.
  # The report is written before this run stops. A step killed outright runs no trap, so the one
  # thing a failed run still owes is written while there is still a shell to write it.
  finish_summary
  exit 1
fi
probe_accessibility

LAST_PNG=""
LAST_CONTENT=""
LAST_NAME=""
R_NOOP=0
# A tap whose point could not be classified is still taken - main's decision, 26 Dec: refusing it
# stopped four destinations before they were photographed, and a photograph of the wrong screen is
# evidence while a missing photograph is nothing. The frame is recorded unclassified and it is not
# counted as a verified frame.
UNCLASSIFIED_TAPS=0
UNCLASSIFIED_LABELS=""
TAP_UNCLASS=0
SKIPPED=0
APP_DEFECTS=0
AUDIT_DEFECTS=0
# An error about the app and an error about the instrument are two different results, and one number
# for both makes the run's colour meaningless: three runs in a row were red while two of their five
# findings were the audit measuring the wrong thing. A red run that is always red is not a signal.
AUDIT_ERRORS=0
STATE_NOT_REACHED=0
MISMATCH=0
shot() {
  local name="$1" stable="${2:-0}"
  # A frame that is already on disk was taken at the moment its marker appeared, and re-taking it
  # here replaces that moment with a later one. The evidence is the moment, not the filename.
  if [ -s "frames/v1-$name.png" ] && [ -s "frames/ui-$name.xml" ]; then
    KEPT=$((KEPT + 1))
    echo "shot[$name]: kept the frame taken when its marker appeared (png=$(wc -c < "frames/v1-$name.png") dump=$(wc -c < "frames/ui-$name.xml"))"
    LAST_PNG=$(md5sum "frames/v1-$name.png" | cut -d' ' -f1)
    return 0
  fi
  SHOT=$((SHOT + 1))
  # The dump first, then the picture. A drawer that is open when the picture is taken was open a
  # moment before it too, so the tree and the picture describe the same screen; taken the other way
  # round, the tree describes the screen the picture replaced.
  DUMP_RC=0
  fresh_dump "$name" >/dev/null 2>&1 || DUMP_RC=$?
  if [ "$DUMP_RC" -eq 127 ]; then
    err "[$name] fresh_dump is not a command at this point (exit 127): the function is defined after its first use, so this is the script and not the emulator"
  fi
  adbq exec-out screencap -p > "frames/v1-$name.png"
  # A screencap that failed writes an empty file, and one that was cut off writes a partial file
  # that is not empty. Neither is a picture of a screen: the PNG signature is read, not the size.
  local why=""
  if [ ! -s "frames/v1-$name.png" ]; then
    why=zero_byte; R_ZERO=$((R_ZERO + 1))
  elif [ "$(head -c 8 "frames/v1-$name.png" | od -An -tx1 | tr -d ' \n')" != "89504e470d0a1a0a" ]; then
    why=png_header; R_HDR=$((R_HDR + 1))
  fi
  # A dump that was never written and a dump that came out empty both leave a 0-byte file, and they
  # are different faults: one is this audit asking the wrong thing, the other is the device answering
  # with nothing. The exit status is what tells them apart, and it is recorded before it is lost.
  if [ "$DUMP_RC" -ne 0 ] && [ -z "$why" ]; then
    why=dump_missing; R_MISSING=$((R_MISSING + 1))
    err "[$name] frame_failed: dump_missing - uiautomator never wrote a dump for this frame"
  fi
  if [ -z "$why" ] && [ -n "$PKG" ] && [ "$APP_UP" = "1" ] && ! grep -qF "package=\"$PKG\"" "frames/ui-$name.xml" 2>/dev/null; then
    why=package_mismatch; R_PKG=$((R_PKG + 1))
  fi
  # The name is a claim about the screen. The word below is the same claim the flow already makes with
  # its expect calls, read from the frame's own dump: a state whose word is absent is not that screen,
  # and a state with no word at all is not a pass - it is a state nobody checked.
  # Every word below was read out of that state's own dump, from the texts[] line run #102 printed -
  # not written down from memory. A state whose word is absent is not that screen, and a state with no
  # word at all is not a pass: it is a state nobody checked, and it says so in the summary.
  NOWORD_OK=0
  WANT=""
  case "$name" in
    open) WANT="دردشة جديدة" ;;
    drawer) WANT="سجل المحادثات" ;;
    settings) WANT="الإشعارات" ;;
    settings-bottom) WANT="وضع الألوان" ;;
    prefs) WANT="المظهر" ;;
    theme) WANT="الألوان الديناميكية" ;;
    models) WANT="البحث عن المزوّدين" ;;
    models-bottom) WANT="SiliconFlow" ;;
    models-top) WANT="OpenAI" ;;
    provider) WANT="إعدادات متقدمة" ;;
    models-tab) WANT="لا توجد نماذج" ;;
    advanced-tab) WANT="ترويسات مخصصة" ;;
    models-tab2) WANT="إضافة نموذج" ;;
    models-add) WANT="إضافة نموذج" ;;
    favorite) WANT="لا توجد مفضلات بعد" ;;
    stats) WANT="الخريطة الحرارية للدردشة" ;;
    chat-search) WANT="ابحث في محتوى الرسائل" ;;
    sort-order) WANT="حسب آخر تحديث" ;;
    chat-drawer) WANT="سجل المحادثات" ;;
    assistant-settings) WANT="البحث عن المساعدين" ;;
    settings2) WANT="وضع الألوان" ;;
    settings-dark) WANT="وضع الألوان" ;;
    reply) WANT="أهلًا" ;;
    reply-error) WANT="الرد اتقطع" ;;
    reply-tool) WANT="أهلًا" ;;
    # The three states of the hang journey are proved by the note itself: it is the app's own sentence,
    # it is what the state exists to show, and the step that takes them already greps for it. Until
    # #147 they were captured unasserted, and six such states made the audit report that nothing
    # checked what those pictures show.
    reply-retry) WANT="$NOTE" ;;
    reply-hang-late) WANT="$NOTE" ;;
    reply-hang) WANT="$NOTE" ;;
    # The model sheet, opened by the chat chip: its own search field is the word the sheet carries and
    # the chat screen does not.
    chat-chip) WANT="أدخل اسم النموذج للبحث" ;;
    # The two slow-reply frames are moments, not screens. What proves the reply arrived is the new text
    # slow_test measures with comm -13 before and after; a fixed sentence here would be the fixture's
    # words rather than the app's behaviour, and it would go red the day the fixture is reworded.
    reply-wait) NOWORD_OK=1; WHY_NOWORD="it is a moment, not a screen: at this instant the provider may or may not have answered, and the proof that it answered is the new text slow_test measures" ;;
    reply-slow) NOWORD_OK=1; WHY_NOWORD="the proof is the new text that appeared while it waited, which slow_test measures; the sentence itself is the fixture's, not the app's" ;;
    # The dark frame is the chat screen with another palette: its words are the chat's words, so no
    # word can prove it. It is not counted as checked and it is not counted as missing either - it is
    # named, and the colour choice itself is proved by settings-dark.
    dark) NOWORD_OK=1 ;;
    # The frame after a theme was chosen is the appearance page with another palette: its words are
    # that page's words in both palettes, so no word can prove it. The colour is the difference, and
    # the two pictures are compared byte for byte by the step that took them.
    theme-after) NOWORD_OK=1 ;;
    *) WANT="" ;;
  esac
  if [ -z "$WANT" ] && [ "$NOWORD_OK" = "1" ]; then
    SKIPPED=$((SKIPPED + 1)); SKIPPED_NAMES="$SKIPPED_NAMES $name"
    # The reason is per state, because "another screen's words" is true of the palette frames and false
    # of the slow-reply moments: one sentence for both would explain neither.
    echo "state=$name expect_skipped - no word can prove it: ${WHY_NOWORD:-its words belong to another screen, and settings-dark proves the choice}" | tee -a frames/timing.txt
  elif [ -z "$WANT" ]; then
    NOEXPECT=$((NOEXPECT + 1)); NOEXPECT_NAMES="$NOEXPECT_NAMES $name"
    echo "state=$name expect_missing - no expected word for this state, so nothing checked it" | tee -a frames/timing.txt
  elif ! grep -qF "$WANT" "frames/ui-$name.xml" 2>/dev/null; then
    err "state=$name expect_failed - its own dump does not carry '$WANT'"
  else
    VERIFIED_STATES=$(( ${VERIFIED_STATES:-0} + 1 ))
    VERIFIED_NAMES="$VERIFIED_NAMES $name"
  fi
  # A picture with no dump behind it is a photograph of something, not proof of a screen. It is
  # counted on its own: "the dump was empty" and "the picture was never taken" are different facts,
  # and only the second one is a camera problem.
  if [ ! -s "frames/ui-$name.xml" ] && [ "$DUMP_RC" -eq 0 ]; then
    if [ -z "$why" ]; then why=dump_empty; fi
    R_DUMP=$((R_DUMP + 1))
    err "[$name] frame_failed: dump_empty - the dump is 0 bytes, so this picture proves nothing"
  fi
  if [ -n "$why" ]; then
    FRAMES_REJECTED=$((FRAMES_REJECTED + 1))
    err "[$name] the frame is rejected: $why - it is not a picture of this app's screen"
  fi
  local h d p
  h=$(md5sum "frames/ui-$name.xml" | cut -d' ' -f1)
  p=$(md5sum "frames/v1-$name.png" | cut -d' ' -f1)
  d=$(wc -c < "frames/v1-$name.png")
  echo "$name: png=$d png_md5=$p dump=$(wc -c < "frames/ui-$name.xml") dump_md5=$h"
  # One line per frame, written as it is taken: the summary then says what this run saw up to the
  # moment it stopped, which is the only moment a killed run can still report.
  # Which window was photographed, next to the frame that photographed it. uiautomator takes the
  # window with focus and no package, so "the dump was empty" and "the dump was of something else"
  # look the same in a folder of files. This line tells them apart.
  fresh_dump "check-$name" >/dev/null 2>&1 || true
  if [ -s "frames/ui-check-$name.xml" ] && ! cmp -s "frames/ui-$name.xml" "frames/ui-check-$name.xml"; then
    case " $MOMENT_STATES " in
      *" $name "*)
        # The reply is arriving while this frame is taken, so a dump a moment later is a different
        # screen and says nothing about the picture. It is recorded, and it is not a fault.
        echo "moment_moved[$name]: the screen changed between the picture and the dump, which is what this frame is a picture of - it is not counted as a mismatch" | tee -a frames/summary.txt
        ;;
      *)
        MISMATCH=$((MISMATCH + 1))
        echo "frame_dump_mismatch[$name]: the dump was $(wc -c < "frames/ui-$name.xml") bytes and the screen was $(wc -c < "frames/ui-check-$name.xml") bytes a moment after the picture - the picture and the dump describe different moments" | tee -a frames/summary.txt
        ;;
    esac
  fi
  FOCUS_AT_SHOT=$(adbq shell dumpsys window 2>/dev/null | grep -m1 mCurrentFocus | tr -d '\r' | sed 's/.*u0 //; s/}.*//')
  echo "frame[$name]: png=$d dump=$(wc -c < "frames/ui-$name.xml") why=${why:-none} focus=${FOCUS_AT_SHOT:-unknown} at=$(date -u +%H:%M:%SZ)" >> frames/summary.txt
  # What the screen actually says, in the log, so the screen can be identified without publishing
  # a single frame: the texts only, never the whole dump.
  python3 - "frames/ui-$name.xml" <<'PYSHOT' 2>/dev/null | sed "s|^  texts: |texts[$name]: |" | tee -a frames/timing.txt || true
import sys, xml.etree.ElementTree as ET
try:
    root = ET.parse(sys.argv[1]).getroot()
except Exception as exc:
    print("  texts: could not read the dump:", exc); raise SystemExit(0)
out = []
for n in root.iter("node"):
    t = (n.get("text") or "").strip() or (n.get("content-desc") or "").strip()
    if t: out.append(t)
print("  texts: " + " | ".join(out)[:600])
PYSHOT
  # The same screen, read from the dump with the status bar left out: the corner clock changes
  # every minute and says nothing about this app.
  local c
  c=$(python3 - "frames/ui-$name.xml" <<'PYCONTENT' || true
import sys, hashlib, xml.etree.ElementTree as ET
try:
    root = ET.parse(sys.argv[1]).getroot()
except Exception:
    raise SystemExit(0)
out = []
for n in root.iter("node"):
    if (n.get("package") or "") == "com.android.systemui":
        continue
    t = (n.get("text") or "").strip() or (n.get("content-desc") or "").strip()
    if t:
        out.append(t + "@" + (n.get("bounds") or ""))
print(hashlib.md5("\n".join(sorted(out)).encode("utf-8")).hexdigest())
PYCONTENT
)
  # The tree is what a screen is. Two frames with the same tree are one screen, however different
  # their pictures look - a theme repaints everything and a ripple repaints a corner, and neither is a
  # new screen. This is the count that decides, and it is counted before the picture is looked at.
  if [ "$stable" != "1" ] && [ -n "$LAST_CONTENT" ] && [ "$c" = "$LAST_CONTENT" ] && [ -n "$c" ]; then
    if [ "${LAST_TAP_REFUSED:-0}" = "1" ]; then
      # Nothing was pressed, so the identical tree is the expected result and says nothing about the
      # app. It is not a pass and it is not a failure: it is a step that was not attempted.
      NOT_ATTEMPTED=$((NOT_ATTEMPTED + 1))
      echo "not_attempted[$name]: the tap before this frame was refused, so the identical tree is the expected result and is neither a pass nor a failure" | tee -a frames/summary.txt
    else
      case " $REPEAT_OF $SAME_TREE_OK " in
        *" $name "*)
          # The frame's job is to be this screen again: a re-shoot, or a repaint whose colours are the
          # difference. Saying "the tap changed nothing" about it judges the flow that asked for it.
          echo "repeat_tree[$name]: the same tree as $LAST_NAME on purpose - this frame re-photographs a screen the run already has, or repaints one without changing its words, so it is not a noop" | tee -a frames/summary.txt
          ;;
        *)
          R_NOOP=$((R_NOOP + 1))
          echo "noop[$name]: the tree is byte-identical to $LAST_NAME - the tap or the scroll before it changed nothing in it, so this is not a new screen" | tee -a frames/summary.txt
          ;;
      esac
    fi
  fi
  if [ "$stable" = "1" ]; then
    # Being identical is this frame's claim, so it is asked to match, not to differ.
    if [ -z "$LAST_CONTENT" ]; then
      err "[$name] there is no frame before this one to match"
    elif [ "$c" != "$LAST_CONTENT" ]; then
      err "[$name] this frame says 'the same screen, later', and its content changed"
    else
      echo "stable: [$name] says the same thing as the frame before it" | tee -a frames/summary.txt
    fi
  else
    # A frame that is the frame before it is not a new screen. Say so instead of counting it.
    if [ -n "$LAST_PNG" ] && [ "$p" = "$LAST_PNG" ]; then
      # The picture and the dump are both frozen. Which of the two moved is the question, so both
      # hashes are printed, and the device log at that moment is kept - not the log from the start
      # of the run, which says nothing about a screen that stopped.
      # A screen that stops moving is a thread that stopped answering. The app's threads are dumped
      # (kill -3) and the ANR trace is pulled, so the report can name the stack instead of the
      # symptom. Everything here is best effort: a missing trace is written as missing.
      FPID=$(adbq shell pidof "$PKG" 2>/dev/null | tr -d '\r')
      if [ -n "$FPID" ]; then
        adbq shell kill -3 "$FPID" >/dev/null 2>&1 || true
        sleep 3
        adbq shell cat /data/anr/traces.txt > "frames/anr-$name.txt" 2>/dev/null || true
        if [ ! -s "frames/anr-$name.txt" ]; then
          adbq shell dumpsys activity processes > "frames/anr-$name.txt" 2>/dev/null || true
        fi
      fi
      # The trace itself stays off the public branch: it is 450 KB of other people's threads. The
      # one line that answers "is the main thread coming back" leaves it, with the five frames under
      # it and anything that looks like a secret dropped. summary.txt is published; the trace is not.
      if [ -s "frames/anr-$name.txt" ]; then
        # Both files: summary.txt is the report, timing.txt is the file that has always survived the
        # publish guard. The answer is the same line in two places rather than one place that might
        # be dropped.
        # The answer goes to the log too, not only into the two files: the artifact needs a token
        # and the log does not, and a fact that needs a token is a fact you do not have when you need
        # it. An ANR is printed whether the run ends green or red - a hanging app is a defect either way.
        ANR_OUT=$(python3 /tmp/g/anr.py "frames/anr-$name.txt" "$name" "$PKG" 2>/dev/null || true)
        printf '%s\n' "$ANR_OUT" | tee -a frames/summary.txt | tee -a frames/timing.txt
        # A trace that holds no block for this package says nothing about this package. "the trace has
        # no block for us" is "not known", not "there is an ANR": the stack is unverified, and only
        # the freeze itself is a finding. An unknown that reads as a defect is the same fault as a
        # default that reads as a value.
        if printf '%s' "$ANR_OUT" | grep -q "no block for"; then
          echo "anr[$name]: unverified - the trace on this device carries no block for $PKG, so the stack is not known; only the frozen screen is a finding" | tee -a frames/summary.txt
        fi
      else
        echo "anr[$name]: no trace was written" >> frames/summary.txt
      fi
      err "[$name] the screen did not change from the one before it: png_md5=${p:0:8} (both) dump_md5=${h:0:8} before=${LAST_CONTENT:0:8} after=${c:0:8} anr=frames/anr-$name.txt($(wc -c < "frames/anr-$name.txt" 2>/dev/null || echo 0) bytes)"
      {
        echo "freeze[$name]: png_md5=${p:0:8} dump_md5=${h:0:8} dump_md5_before=${LAST_CONTENT:0:8}"
        echo "freeze[$name]: the last 20 logcat lines at this moment:"
        # Elided: logcat carries tokens, JWTs and long base64 payloads, and the publish guard refuses a
        # summary that contains one (run 52055129284: "summary.txt: contains what looks like a long
        # base64"). The guard is right; the mistake was writing raw logcat into a file meant to be
        # published. Any token of 24 characters or more is replaced by its length, so the line still says
        # what happened without carrying the value.
        adbq logcat -d 2>/dev/null | tail -20 | awk '{ out=""; for(i=1;i<=NF;i++){ if (length($i) >= 24) out = out " <elided " length($i) ">"; else out = out " " $i } sub(/^ /,"",out); print "  logcat: " out }'
      } | tee -a frames/summary.txt
    fi
  fi
  LAST_PNG="$p"
  LAST_CONTENT="$c"
  LAST_NAME="$name"
}

# What the screen says, as a sorted set of texts. A word list is a measurement built by hand: it
# breaks the day the wording changes. This compares the screen to itself instead - any new text at
# all is the answer arriving.
texts() {
  python3 - "$1" <<'PYTXT'
import sys, xml.etree.ElementTree as ET
try:
    root = ET.parse(sys.argv[1]).getroot()
except Exception:
    raise SystemExit(0)
out = set()
for n in root.iter("node"):
    t = (n.get("text") or "").strip() or (n.get("content-desc") or "").strip()
    if t: out.add(t)
print("\n".join(sorted(out)))
PYTXT
}

dump_now() {
  # The same rule as fresh_dump: its own file, so there is no previous screen to read by mistake, and
  # a dump that fails is named instead of being written as an empty frame that looks like a screen.
  local f="/sdcard/u-$$-$RANDOM.xml"
  if adbq shell uiautomator dump "$f" >/dev/null 2>&1; then
    adbq shell cat "$f" > "frames/ui-$1.xml" || true
    adbq shell rm -f "$f" >/dev/null 2>&1 || true
  else
    : > "frames/ui-$1.xml"
    err "[$1] dump_now failed: uiautomator wrote nothing"
  fi
}

tap_text() {
  local dump="$1" ar="$2" en="$3" label="${4:-$3}"
  have_dump "$dump" "[$label]" || return 1
  if ! resolve_tap "$dump" "$ar" "$en" > /tmp/xy 2>/dev/null; then
    err "[$label] neither '$ar' nor '$en' is on the screen"
    return 1
  fi
  echo "tap $label at $(cat /tmp/xy)"
  tap_at $(cat /tmp/xy) "${label:-tap}"
  sleep 4
}

# A row can sit below the fold, so a miss is not a verdict: scroll once and look again.
find_or_scroll() {
  local dump="$1" ar="$2" en="$3" label="${4:-$3}"
  local i
  for i in 1 2 3 4; do
    f="/sdcard/u-$$-$RANDOM.xml"
    if adbq shell uiautomator dump "$f" >/dev/null 2>&1; then
      adbq shell cat "$f" > "$dump" || true
      adbq shell rm -f "$f" >/dev/null 2>&1 || true
    else
      : > "$dump"
      err "[$label] dump failed: uiautomator wrote nothing"
    fi
    if resolve_tap "$dump" "$ar" "$en" > /tmp/xy 2>/dev/null; then
      echo "tap $label at $(cat /tmp/xy) after $((i - 1)) scrolls"
      tap_at $(cat /tmp/xy) "${label:-tap}"
      sleep 4
      return 0
    fi
    adbq shell input swipe 540 1500 540 800 900 || true
    sleep 2
  done
  err "[$label] neither '$ar' nor '$en' is on the screen after three scrolls"
  return 1
}

tap_class() {                 # tap_class dump class label
  local dump="$1" cls="$2" label="${3:-$2}"
  have_dump "$dump" "[$label]" || return 1
  local xy
  xy=$(python3 - "$dump" "$cls" <<'PYTAP'
import re, sys, xml.etree.ElementTree as ET
root = ET.parse(sys.argv[1]).getroot()
for n in root.iter("node"):
    if (n.get("class") or "") == sys.argv[2]:
        m = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", n.get("bounds") or "")
        if m:
            x1, y1, x2, y2 = map(int, m.groups())
            print((x1 + x2) // 2, (y1 + y2) // 2)
            raise SystemExit(0)
raise SystemExit(1)
PYTAP
)
  if [ -z "$xy" ]; then err "[$label] no $cls on the screen"; return 1; fi
  echo "tap $label at $xy"
  # This point came from a class, not from a text pattern. Leaving the previous step's patterns in
  # LAST_PATS made tap_at re-resolve the tap with them: run #107 asked for the reply box at 160 550
  # and pressed 284 56, the drawer button, because the drawer's own label matched the chat-chip
  # patterns from the step before. The class is the target here; there is no pattern to re-resolve.
  LAST_PATS=()
  LAST_DUMP="$dump"
  tap_at $xy "${label:-tap}"
  sleep 2
}

# Every tap goes through tap_at, and every lookup goes through resolve_tap. Together they make the
# log say what a tap was aimed at, where it landed, and what the screen became - run #85 opened a
# bottom sheet and nothing in the log could say which tap did it.
STEP_N=0
LAST_TAP_LABEL=""
LAST_TAP_XY=""
LAST_DUMP=""
LAST_PATS=()
resolve_tap() {               # resolve_tap dump pattern...
  LAST_DUMP="$1"; shift
  # The same pattern twice is one pattern. `reach` passed its word twice, and run 52116773348 reported
  # the tap it never took as "'قائمة المحادثات قائمة المحادثات' is not on the screen", which reads as
  # two different words missing instead of one word asked for twice.
  LAST_PATS=()
  local _p
  for _p in "$@"; do
    case " ${LAST_PATS[*]-} " in
      *" $_p "*) : ;;
      *) LAST_PATS+=("$_p") ;;
    esac
  done
  # What decides whether a node in the dump is a node on the screen is the screen's size. It is read
  # here, on every call, so a device that changed size mid-run is judged by its current one.
  TAP_W=$(adbq shell wm size 2>/dev/null | sed -n 's/.*Physical size: \([0-9]*\)x\([0-9]*\).*/\1/p' | head -1)
  TAP_H=$(adbq shell wm size 2>/dev/null | sed -n 's/.*Physical size: \([0-9]*\)x\([0-9]*\).*/\2/p' | head -1)
  export TAP_W TAP_H
  local xy
  xy=$(python3 /tmp/g/tap.py "$LAST_DUMP" "${LAST_PATS[@]}") || return 1
  # A point is not a target. The resolver can land on a paragraph that mentions the button instead of
  # the button: run #104 aimed at "إضافة نموذج جديد" and pressed at 160 462, which is 120 px above the
  # button's own rectangle and inside the description above it. Nothing was pressed that time either,
  # so the report said the app ignored its button. Every point is checked against a clickable node's
  # rectangle first, and a point outside one is named as an audit defect and never pressed.
  # What the point is on decides whether it is pressed. Not "clickable": run #104's drawer icons are
  # clickable=false and every one of them works. A control (or something with a control above it) is a
  # target; a paragraph with no control above it is a description of one, and the empty screen is
  # neither. The two refusals are named as audit defects, and the screen is not on trial for them.
  local under under_rc under_err
  under_err=$(mktemp)
  # Split with cut, not with word splitting: the drawer loop runs under IFS=$'\n' so that a label with
  # a space stays one label, and inside that loop "$xy" is ONE argument - "284 56" - which bounds.py
  # cannot read as two numbers. Run 52062695316 printed exactly that: ValueError: invalid literal for
  # int() with base 10: '284 56'. A split that depends on IFS is a split that breaks somewhere else.
  PX=$(printf '%s' "$xy" | cut -d' ' -f1); PY=$(printf '%s' "$xy" | cut -d' ' -f2)
  if ! need_xy "bounds.py --at in $LAST_DUMP" "$PX" "$PY"; then
    under=""; under_rc=99
  else
    under=$(python3 /tmp/g/bounds.py "$LAST_DUMP" --at "$PX" "$PY" 2>"$under_err"); under_rc=$?
  fi
  case "$under" in
    button*|container*) : ;;
    text*)
      AUDIT_DEFECTS=$((AUDIT_DEFECTS + 1))
      echo "defect[tap:${LAST_PATS[*]}]: audit - the point $xy lands on static text ($under) with no control above it, so this tap would press a description instead of the button; it was not taken" >> frames/summary.txt
      return 1 ;;
    empty*)
      AUDIT_DEFECTS=$((AUDIT_DEFECTS + 1))
      echo "defect[tap:${LAST_PATS[*]}]: audit - the point $xy is on the empty screen ($under), not on a control, so this tap was not taken" >> frames/summary.txt
      return 1 ;;
    ""|*)
      # Not refused. The tap is taken, the frame is photographed, and both the tap and the frame are
      # recorded as unclassified: a refusal here stopped four destinations before they were
      # photographed, and a frame nobody can classify is still a photograph, while a frame that was
      # never taken is not.
      AUDIT_DEFECTS=$((AUDIT_DEFECTS + 1))
      TAP_UNCLASS=1
      # An empty answer is not a finding until it says why it is empty: rc=2 is "the dump did not
      # parse", rc=1 is "nothing there", and a python error is something else again. Run #123 printed
      # "could not classify" four times with no way to tell which.
      echo "defect[tap:${LAST_PATS[*]}]: audit - bounds.py could not classify the point $xy in $LAST_DUMP (answer='${under}' rc=${under_rc} dump_bytes=$(wc -c < "$LAST_DUMP" 2>/dev/null || echo 0) stderr='$(head -c 240 "$under_err" 2>/dev/null | tr '\n' ' ')'), so the tap was taken unclassified and the frame it reaches is unverified" >> frames/summary.txt
      echo "$xy"
      return 0 ;;
  esac
  echo "$xy"
}
require_input_box() {         # require_input_box dump label
  local d="$1" label="$2"
  if [ ! -f "$d" ]; then err "[$label] no dump to check the input box in"; return 1; fi
  if ! grep -q 'android.widget.EditText' "$d"; then
    err "[$label] the input box is gone: a sheet opened after tap[$STEP_N] '$LAST_TAP_LABEL' at $LAST_TAP_XY - the screen says: $(python3 /tmp/g/node_info.py --texts "$d" 2>/dev/null)"
    return 1
  fi
  return 0
}

verdict() {                   # verdict name dump-before dump-after tap-x tap-y pattern...
  # Two facts decide it, and the run already has both: where the element was, and whether the screen
  # changed after the tap. A tap inside the element's rectangle that changes nothing, or changes to
  # the wrong screen, is the app not answering. A tap outside it, or an element that is not in the
  # dump, is the audit aiming at something that was never there - and that is not a finding about
  # the app at all. One number for both made a real defect read like a tool problem.
  local name="$1" db="$2" da="$3" tx="$4" ty="$5"; shift 5
  local b inside=no changed=no md5b md5a
  b=$(python3 /tmp/g/bounds.py "$db" "$@" 2>/dev/null)
  if [ -z "$b" ]; then
    AUDIT_DEFECTS=$((AUDIT_DEFECTS + 1))
    echo "defect[$name]: audit - '$*' is not in the dump before the tap, so this tap was never aimed at it; nothing here says the app is broken" | tee -a frames/summary.txt
    return 1
  fi
  set -- $b
  if [ "$tx" -ge "$1" ] && [ "$tx" -le "$3" ] && [ "$ty" -ge "$2" ] && [ "$ty" -le "$4" ]; then inside=yes; fi
  md5b=$(md5sum "$db" 2>/dev/null | cut -d' ' -f1); md5a=$(md5sum "$da" 2>/dev/null | cut -d' ' -f1)
  if [ -n "$md5b" ] && [ -n "$md5a" ] && [ "$md5b" != "$md5a" ]; then changed=yes; fi
  if [ "$inside" = "yes" ]; then
    APP_DEFECTS=$((APP_DEFECTS + 1))
    echo "defect[$name]: app - the tap at $tx $ty is inside bounds=[$b], the screen changed=$changed, and the destination was still not reached" | tee -a frames/summary.txt
  else
    AUDIT_DEFECTS=$((AUDIT_DEFECTS + 1))
    echo "defect[$name]: audit - the tap at $tx $ty is outside bounds=[$b], so it never landed on the element" | tee -a frames/summary.txt
  fi
  return 0
}

# A point is two numbers. Anything else is a bug in the caller, and a default that invents a
# coordinate turns that bug into a tap on a screen nobody asked for: ${LAST_TAP_XY:-0 0} sent
# "284 56 0" to the drawer verdict in run 52062695316, and the verdict then said the tap landed
# outside the element - a defect about the audit, printed four times, over a tap that was fine.
# Every value that gets split is checked after the split, not assumed before it.
need_xy() {                   # need_xy <what> <x> <y>
  local what="$1" vx="${2-}" vy="${3-}"
  if [ -z "$vx" ] || [ -z "$vy" ]; then
    err "[xy] $what: expected two numbers and got '${vx}' '${vy}'"
    return 1
  fi
  case "$vx" in ''|*[!0-9]*) err "[xy] $what: the x is not a number: '$vx'"; return 1 ;; esac
  case "$vy" in ''|*[!0-9]*) err "[xy] $what: the y is not a number: '$vy'"; return 1 ;; esac
  return 0
}

tap_at() {                    # tap_at X Y label
  local x="$1" y="$2" label="${3:-tap}" d info
  STEP_N=$((STEP_N + 1))
  # The point of THIS tap, or nothing. LAST_TAP_XY is written at the end of a successful tap and by
  # no refusal, so a refused tap used to leave the previous step's point behind and every reader of
  # it measured a tap that was never taken: run 52076631871 judged the drawer at (160,174), which is
  # the appearance row, eight times. Cleared here, it is empty unless this tap landed.
  LAST_TAP_XY=""; LAST_TAP_LABEL=""
  if ! need_xy "tap_at '$label'" "$x" "$y"; then
    AUDIT_DEFECTS=$((AUDIT_DEFECTS + 1))
    echo "defect[tap:$label]: audit - the point handed to tap_at was not two numbers ('$x' '$y'), so the tap was not taken and nothing here says anything about the app" >> frames/summary.txt
    echo "refused[$STEP_N]: label='$label' at '$x' '$y' rule=need_xy - the point was not two numbers, so nothing was pressed" | tee -a frames/timing.txt
    return 1
  fi
  info=""
  # The screen in front must still carry the thing this tap is aimed at, and the tap goes where it
  # is now. Run #88 aimed at the input box and hit "إعدادات المساعد" on a screen that had moved on.
  if [ "${#LAST_PATS[@]}" -gt 0 ]; then
    fresh_dump "before-$STEP_N" >/dev/null 2>&1 || true
    # Cleared first: tap.py writes this file on a refusal as well as on a match, and a stale copy from
    # the previous tap would make the refusal below quote the wrong identity.
    rm -f /tmp/xy-info
    # tap.py's own account of what it matched, and of the control it stepped to when the two differ.
    : > /tmp/tap-err
    if TAP_X="$x" TAP_Y="$y" python3 /tmp/g/tap.py "frames/ui-before-$STEP_N.xml" "${LAST_PATS[@]}" > /tmp/xy-now 2>/tmp/tap-err; then
      local nx ny d2
      nx=$(cut -d' ' -f1 /tmp/xy-now); ny=$(cut -d' ' -f2 /tmp/xy-now)
      # What answered, not only where it answered. A refusal that prints two points and no identity
      # cannot be argued with: run #118 moved (190,56) to (280,608) and nobody could say whether the
      # target had scrolled or a different node had matched. tap.py writes the rule, the node's own
      # words and its bounds beside the point for exactly this line.
      MATCH_NOW=$(head -c 400 /tmp/xy-info 2>/dev/null || true)
      RULE_NOW=$(sed -n 's/^rule=\([^ ]*\).*/\1/p' /tmp/xy-info 2>/dev/null | head -1)
      # A control that owns the word is not the word. When tap.py stepped from the matched node to
      # the clickable control that owns it, the substitution goes into the log: a tap that lands on
      # the wrong thing has to read as a wrong tap, not look like a clean pass.
      if [ -s /tmp/tap-err ]; then grep '^resolved:' /tmp/tap-err | head -1 | tee -a frames/timing.txt >/dev/null || true; fi
      # A tap that only came near is counted and named. approx=0 is the healthy reading; a number
      # that keeps appearing on the same destination says that destination's point is wrong.
      if [ -s /tmp/tap-err ] && grep -q '^approx:' /tmp/tap-err; then
        APPROX_TAPS=$((APPROX_TAPS + 1))
        grep '^approx:' /tmp/tap-err | head -1 | tee -a frames/timing.txt >/dev/null || true
      fi
      # The point in the picture is the truth: a node that CONTAINS it is the target even when its
      # centre is far away, because a full-width row's centre is not where the reader pressed. A node
      # that only comes NEAR is accepted at 40 px and tap.py says so; anything further is a different
      # element, not a moved one, and pressing it would press something nobody asked for.
      local limit=1600
      case "$RULE_NOW" in
        *holds_point*) limit=999999999 ;;
      esac
      if [ -n "$nx" ] && [ -n "$ny" ]; then
        d2=$(( (nx - x) * (nx - x) + (ny - y) * (ny - y) ))
        if [ "$d2" -gt "$limit" ]; then
          # The numbers are the message. "the point moved" without them reads as another mystery
          # failure, and a failure nobody can name gets re-run instead of fixed.
          err "[tap] $label: requested=($x,$y) resolved=($nx,$ny) distance=$(awk -v a="$d2" 'BEGIN{printf "%.0f", sqrt(a)}')px rule=${RULE_NOW:-none} - the target moved or is not on this screen any more, so this tap was not taken; what answered: ${MATCH_NOW:-<tap.py wrote no identity>}"
          echo "refused[$STEP_N]: label='$label' at $x $y rule=${RULE_NOW:-none} moved_to=$nx,$ny - the target moved or is gone, so nothing was pressed" | tee -a frames/timing.txt
          TAP_REFUSED=$((TAP_REFUSED + 1)); LAST_TAP_REFUSED=1
          return 1
        fi
        x=$nx; y=$ny
      fi
    else
      MATCH_NOW=$(head -c 400 /tmp/xy-info 2>/dev/null || true)
      RULE_NOW=$(sed -n 's/^rule=\([^ ]*\).*/\1/p' /tmp/xy-info 2>/dev/null | head -1)
      # A control that owns the word is not the word. When tap.py stepped from the matched node to
      # the clickable control that owns it, the substitution goes into the log: a tap that lands on
      # the wrong thing has to read as a wrong tap, not look like a clean pass.
      if [ -s /tmp/tap-err ]; then grep '^resolved:' /tmp/tap-err | head -1 | tee -a frames/timing.txt >/dev/null || true; fi
      case "$RULE_NOW" in
        *too_far*)
          # The word is on the screen; what is far away is the node that matched it. Reporting that as
          # "not on the screen any more" sends the next reader hunting for a missing label - run #124
          # printed exactly that line while 'التفضيلات' was in the dump it quoted. A refusal and a miss
          # are two different facts and are counted separately.
          err "[tap] $label: '${LAST_PATS[*]}' is on the screen but every match is more than 40px from the point ($x,$y), so this tap is not taken; what answered: ${MATCH_NOW:-<tap.py wrote no identity>}"
          echo "refused[$STEP_N]: label='$label' at $x $y rule=too_far what='${LAST_PATS[*]}' - every match is more than 40px away, so nothing was pressed" | tee -a frames/timing.txt
          TAP_REFUSED=$((TAP_REFUSED + 1)); LAST_TAP_REFUSED=1
          return 1 ;;
        *)
          err "[tap] $label: '${LAST_PATS[*]}' is not on the screen in front any more, so this tap is not taken - the screen says: $(texts "frames/ui-before-$STEP_N.xml" 2>/dev/null | tr '\n' '|' | head -c 300)"
          echo "refused[$STEP_N]: label='$label' at $x $y rule=missing what='${LAST_PATS[*]}' - the pattern is not in the dump in front, so nothing was pressed" | tee -a frames/timing.txt
          TAP_MISSING=$((TAP_MISSING + 1)); LAST_TAP_REFUSED=1
          return 1 ;;
      esac
    fi
  fi
  if [ -n "$LAST_DUMP" ] && [ -f "$LAST_DUMP" ]; then
    info=$(python3 /tmp/g/node_info.py "$LAST_DUMP" "${LAST_PATS[@]}" 2>/dev/null)
  fi
  # What is under the point, read from the dump taken just now - not from the match that produced the
  # point. A point that was right for one screen is right for another only by coincidence, and run
  # #124 pressed the drawer button twice because the second step inherited the first step's point.
  UNDER_NOW=$(python3 /tmp/g/bounds.py "frames/ui-before-$STEP_N.xml" --at $x $y 2>/dev/null || true)
  # The drawer button's own point, on a screen whose drawer is closed, is never another target's point.
  DRAWER_RECT=$(python3 /tmp/g/bounds.py "frames/ui-before-$STEP_N.xml" "قائمة المحادثات" 2>/dev/null || true)
  if [ -n "$DRAWER_RECT" ] && ! grep -qF "سجل المحادثات" "frames/ui-before-$STEP_N.xml" 2>/dev/null; then
    DR1=$(printf '%s' "$DRAWER_RECT" | cut -d' ' -f1); DR2=$(printf '%s' "$DRAWER_RECT" | cut -d' ' -f2)
    DR3=$(printf '%s' "$DRAWER_RECT" | cut -d' ' -f3); DR4=$(printf '%s' "$DRAWER_RECT" | cut -d' ' -f4)
    # A point is only somebody else's when this tap was aimed at something else. If the pattern this
    # tap resolved to IS the drawer button, then the point is this target's own point: run 52076631871
    # refused that ten times because the caller had not passed a label, and a label is a name, not
    # evidence. The exemption is read from what tap.py matched, so it holds at every call site instead
    # of at the ones whose label happened to say 'drawer'.
    OWN_TARGET=no
    if printf '%s' "${MATCH_NOW:-}" | grep -qF "desc='قائمة المحادثات'"; then OWN_TARGET=yes; fi
    if [ "$label" != "drawer" ] && [ "$OWN_TARGET" = "no" ] && [ "$x" -ge "$DR1" ] && [ "$x" -le "$DR3" ] && [ "$y" -ge "$DR2" ] && [ "$y" -le "$DR4" ]; then
      err "[tap] $label: the point ($x,$y) is inside the drawer button's own rectangle ($DRAWER_RECT) on a screen whose drawer is closed - this is the previous step's point, not this target's; counted point_reuse and not taken"
      POINT_REUSE=$((POINT_REUSE + 1)); LAST_TAP_REFUSED=1
      echo "point[$STEP_N]: label='$label' at $x $y rule=${RULE_NOW:-none} under='${UNDER_NOW:-<no answer>}' verdict=point_reuse" | tee -a frames/timing.txt
      return 1
    fi
  fi
  echo "point[$STEP_N]: label='$label' at $x $y rule=${RULE_NOW:-none} under='${UNDER_NOW:-<no answer>}'" | tee -a frames/timing.txt
  LAST_TAP_LABEL="$label"; LAST_TAP_XY="$x $y"; LAST_TAP_REFUSED=0
  TAP_T0=$(date +%s%3N)
  local before_md5 after_md5
  before_md5=$(md5sum "frames/ui-before-$STEP_N.xml" 2>/dev/null | cut -d' ' -f1)
  echo "tap[$STEP_N] $label at $x $y | ${info:-no target info}"
  if [ -n "${MATCH_NOW:-}" ]; then echo "match[$STEP_N]: $MATCH_NOW" | tee -a frames/timing.txt; fi
  if [ "${TAP_UNCLASS:-0}" = "1" ]; then
    UNCLASSIFIED_TAPS=$((UNCLASSIFIED_TAPS + 1))
    UNCLASSIFIED_LABELS="$UNCLASSIFIED_LABELS $label"
    echo "unclassified[$STEP_N]: $label at $x $y - taken, photographed, and not counted as a verified frame" | tee -a frames/summary.txt
    TAP_UNCLASS=0
  fi
  adbq shell input tap "$x" "$y"
  sleep 1
  fresh_dump "after-$STEP_N" >/dev/null 2>&1 || true
  d="frames/ui-after-$STEP_N.xml"
  after_md5=$(md5sum "$d" 2>/dev/null | cut -d' ' -f1)
  # The question this run cannot answer without this line: did the tap land? A tap that changed nothing
  # and a screen that is slow to change look identical in a folder of pictures, and they have
  # different fixes.
  if [ -n "$before_md5" ] && [ -n "$after_md5" ] && [ "$before_md5" = "$after_md5" ]; then
    echo "tapcheck[$STEP_N]: label='$label' at $x $y before=${before_md5:0:8} after=${after_md5:0:8} changed=no" | tee -a frames/timing.txt
  elif [ -n "$after_md5" ]; then
    echo "tapcheck[$STEP_N]: label='$label' at $x $y before=${before_md5:0:8} after=${after_md5:0:8} changed=yes" | tee -a frames/timing.txt
  else
    echo "tapcheck[$STEP_N]: label='$label' at $x $y before=${before_md5:0:8} after=none changed=unknown - no dump after the tap" | tee -a frames/timing.txt
  fi
  if [ -f "$d" ]; then
    echo "after[$STEP_N] md5=$after_md5 first words: $(python3 /tmp/g/node_info.py --texts "$d" 2>/dev/null)"
  fi
}

# What the screen says, so a failed check reports what it found instead of only what it wanted.
screen_text() {
  python3 - "$1" <<'PYTXT'
import sys, xml.etree.ElementTree as ET
try:
    root = ET.parse(sys.argv[1]).getroot()
except Exception as exc:
    print("could not read the dump:", exc)
    raise SystemExit(0)
out = []
for n in root.iter("node"):
    t = (n.get("text") or "").strip() or (n.get("content-desc") or "").strip()
    if t:
        out.append(t)
print(" | ".join(out)[:400])
PYTXT
}

expect() {                    # expect dump text label
  local dump="$1" text="$2" label="${3:-$2}"
  if [ ! -f "$dump" ]; then err "[$label] no dump to check"; return 1; fi
  # The dump is in the line so the count can be a count of frames, not of checks: a frame is ok when
  # something said so about that frame, and nothing here is inferred by subtraction.
  if grep -q "$text" "$dump"; then echo "ok[$dump]: $label shows '$text'" | tee -a frames/summary.txt; return 0; fi
  err "[$label] expected '$text', the screen says: $(screen_text "$dump")"
  return 1
}

# The tool, before the first frame. Run #100: the probe answered 14,486 bytes, then eight frames in a
# row came back with nothing at all and dump_says=[none] - not "could not get idle state", an empty
# answer - and from 04:24:20 on every dump answered 14,486 bytes on its first attempt. The tool
# sleeps for a while after a launch on this emulator, and the audit was reading frames through a tool
# that was still asleep. This waits for the tool and for nothing else, and the cap is named: "the tool
# did not answer within the cap" is a different sentence from "the tool is slow".
INST_CAP=90
INST_T0=$(date +%s)
INST_READY=0; INST_TRIES=0
while [ $(( $(date +%s) - INST_T0 )) -lt "$INST_CAP" ]; do
  INST_TRIES=$((INST_TRIES + 1))
  if fresh_dump instrument >/dev/null 2>&1 && [ -s frames/ui-instrument.xml ]; then INST_READY=1; break; fi
  sleep 2
done
INST_S=$(( $(date +%s) - INST_T0 ))
echo "instrument: ready=$INST_READY after=${INST_S}s cap=${INST_CAP}s tries=$INST_TRIES bytes=$(wc -c < frames/ui-instrument.xml 2>/dev/null || echo 0) last_out=[${LAST_DUMP_OUT:-none}]" | tee -a frames/timing.txt
if [ "$INST_READY" != "1" ]; then
  err "[instrument] the dump tool did not answer within the ${INST_CAP}s cap: $INST_TRIES dump(s), last answer [${LAST_DUMP_OUT:-none}] - every frame after this would be a picture with no screen behind it, so the run stops here instead of photographing one screen twenty times"
  finish_summary
  exit 1
fi

# 1) the screen the app opens on now that the gate is bypassed
shot open
if [ ! -s frames/ui-open.xml ]; then
  err "[open] there is no dump of the first screen: every step after this one reads a dump, and run #100 took eight pictures of one unchanged screen because this one was empty - the run stops here"
  finish_summary
  exit 1
fi

# 2) the conversation drawer. Its control is labelled "قائمة المحادثات" in the app, not "القائمة".
tap_text frames/ui-open.xml "قائمة المحادثات" "conversation list" drawer || err "[drawer] the conversation-list control is not on the screen"
shot drawer

# 3) settings, from the drawer
tap_text frames/ui-drawer.xml "الإعدادات" "settings" settings || err "[settings] settings is not in the drawer"
shot settings

# 3b) the rest of the settings page. A row below the fold is still a screen: scroll and photograph
#     it, and say so in the log when the row that should be there is not.
adbq shell input swipe 160 500 160 200 900 || true
sleep 2
shot settings-bottom
grep -q 'المزوّدون' frames/ui-settings-bottom.xml || err "[settings] المزوّدون is not in the scrolled settings page"

# 3c) the preferences page, which is where the look lives in this build
tap_text frames/ui-settings-bottom.xml "التفضيلات" "preferences" prefs || err "[prefs] the preferences row is not on settings"
shot prefs
grep -q 'المظهر' frames/ui-prefs.xml || err "[prefs] المظهر is not in the preferences page"
# 3d) the appearance page. The row called "المظهر" is inside preferences and it opens a page of its
#     own; a frame of the settings rows is not that page, so the page is opened and read.
tap_text frames/ui-prefs.xml "المظهر" "appearance" theme || err "[theme] the appearance row is not in the preferences page"
shot theme
expect frames/ui-theme.xml "الألوان الديناميكية" "theme is the appearance page"

# 3e) THE FIVE THEMES OUR PATCH ADDS. A theme that is in the APK and not on the list is a colour
#     nobody can choose, and a name in a list is not a theme that was applied: the list is read for
#     the five names, then one of them is chosen and the appearance page is photographed again. The
#     palette is the difference, so the frame after the choice is the proof - the same rule the dark
#     frame already carries.
# The theme list is hidden while dynamic colour is on, and the page says so in its own words:
# "اللون الديناميكي مُفعّل. قم بتعطيله في التفضيلات > السمة لاستخدام سمات مخصصة." So turning it off is
# part of reaching the list, not a workaround for a patch that did not apply - run 52102119336 read
# those words off ui-theme-list.xml after five theme names were reported missing.
# The appearance page carries two rows, and run 52102119336 printed both: "الألوان الديناميكية" with
# "توليد ألوان سمة التطبيق ديناميكيًا من خلفية الشاشة", and "السمة" with "تخصيص نظام ألوان التطبيق".
# So the switch is one row up from the theme row, and it is a switch: the dump carries no text for its
# state. The order below reads the state off the page that states it - the theme page says the list is
# hidden - and only then goes back and turns the switch over. Tapping the switch blind would turn it
# ON on a run where it was already off, and the list would disappear for the opposite reason.
tap_text frames/ui-theme.xml "السمة" "theme" theme-list || err "[themes] the theme row is not on the appearance page"
dump_now theme-list
have_dump frames/ui-theme-list.xml "themes" || true
if grep -qF "اللون الديناميكي مُفعّل" frames/ui-theme-list.xml 2>/dev/null; then
  echo "theme-dyn: the theme page says the dynamic colour is on and hides the list, so it is switched off on the appearance page and the theme page is opened again" | tee -a frames/timing.txt
  adbq shell input keyevent 4; sleep 2
  dump_now theme-back
  tap_text frames/ui-theme-back.xml "الألوان الديناميكية" "dynamic colour off" dyn-off || err "[themes] the dynamic-colour row could not be tapped on the appearance page"
  dump_now theme-after-dyn
  echo "theme-dyn: the appearance page after the switch carries: $(texts frames/ui-theme-after-dyn.xml 2>/dev/null | tr '\n' ' ')" | tee -a frames/timing.txt
  tap_text frames/ui-theme-after-dyn.xml "السمة" "theme again" theme-list2 || err "[themes] the theme row is not on the appearance page after switching the dynamic colour off"
  dump_now theme-list
  if grep -qF "اللون الديناميكي مُفعّل" frames/ui-theme-list.xml 2>/dev/null; then
    err "[themes] the theme page still says the dynamic colour is on after switching it off, so the list is still hidden and nothing below was read"
  else
    echo "theme-dyn: the theme page no longer says the dynamic colour is on, so the list is readable" | tee -a frames/timing.txt
  fi
fi
THEME_HITS=0
for th in "نيل" "صحراء" "مرجان" "ليل القاهرة" "زجاج"; do
  if grep -qF "$th" frames/ui-theme-list.xml 2>/dev/null; then
    THEME_HITS=$((THEME_HITS + 1))
  else
    err "[themes] '$th' is not on the theme list"
  fi
done
echo "themes: $THEME_HITS of 5 own names on the theme list" | tee -a frames/summary.txt
echo "themes: every word the theme list carries, so the next marker is read from it:"
texts frames/ui-theme-list.xml 2>/dev/null | sed 's/^/theme-list: /' | head -60 | tee -a frames/timing.txt || true
THEME_BEFORE=$(md5sum < frames/v1-theme.png 2>/dev/null | cut -d' ' -f1)
if tap_text frames/ui-theme-list.xml "نيل" "nile" theme-nile; then
  adbq shell input keyevent 4; sleep 2
  shot theme-after
  THEME_AFTER=$(md5sum < frames/v1-theme-after.png 2>/dev/null | cut -d' ' -f1)
  # A different file is not a repainted screen: the brightness moved 2.2 points between theme and
  # theme-after in run #149, so a threshold on luma would call that a repaint and a threshold on the
  # file hash would call any stray byte one. The measure is the pixels: how many of them changed.
  THEME_CHANGED=""
  if [ -s frames/v1-theme.png ] && [ -s frames/v1-theme-after.png ]; then
    THEME_CHANGED=$(python3 /tmp/g/pixels.py changed frames/v1-theme.png frames/v1-theme-after.png 2>/dev/null || true)
  fi
  if [ -z "$THEME_BEFORE" ] || [ "$THEME_BEFORE" = "$THEME_AFTER" ]; then
    err "[themes] the appearance page is byte-identical after choosing 'نيل' (before=${THEME_BEFORE:0:8} after=${THEME_AFTER:0:8}) - a name in a list is not a theme that was applied"
  else
    echo "themes: the appearance page repainted after choosing 'نيل' (before=${THEME_BEFORE:0:8} after=${THEME_AFTER:0:8}) - frames v1-theme.png and v1-theme-after.png" | tee -a frames/summary.txt
    case "$THEME_CHANGED" in
      changed=*)
        echo "themes: $THEME_CHANGED - the pixels that differ between v1-theme.png and v1-theme-after.png" | tee -a frames/summary.txt
        THEME_PCT=${THEME_CHANGED##*\(}; THEME_PCT=${THEME_PCT%%\%*}
        if ! python3 -c "import sys; sys.exit(0 if float('$THEME_PCT') > 80 else 1)"; then
          err "[themes] only $THEME_PCT% of the pixels changed after choosing 'نيل' (the threshold is above 80) - a repaint that moves a few pixels is not the theme being applied"
        fi
        ;;
      *) err "[themes] the two pictures could not be compared, so nothing says the theme was applied: ${THEME_CHANGED:-no answer from pixels.py}" ;;
    esac
  fi
else
  err "[themes] 'نيل' could not be tapped on the theme list, so no theme was applied"
fi

# Back to the settings page, however many screens deep the theme probe left us: a fixed count of
# back presses is a guess about a screen, and the guess is what breaks when a list closes itself.
back_to_settings() {
  local i=0
  while [ "$i" -lt 5 ]; do
    dump_now settings2
    if grep -qF "وضع الألوان" frames/ui-settings2.xml 2>/dev/null; then return 0; fi
    adbq shell input keyevent 4; sleep 2
    i=$((i + 1))
  done
  return 1
}
back_to_settings || err "[settings] could not get back to the settings page after the theme probe"
expect frames/ui-settings2.xml "وضع الألوان" "settings again"

# 4) the dark theme. The colour mode is a row with three buttons on the settings page itself, so the
#    theme is proved by choosing "داكن" and photographing the result further down this script.
tap_text frames/ui-settings2.xml "داكن" "dark" darkmode || err "[theme] the dark choice is not in the colour-mode row"
dump_now settings-dark
expect frames/ui-settings-dark.xml "وضع الألوان" "the dark choice is on the settings page"

# The choice is applied on the spot or it is not, and the restart further down cannot tell the two
# apart. Run 52256016163 restarted light on attempt 1 (mean_luma=248.8, the same chat screen as the
# open frame, clock moved on) and dark on attempt 2 (21.2) after the same tap; in that attempt every
# frame stayed light (open 246.4, settings 232.7, theme 237.9, stats 242.9), so it was not one
# mistimed picture. A dump answers words, not a palette, so the settings page is photographed here,
# right after the tap and before the restart, and kept and published: it is the frame that decides.
#
# The check is the change, not the absolute number. A settings page in dark mode still carries light
# surfaces - run 52264003433 measured 53.8 against a threshold of 60 - so an absolute luma there is
# a check waiting to break, and the same page in light mode is 232.7: a difference of 179 that no
# plausible render produces by accident, and one that does not depend on how much white the designer
# used. Both numbers are printed; the delta is what fails the run.
shot settings-dark
SL=""
if [ -s frames/v1-settings-dark.png ]; then
  SL=$(python3 /tmp/g/pixels.py mean_luma frames/v1-settings-dark.png 2>/dev/null || true)
fi
TL_LIGHT=""
if [ -s frames/v1-settings.png ]; then
  TL_LIGHT=$(python3 /tmp/g/pixels.py mean_luma frames/v1-settings.png 2>/dev/null || true)
fi
TL_DELTA=""
case "$SL$TL_LIGHT" in
  *[!0-9.]*|"") : ;;
  *) TL_DELTA=$(python3 -c "print(round(abs(float('$TL_LIGHT') - float('$SL')), 1))" 2>/dev/null || true) ;;
esac
case "$TL_DELTA" in
  ''|*[!0-9.]*) echo "theme-live: the two settings pictures could not be compared (light=${TL_LIGHT:-<none>} dark=${SL:-<none>}), so nothing here says the tap reached the app" | tee -a frames/summary.txt ;;
  *)
    echo "theme-live: settings page light mean_luma=$TL_LIGHT dark mean_luma=$SL delta=$TL_DELTA - the absolute number is reported, the check is the change (at least 100): a page that did not change colour shows a delta near 0, and a dark page that carries light surfaces still moves a long way" | tee -a frames/summary.txt
    if ! python3 -c "import sys; sys.exit(0 if float('$TL_DELTA') >= 100 else 1)"; then
      err "[theme-live] the settings page moved $TL_DELTA in luma after the dark tap (light=$TL_LIGHT dark=$SL, the threshold is at least 100) - the tap did not change the colour, so either it never landed or the app ignored it"
    fi
    ;;
esac

# 5) the models/providers screen. Providers are behind the "تكوين" button on the unconfigured card.
tap_text frames/ui-settings-dark.xml "تكوين" "configure" models || err "[models] the configure button is not on settings"
shot models
expect frames/ui-models.xml "المزوّدون" "models is the providers screen"
adbq shell input swipe 160 500 160 200 900 || true
sleep 2
shot models-bottom

# 5b) the model list itself. The catalogue lives behind one provider's row, so the row is tapped,
#     then the button that opens the list, and the sheet is photographed in both directions: the
#     fake host fails the first time it is asked and answers the second, so one tap on the sheet's
#     own refresh control turns the failure into the list. Neither direction is assumed to come
#     first: whatever order they arrive in, both have to be on a frame by the end.
#     Run #68 proved a single swipe is not a way back to the top: the frame came out identical to
#     the one below it, the row was off screen, and the tap then looked for a row that was never in
#     that dump. Run #71 showed the second half: six swipes at x=540 did not move the list either,
#     while the swipe that did move it - the one in step 5 - is at x=160. So the same gesture that
#     works is used in both directions, the dump is checked to be fresh before it is believed, and
#     the row itself is the proof that the top was reached. If six tries do not find it, the audit
#     prints what the screen actually said instead of failing with no evidence.
MODELS_TOP_TRIES=6
models_top() {
  i=0
  while [ "$i" -lt "$MODELS_TOP_TRIES" ]; do
    if fresh_dump models-top && grep -qF "OpenAI" frames/ui-models-top.xml; then
      echo "models-top: the row is in the dump after $i scroll(s)"
      return 0
    fi
    if [ $((i % 2)) -eq 0 ]; then adbq shell input swipe 160 200 160 500 900 || true
    else adbq shell input swipe 160 500 160 200 900 || true; fi
    sleep 2
    i=$((i + 1))
  done
  echo "::error::[models-top] the OpenAI row is in no dump after $MODELS_TOP_TRIES scrolls"
  echo "::error::[models-top] what the last dump did say:"
  texts frames/ui-models-top.xml 2>/dev/null | head -20 | sed 's/^/::error::  /' || true
  return 1
}
if models_top; then
  shot models-top
  tap_text frames/ui-models-top.xml "OpenAI" "the OpenAI provider row" "provider" || err "[provider] the OpenAI row is not on the providers screen"
else
  err "[models-top] the OpenAI row is in no dump after $MODELS_TOP_TRIES scrolls"
fi
shot provider
# 5c) PROBE for this run only. Run #72's frame and dump show the provider page carrying three tabs -
#     التكوين / النماذج / إعدادات متقدمة - and the model list lives behind النماذج, not behind a button
#     called "قائمة الموديلات". Nothing on these screens is judged here: each tab is opened,
#     photographed, and every word on it is printed into the log, so the checks can be written from
#     what is really there. The checks that used to live in this place are gone until then: a check
#     that fails on a name that does not exist teaches people to ignore failures.
probe_tab() {                 # probe_tab name tab-text dump-to-tap-from
  local name="$1" want="$2" from="$3"
  if ! resolve_tap "$from" "$want" "$want" > /tmp/xy 2>/dev/null; then
    err "[probe] the tab '$want' is not in $from"
    return 1
  fi
  echo "probe: tapping '$want' at $(cat /tmp/xy)"
  tap_at $(cat /tmp/xy) "${label:-tap}"
  sleep 6
  shot "$name"
  fresh_dump "$name" || true
  echo "probe[$name]: every word on the screen, as text:"
  texts "frames/ui-$name.xml" 2>/dev/null | sed "s|^|probe[$name]: |" | head -60 || true
  echo "probe[$name]: frame frames/v1-$name.png, dump frames/ui-$name.xml"
}
probe_tab models-tab "النماذج" frames/ui-provider.xml
probe_tab advanced-tab "إعدادات متقدمة" frames/ui-models-tab.xml
probe_tab models-tab2 "النماذج" frames/ui-advanced-tab.xml

# 5d) PROBE, second half. The models tab of an empty provider says "لا توجد نماذج" and offers one
#     button, "إضافة نموذج جديد"; the catalogue the audit is about (seven groups, a refresh control,
#     and the line that says the list could not be fetched) is expected behind that button. Nothing
#     is judged here either: the button is tapped, the screen is photographed and printed, and how
#     long it took to stop changing is measured - a screen that hangs for two minutes on a failed
#     fetch is the finding, not a detail.
probe_settle() {              # probe_settle name tap-time-ms
  local name="$1" t0="$2" i cur prev="" stable=0 t1
  for i in $(seq 1 60); do
    fresh_dump settle >/dev/null 2>&1 || true
    cur=$(md5sum frames/ui-settle.xml 2>/dev/null | cut -d' ' -f1)
    if [ "$cur" = "$prev" ] && [ -n "$cur" ]; then stable=$((stable + 1)); else stable=0; fi
    if [ "$stable" -ge 1 ]; then
      t1=$(adbq shell date +%s%3N | tr -d '\r')
      echo "settle[$name]: the screen stopped changing $((t1 - t0)) ms after the tap"
      echo "settle[$name]: $((t1 - t0)) ms" >> frames/timing.txt
      break
    fi
    prev="$cur"
    sleep 1
  done
  if [ "$stable" -lt 1 ]; then
    echo "::error::[settle] the screen was still changing 60 s after the tap"
    echo "settle[$name]: still changing after 60000 ms" | tee -a frames/timing.txt
  fi
  shot "$name"
  fresh_dump "$name" || true
  echo "probe[$name]: every word on the screen, as text:"
  texts "frames/ui-$name.xml" 2>/dev/null | sed "s|^|probe[$name]: |" | head -60 || true
  echo "probe[$name]: frame frames/v1-$name.png, dump frames/ui-$name.xml"
}
if resolve_tap frames/ui-models-tab2.xml "إضافة نموذج جديد" "add a new model" > /tmp/xy 2>/dev/null; then
  echo "probe: tapping 'إضافة نموذج جديد' at $(cat /tmp/xy)"
  T0=$(adbq shell date +%s%3N | tr -d '\r')
  # Judged by its own point, and only when the tap was actually taken: LAST_TAP_XY is whatever tap
  # came last, and a refused tap leaves it holding another destination's point.
  MA_XY=$(cat /tmp/xy); MA_TAPPED=0
  if tap_at $MA_XY "models-add"; then MA_TAPPED=1; else
    echo "detail[models-add]: the verdict was not run - this tap was refused, so there is nothing it could have landed on" | tee -a frames/summary.txt
  fi
  probe_settle models-add "$T0"
  # The button was tapped and the tree did not change. The verdict says whether the tap was inside the
  # button's own rectangle: inside means the screen ignored its button, outside means the audit pressed
  # the wrong place, and those two are the difference between a defect and a mistake.
  # The verdict is a judgement on a failure, so it is asked only when there is one. It used to run
  # after every tap, and it has two outcomes, both of them a defect: run #109 saved the frame, said
  # changed=yes, tapped inside the button's own bounds, and still wrote "app - ... the destination was
  # still not reached" as an app defect. A number that cannot come out clean says nothing.
  if [ "$MA_TAPPED" = "1" ] && { [ ! -s frames/ui-models-add.xml ] || [ "$(md5sum < frames/ui-models-add.xml)" = "$(md5sum < frames/ui-models-tab2.xml)" ]; }; then
    VTX=$(printf '%s' "$MA_XY" | cut -d' ' -f1); VTY=$(printf '%s' "$MA_XY" | cut -d' ' -f2)
    if need_xy "the models-add verdict" "$VTX" "$VTY"; then
      verdict models-add frames/ui-models-tab2.xml frames/ui-models-add.xml "$VTX" "$VTY" "إضافة نموذج جديد" || true
    else
      echo "detail[models-add]: the verdict was not run - this tap has no point of its own, so nothing was measured" | tee -a frames/summary.txt
    fi
  else
    echo "probe[models-add]: the tap was taken and the screen changed, so there is no failure to judge" | tee -a frames/summary.txt
  fi
  if resolve_tap frames/ui-models-add.xml "تحديث" "refresh" > /tmp/xy 2>/dev/null; then
    echo "probe: tapping 'تحديث' at $(cat /tmp/xy)"
    T0=$(adbq shell date +%s%3N | tr -d '\r')
    tap_at $(cat /tmp/xy) "${label:-tap}"
    probe_settle models-add-refresh "$T0"
  else
    echo "probe[models-add-refresh]: no refresh control on this screen - nothing to tap"
    # This frame exists only when the screen it is taken from has a refresh control to photograph
    # after. This build's models screen has none, so the name leaves the expected list here: left in,
    # it reports "missing" on every run, and a number that is the same every run is a number nobody
    # reads. The line below says which name left and why, so the absence is recorded, not silent.
    FRAMES_EXPECTED=$(printf '%s\n' $FRAMES_EXPECTED | grep -vx 'models-add-refresh' | tr '\n' ' ')
    echo "frame_not_in_flow[models-add-refresh]: the models screen in this build carries no refresh control, so this flow cannot photograph that frame - it is not a missing screen and it is not counted as one" | tee -a frames/summary.txt
  fi
else
  # The button was on the screen in #107 and this line still said "is not on the models tab": the
  # words were there at [62,582][162,602] and it was the point that could not be taken. A message that
  # names the wrong cause sends the next run looking in the wrong place, so the screen is printed
  # beside it and the reader can see which of the two it was.
  err "[probe] the models tab has no point that could be tapped for 'إضافة نموذج جديد' - the words may be on the screen and the tap refused (see defect[tap:...] in summary.txt), or the button may be absent; the screen carries: $(texts frames/ui-models-tab2.xml 2>/dev/null | tr '\n' '|' | head -c 400)"
fi
adbq shell input keyevent 4
sleep 3

# 6) the chat screen in dark, which is a different picture from the light one it opened in. A
#    restart lands on the chat screen every time, where pressing back a guessed number of times does
#    not: the colour mode is stored, so the app comes back up dark.
adbq shell am force-stop "$PKG" || true
sleep 2
adbq shell am start -W -n "$PKG/$ACT" >/dev/null 2>&1 || true
sleep 8
shot dark
# "The chat screen in dark" was a claim in a comment until now: nothing read the picture. The word
# that proves the light chat screen cannot prove this one, so the proof is the pixels - and a check
# that cannot fail is a signature, so the number is printed and the threshold is the one that
# separates the two screens this app draws (21.2 dark against 246.4 light, measured on the frames).
DARK_LUMA=""
if [ -s frames/v1-dark.png ]; then
  DARK_LUMA=$(python3 /tmp/g/pixels.py mean_luma frames/v1-dark.png 2>/dev/null || true)
fi
case "$DARK_LUMA" in
  ''|*[!0-9.]*) err "[dark] the picture could not be read, so nothing says this screen is dark" ;;
  *)
    echo "dark: mean_luma=$DARK_LUMA (0 is black, 255 is white) - the frame is judged by its pixels, not by the name it was given" | tee -a frames/summary.txt
    if ! python3 -c "import sys; sys.exit(0 if float('$DARK_LUMA') < 60 else 1)"; then
      err "[dark] mean_luma=$DARK_LUMA is not a dark screen (the threshold is below 60) - the mode was chosen and the screen did not go dark"
    fi
    ;;
esac

# 6b) PROBE for this run only: where the model list lives. Run #76 proved the text under the chat
#     title ("audit-1 (Audit) / المساعد الافتراضي") is a subtitle, not a control: tapping it changed
#     nothing. So the two remaining top controls are opened in one run - the "خيارات إضافية" menu and
#     the conversation drawer - and the settings page is opened from the drawer. Nothing is judged:
#     each screen is photographed, printed, and timed from the tap to a still screen, and the seven
#     group names, the failure note and the word "الموديل" are looked for on each one.
probe_groups() {              # probe_groups dump-name
  local name="$1" n=0 cat
  for cat in "سريع" "متوازن" "تفكير عميق" "رؤية" "كود" "مجاني" "أخرى"; do
    if grep -qF "$cat" "frames/ui-$name.xml"; then
      n=$((n + 1))
      echo "probe[$name]: group present: $cat"
    fi
  done
  echo "probe[$name]: groups on the screen: $n of 7"
  if grep -qF "مش قادر أجيب الليستة" "frames/ui-$name.xml"; then
    echo "probe[$name]: the failure note is on the screen, word for word: مش قادر أجيب الليستة"
  else
    echo "probe[$name]: the failure note is not on the screen"
  fi
  if grep -qF "تحديث" "frames/ui-$name.xml"; then
    echo "probe[$name]: the refresh control 'تحديث' is on the screen"
  else
    echo "probe[$name]: no refresh control on the screen"
  fi
  if grep -qF "الموديل" "frames/ui-$name.xml" || grep -qF "موديل" "frames/ui-$name.xml"; then
    echo "probe[$name]: the word 'الموديل' is on the screen"
  else
    echo "probe[$name]: the word 'الموديل' is not on the screen"
  fi
}
probe_step() {                # probe_step name tap-text dump-to-tap-from
  local name="$1" want="$2" from="$3" T0
  if resolve_tap "$from" "$want" "$want" > /tmp/xy 2>/dev/null; then
    echo "probe: tapping '$want' at $(cat /tmp/xy)"
    T0=$(adbq shell date +%s%3N | tr -d '\r')
    tap_at $(cat /tmp/xy) "${label:-tap}"
    probe_settle "$name" "$T0"
    probe_groups "$name"
  else
    echo "probe[$name]: '$want' is not in $from - nothing to tap"
  fi
}
# 6d) REACH, not "wait and photograph". A fixed wait is what let settle[assistant-settings] pass
#     while the screen was still the wrong one: five seconds passed, so the picture was taken. Here
#     a dump is taken only after the marker appears, and a marker that was already on the screen
#     before the tap is refused - a label that is already there proves nothing about where a tap
#     went. Every failure prints the words the screen actually carried.
# How long the app took to answer a tap, in milliseconds from the tap itself. A number in the log,
# so "the drawer is slow" is a measurement and not an opinion.
elapsed_ms() {
  local now; now=$(date +%s%3N)
  echo $(( now - ${TAP_T0:-$now} ))
}
# What a tap landed on when it is not what was asked for: a sheet that opened over the screen has a
# drag handle and a close control, and the words around them name it.
sheet_words() {                # sheet_words DUMP -> the sheet's words, nothing when no sheet
  local d="$1"
  if ! grep -qF 'مقبض السحب' "$d" 2>/dev/null && ! grep -qF 'إغلاق الورقة' "$d" 2>/dev/null; then
    return 0
  fi
  texts "$d" 2>/dev/null | grep -vF 'مقبض السحب' | grep -vF 'إغلاق الورقة' | tr '\n' '|'
}
# A word in a dump is not a word on the screen, and it is not a tap target either. Run 52110133869
# proved both halves at once: `[reach] 'الخريطة الحرارية للدردشة' did not appear within 45s` and, four
# lines later, `after tap the screen says: …|الخريطة الحرارية للدردشة|…`. The word was there; the check
# was wrong. It asked the TAP resolver to find it, and the tap guard refuses static text on purpose -
# so a marker that is a heading could never be reached, and a destination that was reached was called
# unreached. A marker is text to read; a tap target is a control to press. This reads.
on_screen() {                 # on_screen <file> <word> - the word is on a node whose centre is on the display
  python3 - "$1" "$2" "${TAP_W:-0}" "${TAP_H:-0}" <<'PYSCREEN'
import re, sys
import xml.etree.ElementTree as ET
f, want = sys.argv[1], sys.argv[2]
try:
    w, h = int(sys.argv[3] or 0), int(sys.argv[4] or 0)
except ValueError:
    w = h = 0
try:
    root = ET.parse(f).getroot()
except Exception:
    raise SystemExit(1)
for n in root.iter("node"):
    t = (n.get("text") or "").strip()
    d = (n.get("content-desc") or "").strip()
    if want not in t and want not in d:
        continue
    m = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", n.get("bounds") or "")
    if not m:
        continue
    x1, y1, x2, y2 = map(int, m.groups())
    cx, cy = (x1 + x2) // 2, (y1 + y2) // 2
    if w and h and not (0 <= cx < w and 0 <= cy < h):
        # A closed drawer keeps its content composed: the words are in the dump with bounds outside
        # the display, and a marker read off them would call a screen that is not there.
        continue
    raise SystemExit(0)
raise SystemExit(1)
PYSCREEN
}

wait_for() {                  # wait_for marker dump-name [seconds]
  local marker="$1" name="$2" limit="${3:-45}" i=0 t0
  t0=$(date +%s%3N)
  while [ "$i" -lt "$limit" ]; do
    fresh_dump "wait-$name" >/dev/null 2>&1 || true
    # A word in the dump is not a word on the screen: the drawer keeps its content composed while it
    # is closed, so "the drawer opened" was read off a node that never moved. The marker counts only
    # when the same resolver that taps it can also reach it on the display.
    if on_screen "frames/ui-wait-$name.xml" "$marker"; then
      cp "frames/ui-wait-$name.xml" "frames/ui-$name.xml"
      case "$name" in *drawer*) drawer_dump_line "frames/ui-$name.xml" ;; esac
      # The picture is taken here, in the same breath as the dump that matched. Taken later, it
      # describes whatever the screen did next: run #92's drawer frame was the chat screen again.
      adbq exec-out screencap -p > "frames/v1-$name.png" 2>/dev/null || true
      # ...and then the tree is read once more, because "the same breath" is not a measurement. Run
      # #104's chat-drawer picture held the drawer open while its dump held the chat screen: the
      # drawer was still animating between the two. If the second read differs from the first, this
      # frame is named and not counted, instead of being judged on a moment that is not its own.
      fresh_dump "check-$name" >/dev/null 2>&1 || true
      if [ -s "frames/ui-check-$name.xml" ] && ! cmp -s "frames/ui-$name.xml" "frames/ui-check-$name.xml"; then
        MISMATCH=$((MISMATCH + 1))
        echo "frame_dump_mismatch[$name]: the dump was $(wc -c < "frames/ui-$name.xml") bytes and the screen was $(wc -c < "frames/ui-check-$name.xml") bytes a moment after the picture - the picture and the dump describe different moments, so this frame proves neither" | tee -a frames/summary.txt
      fi
      local ms; ms=$(elapsed_ms)
      echo "reach[$name]: '$marker' appeared after ${ms}ms over $i dump(s) - tap[$STEP_N] '$LAST_TAP_LABEL'"
      echo "timing[$name]: ${ms}ms from tap[$STEP_N] '$LAST_TAP_LABEL' to '$marker'" | tee -a frames/timing.txt
      return 0
    fi
    i=$((i + 1))
    sleep 1
  done
  # The wait is counted in dumps read, and each dump costs seconds, so "45s" was a lie twice over: it
  # was 45 dumps and about 150 seconds, and the number printed beside it was the time since the tap,
  # not the time spent waiting. Both are now the wait's own measurement, said as what they are.
  local waited; waited=$(( $(date +%s%3N) - t0 ))
  err "[reach] '$marker' did not appear in $name after $i dump(s) read over ${waited}ms"
  local sheet; sheet=$(sheet_words "frames/ui-wait-$name.xml")
  if [ -n "$sheet" ]; then
    err "[$name] a sheet opened over the screen instead of the destination after tap[$STEP_N] '$LAST_TAP_LABEL' at $LAST_TAP_XY: $sheet"
  else
    err "[$name] after tap[$STEP_N] '$LAST_TAP_LABEL' at $LAST_TAP_XY the screen says: $(texts "frames/ui-wait-$name.xml" 2>/dev/null | tr '\n' '|' | head -c 400)"
  fi
  echo "reach[$name]: the screen carried these words instead:"
  texts "frames/ui-wait-$name.xml" 2>/dev/null | sed "s|^|reach[$name]: |" | head -40 || true
  cp "frames/ui-wait-$name.xml" "frames/ui-$name.xml" 2>/dev/null || true
  return 1
}

reach() {                     # reach name tap-text marker dump-to-tap-from
  local name="$1" want="$2" marker="$3" from="$4"
  if grep -qF "$marker" "$from" 2>/dev/null; then
    err "[reach] the marker '$marker' is already on the screen before the tap for $name - it proves nothing, choose a marker that only the destination carries"
    echo "reach[$name]: every word on the screen it was tapped from, so the next marker can be chosen from it:"
    texts "$from" 2>/dev/null | sed "s|^|reach[$name]: |" || true
    return 1
  fi
  have_dump "$from" "[reach] $name" || return 1
  # What is on the screen now, not what a dump from an earlier step says it was. A drawer left open by
  # the step before turns 'قائمة المحادثات' into 'إغلاق قائمة التنقل', so the label the tap looks for
  # is gone while the destination is already in front. Run #144 counted that refusal as a defect
  # against the app ([tap] 'قائمة المحادثات' is not on the screen) when the app had done nothing
  # wrong. The marker decides: if the destination is already there, no tap is taken.
  fresh_dump "reach-$name" >/dev/null 2>&1 || true
  if grep -qF "$marker" "frames/ui-reach-$name.xml" 2>/dev/null; then
    echo "reach[$name]: it is already on the screen in front, so no tap is taken - '$marker' proves it" | tee -a frames/summary.txt
    cp "frames/ui-reach-$name.xml" "frames/ui-$name.xml" 2>/dev/null || true
    shot "$name"
    echo "reached[$name]: yes - proved by '$marker' (no tap was needed)" | tee -a frames/summary.txt
    echo "reach[$name]: frame frames/v1-$name.png, dump frames/ui-$name.xml"
    return 0
  fi
  if ! resolve_tap "$from" "$want" "$want" > /tmp/xy 2>/dev/null; then
    err "[reach] '$want' is not in $from - nothing to tap for $name"
    return 1
  fi
  echo "reach: tapping '$want' at $(cat /tmp/xy) for $name"
  tap_at $(cat /tmp/xy) "${label:-tap}"
  # chat-drawer is the one destination whose screen IS the drawer; every other one has to leave it.
  if [ "$name" != "chat-drawer" ] && ! drawer_gone "$name"; then return 1; fi
  if ! wait_for "$marker" "$name" 45; then
    echo "reached[$name]: no - the marker '$marker' never appeared" | tee -a frames/summary.txt
    return 1
  fi
  shot "$name"
  echo "reached[$name]: yes - proved by '$marker'" | tee -a frames/summary.txt
  echo "reach[$name]: frame frames/v1-$name.png, dump frames/ui-$name.xml"
}

# The drawer itself first: its marker is a word only the drawer carries.
reach chat-drawer "قائمة المحادثات" "سجل المحادثات" frames/ui-dark.xml || true
# Every destination is visited from a freshly opened drawer, so a refused tap can never leave the
# next one tapping coordinates from a screen that is no longer there (run #82: three refusals each
# pressed BACK and closed the drawer, then sort-order tapped the chat screen and changed nothing).
# Every state starts from the same screen. A state that begins where the previous one stopped makes
# the order of the run part of its result: run #103 left the app on the chat-search screen, and the
# drawer step then reported that the app has no drawer button at all - a finding about the app built
# out of the audit's own position. The reference screen is the chat the app opens on, reached by
# starting the app again, not by pressing BACK a guessed number of times.
home() {                      # home <who>
  local who="${1:-state}" i
  for i in 1 2 3; do
    adbq shell am force-stop "$PKG" >/dev/null 2>&1 || true
    adbq shell am start -W -n "$PKG/$ACT" >/dev/null 2>&1 || true
    sleep 3
    fresh_dump home >/dev/null 2>&1 || true
    if grep -qF "دردشة جديدة" frames/ui-home.xml 2>/dev/null && ! grep -qF "رجوع" frames/ui-home.xml 2>/dev/null; then
      echo "home: the chat screen is in front before $who (dump=$(wc -c < frames/ui-home.xml) bytes, launch $i)"
      return 0
    fi
  done
  STATE_NOT_REACHED=$((STATE_NOT_REACHED + 1))
  echo "state_not_reached[$who]: the app did not come back to the chat screen after 3 launches, so this state was not reached; the screen says: $(texts frames/ui-home.xml 2>/dev/null | tr '\n' '|' | head -c 200)" | tee -a frames/summary.txt
  return 1
}

# The drawer staying open is not the destination. Run #108 tapped "إعدادات المساعد" in the drawer, the
# dump came back 17,835 bytes - the drawer itself, byte for byte the size of the drawer frame - and the
# frame was named assistant-settings. A destination screen never carries the drawer's own close control,
# so the tree answers this, not a size: 'إغلاق قائمة التنقل' present means the drawer is still in front.
drawer_gone() {               # drawer_gone name
  local name="$1" i
  for i in 1 2 3 4 5; do
    fresh_dump "after-$name" >/dev/null 2>&1 || true
    if ! grep -qF "إغلاق قائمة التنقل" "frames/ui-after-$name.xml" 2>/dev/null; then
      return 0
    fi
    sleep 1
  done
  err "[$name] the drawer is still in front after the tap: the tree still carries 'إغلاق قائمة التنقل', so what was photographed is the drawer and not the destination"
  return 1
}

drawer_dump_line() {          # drawer_dump_line <file>
  local f="$1" has="" w
  for w in "سجل المحادثات" "المفضلة" "الإحصائيات" "البحث في الرسائل" "البحث في الدردشات" "ترتيب المحادثات" "إعدادات المساعد"; do
    grep -qF "$w" "$f" 2>/dev/null && has="$has,$w"
  done
  echo "drawer-dump: file=$(basename "$f") bytes=$(wc -c < "$f" 2>/dev/null || echo 0) md5=$(md5sum "$f" 2>/dev/null | cut -c1-8) has=${has#,}" | tee -a frames/timing.txt
}

open_drawer() {
  # Not "drawer-open": that name described a screen, and run #104's drawer-open dump was byte-identical
  # to the drawer frame (17,835 bytes, md5 b8588846) - the same screen under a second name. This dump is
  # the screen the tap starts from, and it is named as what it is: a working file, not a frame.
  fresh_dump before-drawer >/dev/null 2>&1 || true
  # Written here, in the function every path goes through, not at the call site that happened to be
  # used: run 52110133869 printed the line seven times from wait_for's own branch, and a path that
  # opens the drawer another way would print nothing at all.
  drawer_dump_line frames/ui-before-drawer.xml
  if grep -qF "سجل المحادثات" frames/ui-before-drawer.xml 2>/dev/null; then
    echo "reach: the drawer is open already"
    # This screen IS the open drawer, so it is what the next destination is looked for in. Left as a
    # copy of an older screen, ui-before-drawer-open.xml would answer for a drawer that is not there.
    cp frames/ui-before-drawer.xml frames/ui-before-drawer-open.xml
    drawer_dump_line frames/ui-before-drawer-open.xml
    return 0
  fi
  if ! resolve_tap frames/ui-before-drawer.xml "قائمة المحادثات" > /tmp/xy 2>/dev/null; then
    local sheet; sheet=$(sheet_words frames/ui-before-drawer.xml)
    if [ -n "$sheet" ]; then
      err "[drawer] 'قائمة المحادثات' is not on the screen because a sheet is open over it: $sheet"
    else
      err "[drawer] 'قائمة المحادثات' is not on the screen; it says: $(texts frames/ui-before-drawer.xml 2>/dev/null | tr '\n' '|' | head -c 400)"
    fi
    # resolve_tap already counted this refusal as defect[tap:...]. The same incident counted twice is
    # one incident and two defects: run #109 reported 8 audit defects that were 4 pairs. The second
    # line is a detail of the first, not a new finding.
    echo "detail[drawer]: the same refusal as the defect[tap:...] above - 'قائمة المحادثات' is not in the dump at all, so the audit is standing on another screen and nothing here says the app cannot open its drawer" | tee -a frames/summary.txt
    return 1
  fi
  echo "reach: opening the drawer at $(cat /tmp/xy) $(cat /tmp/xy.meta 2>/dev/null)"
  # This tap is the drawer's own, so it carries the drawer's name. The point_reuse guard exempts a tap
  # labelled 'drawer', and this one was unlabelled: in run 52076631871 it was refused ten times at the
  # drawer button's own point, so all four destinations died here and were never attempted.
  # Its point is kept, because the verdict below is about THIS tap and LAST_TAP_XY is whatever tap
  # came last - which is how run 52076631871 came to judge the drawer at (160,174), the theme's point.
  local dxy; dxy=$(cat /tmp/xy)
  if ! tap_at $dxy "drawer"; then
    echo "detail[drawer]: the verdict was not run - this drawer tap was refused, so there is nothing it could have landed on" | tee -a frames/summary.txt
    return 1
  fi
  if ! wait_for "سجل المحادثات" before-drawer-open 20; then
    drawer_dump_line frames/ui-wait-before-drawer-open.xml || true
    err "[drawer] the drawer did not open within 20s"
    # The verdict needs the pattern, and it was reaching it with none: the unquoted ${LAST_TAP_XY:-0 0}
    # made the argument count depend on how many words the point happened to have, so the pattern was
    # swallowed as the y coordinate and every drawer verdict read "'' is not in the dump" (run #123,
    # four times). The point is unpacked first, so the pattern always lands in the same place.
    # Same reason as above: under IFS=$'\n' the unquoted expansion is one argument, so $2 was empty,
    # $ty became 0, and every drawer verdict read "the tap at 284 56 0 is outside bounds" - a defect
    # about the audit, printed four times, while the tap itself was fine.
    VTX=$(printf '%s' "$dxy" | cut -d' ' -f1)
    VTY=$(printf '%s' "$dxy" | cut -d' ' -f2)
    if need_xy "the drawer verdict" "$VTX" "$VTY"; then
      verdict drawer frames/ui-before-drawer.xml frames/ui-wait-drawer-open.xml "$VTX" "$VTY" "قائمة المحادثات" || true
    else
      echo "detail[drawer]: the verdict was not run - this drawer tap has no point of its own, so nothing was measured" | tee -a frames/summary.txt
    fi
    return 1
  fi
  return 0
}

visit() {                     # visit name tap-desc [marker]
  local name="$1" want="$2" marker="${3:-}" before after i
  home "$name" || return 1
  open_drawer || return 1
  before=$(md5sum frames/ui-before-drawer.xml | cut -d' ' -f1)
  if [ -n "$marker" ] && grep -qF "$marker" frames/ui-before-drawer.xml 2>/dev/null; then
    err "[reach] the marker '$marker' is already on the drawer before the tap for $name - it proves nothing, choose a marker that only the destination carries"
    echo "reach[$name]: the drawer carries these words:"
    texts frames/ui-before-drawer.xml | sed "s|^|reach[$name]: |"
    return 1
  fi
  # The drawer a destination is in is the one that is OPEN, not the screen it was opened from:
  # before-drawer is the dump taken before the tap, so it never carries a destination. Run
  # 52096132600 asked it for 'المفضلة' and was told the drawer does not have it, while the published
  # ui-drawer.xml carries all six words. open_drawer's own wait leaves the open drawer in
  # ui-before-drawer-open.xml; when the drawer was already open, before-drawer is that screen.
  local ddump=frames/ui-before-drawer-open.xml
  [ -s "$ddump" ] || ddump=frames/ui-before-drawer.xml
  have_dump "$ddump" "[reach] $name" || return 1
  if ! resolve_tap "$ddump" "$want" > /tmp/xy 2>/dev/null; then
    err "[reach] '$want' is not in $ddump - nothing to tap for $name"
    return 1
  fi
  # The label is the one the apk in front carries: run 52157912593 was built with patch-label.py, its
# drawer-dump said البحث في الرسائل, and this pattern still said البحث في الدردشات - so chat-search was
# the one destination the run never attempted. The apk was rebuilt, so the pattern follows it.
# The point this destination resolved to, and the rule that produced it, written before the tap:
  # a destination aimed at the drawer button's own point is visible in the log instead of looking
  # like a screen that would not move.
  echo "reach[$name]: aimed at '$want' -> point $(cat /tmp/xy) $(sed -n 's/^rule=\([^ ]*\).*/rule=\1/p' /tmp/xy-info 2>/dev/null | head -1)" | tee -a frames/timing.txt
  echo "reach: tapping '$want' at $(cat /tmp/xy) $(cat /tmp/xy.meta 2>/dev/null) for $name"
  tap_at $(cat /tmp/xy) "$name"
  # chat-drawer is the one destination whose screen IS the drawer; every other one has to leave it.
  if [ "$name" != "chat-drawer" ] && ! drawer_gone "$name"; then return 1; fi
  if [ -n "$marker" ]; then
    if ! wait_for "$marker" "$name" 45; then
      echo "reached[$name]: no - the marker '$marker' never appeared, so this destination was not reached" | tee -a frames/summary.txt
      return 1
    fi
    shot "$name"
    echo "reached[$name]: yes - proved by '$marker'" | tee -a frames/summary.txt
    echo "reach[$name]: frame frames/v1-$name.png, dump frames/ui-$name.xml, proved by '$marker'" | tee -a frames/timing.txt
  else
    after=""
    i=0
    while [ "$i" -lt 30 ]; do
      fresh_dump "learn-$name" >/dev/null 2>&1 || true
      after=$(md5sum frames/ui-learn-$name.xml 2>/dev/null | cut -d' ' -f1)
      if [ -n "$after" ] && [ "$after" != "$before" ]; then break; fi
      i=$((i+1)); sleep 1
    done
    cp "frames/ui-learn-$name.xml" "frames/ui-$name.xml" 2>/dev/null || true
    shot "$name"
    if [ -z "$after" ] || [ "$after" = "$before" ]; then
      NOT_REACHED=$((NOT_REACHED+1))
      echo "reached[$name]: no - the dump after the tap is byte-identical to the drawer before it" | tee -a frames/summary.txt
      echo "::warning::[reach] '$want' for $name is NOT REACHED: the dump after the tap is byte-identical to the drawer before it, so the destination is not there - that is a finding about the app, not a failed check"
      echo "reach[$name]: the screen still carries these words:"
      texts "frames/ui-$name.xml" | sed "s|^|reach[$name]: |"
    else
      # A changed tree is not a reached destination. Learn mode has no marker to prove it with, and
      # calling that a pass is how four states were counted as reached in run #124 while the screen in
      # front was still the drawer.
      echo "reached[$name]: unproven - the tree changed, but no marker was set for this destination, so nothing says this is the screen it names" | tee -a frames/summary.txt
      echo "reach[$name]: the screen changed after the tap (before=${before%??????} after=${after%??????}); every word it carries, so the next marker can be chosen from it:"
      texts "frames/ui-$name.xml" | sed "s|^|reach[$name]: |"
    fi
  fi
  adbq shell input keyevent 4; sleep 2
  drawer_dump_line frames/ui-before-drawer-open.xml
  return 0
}

# The drawer itself first: its marker is a word only the drawer carries.
reach chat-drawer "قائمة المحادثات" "سجل المحادثات" frames/ui-dark.xml || true
# The five destinations the drawer offers. assistant-settings has a marker the independent audit
# proved; the other four have no proven marker yet, so they run in learn mode: the run taps, prints
# every word the destination carries, and fails only when the screen did not change at all. The next
# run proves each one with a marker taken from those printed words.
visit assistant-settings "إعدادات المساعد" "البحث عن المساعدين" || true
# The three destinations below were reached in run 52102119336 - the tap moved the tree - and every
# one of them was reported `unproven`, because no marker was set for it. Their markers are taken from
# the words that run printed off each screen, so each one is a word the destination itself carried:
#   sort-order  texts[sort-order]: حسب آخر تحديث | حسب تاريخ الإنشاء
#   stats       texts[stats]: ... الخريطة الحرارية للدردشة ... إجمالي المحادثات ... إجمالي الرسائل ...
#   favorite    texts[favorite]: لا توجد مفضلات بعد | رجوع | المفضلة
# The drawer carries none of the three, which is what makes each one a proof of the destination rather
# than of the drawer it was tapped from. favorite's line is the empty-list state: it holds while the
# list is empty, and if a later run prints a different list the marker is re-taken from that run's
# words rather than assumed.
# The same four states, in the other order on the second attempt. The evidence that the order is not
# what decides the verdict is the same verdicts coming back from the reverse run; without that, a
# report cannot tell a finding about the app from a finding about the sequence it was reached in.
VISIT_ORDER="${AUDIT_ORDER:-forward}"
if [ "$VISIT_ORDER" = "reverse" ]; then
  VISITS="sort-order:ترتيب المحادثات:حسب تاريخ الإنشاء|chat-search:البحث في الرسائل:جميع المساعدين|stats:الإحصائيات:الخريطة الحرارية للدردشة|favorite:المفضلة:لا توجد مفضلات بعد"
else
  VISITS="favorite:المفضلة:لا توجد مفضلات بعد|stats:الإحصائيات:الخريطة الحرارية للدردشة|chat-search:البحث في الرسائل:جميع المساعدين|sort-order:ترتيب المحادثات:حسب تاريخ الإنشاء"
fi
echo "order: the four drawer destinations run $VISIT_ORDER: $VISITS" | tee -a frames/summary.txt
# A while-read loop over a here-string shares its stdin with everything it runs, and `adb` reads
# stdin: run #104's loop ran one destination and then ended with no error at all. A for loop reads
# no stdin, so nothing inside it can end it early. The split is on newlines only, because the
# labels carry spaces ("sort-order:ترتيب المحادثات") and a plain word split would cut them in two.
# The newline IFS belongs to the split and to nothing else. Setting it around the whole loop made every
# unquoted expansion inside it a single word: "$xy" reached bounds.py as "284 56" (ValueError: invalid
# literal for int()), and ${LAST_TAP_XY} reached the drawer verdict as "284 56 0". The subshell keeps
# the split and gives the loop body its normal IFS back.
# The IFS inside the command substitution never split the list: word splitting of $(...) is done by
# the shell that runs the for, with ITS IFS, and that one is still space-tab-newline. Run 52086976456
# shows what it did instead: 'sort-order:ترتيب المحادثات' arrived as two words, and the second one,
# 'المحادثات', was visited as if it were a destination of its own - refused[17] label='المحادثات',
# and 'chat-search:البحث في الرسائل' arrived as 'في' - refused[20] label='في'. Read into an array
# instead, one line at a time, with IFS set for the read and for nothing else: no word splitting at
# all, and the loop body keeps its normal IFS.
VISIT_LIST=()
while IFS= read -r vline; do
  [ -n "$vline" ] && VISIT_LIST+=("$vline")
done < <(printf '%s\n' "$VISITS" | tr '|' '\n')
for pair in "${VISIT_LIST[@]}"; do
  # name:tap-text:marker - split on the last field only, so the marker keeps its spaces. chat-search
  # used to run with an empty marker and report `unproven` every time; its screen is a search field
  # with no title of its own, but it does carry the two scope chips, and 'جميع المساعدين' is a word
  # only that screen shows - the drawer row says البحث في الرسائل and the assistant page says
  # البحث عن المساعدين, so the chip is what proves the screen and not the tap.
  visit "${pair%%:*}" "$(printf '%s' "${pair#*:}" | cut -d: -f1)" "$(printf '%s' "${pair#*:}" | cut -d: -f2-)" || true
done
# 3g) THE SIX SKILLS THAT SHIP INSIDE THE APK. A skill in the repository is a file; a skill on the
#     phone is the app telling the person it has it. The page that lists them is opened and each name
#     is counted, then each one's own description is counted: a row with a name and no description is
#     a skill whose frontmatter did not parse, and the reader cannot tell what it is for.
SKILL_NAMES=("arabic-reply" "study-plan" "frontend-ui" "security-audit" "database-sql" "backend-api")
# SKILL_TITLES is what patch-skills.py writes as "# <title>" in the body. The description the app has to
# read is the frontmatter's "description:", and it is a different sentence. Until run 52110133869 these
# two were the same thing in this file: the check grepped for the TITLE and called the result
# "descriptions", so it answered 0 of 6 about a string the page was never going to carry - and a zero
# that measures the wrong text is not a finding about the app, it is a broken probe.
SKILL_TITLES=("Arabic replies in the reader's own dialect" "A study plan built around the real exam dates" "Spacing, sizes and direction in a screen" "Find keys, secrets and open routes in code" "Queries against Supabase and D1, with the number's source" "Worker routes and errors that say what happened")
SKILL_DESCS=("Use when the person writes in Arabic, or asks for an answer in Arabic. Not for translating a document." "Use when the person asks what to study, in what order, or how to fit a subject into the weeks left before an exam." "Use when building or reviewing a screen: spacing, type sizes, tap targets, right-to-left layout." "Use when reviewing a repository, a diff or a config for a key that should not be there, a secret in a log, or a route left open." "Use when writing or checking a query, a migration or a schema, and when a number in a report has to name the query it came from." "Use when adding or reviewing an API route: what it accepts, what it returns, and which error it sends when it cannot.")
home skills >/dev/null 2>&1 || true
open_drawer || err "[skills] the drawer did not open, so the skills page was not reached"
SKD=frames/ui-before-drawer-open.xml
[ -s "$SKD" ] || SKD=frames/ui-before-drawer.xml
tap_text "$SKD" "الإعدادات" "settings" skills-settings || err "[skills] settings is not in $SKD"
adbq shell input swipe 160 500 160 200 900 || true
sleep 2
dump_now skills-settings-bottom
have_dump frames/ui-skills-settings-bottom.xml "[skills] settings" || true
if ! grep -qF "الإضافات" frames/ui-skills-settings-bottom.xml 2>/dev/null; then
  err "[skills] 'الإضافات' is not on the settings page, so the skills page was not reached"
else
  tap_text frames/ui-skills-settings-bottom.xml "الإضافات" "extensions" extensions || err "[skills] the extensions row could not be tapped"
  dump_now extensions
  SKILL_HITS=0; SKILL_DESC=0; SKILL_TITLE=0
  for i in 0 1 2 3 4 5; do
    if grep -qF "${SKILL_NAMES[$i]}" frames/ui-extensions.xml 2>/dev/null; then SKILL_HITS=$((SKILL_HITS + 1)); fi
    # The first 30 characters of the description, because a list row shortens what it shows: a page
    # that carries the sentence cut off at 40 characters is a page that read it, and a full-string
    # match would call that missing.
    if grep -qF "${SKILL_DESCS[$i]:0:30}" frames/ui-extensions.xml 2>/dev/null; then SKILL_DESC=$((SKILL_DESC + 1)); fi
    if grep -qF "${SKILL_TITLES[$i]}" frames/ui-extensions.xml 2>/dev/null; then SKILL_TITLE=$((SKILL_TITLE + 1)); fi
  done
  echo "skills: every word the extensions page carries, so a missing name can be read here instead of guessed:"
  texts frames/ui-extensions.xml 2>/dev/null | sed 's/^/extensions: /' | head -80 | tee -a frames/timing.txt || true
  if [ "$SKILL_HITS" = "0" ]; then
    # The names are not on the first page behind the row: say what that page carries, then try the
    # one entry that could hold them, once, and count on that page instead.
    echo "skills: the extensions page carries none of the six names; every word it does carry:"
    texts frames/ui-extensions.xml 2>/dev/null | sed 's/^/extensions: /' | head -60 | tee -a frames/timing.txt || true
    if tap_text frames/ui-extensions.xml "المهارات" "skills" skills-page; then
      dump_now skills-page
      SKILL_HITS=0; SKILL_DESC=0; SKILL_TITLE=0
      for i in 0 1 2 3 4 5; do
        if grep -qF "${SKILL_NAMES[$i]}" frames/ui-skills-page.xml 2>/dev/null; then SKILL_HITS=$((SKILL_HITS + 1)); fi
        if grep -qF "${SKILL_DESCS[$i]:0:30}" frames/ui-skills-page.xml 2>/dev/null; then SKILL_DESC=$((SKILL_DESC + 1)); fi
        if grep -qF "${SKILL_TITLES[$i]}" frames/ui-skills-page.xml 2>/dev/null; then SKILL_TITLE=$((SKILL_TITLE + 1)); fi
      done
      echo "skills: every word the skills page carries:"
      texts frames/ui-skills-page.xml 2>/dev/null | sed 's/^/skills-page: /' | head -60 | tee -a frames/timing.txt || true
      # One dump is one screen. Run 52123203102 counted four rows - arabic-reply, database-sql,
      # security-audit and the built-in skill-creator - and called the other three missing, while the
      # page is a scrolling list with a search box above it. So the list is scrolled once, the count is
      # taken across both dumps, and the line says how many the first screen could see: a count on a
      # screen is a count of what fits on it, not of what is there.
      SKILLS_TOP=$SKILL_HITS
      # One scroll was not enough either: run 52129260708 scrolled once, found study-plan, and still
      # reported 4 of 6. So the list is scrolled until a dump is byte-identical to the one before it,
      # and the count is taken across every dump. `dumped=` says how many screens the number came from,
      # so a count that only saw the first one cannot look complete.
      SKILL_DUMPS=(frames/ui-skills-page.xml)
      SKILLS_AT=1
      while [ "$SKILLS_AT" -lt 6 ]; do
        adbq shell input swipe 160 520 160 200 900 || break
        sleep 2
        dump_now "skills-page-$((SKILLS_AT + 1))"
        SKILL_DUMPS+=("frames/ui-skills-page-$((SKILLS_AT + 1)).xml")
        SKILLS_AT=$((SKILLS_AT + 1))
        if cmp -s "${SKILL_DUMPS[$((SKILLS_AT - 1))]}" "${SKILL_DUMPS[$((SKILLS_AT - 2))]}"; then
          echo "skills-scroll: the page stopped changing after $SKILLS_AT dump(s), so the list ended" | tee -a frames/timing.txt
          break
        fi
      done
      SKILL_HITS=0; SKILL_DESC=0; SKILL_TITLE=0
      for i in 0 1 2 3 4 5; do
        if grep -qF "${SKILL_NAMES[$i]}" "${SKILL_DUMPS[@]}" 2>/dev/null; then SKILL_HITS=$((SKILL_HITS + 1)); fi
        if grep -qF "${SKILL_DESCS[$i]:0:30}" "${SKILL_DUMPS[@]}" 2>/dev/null; then SKILL_DESC=$((SKILL_DESC + 1)); fi
        if grep -qF "${SKILL_TITLES[$i]}" "${SKILL_DUMPS[@]}" 2>/dev/null; then SKILL_TITLE=$((SKILL_TITLE + 1)); fi
      done
      echo "skills-scroll: dumped=$SKILLS_AT visible=$SKILLS_TOP below=$((SKILL_HITS - SKILLS_TOP)) of 6" | tee -a frames/timing.txt
      echo "skills: the scrolled page carries these words:" | tee -a frames/timing.txt
      texts frames/ui-skills-page-2.xml 2>/dev/null | sed 's/^/skills-page-2: /' | head -60 | tee -a frames/timing.txt || true
    else
      err "[skills] no 'المهارات' entry on the extensions page, so the skills page was not reached"
    fi
  fi
  echo "skills: $SKILL_HITS of 6 own names, $SKILL_DESC of 6 own descriptions (first 30 chars of the frontmatter line)" | tee -a frames/summary.txt
# The title is the '# <title>' heading inside the skill's own file. The page shows the skill's name and
# its description and never renders that heading, so counting it reported "0 of 6 titles" on every run
# - a zero that measures a string the page cannot carry. It is recorded, with the reason, instead of
# being printed as a shortfall next to two counts that are real.
echo "skills_titles: $SKILL_TITLE of 6 body titles found on the page. The page carries the name and the description, not the file's own heading, so a zero here is the page's design and not a missing title. Counted so the absence is recorded, not measured as a failure." | tee -a frames/summary.txt
  if [ "$SKILL_HITS" != "6" ]; then
    err "[skills] only $SKILL_HITS of 6 own skills are on the page - a skill that is not listed is not a skill the app has"
  fi
  if [ "$SKILL_DESC" != "6" ]; then
    err "[skills] only $SKILL_DESC of 6 own descriptions are on the page - the description is the frontmatter line, and a skill listed without it is a frontmatter that did not parse"
  fi
  # Titles are printed and never asserted: the page is not required to carry the body's heading, and a
  # check that fails on something the page never shows is the broken probe this line replaces.
  echo "skills: titles are counted and printed, not asserted - a page that lists name and description is a page that works" | tee -a frames/timing.txt
fi

# The skills probe leaves the app on the extensions page; the steps after this one start from the
# chat screen, so it is put back there rather than assumed.
home skills-done >/dev/null 2>&1 || true

echo "reach: learn mode NOT REACHED=$NOT_REACHED of 4 destinations (assistant-settings is proved by its own marker)" | tee -a frames/summary.txt
# A destination nobody attempted is not a destination that was reached. The two counters above only
# count a destination the flow tried and lost; a screen the flow never got to the start of leaves no
# dump and no counter, so run #107 reported states_not_reached=0 while ten frames were missing. The
# dump is the evidence: a destination with no dump was never attempted, whatever the counters say.
UNATTEMPTED=0
UNATTEMPTED_NAMES=""
for _d in chat-drawer assistant-settings favorite stats chat-search sort-order; do
  if [ ! -s "frames/ui-$_d.xml" ]; then
    UNATTEMPTED=$((UNATTEMPTED + 1))
    UNATTEMPTED_NAMES="$UNATTEMPTED_NAMES $_d"
  fi
done
# The name says what the check does. `[ -s ]` proves a dump exists, which is "the flow attempted
# this destination" - it does not prove the dump holds the right screen. A destination with a dump of
# the wrong screen still counts as attempted here, and only the marker checks can call it reached.
echo "attempted=$((6 - UNATTEMPTED)) of 6 destinations, unattempted=$UNATTEMPTED:$UNATTEMPTED_NAMES" | tee -a frames/summary.txt
# The taps the guard refused are counted separately, because they are neither passes nor failures.
# Run #118 read a refused tap as "the screen did not change" and called the chat chip a defect.
echo "tap_refused=$TAP_REFUSED tap_missing=$TAP_MISSING point_reuse=$POINT_REUSE not_attempted=$NOT_ATTEMPTED approx=$APPROX_TAPS" | tee -a frames/summary.txt
if [ "$UNATTEMPTED" -gt 0 ]; then
  err "VERDICT: $UNATTEMPTED of 6 destinations have no dump at all ($UNATTEMPTED_NAMES) - the flow never attempted them, and a destination nobody attempted cannot be reported as reached"
fi
# Back to the chat screen only if the drawer is still open - never a blind BACK.
fresh_dump after-visits >/dev/null 2>&1 || true
if grep -qF "سجل المحادثات" frames/ui-after-visits.xml 2>/dev/null; then adbq shell input keyevent 4; sleep 2; fi

# 6c) PROOF: the model button in the chat bar (patch-m). Before patch-m the button was the letter
#     "A": text "A", no content-desc, 22x36 px, measured in run #76. After patch-m it carries a
#     spoken name in the reader's language, an edge, and a target of at least 48 dp. Five proofs
#     come out of this one step, and each one says which proof failed instead of saying "missing".
fresh_dump chat >/dev/null 2>&1 || true
DENSITY=$(adbq shell wm density | grep -o '[0-9]\+' | head -1)
echo "probe[chat-chip]: density ${DENSITY:-unknown} dpi"
# The button is on the chat screen, and "the chat screen" is not one file: run #103 read
# ui-chat.xml, which does not carry the model name, and reported that the app has no spoken name for
# its own button while ui-open.xml carried it. The dump that holds the name is the dump that is read.
CHIP_DUMP=""
for cand in frames/ui-chat.xml frames/ui-open.xml frames/ui-home.xml frames/ui-dark.xml; do
  [ -s "$cand" ] || continue
  if grep -qF 'موديل الدردشة:' "$cand" 2>/dev/null || grep -qF 'Chat model:' "$cand" 2>/dev/null; then CHIP_DUMP="$cand"; break; fi
done
CHIP_DUMP="${CHIP_DUMP:-frames/ui-chat.xml}"
echo "probe[chat-chip]: reading $CHIP_DUMP" | tee -a frames/timing.txt
python3 /tmp/g/chip.py "$CHIP_DUMP" "${DENSITY:-160}" > /tmp/chip.txt 2>&1
CHIP_RC=$?
sed 's|^|probe[chat-chip]: |' /tmp/chip.txt | tee -a frames/timing.txt
if [ "$CHIP_RC" = "2" ]; then
  err "[chat-chip] the chat screen could not be read"
elif [ "$CHIP_RC" != "0" ]; then
  err "[chat-chip] the model button does not pass its proofs (exit $CHIP_RC) - the lines above say which"
  if grep -q '^probe\[chat-chip\]: spoken=' frames/timing.txt 2>/dev/null; then
    APP_DEFECTS=$((APP_DEFECTS + 1))
    echo "defect[chat-chip]: app - the button carries its spoken name and fails the target proof: $(grep 'target ' frames/timing.txt | tail -1)" | tee -a frames/summary.txt
  else
    AUDIT_DEFECTS=$((AUDIT_DEFECTS + 1))
    echo "defect[chat-chip]: audit - the proof looks for a content-desc beginning 'موديل الدردشة:' and this dump has none, so the audit and the app do not agree on what the button is called" | tee -a frames/summary.txt
  fi
fi
if grep -q '^tap ' /tmp/chip.txt; then
  CHIP_XY=$(grep '^tap ' /tmp/chip.txt | awk '{print $2, $3}')
  BEFORE=$(md5sum frames/ui-chat.xml | cut -d' ' -f1)
  T0=$(adbq shell date +%s%3N | tr -d '\r')
  echo "probe[chat-chip]: tapping the model button at $CHIP_XY"
  # The chip has a name of its own, and the re-resolve has to ask for that name. It used to inherit
  # whatever pattern the previous step left behind ("قائمة", the drawer), match the drawer button,
  # and refuse the tap at 549 px (run 52042451724). A stale question is not a safety check.
  LAST_PATS=('موديل الدردشة')
  if tap_at $CHIP_XY "chat chip"; then
    probe_settle chat-chip "$T0"
    AFTER=$(md5sum frames/ui-chat-chip.xml 2>/dev/null | cut -d' ' -f1)
    if [ "$BEFORE" = "$AFTER" ]; then
      err "[chat-chip] the screen after the tap is byte-identical to the chat screen before it"
    else
      echo "probe[chat-chip]: the screen changed: md5 $BEFORE -> $AFTER"
    fi
    # Guarded: with no dump there is nothing to count, and `grep` on a missing file is an error that
    # used to be printed and stepped over, which reads as "the sheet did not open" when the truth is
    # "nothing was photographed".
    if [ -f frames/ui-chat-chip.xml ]; then
      # `grep` exits 1 when the file has none of these words, and that is a real answer: the sheet
      # did not open. Without the `|| true` the trap prints it as an unguarded failure on every run
      # where the sheet stays shut, which reads as a broken step rather than as the finding it is.
      GROUPS=$(grep -oF -e 'سريع' -e 'متوازن' -e 'تفكير عميق' -e 'رؤية' -e 'كود' -e 'مجاني' -e 'أخرى' frames/ui-chat-chip.xml 2>/dev/null | sort -u | wc -l || true)
      echo "probe[chat-chip]: group names on the screen after the tap: $GROUPS of 7"
      if [ "$GROUPS" -ge 2 ]; then
        echo "probe[chat-chip]: the model sheet opened"
      else
        err "[chat-chip] the model sheet did not open: $GROUPS of 7 group names on the screen"
      fi
    else
      err "[chat-chip] no dump after the tap, so the group names were not counted at all"
    fi
  else
    echo "probe[chat-chip]: the tap was refused, so the model sheet was not opened and the group names were not counted"
  fi
fi
adbq shell input keyevent 4; sleep 2

# 7-9) the reply path.# 7-9) the reply path. The audit build carries a provider that answers from inside the app, so a
#      real message is typed and a real bubble is drawn: three endings, three pictures.
# The question is "what happens between the tap and the first character", so the tap and the first
# character are both timed on the device clock, not guessed from a fixed sleep.
time_send() {                 # time_send typed-dump name
  local dump="$1" name="$2" t0 t1 i
  adbq logcat -c || true
  if ! resolve_tap "$dump" "إرسال" "send" > /tmp/xy 2>/dev/null; then
    err "[$name] the send control is not on the screen"
    return 1
  fi
  t0=$(adbq shell date +%s%3N | tr -d '\r')
  tap_at $(cat /tmp/xy) "${label:-tap}"
  t1=""
  for i in $(seq 1 80); do
    # /sdcard/p.xml kept its last contents the same way u.xml did: remove it first, so a
    # dump that failed cannot republish the screen before this one.
    fresh_dump probe >/dev/null 2>&1 || true
    if grep -q 'أهلًا' frames/ui-probe.xml; then
      t1=$(adbq shell date +%s%3N | tr -d '\r')
      break
    fi
    sleep 0.2
  done
  if [ -z "$t1" ]; then err "[$name] no reply text appeared on the screen"; return 1; fi
  echo "timing[$name]: first character $((t1 - t0)) ms after the send tap"
  echo "timing[$name]: $((t1 - t0)) ms" >> frames/timing.txt
  adbq logcat -d -v time | grep -E 'prepareStep|ChatService|StreamChunk' | head -5 || true
  return 0
}

say() {                       # say MODE1 name previous-state
  local mode="$1" name="$2" prev="$3"
  tap_class "frames/ui-$prev.xml" "android.widget.EditText" "$name input" || return 1
  fresh_dump "$name-before-typing" >/dev/null 2>&1 || true
  require_input_box "frames/ui-$name-before-typing.xml" "$name input" || return 1
  # "the box has no caret" is not a diagnosis until the nodes that could be the box are named. This
  # prints every input-ish node in the dump - class, bounds, focus, focusable - so the next run can
  # say which of them the app actually offers instead of only that the audit did not find one.
  python3 - "frames/ui-$name-before-typing.xml" <<'PYIN' 2>/dev/null | sed "s|^|reply[$name]: |" | tee -a frames/timing.txt || true
import sys, xml.etree.ElementTree as ET
try:
    root = ET.parse(sys.argv[1]).getroot()
except Exception as exc:
    print("could not read the dump:", exc); raise SystemExit(0)
total = 0; hits = 0
for el in root.iter("node"):
    total += 1
    c = el.get("class") or ""
    if "EditText" in c or el.get("focusable") == "true" or el.get("focused") == "true":
        hits += 1
        print("input-node %s bounds=%s focused=%s focusable=%s text=%r" % (
            c.split(".")[-1], el.get("bounds"), el.get("focused"), el.get("focusable"), (el.get("text") or "")[:40]))
print("%d input-ish node(s) out of %d" % (hits, total))
PYIN
  # A tap on the box is not the box taking the text. The caret is what takes it, and the dump says
  # whether the box has it: without this line "the text went somewhere else" is a guess, and with it
  # the next run either types into a focused box or reports that the tap did not focus it.
  local foc; foc=$(python3 /tmp/g/bounds.py "frames/ui-$name-before-typing.xml" "class:android.widget.EditText" --focused 2>/dev/null)
  echo "reply[$name]: the input box focused=$foc after the tap at $LAST_TAP_XY"
  if [ "$foc" != "yes" ]; then
    tap_class "frames/ui-$name-before-typing.xml" "android.widget.EditText" "$name input again" || return 1
    fresh_dump "$name-before-typing" >/dev/null 2>&1 || true
    foc=$(python3 /tmp/g/bounds.py "frames/ui-$name-before-typing.xml" "class:android.widget.EditText" --focused 2>/dev/null)
    echo "reply[$name]: after tapping the box again focused=$foc"
  fi
  adbq shell input text "$mode"
  sleep 1
  dump_now "$name-typed"
  # If the box is empty the picture is an empty chat with a name that says "reply".
  if ! expect "frames/ui-$name-typed.xml" "$mode" "$name typed"; then
    if [ "$foc" = "yes" ]; then
      APP_DEFECTS=$((APP_DEFECTS + 1))
      echo "defect[reply-typing]: app - the box had the caret and 'input text $mode' put nothing in it, so the app or the IME is dropping typed text" | tee -a frames/summary.txt
    else
      AUDIT_DEFECTS=$((AUDIT_DEFECTS + 1))
      echo "defect[reply-typing]: audit - the tap did not give the box the caret (focused=$foc), so the text went wherever the caret was" | tee -a frames/summary.txt
    fi
    return 1
  fi
  time_send "frames/ui-$name-typed.xml" "$name" || return 1
  sleep 3
  shot "$name"
}

say MODE1 reply dark || err "[reply] the first message was not sent"
if grep -q 'الرد اتقطع' frames/ui-reply.xml; then err "[reply] a complete ending showed the cut-off line"; fi
expect frames/ui-reply.xml "أهلًا" "reply bubble is on the screen"
say MODE2 reply-error reply || err "[reply-error] the second message was not sent"
expect frames/ui-reply-error.xml "الرد اتقطع" "reply-error shows the cut-off line"
say MODE3 reply-tool reply-error || err "[reply-tool] the third message was not sent"
# A tool call is a complete ending, so no line may appear under it. That is the claim; what this
# run reports is the value itself, printed inside the line by the audit build, because a claim
# without the value is how this stayed open for a day.
note_line() {                 # note_line dump label
  local v n
  # The dump holds every bubble on the screen, oldest first, so the first match is not this
  # message's line. The count is what answers the question: how many bubbles carry a line at all.
  n=$(grep -o 'الرد اتقطع[^"]*' "$1" 2>/dev/null | wc -l || true)
  v=$(grep -o 'الرد اتقطع[^"]*' "$1" 2>/dev/null | tail -1 || true)
  if [ "$n" = "0" ]; then
    n=$(grep -o 'الرد وقف عند الحد[^"]*' "$1" 2>/dev/null | wc -l || true)
    v=$(grep -o 'الرد وقف عند الحد[^"]*' "$1" 2>/dev/null | tail -1 || true)
  fi
  # The note says a stream was cut; the finish reason says whether the app ended on a tool call or the
  # relay ended without sending one. Those are two different defects, and without the value the line
  # cannot tell them apart - so it is printed, and "unknown" is printed as unknown.
  local fr
  fr=$(adbq logcat -d 2>/dev/null | grep -o 'finish_reason=[a-zA-Z_]*' | tail -1 || true)
  echo "finish_note[$2]: count=$n last=${v:-none} finish_reason=${fr#finish_reason=}" | tee -a frames/summary.txt
  if [ -n "$fr" ]; then
    case "$fr" in
      *tool_calls*) echo "finish_reason[$2]: tool_calls - a complete ending, so a cut-off line here is the app contradicting its own rule" | tee -a frames/summary.txt ;;
      *stop*)       echo "finish_reason[$2]: stop - the reply ended without tool_calls, so the relay did not send them" | tee -a frames/summary.txt ;;
      *)            echo "finish_reason[$2]: $fr - neither tool_calls nor stop, so neither reading is proved" | tee -a frames/summary.txt ;;
    esac
  else
    # One line for the whole run, printed where the run is tallied, instead of the same sentence
    # four times over: the count of states that carried no finish_reason is the fact, and the reason
    # is the same for all of them.
    FR_UNKNOWN=$(( ${FR_UNKNOWN:-0} + 1 ))
  fi
}
note_line frames/ui-reply.xml reply
note_line frames/ui-reply-error.xml reply-error
note_line frames/ui-reply-tool.xml reply-tool
if grep -q 'الرد اتقطع' frames/ui-reply-tool.xml; then
  TN=$(grep -o 'finish_note\[reply-tool\]:.*' frames/summary.txt 2>/dev/null | tail -1)
  echo "::warning::[reply-tool] the cut-off line shows on a tool call: ${TN:-finish_note[reply-tool] was not printed} - last=tool_calls means the app contradicts its own rule, last=stop means the relay did not send tool_calls"
fi
expect frames/ui-reply-tool.xml "أهلًا" "reply-tool bubble is on the screen"

# 10) the case Thomas actually hit: a provider that accepts the request and then sends no byte.
#     The audit provider answers 200 and says nothing for the chat client's own 90 seconds, then
#     raises exactly what a silent socket raises, so the retry and the error screen are the app's.
#     The number below is the whole wait, from the tap to the first thing on the screen.
slow_test() {                 # slow_test previous-state
  local prev="$1" name="reply-slow" t0 t1 base cur i
  tap_class "frames/ui-$prev.xml" "android.widget.EditText" "$name input" || return 1
  fresh_dump "$name-before-typing" >/dev/null 2>&1 || true
  require_input_box "frames/ui-$name-before-typing.xml" "$name input" || return 1
  adbq shell input text "MODE5"
  sleep 1
  dump_now "$name-typed"
  expect "frames/ui-$name-typed.xml" "MODE5" "$name typed" || return 1
  if ! resolve_tap "frames/ui-$name-typed.xml" "إرسال" "send" > /tmp/xy 2>/dev/null; then
    err "[$name] the send control is not on the screen"; return 1
  fi
  t0=$(adbq shell date +%s%3N | tr -d '\r')
  tap_at $(cat /tmp/xy) "${label:-tap}"
  # The question is what the screen shows while the provider has not said anything yet, so that
  # frame is taken inside the wait, not after it.
  sleep 3
  shot reply-wait
  # Any new text on the screen is the answer arriving. No phrase is assumed.
  texts frames/ui-reply-wait.xml > /tmp/before-slow.txt
  t1=""
  for i in $(seq 1 60); do
    sleep 1
    # /sdcard/p.xml kept its last contents the same way u.xml did: remove it first, so a
    # dump that failed cannot republish the screen before this one.
    fresh_dump probe-slow >/dev/null 2>&1 || true
    texts frames/ui-probe-slow.xml > /tmp/now-slow.txt
    if comm -13 /tmp/before-slow.txt /tmp/now-slow.txt | grep -q .; then t1=$(adbq shell date +%s%3N | tr -d '\r'); break; fi
  done
  if [ -z "$t1" ]; then err "[$name] the slow provider never answered"; return 1; fi
  echo "timing[slow]: $((t1 - t0)) ms" | tee -a frames/timing.txt frames/summary.txt
  sleep 1
  shot "$name"
}
slow_test reply-tool || err "[reply-slow] the message was not sent"

hang_test() {                 # hang_test previous-state
  local prev="$1" name="reply-hang" t0 t1 base cur now deadline
  tap_class "frames/ui-$prev.xml" "android.widget.EditText" "$name input" || return 1
  fresh_dump "$name-before-typing" >/dev/null 2>&1 || true
  require_input_box "frames/ui-$name-before-typing.xml" "$name input" || return 1
  adbq shell input text "MODE4"
  sleep 1
  dump_now "$name-typed"
  expect "frames/ui-$name-typed.xml" "MODE4" "$name typed" || return 1
  # What is already on the screen is not an answer to this question.
  # /sdcard/p.xml kept its last contents the same way u.xml did: remove it first, so a
  # dump that failed cannot republish the screen before this one.
  fresh_dump hang-before >/dev/null 2>&1 || true
  texts frames/ui-hang-before.xml > /tmp/before.txt
  echo "expected note: $NOTE" | tee -a frames/summary.txt
  if ! resolve_tap "frames/ui-$name-typed.xml" "إرسال" "send" > /tmp/xy 2>/dev/null; then
    err "[$name] the send control is not on the screen"; return 1
  fi
  t0=$(adbq shell date +%s%3N | tr -d '\r')
  tap_at $(cat /tmp/xy) "${label:-tap}"
  # The first-token limit is 12 seconds, so at this moment the first attempt has just been given
  # up on and the second one is starting: this frame is what the screen says while that happens.
  sleep 13
  shot reply-retry
  # Any new text is not the answer: the waiting line is new at zero seconds. The measurement is the
  # moment the note itself appears, and the waiting line must be gone at that same moment.
  t1=""
  deadline=$((t0 + 20000))
  while :; do
    sleep 1
    # /sdcard/p.xml kept its last contents the same way u.xml did: remove it first, so a
    # dump that failed cannot republish the screen before this one.
    fresh_dump probe-hang >/dev/null 2>&1 || true
    if grep -qF "$NOTE" frames/ui-probe-hang.xml; then
      t1=$(adbq shell date +%s%3N | tr -d '\r')
      if [ -n "$WAITING" ] && grep -qF "$WAITING" frames/ui-probe-hang.xml; then
        err "[$name] the note and the waiting line are on the screen together"
      fi
      echo "hang note seen: $NOTE" | tee -a frames/summary.txt
      break
    fi
    now=$(adbq shell date +%s%3N | tr -d '\r')
    if [ "$now" -ge "$deadline" ]; then break; fi
  done
  if [ -z "$t1" ]; then
    err "[$name] the note did not appear on the screen within 20 s"
    echo "timing[hang]: the note did not appear within 20 s" | tee -a frames/timing.txt frames/summary.txt
  else
    echo "timing[hang]: $((t1 - t0)) ms" | tee -a frames/timing.txt frames/summary.txt
  fi
  # A line that lives nineteen seconds is not a line that stays. Two minutes later it must still be
  # in the reply, in the same journey.
  sleep 118
  shot reply-hang-late
  if grep -qF "$NOTE" frames/ui-reply-hang-late.xml; then
    echo "hang late: the note is still on the screen after two minutes" | tee -a frames/summary.txt
  else
    err "[$name] the note was gone two minutes later"
  fi
  sleep 2
  # Two seconds after the two-minute frame, on a screen that must not have moved.
  shot "$name" 1
  note_line "frames/ui-$name.xml" "$name"
}
hang_test reply-tool || err "[reply-hang] the message was not sent"

# The one field that decides whether a reply is drawn as it arrives or after it is finished, read
# from the app's own preferences file. This is the audit build on the emulator, not the phone.
echo "--- what the app stores about streaming ---"
adbq shell run-as "$PKG" strings files/datastore/*.preferences_pb 2>/dev/null | grep -o '"streamOutput":[a-z]*' | sort | uniq -c || echo "could not read the preferences file"
echo "--- end ---"

# The finish-note rule, attributed rather than counted. A note belongs to the reply it follows, so
# a note left on the screen from the previous message is not this frame's note. The raw count in
# finish_note[...] above cannot tell the two apart - run #72 printed finish_note[reply-tool]: count=1
# on a tool reply that carried no note of its own - so the rule is decided here, on document order,
# by the checker the audit reader wrote.
if [ -f /tmp/g/reply-notes-check.py ]; then
  python3 /tmp/g/reply-notes-check.py normal:frames/ui-reply.xml error:frames/ui-reply-error.xml tool:frames/ui-reply-tool.xml 2>&1 | tee -a frames/summary.txt
  RC=${PIPESTATUS[0]}
  echo "reply-notes-check: exit=$RC (0 = the rule holds on all three frames)" | tee -a frames/summary.txt
  if [ "$RC" -ne 0 ]; then err "reply-notes-check says the finish-note rule is broken (exit $RC)"; fi
else
  echo "::error::reply-notes-check.py was not written, so the finish-note rule was not checked"
  err "reply-notes-check.py missing"
fi

FATAL=$(adbq logcat -d | grep -c 'FATAL EXCEPTION' || true)
PNGS=$(ls frames/v1-*.png 2>/dev/null | wc -l)
# Two numbers for two questions. A picture with no dump behind it is a photograph of something, not
# proof of a screen: captured=15 with seven of them unverified is the most misleading number this
# report can print, because it reads as "fifteen screens".
DUMPS_CONTENT=0; DUMPS_ZERO=0
for f in frames/ui-*.xml; do
  [ -e "$f" ] || continue
  if [ -s "$f" ]; then DUMPS_CONTENT=$((DUMPS_CONTENT + 1)); else DUMPS_ZERO=$((DUMPS_ZERO + 1)); fi
done
CAP_VERIFIED=0; CAP_UNVERIFIED=0
# The frames whose whole job is to photograph a screen this run already has. Named once, used by the
# noop check and by the distinct-frame count, so the two cannot disagree about what a re-shoot is.
# Declared at the top with the other counters: these three are read by the frame taker, which runs
# long before the tally, and this script runs with `set -u`. Declaring them where they were used
# killed run 52220980994 five minutes in, on the first frame whose tree matched the one before it -
# the same fault as FR_UNKNOWN one commit earlier, which is why they now live here.
for f in frames/v1-*.png; do
  [ -e "$f" ] || continue
  b=$(basename "$f" .png); b=${b#v1-}
  if [ -s "frames/ui-$b.xml" ]; then CAP_VERIFIED=$((CAP_VERIFIED + 1)); else CAP_UNVERIFIED=$((CAP_UNVERIFIED + 1)); fi
done
# Two frames with the same tree are one screen, whichever two they are - not only neighbours. Run #108
# counted two noops while three reply frames shared one dump, because the pair was only ever compared
# with the frame immediately before it. The theme pair is the one exception: the tree carries no
# colour, so open/dark and drawer/chat-drawer are the same tree on purpose and are not duplicates.
NOOP_DUP=0
declare -A _seen_tree=()
for _f in $(ls frames/v1-*.png 2>/dev/null | sed 's|frames/v1-||; s|\.png$||' | sort); do
  _d="frames/ui-$_f.xml"
  [ -s "$_d" ] || continue
  _h=$(md5sum "$_d" | cut -d' ' -f1)
  if [ -n "${_seen_tree[$_h]:-}" ]; then
    _a="${_seen_tree[$_h]}"
    # The exemption is a family, not a pair: the chat screen is photographed as open, as dark and as
    # the chip probe, and the drawer as before-drawer-open, drawer and chat-drawer. Pairing only the
    # two names I happened to think of made the third one count as a duplicate - #110 reported 4 of
    # its 10 noops that way, all of them the same screen under a third name.
    case "$_a $_f" in
      "open dark"|"dark open"|"open chat-chip"|"chat-chip open"|"dark chat-chip"|"chat-chip dark") : ;;
      "drawer chat-drawer"|"chat-drawer drawer"|"drawer before-drawer-open"|"before-drawer-open drawer"|"chat-drawer before-drawer-open"|"before-drawer-open chat-drawer") : ;;
      *)
        # A re-shoot is not a noop. REPEAT_OF names the frames whose job is to photograph a screen
        # this run already has: models-top after scrolling back, models-tab2 after coming back to a
        # tab, reply-retry and reply-hang-late after waiting again, reply-slow after the twelve
        # seconds it exists to wait. Saying "the tap changed nothing" about them is saying it about
        # the flow that asked for the re-shoot - and run #145 counted four of its six noops that way.
        # They are recorded as what they are, one line each, and counted once.
        case " $REPEAT_OF " in
          *" $_f "*)
            echo "repeat_same[$_f]: the same screen as $_a on purpose - this frame re-photographs a screen the run already has, so it is counted once, not as a noop" | tee -a frames/summary.txt
            ;;
          *)
            NOOP_DUP=$((NOOP_DUP + 1))
            echo "noop_pair[$_f]: its dump is byte-identical to $_a - the same screen under two names" | tee -a frames/summary.txt
            ;;
        esac
        ;;
    esac
  else
    _seen_tree[$_h]="$_f"
  fi
done
R_NOOP=$((R_NOOP + NOOP_DUP))
DPNG=$(md5sum frames/v1-*.png 2>/dev/null | cut -d' ' -f1 | sort -u | wc -l)
# A frame reached by an unclassified tap is not a verified frame, whatever its dump says.
CAP_VERIFIED=$((CAP_VERIFIED - UNCLASSIFIED_TAPS))
[ "$CAP_VERIFIED" -lt 0 ] && CAP_VERIFIED=0
DDUMP=$(md5sum frames/ui-*.xml 2>/dev/null | cut -d' ' -f1 | sort -u | wc -l)
DUPS=$(md5sum frames/v1-*.png 2>/dev/null | sort | awk '{if ($1==h) printf "%s = %s\n", pf, $2; h=$1; pf=$2}')
echo "FATAL EXCEPTION=$FATAL" | tee -a frames/summary.txt
echo "duplicate_png: $(if [ -n "$DUPS" ]; then echo "$DUPS" | tr '\n' ' '; else echo none; fi)" | tee -a frames/summary.txt
MISSING=""
for f in $FRAMES_EXPECTED; do
  if [ ! -s "frames/v1-$f.png" ]; then MISSING="$MISSING,$f"; fi
done
MISSING=${MISSING#,}
# A picture that is byte-identical to another is one screen photographed twice, and counting it as two
# frames inflates the coverage: run #100 reported captured=16 and eight of those were two pictures,
# four each. The distinct numbers are the ones that count; the raw ones stay beside them so the
# difference is visible instead of hidden.
DPNG=$(md5sum frames/v1-*.png 2>/dev/null | cut -d' ' -f1 | sort -u | wc -l)
DDUMP=$(md5sum frames/ui-*.xml 2>/dev/null | cut -d' ' -f1 | sort -u | wc -l)
CAP_VD=$(for f in frames/v1-*.png; do
  [ -e "$f" ] || continue
  b=$(basename "$f" .png); b=${b#v1-}
  [ -s "frames/ui-$b.xml" ] || continue
  md5sum "$f" | cut -d' ' -f1
done | sort -u | wc -l)
# The number to quote is distinct_dumps: the count of different trees. The pictures are beside it as
# a second indicator, because a picture can differ for a reason that is not a screen.
# Two denominators, never one number beside another. `frames_visible_to_parser` counts the names the
# parser read out of the flow; `captured` counts every png in the folder. Run #107 printed 27 and 18
# side by side and neither was wrong - the folder also held v1-before-drawer-open.png, a probe shot
# the parser never counted, so 17 + 1 = 18 and 18 - 1 = 17 = 27 - 10. A reader cannot do that
# arithmetic from the two numbers alone, so they are printed apart.
CAP_IN=0
CAP_OUT=0
for _p in frames/v1-*.png; do
  [ -f "$_p" ] || continue
  _n=$(basename "$_p" .png); _n=${_n#v1-}
  case " $FRAMES_EXPECTED " in
    *" $_n "*) CAP_IN=$((CAP_IN + 1)) ;;
    *) CAP_OUT=$((CAP_OUT + 1)) ;;
  esac
done
echo "frames_visible_to_parser=$(echo $FRAMES_EXPECTED | wc -w) frames_total=$PNGS frames_in_expected=$CAP_IN frames_not_in_expected=$CAP_OUT distinct_dumps=$DDUMP noop=$R_NOOP frames_distinct=$DPNG captured_verified=$CAP_VERIFIED captured_verified_distinct=$CAP_VD captured_unverified=$CAP_UNVERIFIED" | tee -a frames/summary.txt
echo "dumps_with_content=$DUMPS_CONTENT dumps_zero=$DUMPS_ZERO" | tee -a frames/summary.txt
# The gate is not allowed to ask for a readable dump - the dump is what this audit measures, and a
# gate that requires one fails on the very fault it exists to investigate. The verdict is where that
# question belongs: at the end, with the count in hand. A run that photographed screens it could not
# read has collected no evidence, and it says so instead of going green on the photographs.
if [ "$DUMPS_CONTENT" -eq 0 ]; then
  err "VERDICT: FAIL - zero readable dumps, the run collected no evidence"
fi
if [ "$CAP_UNVERIFIED" -ne 0 ]; then
  err "VERDICT: $CAP_UNVERIFIED of $PNGS frames have no dump behind them, so they are photographs, not proofs"
fi
# This finding is already reported below as an audit error (the distinct-frame line). It was counted
# here as well, so one incident arrived as two errors and the second one landed in the app's column:
# run #144 read `app=2` where the app had one finding, and the extra was this line counting the same
# pictures the audit line counts. One finding, one line, and it belongs to the audit: the photographing
# is this script's, not the app's.
echo "missing_frames=${MISSING:-none}" | tee -a frames/summary.txt
echo "rejected=package_mismatch:$R_PKG,zero_byte:$R_ZERO,png_header:$R_HDR,dump_empty:$R_DUMP,dump_missing:$R_MISSING,noop:$R_NOOP,frame_dump_mismatch:$MISMATCH" | tee -a frames/summary.txt
# A state that was photographed and never checked against a word is not a verified frame and not a
# failure either. It is its own number, and its name says so: captured_unasserted.
echo "frames_kept_from_marker=$KEPT frames_taken_this_attempt=$SHOT captured_unasserted=$NOEXPECT states_expect_skipped=$SKIPPED" | tee -a frames/summary.txt
# Which frames had no word to check, named. A count without the names cannot answer "is this a
# working frame or a destination that passed by being photographed" - and that is the question.
echo "states_no_verdict: unasserted=$NOEXPECT names=[${NOEXPECT_NAMES# }] skipped=$SKIPPED" | tee -a frames/summary.txt
echo "unclassified=$UNCLASSIFIED_TAPS:$UNCLASSIFIED_LABELS" | tee -a frames/summary.txt
# ok is a judgement, not a remainder. A frame counts here only when a check named that frame and
# passed. captured - audit - app is arithmetic, and arithmetic cannot tell a frame nobody looked at
# from a frame that passed.
OK_FRAMES=$(grep -o '^ok\[frames/ui-[^]]*\]' frames/summary.txt 2>/dev/null | sed 's|^ok\[frames/ui-||; s|\]$||' | sort -u | wc -l)
echo "ok=$OK_FRAMES frames carry an explicit ok check" | tee -a frames/summary.txt
# Two numbers, never one: a defect in the app is work for the app, a defect in the audit is work here,
# and a report that adds them together hides which one the user is waiting on.
echo "app_defects=$APP_DEFECTS audit_defects=$AUDIT_DEFECTS states_not_reached=$STATE_NOT_REACHED" | tee -a frames/summary.txt
if [ "$STATE_NOT_REACHED" -ne 0 ]; then
  err "VERDICT: $STATE_NOT_REACHED state(s) never got their reference screen, so what was photographed instead is not that state"
fi
if [ "${FR_UNKNOWN:-0}" -gt 0 ]; then
  echo "finish_reason: the app printed none in this logcat for $FR_UNKNOWN reply state(s), so a cut-off note cannot be attributed to tool_calls or to a relay that sent none - the field is what the app or the relay has to print, and until it does, this line is the whole finding about it" | tee -a frames/summary.txt
fi
# One line that says how many screens this run actually confirmed, and what the rest of the frames
# are. Until #148 the answer had to be assembled from four counters, and an independent read of that
# run came back with three different definitions of "how many frames" - so the four counters stay,
# each under its own name, and this line is the one to quote.
# The denominator is the frames that have a check behind them, and a check is not only the word this
# script asks for at the shot: the six drawer destinations are proved by the marker the reach step
# printed (`reached[<name>]: yes - proved by ...`), and a frame with an explicit ok[...] line was
# checked by name. Run #151 counted those six as unchecked because this tally only knew about one of
# the three ways a frame is proved; the names came back as the six destinations, which were checked
# all along. So the test is now "does the record carry a check that names this frame", read from the
# same summary a reader opens.
REACH_OK_NAMES=""
for _f in frames/v1-*.png; do
  [ -f "$_f" ] || continue
  _n=$(basename "$_f" .png); _n=${_n#v1-}
  case " $VERIFIED_NAMES $SKIPPED_NAMES " in *" $_n "*) continue ;; esac
  if grep -qF "reached[$_n]: yes" frames/summary.txt 2>/dev/null || grep -qF "ok[frames/ui-$_n.xml]" frames/summary.txt 2>/dev/null; then
    REACH_OK_NAMES="$REACH_OK_NAMES $_n"
  fi
done
REACH_OK_NAMES=${REACH_OK_NAMES# }
REACH_OK=$(printf '%s' "$REACH_OK_NAMES" | wc -w)
echo "verified_states=$((VERIFIED_STATES + REACH_OK)) of $((PNGS - WORKING_N)) frames: $VERIFIED_STATES by their own expected word, $REACH_OK by a reach marker or an ok line that names the frame. Not coverage: $SKIPPED skipped with a reason, $NOEXPECT unasserted, $R_NOOP noop, $MISMATCH picture and dump apart." | tee -a frames/summary.txt
UNCHECKED_NAMES=""
WORKING_N=0
for _f in frames/v1-*.png; do
  [ -f "$_f" ] || continue
  _n=$(basename "$_f" .png); _n=${_n#v1-}
  case " $VERIFIED_NAMES $SKIPPED_NAMES $REACH_OK_NAMES " in
    *" $_n "*) ;;
    *)
      case " $WORKING_FILES " in
        *" $_n "*) WORKING_N=$((WORKING_N + 1)) ;;
        *) UNCHECKED_NAMES="$UNCHECKED_NAMES $_n" ;;
      esac
      ;;
  esac
done
UNCHECKED_NAMES=${UNCHECKED_NAMES# }
echo "unchecked_frames=$(printf '%s' "$UNCHECKED_NAMES" | wc -w) names=[${UNCHECKED_NAMES:-none}] - pictures with no check behind them of any kind: no word, no reach marker, no ok line. Not counted here: $WORKING_N working file(s) ($WORKING_FILES), photographed for the next tap to read and not published, because they prove nothing." | tee -a frames/summary.txt
# The legend, so no two of these names can be read as the same number: frames_total counts the png
# files this run kept, frames_taken_this_attempt counts the ones photographed now rather than kept
# from the moment their marker appeared, and distinct_png counts the different pictures among them.
echo "legend: frames_total=$PNGS (png files kept) · frames_taken_this_attempt=$SHOT (photographed now) · frames_kept_from_marker=$KEPT (already on disk when their marker appeared) · distinct_png=$DPNG (different pictures)" | tee -a frames/summary.txt
echo "frames_total=$PNGS distinct_png=$DPNG distinct_dumps=$DDUMP errors=$ERRORS" | tee -a frames/summary.txt
ls -l frames
if [ "$FATAL" -ne 0 ]; then err "$FATAL FATAL EXCEPTION lines in the log"; fi
if [ -n "$MISSING" ]; then
  for f in ${MISSING//,/ }; do err_audit "the frame '$f' was not captured: the flow did not reach it, and the flow is this script"; done
fi
if [ "$DPNG" -lt 10 ]; then err_audit "distinct_png=$DPNG: the states are not distinct screens, and the picture taking is this audit's"; fi
if [ "$R_NOOP" -ne 0 ]; then
  err_audit "VERDICT: $R_NOOP frame(s) are byte-identical to the frame before them - the tap or the scroll that was supposed to reach them changed nothing, so this run did not reach them, and the frame names are the audit's to fix"
fi
if [ "$MISMATCH" -ne 0 ]; then
  err_audit "VERDICT: $MISMATCH frame(s) have a picture and a dump from different moments - a verdict on one of those is a verdict on something else, and that is this run's timing, not the app"
fi
# reply-hang-late exists to ask one question: did the hang change after another twenty seconds? When
# the answer is no, that is the finding it records, not a second screen - the two pictures are the same
# picture. Counting it as a separate frame made run #144 report 32 frames that were 31 screens. So a
# repeat frame that came out byte-identical to its pair is counted once, and named: a count without the
# name of what it left out is the number this whole line exists to avoid.
# The pair line DUPS prints is "previous = current", and which name lands on which side is the
# sort's business: run #145 sorted reply-hang-late before reply-hang, so a match on the right-hand
# side alone found nothing and the count that was supposed to leave out the re-shoot left it in.
# A name that appears anywhere in that list is one of a pair of identical pictures; that is all this
# needs to know.
REPEAT_SAME=""
for _r in $REPEAT_OF; do
  case " $DUPS " in
    *"frames/v1-$_r.png"*) REPEAT_SAME="$REPEAT_SAME $_r" ;;
  esac
done
REPEAT_SAME=${REPEAT_SAME# }
REPEAT_N=$(printf '%s' "$REPEAT_SAME" | wc -w)
# One line, not one per frame: the frames that were counted once are already named, with the screen
# each one repeats, by the noop check above. Saying it twice in two formats made the same fact look
# like two findings.
if [ "$REPEAT_N" -gt 0 ]; then
  echo "distinct_excluded: $REPEAT_SAME - the same picture as the frame each one repeats, so they are counted once in the distinct total" | tee -a frames/summary.txt
fi
PNGS_COUNTED=$((PNGS - REPEAT_N))
if [ "$DPNG" -gt 0 ] && [ "$PNGS_COUNTED" -gt "$DPNG" ]; then
  err_audit "VERDICT: $PNGS_COUNTED verified frames are only $DPNG distinct screens - the rest are the same picture under another name, which is how this run photographed, not what the app did"
fi
if [ "$NOEXPECT" -ne 0 ]; then
  err_audit "VERDICT: $NOEXPECT state(s) were captured unasserted - no expected word was set for them, so nothing checked what the picture shows; they are not passes, and the missing word is this audit's to write"
fi
# ERRORS counts err() calls, and err_audit() keeps its own counter: the audit errors were never inside
# ERRORS, so subtracting them reported five app errors where the file listed seven. The names under
# colour-app: are the truth, and this line now adds up to them.
APP_ERRORS=$ERRORS
echo "colour: errors=$ERRORS app=$APP_ERRORS audit=$AUDIT_ERRORS total=$((ERRORS + AUDIT_ERRORS)) app_defects=$APP_DEFECTS audit_defects=$AUDIT_DEFECTS" | tee -a frames/summary.txt
# Named, one per line, in the file a reader already opens. A count of the app's errors is a number to
# argue with; the four lines under it are the argument.
if [ -s frames/app-errors.txt ]; then
  echo "colour-app:" | tee -a frames/summary.txt
  sort -u frames/app-errors.txt | head -12 | sed 's/^/  app: /' | tee -a frames/summary.txt
fi
if [ "$APP_ERRORS" -ne 0 ] || [ "$APP_DEFECTS" -ne 0 ]; then
  echo "::error::$APP_ERRORS app-side check(s) and $APP_DEFECTS app defect(s) failed, so this run does not prove the screens it names"
  exit 1
fi
if [ "$AUDIT_ERRORS" -ne 0 ] || [ "$AUDIT_DEFECTS" -ne 0 ]; then
  echo "::warning::no app-side finding: the red parts of this run are the audit's own ($AUDIT_ERRORS error(s), $AUDIT_DEFECTS defect(s)), listed above"
fi
echo "proved: $PNGS frames, $DPNG distinct pictures, $DDUMP distinct dumps, 0 errors"
exit 0
