#!/usr/bin/env bash
# The room-link path on the build a person actually installs.
#
# Every other run in this repo builds with ui_audit=true, which writes the audit interceptor and the
# seeded audit-1 provider into the tree AND removes the bypass from RoomLinkPage.kt - so the app
# arrives configured and the room-link page, the state Thomas meets on a fresh install, is never on
# any frame. Run 52983667708 measured that: after pm clear the app opened on the chat screen
# (Conversation list|New Chat|audit-1 (Audit)) and the one EditText was the composer.
#
# This runs on ui_audit=false, where the bypass is not in the tree at all: no provider, no link, the
# relay answering 503, and one question - does the app tell the person the truth and keep the link?
#
# One verdict line at the end: roomlink_verdict=measured|not_measured. not_measured is a red run.
set -uo pipefail
PKG=${PKG:-me.rerere.rikkahub}
FRAMES=${FRAMES:-frames}
ERRORS=0
mkdir -p "$FRAMES"

adbq() { adb "$@" </dev/null; }
err() { echo "::error::$*"; ERRORS=$((ERRORS + 1)); echo "error: $*" >> "$FRAMES/summary.txt"; }
say() { echo "$*" | tee -a "$FRAMES/summary.txt"; }
verdict() { echo "roomlink_verdict=$1 reason=$2" | tee -a "$FRAMES/summary.txt"; }

fresh_dump() {                # fresh_dump <name> -> $FRAMES/ui-<name>.xml, non-empty or it fails
  local name="$1" f="/sdcard/u-$$-$RANDOM.xml" out bytes i
  for i in 1 2 3; do
    out=$(adbq shell uiautomator dump "$f" 2>&1 || true)
    case "$out" in *"dumped to"*) : ;; *) continue ;; esac
    adbq exec-out cat "$f" > "$FRAMES/ui-$name.xml" 2>/dev/null || true
    bytes=$(wc -c < "$FRAMES/ui-$name.xml" 2>/dev/null | tr -d ' ')
    case "$bytes" in ''|*[!0-9]*) bytes=0 ;; esac
    if [ "$bytes" -gt 0 ]; then adbq shell rm -f "$f" >/dev/null 2>&1 || true; return 0; fi
  done
  adbq shell rm -f "$f" >/dev/null 2>&1 || true
  echo "dump[$name]: nothing was written after 3 attempts" >&2
  return 1
}
shot() { adbq exec-out screencap -p > "$FRAMES/v1-$1.png" 2>/dev/null || true; }
tap_at() { adbq shell input tap $1 $2 >/dev/null 2>&1 || true; sleep 2; }
texts() { grep -oE 'text="[^"]+"' "$1" 2>/dev/null | sed 's/^text="//; s/"$//' | grep -v '^$'; }
has() { grep -qF -- "$2" "$1" 2>/dev/null; }

# Which build this is, from the job's own environment rather than from the branch name: the parent
# asked for this line, and it also answers whether UI_AUDIT reaches the audit job at all (it is
# set on the build steps in v1-build.yml, not on this one - so `unset` here is expected and says so).
echo "ui_audit=${UI_AUDIT:-unset}"
echo "--- what the apk carries ---"
echo "roomlink: this is the ui_audit=false build, so there is no bypass in the tree and no seeded provider"
echo "---"

# 1) the relay, before anything is touched
# The address comes from the apk the job installed, not from a secret in this job's environment:
# run 52996090000 failed with `RELAY_BASE_URL is not set in this job` because the token is a build-time
# secret by rule 21 and this job never had it. The app carries the same address in its own assets, and
# reading it there also proves the build was made with one.
# The apk is the one the job picked, not the first one in the directory.
# Run 53033759805: the workflow's `Pick the x86_64 release apk` step chose the x86_64 apk and exported
# it as $APK, and this line re-picked with `find ... | head -1`, which returned the arm64 split. The
# emulator refused it (INSTALL_FAILED_NO_MATCHING_ABIS) and the run measured nothing while printing
# not_measured. Two components choosing "the apk" is one choice too many: the job's choice wins, and
# this only falls back when the job gave none - and says which of the three ways it got here.
APK_SRC="job-env"
APK="${APK:-}"
if [ -z "$APK" ] || [ ! -f "$APK" ]; then
  APK=$(find /tmp/apk -name '*x86_64-release.apk' 2>/dev/null | head -1)
  APK_SRC="glob-x86_64-release"
fi
if [ -z "$APK" ] || [ ! -f "$APK" ]; then
  APK=$(find /tmp/apk -name '*.apk' 2>/dev/null | head -1)
  APK_SRC="glob-any"
fi
if [ -z "$APK" ] || [ ! -f "$APK" ]; then
  verdict not_measured "no apk in /tmp/apk, so the address the app was built with could not be read"
  exit 1
fi
APK_SHA256=$(sha256sum "$APK" | cut -d' ' -f1)
say "roomlink: apk source=$APK_SRC file=$(basename "$APK") sha256=$APK_SHA256"
# The job's own sha is the one that goes in the report, so a disagreement here is a red run: it means
# the file about to be installed is not the file the job chose, whatever the reason.
if [ -n "${APK_SHA:-}" ] && [ "$APK_SHA" != "$APK_SHA256" ]; then
  verdict not_measured "the job picked sha256=$APK_SHA and this script would install sha256=$APK_SHA256 ($(basename "$APK")), so the file measured here is not the file the job chose"
  exit 1
fi
# The address the APP uses, not just the one a file mentions. RoomLink.kt carries the host as a
# constant, and assets/v1-defaults.json is written but never read by the app - so a check that typed
# the asset's value could pass while the app talked to a different address, which is a test path that
# is not the production path. Both are read, the app's constant is what gets typed, and a disagreement
# is a red run rather than a quiet pick of one of them.
HOST_DEX=$(unzip -p "$APK" 'classes*.dex' 2>/dev/null | strings -n 8 | grep -oE 'relay\.[A-Za-z0-9.-]+\.workers\.dev' | sort -u | head -1)
HOST_ASSET=$(unzip -p "$APK" 'assets/v1-defaults.json' 2>/dev/null | grep -oE 'relay\.[A-Za-z0-9.-]+\.workers\.dev' | head -1)
say "roomlink: address in the app's code=${HOST_DEX:-none} in the asset=${HOST_ASSET:-none}"
if [ -n "$HOST_DEX" ] && [ -n "$HOST_ASSET" ] && [ "$HOST_DEX" != "$HOST_ASSET" ]; then
  verdict not_measured "the asset and the app disagree on the relay address (code=$HOST_DEX asset=$HOST_ASSET), so any address typed here is not certainly the app's"
  exit 1
fi
HOST="${HOST_DEX:-$HOST_ASSET}"
if [ -z "$HOST" ]; then
  verdict not_measured "no relay address in the apk's code and none in its asset (apk=$(basename "$APK")), so there is nothing to type"
  exit 1
fi
# A room link, not the relay's address. Measured 31 Dec: GET /api/messages on the origin answers
# 404 Not found, while GET /r/<token>/api/messages answers 401 bad_token - the room route exists and
# the origin has none. So typing the origin measured nothing and its 404 was read as "the app cannot
# reach anything" for four days. The link comes from ROOM_LINK when the run has one; without it this
# run says so by name instead of failing later on a screen that was never going to appear.
BASE=""
ENTERED_SRC=room-link
if [ -n "${ROOM_LINK:-}" ]; then
  BASE="$ROOM_LINK"
  say "roomlink: using ROOM_LINK len=$(printf '%s' "$ROOM_LINK" | wc -c) hash8=$(printf '%s' "$ROOM_LINK" | sha256sum | cut -c1-8)"
elif [ -n "${ROOM_TOKEN:-}" ]; then
  BASE="https://$HOST/r/$ROOM_TOKEN/"
  ENTERED_SRC=room-token
  say "roomlink: using ROOM_TOKEN len=$(printf '%s' "$ROOM_TOKEN" | wc -c) hash8=$(printf '%s' "$ROOM_TOKEN" | sha256sum | cut -c1-8)"
else
  # No link in this job, and none can be minted while the store is closed (postgres, sb 402 until
  # 2027-01-07). The one question that can still be answered without a secret is whether the app keeps
  # the /v1 that was typed into it - so the address the parent actually sent is used as the entered
  # value, built from the apk's own host. It is labelled as a probe, and the run says in words that it
  # measured the strip and not a room link, so nobody reads its outcome as the NotReady path passing.
  BASE="https://$HOST/v1"
  ENTERED_SRC=probe-v1
  say "roomlink: no ROOM_LINK and no ROOM_TOKEN in this job, so the entered address is a /v1 probe built from the apk's own host - this measures the strip, not a room link, and the NotReady path stays unmeasured"
fi
HOST=$(echo "$BASE" | sed -E 's#https?://([^/]+).*#\1#')
say "roomlink: address read from the apk's own asset: host=$HOST"
CODE=$(curl -sS -o /dev/null -m 15 -w '%{http_code}' "https://$HOST/v1/models" 2>/dev/null) || CODE=""
say "roomlink: relay http=$CODE host=$HOST"
case "$CODE" in 5??) say "roomlink: the relay answers 5xx, which is the condition this path exists for" ;;
  *) say "roomlink: the relay answered '${CODE:-nothing}', not 5xx - what follows measures the app against that answer, not against a closed store" ;; esac

# 2) a clean install: no link, no provider, the first screen a person sees
#
# The apk was never installed here. emu-audit5.sh installs it (`adbq install -r "$APK"`) and the tour
# has always opened the app; this script went straight to `pm clear` and a launch. So every run of it
# measured an emulator with no app on it, and reported the launcher it found as "the app does not
# open" - runs 53000484846, 53004148498, 53014120864, 53021107728. The install is now this script's
# own step, its output is printed, and a failed install stops the run by name instead of turning into
# a verdict about the app.
say "roomlink: installing $(basename "$APK")"
INSTALL_OUT=$(adbq install -r "$APK" 2>&1); INSTALL_RC=$?
printf '%s\n' "$INSTALL_OUT" | tail -5 | sed 's/^/roomlink:   /'
say "roomlink: install rc=$INSTALL_RC"
case "$INSTALL_OUT" in
  *Success*) say "roomlink: installed" ;;
  *) err "[roomlink] the apk did not install (rc=$INSTALL_RC): $(printf '%s' "$INSTALL_OUT" | tr '\n' ' ' | cut -c1-200)"
     verdict not_measured "install_failed rc=$INSTALL_RC"
     exit 1 ;;
esac
say "roomlink: pm path $PKG after install=[$(adbq shell pm path "$PKG" 2>&1 | tr '\n' ' ')]"
adbq shell pm clear "$PKG" >/dev/null 2>&1 || true
sleep 3
# Run 53004148498 said the first screen was the LAUNCHER's home menu ("Wallpaper & style", "Widgets",
# "Home settings"), which means the app never reached the screen - and the old launch could not say why:
# `monkey ... || true` throws its exit code away. So the launch is now named, and four things are printed
# verbatim: am start -W, pidof, the crash buffer, and the filtered main log. Each one picks a different
# repair: a refused start is a wrong component in this script, no pid is a crash on open, and a live pid
# that is not focused is a window/permission problem.
# The package name is read out of the apk, not assumed. It was `PKG=${PKG:-me.rerere.rikkahub}` with
# nothing checking that the build carries that name, and run 53021107728's ActivityManager carried
# `Invalid packageName: me.rerere.rikkahub` while the check talked to it anyway.
APK_PKG=""; APK_ACT=""
if command -v aapt >/dev/null 2>&1; then
  APK_PKG=$(aapt dump badging "$APK" 2>/dev/null | sed -n "s/^package: name='\([^']*\)'.*/\1/p" | head -1)
  APK_ACT=$(aapt dump badging "$APK" 2>/dev/null | sed -n "s/^launchable-activity: name='\([^']*\)'.*/\1/p" | head -1)
  say "roomlink: aapt dump badging package=${APK_PKG:-none} launchable=${APK_ACT:-none}"
else
  # No aapt on the runner: the manifest is binary XML, but its string pool still carries the package
  # name as plain text, so it is read rather than guessed.
  APK_PKG=$(unzip -p "$APK" AndroidManifest.xml 2>/dev/null | strings -n 6 | grep -E '^[a-z][a-z0-9_]*(\.[a-z0-9_]+)+$' | head -1)
  say "roomlink: no aapt on this runner; package read from AndroidManifest.xml strings=${APK_PKG:-none}"
fi
INSTALLED=$(adbq shell pm list packages 2>/dev/null | tr -d '\r' | sed 's/^package://' | grep -i rikka | tr '\n' ' ')
say "roomlink: installed packages matching rikka=[$INSTALLED]"
say "roomlink: pm path $PKG=[$(adbq shell pm path "$PKG" 2>&1 | tr '\n' ' ')]"
case " $INSTALLED " in
  *" $PKG "*) : ;;
  *)
    err "[roomlink] the package '$PKG' is not installed on this emulator - the packages matching rikka are [$INSTALLED] and the apk declares '${APK_PKG:-unknown}'. Nothing was launched, so nothing here says anything about the app"
    verdict not_measured "not_installed pkg=$PKG installed=[$INSTALLED] apk_pkg=${APK_PKG:-unknown}"
    exit 1
    ;;
esac
ACT=$(adbq shell cmd package resolve-activity --brief -c android.intent.category.LAUNCHER "$PKG" 2>/dev/null | tr -d '\r' | tail -1)
say "roomlink: launcher activity=${ACT:-none}"
# Run 53021107728 passed this straight to `am start -n` and the system answered
# `Bad component name: No ...` with rc=255: resolve-activity had returned a sentence, not a component,
# and the check spent four runs photographing the launcher instead of saying that. So the value is
# validated before it is used, and when it is not a component the package itself is asked about.
case "$ACT" in
  */*) : ;;
  *)
    say "roomlink: resolve-activity did not return a component, so nothing was launched"
    say "roomlink: installed packages matching rikka=[$(adbq shell pm list packages 2>/dev/null | grep -i rikka | tr '\n' ' ')]"
    say "roomlink: pm path $PKG=[$(adbq shell pm path "$PKG" 2>&1 | tr '\n' ' ')]"
    say "roomlink: pm list packages | wc -l=[$(adbq shell pm list packages 2>/dev/null | wc -l)]"
    err "[roomlink] the package '$PKG' has no launchable component on this emulator (resolve said: $ACT) - either the apk is not installed here or its package name is not $PKG"
    verdict not_measured "no_component pkg=$PKG resolve=[${ACT:-empty}]"
    exit 1
    ;;
esac
say "roomlink: am start -W says:"
# Kept in a variable as well as printed: run 53014120864 printed all of this above the last 350 lines,
# and the job page shows only the tail, so the launch evidence was unreadable in the one run that
# needed it. The same four facts are repeated in the verdict line at the end, where they always land.
START_OUT=$(adbq shell am start -W -n "${ACT:-$PKG}" 2>&1); START_RC=$?
say "roomlink: am start -W rc=$START_RC"
printf '%s\n' "$START_OUT" | sed 's/^/roomlink:   /' || true
START_ONE=$(printf '%s' "$START_OUT" | tr '\n' ' ' | cut -c1-110)
sleep 5
PID=$(adbq shell pidof "$PKG" 2>/dev/null | tr -d '\r')
say "roomlink: pidof after 5s=${PID:-none}"
say "roomlink: pm path $PKG after the launch=[$(adbq shell pm path "$PKG" 2>&1 | tr '\n' ' ')]"
CRASH=$(adbq logcat -d -b crash 2>&1 | grep -c . || true)
say "roomlink: logcat -d -b crash says (${CRASH:-0} line(s)):"
# The count alone says nothing: zero can mean "no crash" and it can mean "could not read". The first
# ten lines are printed, and an empty buffer says `crash=empty` in words.
CRASH_HEAD=$(adbq logcat -d -b crash 2>&1 | head -10 | tr '\n' '|' | cut -c1-400)
adbq logcat -d -b crash 2>&1 | tail -40 | sed 's/^/roomlink:   /' || true
if [ "${CRASH:-0}" -eq 0 ] 2>/dev/null; then say "roomlink: crash=empty"; fi
FILT=$(adbq logcat -d 2>&1 | grep -cE 'AndroidRuntime|FATAL|ActivityManager|libc' || true)
say "roomlink: logcat filtered says (${FILT:-0} line(s)):"
adbq logcat -d 2>&1 | grep -E 'AndroidRuntime|FATAL|ActivityManager|libc' | tail -40 | sed 's/^/roomlink:   /' || true
# What the system did with the package at launch: a start that was refused, a process that died, and a
# window that was displayed are three different sentences, and the app's own log cannot say any of them.
AM=$(adbq logcat -d 2>/dev/null | grep -E "ActivityManager.*($PKG|Displayed|START u0|has died)" | tail -12 | tr '\n' '|' | cut -c1-600)
say "roomlink: ActivityManager around the launch=[${AM:-none}]"
FOCUS=$(adbq shell dumpsys window 2>/dev/null | grep -m1 mCurrentFocus | tr -d '\r')
say "roomlink: focus=${FOCUS:-none}"
sleep 4
if ! fresh_dump roomlink-1; then verdict not_measured "no dump of the first screen"; exit 1; fi
FIELDS=$(grep -o 'class="android.widget.EditText"' "$FRAMES/ui-roomlink-1.xml" | wc -l | tr -d ' ')
case "$FIELDS" in ''|*[!0-9]*) FIELDS=0 ;; esac
if has "$FRAMES/ui-roomlink-1.xml" "إرسال"; then SCREEN=chat
elif [ "$FIELDS" -gt 0 ]; then SCREEN=roomlink
else SCREEN=unknown; fi
say "roomlink: first_screen=$SCREEN editfields=$FIELDS - chat means this build also opens past the gate, which contradicts ui_audit=false"
if [ "$SCREEN" != "roomlink" ]; then
  # A verdict of 'unknown' with no words is the same mistake as counting an element: it says what the
  # screen is not and nothing about what it is. Run 53000484846 printed `first_screen=unknown
  # editfields=0` and left the next reader with no way to see the screen - so the words are printed.
  echo "roomlink: the first screen carries these words:"
  texts "$FRAMES/ui-roomlink-1.xml" | sed 's/^/roomlink:   /' | head -30
  shot roomlink-unknown
  err "[roomlink] the first screen after a clean install is '$SCREEN', not the room-link page, so nothing below measured the path"
  # One line, at the end, carrying the four facts that name the cause. It is printed again here because
  # the page keeps the tail: the diagnosis has to survive the log viewer, not only the log file.
  say "roomlink_launch: rc=${START_RC:-none} pid=${PID:-none} crash_lines=${CRASH:-0} filtered_lines=${FILT:-0} focus=${FOCUS:-none}"
  say "roomlink_launch: crash=[${CRASH_HEAD:-empty}]"
  say "roomlink_launch: activitymanager=[${AM:-none}]"
  say "roomlink_launch: am start -W said [$START_ONE]"
  verdict not_measured "first_screen=$SCREEN rc=${START_RC:-none} pid=${PID:-none} crash_lines=${CRASH:-0} filtered_lines=${FILT:-0} focus=${FOCUS##* }"
  exit 1
fi
shot roomlink-1

# 3) the address, then the connect button that sits under the field - not the first Button in tree
XY=$(python3 - "$FRAMES/ui-roomlink-1.xml" <<'PYF'
import re, sys, xml.etree.ElementTree as ET
root = ET.parse(sys.argv[1]).getroot()
for n in root.iter("node"):
    if (n.get("class") or "") == "android.widget.EditText":
        m = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", n.get("bounds") or "")
        if m:
            x1, y1, x2, y2 = map(int, m.groups()); print((x1+x2)//2, (y1+y2)//2); raise SystemExit(0)
raise SystemExit(1)
PYF
)
if [ -z "$XY" ]; then err "[roomlink] the link page carries no text field"; verdict not_measured "no link field"; exit 1; fi
tap_at $XY
adbq shell input text "$BASE" >/dev/null 2>&1 || true
sleep 2
fresh_dump roomlink-2 || true
XY=$(python3 - "$FRAMES/ui-roomlink-2.xml" <<'PYB'
import re, sys, xml.etree.ElementTree as ET
root = ET.parse(sys.argv[1]).getroot()
fields, buttons = [], []
for n in root.iter("node"):
    m = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", n.get("bounds") or "")
    if not m: continue
    x1, y1, x2, y2 = map(int, m.groups())
    if (n.get("class") or "") == "android.widget.EditText": fields.append(y2)
    if (n.get("class") or "") == "android.widget.Button": buttons.append(((x1+x2)//2, (y1+y2)//2, y1))
if not fields or not buttons: raise SystemExit(1)
below = [b for b in buttons if b[2] >= max(fields)]
pick = below[0] if below else max(buttons, key=lambda b: b[2])
print(pick[0], pick[1])
PYB
)
if [ -z "$XY" ]; then
  err "[roomlink] connect=not_measured: no Button under the link field, so the address was typed and never sent"
  verdict not_measured "connect=not_measured"
  exit 1
fi
tap_at $XY

# 3b) what the app actually kept, read from its own storage rather than from the screen.
# The parent's question is one: did the /v1 come off. The host is identical either way, so the host
# proves nothing - the value in storage does. `run-as` works because this build is debuggable, and
# when it returns nothing that is printed as absent instead of being left to look like agreement.
read_stored_base() {
  local files f u out
  files=$(adbq exec-out run-as "$PKG" sh -c "find /data/data/$PKG -maxdepth 4 -type f 2>/dev/null" 2>/dev/null | tr -d '\r')
  if [ -z "$files" ]; then echo "run-as-returned-nothing"; return 0; fi
  out=""
  while IFS= read -r f; do
    case "$f" in *"$PKG"*) : ;; *) continue ;; esac
    u=$(adbq exec-out run-as "$PKG" cat "$f" 2>/dev/null | tr -c '[:print:]' '\n' \
        | grep -oE 'https?://[A-Za-z0-9._~:/?#@!$&*+,;=%+-]+' | grep -F "$HOST" | head -2 | tr '\n' ' ')
    [ -n "$u" ] && out="$out $u"
  done <<EOF
$files
EOF
  printf '%s' "$out" | tr ' ' '\n' | grep -F "$HOST" | head -1
}
STORED_FILES=$(adbq exec-out run-as "$PKG" sh -c "find /data/data/$PKG -maxdepth 4 -type f 2>/dev/null" 2>/dev/null | tr -d '\r')
STORED_BASE=$(read_stored_base)
say "roomlink: entered=$BASE entered_source=${ENTERED_SRC:-unknown}"
case "$STORED_BASE" in
  run-as-returned-nothing)
    say "roomlink: stored base=absent (run-as returned no files, so either this build is not debuggable or its storage is elsewhere)" ;;
  "")
    say "roomlink: stored base=absent (nothing in the app's storage carried $HOST); the files it read were: $(printf '%s' "$STORED_FILES" | tr '\n' ' ' | cut -c1-300)" ;;
  *)
    say "roomlink: stored base=$STORED_BASE" ;;
esac
# The one thing that separates "the address is right" from "the address was typed and ignored": the
# entered value and the kept value, side by side, with a named outcome rather than a reader's inference.
case "$BASE" in
  */v1|*/v1/)
    case "$STORED_BASE" in
      */v1|*/v1/) err "[roomlink] entered=$BASE ends in /v1 and the stored value does too: the strip did not happen" ;;
      ""|run-as-returned-nothing) say "roomlink: strip=unproven (the entered address ends in /v1 and nothing was read from storage)" ;;
      *) say "roomlink: strip=yes (the entered address ended in /v1 and the stored one does not)" ;;
    esac ;;
  *) say "roomlink: strip=not-applicable (the entered address carries no /v1 on the end)" ;;
esac

# 4) NotReady: the sentence, the relay's own word, and something to press
found=0
for i in 1 2 3 4 5 6 7 8; do
  sleep 5
  fresh_dump notready-1 || continue
  has "$FRAMES/ui-notready-1.xml" "إعادة المحاولة" && { found=1; break; }
done
if [ "$found" -ne 1 ]; then
  # "no retry button" says what was not there and nothing about what was. Run 53025435650 failed here
  # and left the next reader with no idea what the app showed after اتصال - the same "count instead of
  # name" error the whole day was made of. The screen's own words, the focus, and whatever the app
  # logged about the network are printed, then the frame, then the verdict.
  say "roomlink: after اتصال the screen says:"
  texts "$FRAMES/ui-notready-1.xml" 2>/dev/null | head -25 | sed 's/^/roomlink:   /' || true
  say "roomlink: after اتصال focus=$(adbq shell dumpsys window 2>/dev/null | grep -m1 mCurrentFocus | tr -d '\r')"
  NET=$(adbq logcat -d 2>/dev/null | grep -iE "okhttp|http|relay|RoomLink|retrofit|Exception|503|NotReady" | tail -15 | tr '\n' '|' | cut -c1-800)
  say "roomlink: after اتصال app network lines=[${NET:-none}]"
  shot roomlink-after-connect
  WORDS=$(texts "$FRAMES/ui-notready-1.xml" 2>/dev/null | head -8 | tr '\n' '/')
  if has "$FRAMES/ui-notready-1.xml" "this is the relay address"; then
    # The app did the right thing with this input: the link handed to it was the relay's own address,
    # and the app said so instead of calling it a network failure. That is a measured behaviour, and it
    # is still not the NotReady path, so the run is red and says which of the two it measured.
    say "roomlink: the app refused the relay address and pointed at the chat for a room link - the input was not a room link, so NotReady was never on this path"
    verdict origin_refused "entered=$BASE stored=${STORED_BASE:-absent} words=[$WORDS]"
    exit 1
  fi
  err "[roomlink] after اتصال the screen never showed a retry button: the app did not arrive at NotReady; the screen said [$WORDS]"
  verdict not_measured "no NotReady screen after اتصال words=[$WORDS] focus=$(adbq shell dumpsys window 2>/dev/null | grep -m1 mCurrentFocus | tr -d '\r' | sed 's/.*u0 //')"
  exit 1
fi
shot notready-1
N=0
for w in "الريلاي شغال، بس مخزن الرسايل مش مقروء دلوقتي. جرّب تاني بعد شوية." "store_unreadable" "إعادة المحاولة"; do
  has "$FRAMES/ui-notready-1.xml" "$w" && N=$((N + 1))
done
say "roomlink: notready found=$N of 3 (sentence + the relay's own word + a retry button)"
[ "$N" -eq 3 ] || err "[roomlink] NotReady is missing part of what it has to say: found=$N of 3"

# 5) retry: pressed once, photographed again; it must stay on NotReady while the store is closed
XY=$(python3 - "$FRAMES/ui-notready-1.xml" <<'PYR'
import re, sys, xml.etree.ElementTree as ET
root = ET.parse(sys.argv[1]).getroot()
for n in root.iter("node"):
    if (n.get("text") or "") == "إعادة المحاولة":
        m = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", n.get("bounds") or "")
        if m:
            x1, y1, x2, y2 = map(int, m.groups()); print((x1+x2)//2, (y1+y2)//2); raise SystemExit(0)
raise SystemExit(1)
PYR
)
if [ -n "$XY" ]; then
  tap_at $XY
  ok=0
  for i in 1 2 3 4 5 6; do sleep 5; fresh_dump notready-2 || continue; has "$FRAMES/ui-notready-2.xml" "إعادة المحاولة" && { ok=1; break; }; done
  shot notready-2
  if [ "$ok" -eq 1 ]; then say "roomlink: retry stayed on NotReady, which is right while the store is closed"
  else err "[roomlink] after pressing إعادة المحاولة the app left NotReady with nothing to press; frames/ui-notready-2.xml is where it went"; fi
fi

# 6) the restart: the proof that the link was kept, not that a screen said so
adbq shell am force-stop "$PKG" >/dev/null 2>&1 || true
sleep 2
adbq shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1 || true
sleep 12
fresh_dump notready-relaunch || true
shot notready-relaunch
F2=$(grep -o 'class="android.widget.EditText"' "$FRAMES/ui-notready-relaunch.xml" 2>/dev/null | wc -l | tr -d ' ')
case "$F2" in ''|*[!0-9]*) F2=0 ;; esac
if has "$FRAMES/ui-notready-relaunch.xml" "إعادة المحاولة"; then
  say "roomlink: relaunch link_saved=yes opened=notready"
elif has "$FRAMES/ui-notready-relaunch.xml" "إرسال"; then
  say "roomlink: relaunch link_saved=yes opened=chat - the app kept the link and opened on what it kept"
else
  err "[roomlink] after a restart the app asks for the link again (editfields=$F2): the address was never saved, and the person is asked for it every time"
fi

if [ "$ERRORS" -eq 0 ]; then
  if has "$FRAMES/ui-notready-1.xml" "store_unreadable"; then
    # The relay answering store_unreadable is the closed store, not a wrong address: the address was
    # accepted and the app reached the state this whole path exists for. Named separately, because
    # "measured" alone would let this pass as a working relay.
    verdict relay_503 "the address was accepted, the app reached NotReady with the relay's own word, the retry stayed, and the link survived a restart - the store is closed until 2027-01-07. entered=$BASE stored=${STORED_BASE:-absent}"
  else
    verdict measured "the link page, اتصال, NotReady with its sentence and reason, the retry, and the restart. entered=$BASE stored=${STORED_BASE:-absent}"
  fi
else
  verdict not_measured "$ERRORS check(s) failed, named above"
  exit 1
fi
