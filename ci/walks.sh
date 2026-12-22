#!/usr/bin/env bash
# One path through the app, on its own emulator, with the same three moments photographed as every
# other walk so ten pictures of one moment line up in a grid.
#
#   ci/walks.sh <name> "WalkTest#method [WalkTest#method ...]"
#
# The moments, identical for every walk:
#   01-start     the app after the link is handed to it: the chat, before the path is run
#   02-after-path  the app opened again after its own path
#   03-rotated   the phone turned while that state is loaded, which is where state bugs show
set -euo pipefail

NAME=${1:?walk name}
shift
METHODS=${*:?at least one test method}
# set -u made an unset PAUSE_BETWEEN fatal at the first expansion, which killed all three jobs of
# run 49008665268 on line 98 before a single test ran. A value the job may or may not pass gets a
# default here, where the script owns it, instead of relying on every caller to pass it.
PAUSE_BETWEEN=${PAUSE_BETWEEN:-0}
pausedOnce=0
PKG=com.thomas0maged.relay
TESTER=$PKG.test
APK=$(ls app/build/outputs/apk/release/app-release.apk 2>/dev/null || ls app/build/outputs/apk/release/*.apk | head -1)
TESTAPK=$(ls app/build/outputs/apk/androidTest/release/*.apk | head -1)

adb wait-for-device
for i in $(seq 1 120); do
  if [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; then break; fi
  sleep 2
done
# The geometry a job asks for, applied here rather than in the workflow's script block: the
# emulator action runs a multi-line `script:` one line at a time, so an `if` written there arrives
# at sh as its first line alone and dies with "expecting fi" (run 49006805820, all three jobs).
if [ -n "${WM_SIZE:-}" ]; then
  adb shell wm size "$WM_SIZE"
  adb shell wm density "${WM_DPI:-400}"
  adb shell wm size
  adb shell wm density
fi
adb shell input keyevent 82 || true
# A loaded runner makes System UI and the launcher ANR, and their dialog covers the app.
adb shell settings put global hide_error_dialogs 1 || true
adb shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS > /dev/null 2>&1 || true
sleep 3

echo "installing $APK"
adb install -r -t "$APK"
echo "installing $TESTAPK"
adb install -r -t "$TESTAPK"

rm -rf screenshots && mkdir -p screenshots
adb logcat -c || true

# The evidence is pulled on the way out, whatever the way out is. Every early `exit 1` in this file -
# a hung walk, a method that matched no test, a failed assert - used to leave the job with no
# logcat.txt at all, because the dump further down was never reached. tonight-viewer in run 278
# failed with `Already closed` and nothing to read, so the one artefact that would have said why was
# missing exactly when it was needed (main, 14 Dec). A trap runs on `exit 1` too, and running the
# same dump twice costs nothing.
collect_evidence() {
  adb logcat -d > logcat.txt 2>/dev/null || true
  adb shell dumpsys activity activities > activities.txt 2>/dev/null || true
  adb pull "/sdcard/Android/data/$PKG/files/shots/." screenshots/ >/dev/null 2>&1 || true
}
trap collect_evidence EXIT

snap() {
  local point="$1"
  adb exec-out screencap -p > "screenshots/${NAME}-${point}.png" || true
  echo "photographed ${NAME}-${point}"
}

# Every walk starts from the same screen: the chat, with the link handed over by the runner rather
# than typed, so nothing about it is in the APK.
timeout 1500 adb shell am instrument -w -r -e class "$PKG.LinkGateTest#aRightLinkOpensTheChat" \
  -e relayLink "${WALK_TOKEN:?WALK_TOKEN must be set in the environment}" \
  $( [ -n "${WALK_THREAD:-}" ] && printf -- '-e relayThread %s' "$WALK_THREAD" ) \
  "$TESTER/androidx.test.runner.AndroidJUnitRunner" > link.txt || true
# The link test closes the app when it ends, so this snap used to photograph whatever was behind
# it: run 48768259044 came out blank at 360dp and 411dp and showed the home screen at 432dp, while
# the file name promised the chat. Open the chat again and wait for its header before the frame
# that claims to be it. The wait is bounded and the snap happens either way, so a slow start costs
# a worse picture, never a failed walk.
adb shell am start -n "$PKG/.MainActivity" > /dev/null 2>&1 || true
for i in $(seq 1 40); do
  if adb shell uiautomator dump /sdcard/walk.xml > /dev/null 2>&1 &&
     adb shell cat /sdcard/walk.xml 2>/dev/null | grep -q "☰"; then
    break
  fi
  sleep 1
done
sleep 1
snap 01-start

# The offline walk has to run with the phone actually offline. It said so in a comment for months
# while the script never cut anything, so the walk was green on a phone with a working network.
# Airplane mode is set here, checked here, and checked again inside the test itself.
if [ "$NAME" = "offline" ]; then
  adb shell cmd connectivity airplane-mode enable || adb shell svc wifi disable || true
  sleep 5
  echo "airplane_mode_on=$(adb shell settings get global airplane_mode_on | tr -d '\r')"
  if adb shell ping -c 1 -W 3 1.1.1.1 > /dev/null 2>&1; then
    echo "::error::the phone still reached the network after airplane mode was set"
    exit 1
  fi
  echo "network is off: ping to 1.1.1.1 failed"
  adb shell am force-stop "$PKG" || true
fi

set +e
pausedOnce=0
for m in $METHODS; do
  # Two walks in one job read answers out of the same room, so they are serialised here rather than
  # by the matrix: the reply job sets PAUSE_BETWEEN, and the room is given that long to go quiet
  # between the two. Every other job leaves it at 0 and its methods run back to back.
  if [ "$PAUSE_BETWEEN" != "0" ] && [ "$pausedOnce" = "1" ]; then
    echo "pause ${PAUSE_BETWEEN}s before $m, so the room goes quiet"
    sleep "$PAUSE_BETWEEN"
  fi
  pausedOnce=1
  echo "== $m"
  # Kept per method: a class#method that no longer exists runs nothing and still prints "OK (0
  # tests)", which reads exactly like a pass. Run 48340719266 proved it: the link probe named
  # WalkTest for a method that lives in LinkGateTest, zero tests ran, and the probe called the
  # walk blind. A walk that ran no test has not looked at anything.
  one="instrumentation-${NAME}-$(echo "$m" | tr '#/' '__').txt"
  # A UiAutomator call that blocks has no ceiling of its own, and this step had none either: on 13
  # Dec tonight-page sat in this loop for 17.7 minutes on a test whose own ceiling is about 3.5,
  # and the only limit was the job's sixty. Twenty-five minutes: one real walk took 19m of it on 13 Dec, so ten would cut a working test.
  # 124 is timeout(1)'s own code, so a hang says it is a hang instead of arriving as a red assert.
  # A still frame says what the screen looked like; it cannot say what the walk did. A recording can,
  # so each method is recorded while it runs. A recording that fails - the emulator drops ColorBuffers
  # on a loaded runner, and the logs already show it - is reported and never fails the walk: the
  # frames and the tree dumps stay the evidence a decision is made on.
  adb shell rm -f /sdcard/walk.mp4 > /dev/null 2>&1 || true
  adb shell screenrecord --time-limit 180 --bit-rate 4000000 /sdcard/walk.mp4 > /dev/null 2>&1 &
  recpid=$!
  timeout 1500 adb shell am instrument -w -r -e class "$PKG.$m" \
    -e relayLink "$WALK_TOKEN" \
    $( [ -n "${WALK_THREAD:-}" ] && printf -- '-e relayThread %s' "$WALK_THREAD" ) \
    "$TESTER/androidx.test.runner.AndroidJUnitRunner" | tee -a instrumentation.txt | tee "$one"
  # PIPESTATUS, not $?, and not because $? is wrong today: pipefail is set at the top of this file and
  # never turned off, so $? here is already the first non-zero status in the pipeline - a hang reads
  # 124 and a failed test reads 1, checked by hand on 13 Dec (tee exits 0 either way, so the naive
  # reading that $? is always tee's would need pipefail off). This names the command we care about
  # instead of depending on an option that a later edit could switch off, which is exactly how a
  # hang would come back as an ordinary red with no ceiling named.
  ran=${PIPESTATUS[0]}
  # screenrecord writes its file when it is interrupted, not when it is killed, so it gets SIGINT and
  # the pull is tried whatever it says: a partial file still shows the walk up to where it stopped.
  adb shell pkill -INT screenrecord > /dev/null 2>&1 || true
  wait "$recpid" 2>/dev/null || true
  sleep 2
  recfile="screenshots/walk-$(echo "$m" | tr '#/' '__').mp4"
  if adb pull /sdcard/walk.mp4 "$recfile" > /dev/null 2>&1 && [ -s "$recfile" ]; then
    echo "RECORDED $recfile bytes=$(wc -c < "$recfile" | tr -d ' ')"
  else
    echo "RECORD-FAILED «$m»: screenrecord produced no file on this runner"
  fi
  if [ "$ran" = "124" ]; then
    echo "::error title=The walk hung, not failed::«$m» was still running after 1500s and was cut. No assertion failed; something in it is waiting forever. instrumentation.txt holds the last line it printed."
    exit 1
  fi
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
# The evidence comes off the device before anything is counted from it. A notice block that exits
# early (a grep with no match took run 48993559043's whole walk down before the pull) then costs a
# red result instead of the red result plus the frames that explain it.
adb shell dumpsys activity activities > activities.txt || true
adb pull "/sdcard/Android/data/$PKG/files/shots/." screenshots/ || true
# The same directory from inside the app, for a device whose external storage is not mounted: the
# Nexus One job pulled nothing while its tests had taken every frame.
adb root > /dev/null 2>&1 || true
sleep 1
adb pull "/data/data/$PKG/files/shots/." screenshots/ || true
adb shell rm -rf "/sdcard/Android/data/$PKG/files/shots" || true
ls -l screenshots || true
# Everything this step will say is measured first, then printed in the order that survives.
#
# GitHub keeps only the first ten notices of a step and this script used to print about thirty:
# SENDS, STORE, OPEN-MS, MORE-ROWS, SHEET-FAIL, MAQAR_BOXES, MAQAR_GL and every FRAME line were
# written after the tenth and never reached the run page at all - run 49094102864's tonight-432 kept
# exactly ten and the last of them was RUN. So there are exactly ten now, the six a decision is made
# from come first, and nothing is merged away: min and max both stay, and every counter keeps its
# own number on its own line's field.
ink=$(cat screenshots/66-maqar-ink.txt 2>/dev/null || true)
# Nothing here measures frame rate. fps, fpsmin, fpsmax and wallmax were parsed and never printed -
# dead code that still ran, and the kind of thing a later edit puts back on a notice line by mistake.
dups=$(grep -c "dup blocked by=" logcat.txt 2>/dev/null || true)
mini=$(grep -o "MINISKIN taps=[0-9]* copies=[-0-9]*" logcat.txt 2>/dev/null | tail -1 | sed 's/^MINISKIN //' || true)
# [^ ]* stopped at the first space, and every row the walk looks for that has a space in its name -
# «سجل الشغل», «لوحة المتابعة», «الموديلات المحلية» - was dropped from this line: the notice said
# scroll=none while the helper had scrolled forty steps (runs 49128242133 and 49129870122, where the
# work log card was never found). A grep that cannot match the name it is given is not a measurement.
scrolled=$(grep -o "SCROLL found=.*" logcat.txt 2>/dev/null | tail -3 | tr '\n' ';' || true)
edge=$(grep -o "EDGE d=[0-9]* edge=[0-9a-f]* page=[0-9a-f]*" logcat.txt 2>/dev/null | tail -1 || true)
refused=$(grep -cE "http 401 url=.*api/(send|reply_status|messages|read)" logcat.txt 2>/dev/null || true)
words=$(grep -o "reconciled by words=[0-9]*" logcat.txt 2>/dev/null | tail -1 | sed 's/.*=//' || true)
sends=$(grep -c "send attempt id=" logcat.txt 2>/dev/null || true)
viai=$(grep -c "send attempt .* via=instinct" logcat.txt 2>/dev/null || true)
viaf=$(grep -c "send attempt .* via=flush" logcat.txt 2>/dev/null || true)
marked=$(grep -c "send harness=true" logcat.txt 2>/dev/null || true)
store=$(grep -o "STORE copies=[0-9]* rows=[^ ]*" logcat.txt 2>/dev/null | tail -1 | sed 's/^STORE //' || true)
st=$(printf '%s' "$store" | grep -o "copies=[0-9]*" | sed 's/copies=//' || true)
surf=$(grep -o "gles attached [0-9]*x[0-9]*" logcat.txt 2>/dev/null | sed 's/gles attached //' | sort -u | tr '\n' ',' || true)
# No field is printed that has never carried a value. side= read the app's "SIDEBAR sections loaded
# in Xs" line, which no run has ever produced, and geom= read a "gles attached ... boxes=" line that
# no run has ever produced either: both printed none on every run since they were added, and a
# permanent none reads as a zero to whoever sees it next week (main, 13 Dec). The sources stay in
# the app and the probe; the fields come off the line until they have a number behind them.
moves=$(grep -o "SCROLL-SHEET step=[0-9]* from=[^ ]* to=[^ ]*" logcat.txt 2>/dev/null | head -3 | tr '\n' ';' || true)
gl=$(grep -o "gles renderer=.* version=.*" logcat.txt 2>/dev/null | tail -1 | sed 's/^gles renderer=//' || true)
sheetsteps=$(grep -o "SHEET-STEPS .*per_find_ms=[0-9]*" logcat.txt 2>/dev/null | tail -1 | sed 's/^SHEET-STEPS //' || true)
scrolldown=$(grep -o "SCROLLDOWN [a-z]*=[^ ]* swipes=[0-9]*" logcat.txt 2>/dev/null | tail -1 | sed 's/^SCROLLDOWN //' || true)
ua=$(grep -o "UA-SENT .* host=[^ ]* path=[^ ]*" logcat.txt 2>/dev/null | tail -1 | sed 's/^UA-SENT //' || true)
sheet=$(grep -o "SHEET-FAIL [a-z]*=[a-z-]*" logcat.txt 2>/dev/null | tail -2 | sed 's/^SHEET-FAIL //' | tr '\n' ';' || true)
openms=$(grep -o "OPEN-MS screen=[a-z0-9-]* ms=[0-9]*" logcat.txt 2>/dev/null | tr '\n' ';' || true)
openmsn=$(grep -c "OPEN-MS screen=" logcat.txt 2>/dev/null || true)
morerows=$(grep -o "MORE-ROWS rows=[0-9]* source=[a-z]*" logcat.txt 2>/dev/null | tail -1 | sed 's/^MORE-ROWS //' || true)
mrowdoc=$(grep -c "MORE-ROWS rows=[0-9]* source=doc" logcat.txt 2>/dev/null || true)
mrowfb=$(grep -c "MORE-ROWS rows=[0-9]* source=fallback" logcat.txt 2>/dev/null || true)
frames=$(for f in screenshots/*.png; do [ -e "$f" ] || continue; printf '%s:%s;' "$(basename "$f" .png)" "$(md5sum "$f" | cut -c1-12)"; done || true)
framen=$(printf '%s' "$frames" | tr ';' '\n' | grep -c . || true)

# 1 - the numbers a run is judged by, and the notice budget it was printed under.
echo "::notice::RUN sends=${sends:-0} flush=${viaf:-0} marked=${marked:-0} store_copies=${st:-0} surface=${surf:-none} notices=10"
# 2 - the host and path the app actually put its User-Agent on.
echo "::notice::UA-SENT ${ua:-none}"
# 3 - which of the four worlds the page row failed in.
echo "::notice::SHEET-FAIL ${sheet:-none}"
# 4 - sends split three ways: asked for, retried by the queue, and marked harness.
echo "::notice::SENDS total=${sends:-0} instinct=${viai:-0} flush=${viaf:-0}"
# 5 - the More screen's rows, and how many builds came from the document and how many from the
# compiled fallback. One line alone hides a run that had both.
# doc= and fallback= were grep -c counts of log LINES, printed beside rows= which is a ROW count: a
# notice read "rows=7 doc=5" and the two numbers looked like the same kind of thing. They are not -
# seven rows on screen, five lines that said they came from the document (main, 13 Dec).
# Which node the walk actually scrolled, and whether that node's content moved. A container's own
# bounds do not change when its content scrolls, so the child's position is the proof: "page moved"
# alone cannot tell a row list scrolling from a sheet closing (main, 13 Dec).
# To the end of the line, not to moved=: scroll_px= and verdict= come after it, and a pattern that
# stops at moved= printed the flag and dropped the distance it was meant to explain (main, 13 Dec).
snode=$(grep -o "SCROLLNODE .*" logcat.txt 2>/dev/null | tail -1 | cut -c1-600 || true)
# The door the walk wanted, what it matched, and how many texts were on screen when it decided.
# To the end of the line: texts= comes after present=, and a pattern that stops at present= answered
# "how many" and dropped "which ones" - the one thing needed to tell a missing door from a wrong
# label (main, 13 Dec).
doors=$(grep -o "DOORS want=.*" logcat.txt 2>/dev/null | tail -1 | cut -c1-700 || true)
# How many times the More screen's row source flipped between the document and the compiled fallback,
# and when. Counted from the lines the app already printed: doc_lines + fallback_lines is the number
# of compositions the count is taken over, and 0 lines is "no log", not "no flips" (main, 13 Dec).
rows_total=$(( ${mrowdoc:-0} + ${mrowfb:-0} ))
if [ "$rows_total" -eq 0 ]; then
  flips=none; firstflip=none; lastflip=none; rows_changed=none
else
  # The source token alone is compared, not the whole line: rows=7 and rows=5 are two row counts of
  # one source, and comparing whole lines counted that as a flip (main, 13 Dec). A row count that
  # changes is a different fact, so it gets its own counter instead of being folded into this one.
  flips=$(awk '/MORE-ROWS rows=[0-9]* source=/ { split($0,a,"source="); s=a[2]; sub(/[ \r].*/,"",s); if (seen && s!=prev) {n++} prev=s; seen=1 } END{print n+0}' logcat.txt 2>/dev/null || true)
  rows_changed=$(awk '/MORE-ROWS rows=[0-9]* source=/ { match($0,/rows=[0-9]+/); r=substr($0,RSTART,RLENGTH); if (seen && r!=prev) {n++} prev=r; seen=1 } END{print n+0}' logcat.txt 2>/dev/null || true)
  firstflip=$(awk '/MORE-ROWS rows=[0-9]* source=/ { split($0,a,"source="); s=a[2]; if (seen && s!=prev) { print $2; exit } prev=s; seen=1 }' logcat.txt 2>/dev/null || true)
  lastflip=$(awk '/MORE-ROWS rows=[0-9]* source=/ { split($0,a,"source="); s=a[2]; if (seen && s!=prev) { t=$2 } prev=s; seen=1 } END{ print t }' logcat.txt 2>/dev/null || true)
fi
# The door's own bounds against its scroll container, and the node tree under that container. A row
# drawn below sv_bottom is off the screen; a row inside it with a tiny rect was never laid out; and a
# RecyclerView or WebView under the container means the swipe went to the wrong one of the two.
doorbounds=$(grep -o "DOOR-BOUNDS .*" logcat.txt 2>/dev/null | tail -1 | cut -c1-500 || true)
stree=$(grep -o "SCROLL-TREE .*" logcat.txt 2>/dev/null | head -6 | tr '\n' ';' | cut -c1-700 || true)
srange=$(grep -o "SCROLL-RANGE .*" logcat.txt 2>/dev/null | tail -1 | cut -c1-200 || true)
# One finger swipe of 0.58 of the screen in 400ms, measured on the page node itself. It answers the
# question the node scroll cannot: does a real gesture move this container at all? (main, 13 Dec)
swipeprobe=$(grep -o "SWIPE-PROBE .*" logcat.txt 2>/dev/null | tail -1 | cut -c1-300 || true)
# The models screen's own door check. It never calls tapScrolled, so it has no DOORS line: without this
# grep its texts= existed in no notice at all (main, 13 Dec).
# Both door checks on the models screen. They live in one function, so they are labelled 432a and 432b
# rather than 432 twice: one grep that took only the last would drop the first, and a name that changes
# when the order changes is not a name (main, 13 Dec).
doors432=$(grep -oE "DOORS-432[ab] .*" logcat.txt 2>/dev/null | tail -2 | tr '\n' ';' | cut -c1-1400 || true)
# The work log's own numbers. Each of these existed in logcat and reached no notice, which is the
# fourth time tonight that a missing number was a missing grep and not a missing measurement
# (main, 13 Dec). Every new Log.i in the test gets its grep in the same batch.
worklog=$(grep -oE "WORKLOG-SCROLL .*" logcat.txt 2>/dev/null | tail -1 | cut -c1-500 || true)
wlnode=$(grep -oE "WORKLOG-NODE .*" logcat.txt 2>/dev/null | tail -1 | cut -c1-400 || true)
wlrender=$(grep -oE "WORKLOG-RENDER .*" logcat.txt 2>/dev/null | tail -1 | cut -c1-300 || true)
ttfd=$(grep -oE "TTFD(-[A-Z]+)? .*" logcat.txt 2>/dev/null | tail -4 | tr '\n' ';' | cut -c1-300 || true)
probecost=$(grep -oE "SCROLL-PROBE-COST .*" logcat.txt 2>/dev/null | tail -1 | cut -c1-200 || true)
# The tree as the models screen opens: every node with its class, bounds, text and description. Only
# the nodes that carry a name are put on the notice - the rest are in logcat.txt - because the question
# is "is the door in the tree, and where", not "how many dividers are there" (main, 14 Dec).
# The whole line, then the fields out of it. The previous version glued nodes= to the tag, so adding
# at_ms= between them made the pattern match nothing - a new field silently cut the line it was added
# to (main, 14 Dec). A pattern that ends in ".*" cannot be broken by a new field.
# The tag is part of the reading, not decoration: v67 writes a sixth dump as `more-after-swipe`,
# and a pattern that names `more-1080` alone drops it without saying so - the number reaches
# logcat and never reaches the report, which reads exactly like the dump never ran. Widened, and
# the tag is kept in the output so six dumps say which one is which (test agent, 14 Dec).
treedumps=$(grep -oE "TREE-DUMP tag=more-[a-z0-9-]+ .*" logcat.txt 2>/dev/null | grep -oE "tag=more-[a-z0-9-]+ at_ms=[0-9]+ nodes=[0-9]+ door_hits=[0-9]+" | tr '\n' ';' | cut -c1-600 || true)
treedump=$(grep -oE "TREE-DUMP tag=more-1080 .*" logcat.txt 2>/dev/null | grep -E "text=[^ ]|desc=[^ ]" | sed -E 's/.*TREE-DUMP tag=more-1080 //' | head -20 | tr '\n' ';' | cut -c1-1200 || true)
treenodes=$(grep -oE "TREE-DUMP tag=more-1080 .*" logcat.txt 2>/dev/null | grep -oE "nodes=[0-9]+" | tail -1 | sed 's/nodes=//' || true)
echo "::notice::MORE-ROWS ${morerows:-none} doc_lines=${mrowdoc:-0} fallback_lines=${mrowfb:-0} rows_total=${rows_total} flips=${flips:-none} rows_changed=${rows_changed:-none} first_flip=${firstflip:-none} last_flip=${lastflip:-none} ${doors:-doors=none} ${snode:-scrollnode=none} ${doorbounds:-doorbounds=none} ${srange:-scrollrange=none} ${swipeprobe:-swipeprobe=none} ${doors432:-doors432=none} ${worklog:-worklog=none} ${wlnode:-worklognode=none} ${wlrender:-worklogrender=none} ttfd=${ttfd:-none} ${probecost:-probecost=none} tree_nodes=${treenodes:-none} tree_dumps=${treedumps:-none} tree_named=${treedump:-none} tree=${stree:-none}"
# 6 - every screen's time to appear.
echo "::notice::OPEN-MS count=${openmsn:-0} ${openms:-none}"
# 7 - what the app's own store held for the line it sent.
echo "::notice::STORE ${store:-none}"
# 8 - the four counters that used to be four notices, each keeping its own number.
echo "::notice::SEND dupblocked=${dups:-0} miniskin=${mini:-none} reconciled=${words:-0} refused401=${refused:-0} edge=${edge:-none}"
# 9 - what the maqar drew, not how fast it drew it. The fps the probe prints is the emulator on
# swiftshader and it moved 10.8 - 7.8 - 6.8 - 7.16 on identical code, so it is noise wearing the
# shape of a number and it stays out of this line (main, 13 Dec). The box count, the ink and the
# driver's own name are what describe the drawing.
echo "::notice::MAQAR ink=${ink:-none} gl=${gl:-none}"
# 10 - the sidebar, the scrolls, and every frame with its hash and the commit that drew it.
echo "::notice::SIDEBAR scroll=${scrolled:-none} sheet=${sheetsteps:-none} down=${scrolldown:-none} moves=${moves:-none} frames=${framen:-0} commit=$(echo "${GITHUB_SHA:-unknown}" | cut -c1-7) ${frames:-none}"

# A test that failed or errored is a red walk, whatever the OK counts say.
# An assumption violation (-4) is the identity walk refusing to judge a room another writer is in.
# It is a skip with a named reason, not a failure, and reading it as red is how a guard nobody can
# tell apart from a defect gets ignored.
if grep -qE "INSTRUMENTATION_STATUS_CODE: -([0-2]|[5-9])|FAILURES!!!" instrumentation.txt; then
  echo "walk $NAME failed - see instrumentation.txt"
  # The sentence that says what broke, in the job's own log: a red job whose reason only exists in
  # a downloaded file is a job nobody can read (run 49013881587's tonight-skins).
  grep -m 3 -E "AssertionError|INSTRUMENTATION_STATUS: stack=" instrumentation.txt || true
  # The same sentence as an annotation, because that log line is not readable without a token: the
  # log endpoint answers 403, the log view is drawn by JavaScript, and the artifact holding
  # instrumentation.txt cannot be downloaded from a browser. An ::error:: annotation is readable by
  # anyone holding the API, and errors have their own ten-per-step budget, so this costs no notice
  # (main, 13 Dec: a red run whose reason can only be read by downloading a file is a run nobody
  # can act on). One line, escaped, or a sentence that says there was none.
  assertline=$(grep -m 1 -E "AssertionError|junit.framework" instrumentation.txt 2>/dev/null \
    | sed 's/^[[:space:]]*//' | tr -d '\r' | tr '\n' ' ' | cut -c1-900 | sed 's/%/%25/g' || true)
  if [ -n "${assertline:-}" ]; then
    echo "::error::walk ${NAME}: ${assertline}"
  else
    echo "::error::walk ${NAME}: no AssertionError line in instrumentation.txt - the test failed without one"
  fi
  exit 1
fi
echo "walk $NAME finished"



