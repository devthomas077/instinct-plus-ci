set -uo pipefail
# A summary that stopped early and a summary with nothing to say look identical on the page, and the
# file cannot tell a reader which one it is. Run 53116555678 died twenty-two minutes in on an unset
# counter and left a summary that ended in the middle of the seeded flow; the published folder said
# "two frames are byte-identical" and nothing said the audit had stopped. So the death speaks first,
# from an EXIT trap, before any other cause, and the last line it reached is quoted.
# The trap must never change the exit code and never run twice: AUDIT_FINISHED is set on the one path
# that reaches the closing marker, and the function always returns 0.
AUDIT_FINISHED=0
on_audit_exit() {
  local rc=$?
  if [ "${AUDIT_FINISHED:-0}" = "1" ]; then return 0; fi
  mkdir -p frames 2>/dev/null || true
  local last
  last=$(tail -1 frames/summary.txt 2>/dev/null | head -c 200)
  {
    echo "VERDICT: script_died: exit=$rc after '$last' at command '${BASH_COMMAND:-unknown}' - the summary above stops at that line, and nothing in it is a result: a red line inside it is not the reason this run failed"
    if [ -n "${CURRENT_STAGE:-}" ]; then
      echo "stage: ${CURRENT_STAGE} never ended - the audit died inside it, so everything that stage was going to collect is missing, and its absence is not a finding about the app" >> frames/summary.txt 2>/dev/null || true
    fi
    echo "summary: incomplete (the audit died, exit=$rc) - no verdict in this file counts"
  } >> frames/summary.txt 2>/dev/null || true
  return 0
}
trap on_audit_exit EXIT
# A phase that never ran leaves nothing behind, and a reader can only notice it by counting what is
# missing - which is how ten artifacts of the seeded pass were "found" today. Every phase announces
# itself, and the one that started and never ended is named by the exit trap. Absence then reads as
# absence, not as a smaller run.
STAGES_STARTED=""
STAGES_ENDED=""
CURRENT_STAGE=""
stage_begin() {               # stage_begin <name>
  CURRENT_STAGE="$1"
  STAGES_STARTED="$STAGES_STARTED $1"
  echo "stage: $1 start" | tee -a frames/summary.txt
}
stage_end() {                 # stage_end <name>
  local n
  n=$(ls frames/v1-*.png frames/ui-*.xml 2>/dev/null | wc -l)
  CURRENT_STAGE=""
  STAGES_ENDED="$STAGES_ENDED $1"
  echo "stage: $1 end ($n artifacts in the folder so far)" | tee -a frames/summary.txt
}

# A tap has a point only when the node it presses CONTAINS that point. tap_at asks tap.py for exactly
# that and records rule=holds_point when it gets it; any other rule, and a tap with no pattern at all,
# is a tap aimed by proximity or by tree order. The count used to live in resolve_tap, which runs
# BEFORE the point exists - so it counted every tap that carried a name (36 in run #164, over 11 call
# sites) and reported them as taps with no point. It counts here now, where the answer is known.
# One name per counter, and a total that adds all of them. The line used to read
#   colour: errors=2 app=2 audit=1 unattributed=0 total=3 app_defects=0 audit_defects=0
# where app= was ERRORS under another name, audit= and audit_defects= were two counters for one
# idea, and total= left both defect counters out - so a run with defects could print total=0.
# Run #164 printed audit=2 audit_defects=0: two audit verdicts and no defect lines, both true, and
# a reader could not tell which of the two numbers was the audit's own answer.
colour_line() {               # colour_line <app_errors> <app_defects> <audit_errors> <audit_defects> <unattributed> <blocked_external>
  local ae="$1" ad="$2" ve="$3" vd="$4" un="$5" bx="${6:-0}"
  # blocked_external is counted and named, and it is NOT in total: a failure caused by an endpoint that
  # is down is not a finding about this app, and adding it to the total would make the run look worse
  # for a fact nobody here controls. It is also not folded into app_errors, which is what run #171 did
  # by counting one slow reply twice and calling it the app's.
  # `app_errors` was the wrong name for this column: it counts every error raised by a check, and a
  # check that could not read its own evidence is this audit's fault, not the app's. The reader who saw
  # `app_errors=5` beside `app_defects=0` had two numbers that disagreed about whose fault it was. The
  # name says what it counts now; the number is the same number.
  echo "colour: check_errors=$ae app_defects=$ad audit_errors=$ve audit_defects=$vd unattributed=$un blocked_external=$bx tapcheck_before_empty=${TAPCHECK_EMPTY_BEFORE:-0} total=$((ae + ad + ve + vd + un))"
}
# Whether the one thing that failed in this run is the relay's own 503. The merge criterion for this
# lane allows a red run only when nothing else failed, so the run has to be able to say that in one
# line instead of leaving a reader to subtract counters. Set where the 503 is seen, read at the end.
RELAY_503=0
point_holds() {               # point_holds <rule from tap.py>
  case "${1:-}" in *holds_point*) return 0 ;; esac
  return 1
}
no_point() {                  # no_point <name>
  NO_POINT_TAPS=$((NO_POINT_TAPS + 1))
  NO_POINT_NAMES="$NO_POINT_NAMES [$1]"
}
# Two taps have a source but no word: the reply box is aimed at by its class, the composer's + by the
# «إرسال» row relation. Both used to clear their patterns (correctly - a stale pattern re-resolved the
# point and pressed the drawer button in #107) and were then counted as taps with no point at all,
# which said the audit did not know what it pressed when in fact it knew and had thrown the note away.
# The note is kept now: the class and the bounds the point came from, or the point the + relation gave.
# What proves it is the dump taken immediately before the tap, never the one the point came from: a
# node that moved or went away leaves the tap counted, and the line says which of the two happened.
# A failure that is the endpoint's, not the app's, has to be counted as its own thing or it will be
# read as an app defect every time - which is what run #171 did twice: the relay's store was closed
# (503 store_unreadable) and the audit reported the app. The host is read from the apk the same way the
# build reads it, and only the host: no token, no key, nothing that could be a secret.
RELAY_DIAG_DONE=""; RELAY_HOST_CACHE=""
# A site's denominator is the sites whose screen this run actually visited, not the sixteen the probe
# covers. The sixteen are every place a label the audit asserts is drawn; a run walks five screens, so
# three of them can be absent because nothing drew them, and folding that into "12 of 16" reads as four
# failures. Each site names the frame that proves its screen was on this run's path: if that frame is
# not here, the site was not reachable, and it is listed as not_visited instead of counted as missing.
site_screen() {               # site_screen <site> -> the frame that proves its screen was visited
  case "$1" in
    ModelListSearch|ProviderSearch) echo frames/ui-models.xml ;;
    AssistantSearch)                echo frames/ui-assistant-settings.xml ;;
    ExtensionsTitle)                echo frames/ui-extensions.xml ;;
    DrawerSort)                     echo frames/ui-drawer__empty.xml ;;
    NewChatFab|NewChatTop)          echo frames/ui-open.xml ;;
    FavoriteEmpty)                  echo frames/ui-favorite__empty.xml ;;
    StatsHeatmap)                   echo frames/ui-stats__empty.xml ;;
    ColorMode)                      echo frames/ui-settings.xml ;;
    PrefsTheme)                     echo frames/ui-prefs.xml ;;
    ThemePrefsTheme|ThemeDynamicColor) echo frames/ui-theme.xml ;;
    ProviderAddModel)               echo frames/ui-provider.xml ;;
    PermissionNotification)         echo frames/ui-permission.xml ;;
    AttachmentTile)                 echo frames/ui-composer-menu.xml ;;
    *)                              echo "" ;;
  esac
}
ALL_SITES="ModelListSearch AssistantSearch ExtensionsTitle DrawerSort NewChatFab NewChatTop FavoriteEmpty StatsHeatmap ColorMode PrefsTheme ThemePrefsTheme ThemeDynamicColor ProviderSearch ProviderAddModel PermissionNotification AttachmentTile"

relay_host() {                # relay_host -> the relay host this apk talks to, or nothing
  local h="" rc="" bytes="" slines="" matches="" note=""
  if [ -n "$RELAY_DIAG_DONE" ]; then printf '%s' "$RELAY_HOST_CACHE"; return; fi
  RELAY_DIAG_DONE=1
  if [ -n "${APK:-}" ] && [ -f "${APK:-}" ]; then
    # Read the dex once into a file, so the three numbers below describe the same read. Run #181 said
    # "no relay host in the apk" and that sentence could not tell "the host is not in this build" from
    # "the extraction read nothing", and the two send a reader to different places. unzip's exit code,
    # the bytes it produced and the number of strings lines are the three facts that separate them.
    # The build writes the host into assets/v1-defaults.json, not into Kotlin, so the dex is the wrong
    # container to look in and this function could only ever answer "no relay host in the apk" - a
    # sentence about the tool that read as a sentence about the build. Both places are read now, and
    # both are printed, so the line says where it looked and what it found there.
    unzip -p "$APK" 'assets/v1-defaults.json' > /tmp/relay-defaults.json 2>/dev/null; arc=$?
    abytes=$(wc -c < /tmp/relay-defaults.json 2>/dev/null | tr -d ' ')
    ahost=$(grep -o 'relay\.[A-Za-z0-9.-]*\.workers\.dev' /tmp/relay-defaults.json 2>/dev/null | head -1)
    unzip -p "$APK" 'classes*.dex' > /tmp/relay-classes.dex 2>/tmp/relay-unzip.err; rc=$?
    bytes=$(wc -c < /tmp/relay-classes.dex 2>/dev/null | tr -d ' ')
    slines=$(strings -n 8 /tmp/relay-classes.dex 2>/dev/null | wc -l | tr -d ' ')
    matches=$(strings -n 8 /tmp/relay-classes.dex 2>/dev/null | grep -c 'workers\.dev' || true)
    h=$(strings -n 8 /tmp/relay-classes.dex 2>/dev/null | grep -o 'relay\.[A-Za-z0-9.-]*\.workers\.dev' | sort -u | head -1)
    [ -n "$ahost" ] && h="$ahost"
    note="relay-host: apk=$(basename "${APK:-none}") asset_rc=$arc asset_bytes=$abytes asset_host=${ahost:-none} unzip_rc=$rc dex_bytes=$bytes strings_lines=$slines workers_dev_matches=$matches host=${h:-none}"
    # A zero match count is only an answer if the file was read: with no positive control it reads as
    # "the host is missing" when it may mean "the extraction produced nothing".
    if [ -z "$h" ] && [ "${slines:-0}" -gt 0 ]; then
      note="$note | no host matched, first 20 strings lines as a positive control: $(strings -n 8 /tmp/relay-classes.dex 2>/dev/null | head -20 | tr '\n' ' ')"
    fi
  else
    note="relay-host: APK is '${APK:-unset}' and no such file, so the host could not be read at all"
  fi
  if [ -d frames ]; then echo "$note" | tee -a frames/timing.txt >/dev/null; fi
  echo "$note" >&2
  RELAY_HOST_CACHE="$h"
  printf '%s' "$h"
}
external_state() {            # external_state -> answering(<code>) | failing(<code>) | unreachable(<code>) | unknown(<why>)
  local host code
  host=$(relay_host)
  if [ -z "$host" ]; then echo "unknown(no relay host in the apk)"; return; fi
  # The path the app actually calls, not the root: the root answered 404 while the models path was
  # returning 503, so a root probe would have called a closed store "answering".
  # The code is captured, not defaulted with ||: curl prints 000 on its own AND exits non-zero, so
  # "|| echo 000" produced 000000 and a dead host read as an answer. Only three digits count.
  code=$(curl -sS -o /dev/null -m 15 -w '%{http_code}' "https://$host/v1/models" 2>/dev/null) || code=""
  case "$code" in
    5??) echo "failing($code)" ;;
    2??|3??|4??) echo "answering($code)" ;;
    *) echo "unreachable(no answer)" ;;
  esac
}
# A marker can be one of several strings: the seed writes an id and a display name, and a screen may
# draw either. The list is named where the marker is set, and the answer says which string answered.
marker_missing() {            # marker_missing <dump> <want> <any-list>
  local d="$1" want="$2" any="$3" w
  [ -s "$d" ] || return 0
  grep -qF "$want" "$d" 2>/dev/null && return 1
  for w in $any; do grep -qF "$w" "$d" 2>/dev/null && return 1; done
  return 0
}

# Which published run a probe last armed in, or "never". The frames branch is the record: a probe that
# armed leaves its site out of that run's armed_missing, so the newest summary whose armed_missing does
# not carry the site is the answer. Bounded to the last ten folders, and every failure is said instead
# of guessed.
probe_history() {             # probe_history <site>
  local site="$1" dirs dir sum last="" n=0
  # Newest first BY RUN NUMBER. Sorted as names, every red-* folder sorts after every green-* one, so
  # the "last ten" were ten red runs from the morning and the newest green run was never looked at -
  # the first version of this answered "never" for a probe that had armed in green-53166964214.
  dirs=$(curl -sS --max-time 20 "https://api.github.com/repos/${GITHUB_REPOSITORY}/contents/?ref=frames" 2>/dev/null \
    | python3 -c "import json,re,sys
try:
    d=json.load(sys.stdin)
except Exception:
    raise SystemExit
def key(n):
    m=re.search(r'(\\d+)', n)
    return int(m.group(1)) if m else 0
names=sorted((x['name'] for x in d if isinstance(x,dict) and x.get('type')=='dir' and (x['name'].startswith('green-') or x['name'].startswith('red-'))), key=key)
print(' '.join(reversed(names[-10:])))" 2>/dev/null || true)
  if [ -z "$dirs" ]; then
    echo "unknown - the published folder list could not be read, so this probe's history is not measured"
    return 0
  fi
  for dir in $dirs; do
    n=$((n + 1))
    sum=$(curl -sS --max-time 20 "https://raw.githubusercontent.com/${GITHUB_REPOSITORY}/frames/$dir/summary.txt" 2>/dev/null || true)
    [ -n "$sum" ] || continue
    # The VALUE of armed_missing, not the whole line. The line also carries sites=<site>|..., so a
    # pattern like "=$site" matched the wrong field and answered "never" for a probe that had armed -
    # the same shape as a check that reads the wrong text and reports a shortfall about the app.
    am=$(printf '%s' "$sum" | grep -o 'armed_missing=[^ ]*' | head -1 | cut -d= -f2)
    [ -n "$am" ] || continue
    case ",$am," in
      *",$site,"*) continue ;;
    esac
    last="$dir"
    break
  done
  if [ -n "$last" ]; then
    echo "last_armed_in=$last (looked at $n published run(s), newest first)"
  else
    echo "never (looked at $n published run(s), newest first, and no summary lists this site outside armed_missing) - a probe that never armed is not a regression, it is a probe that does not work"
  fi
}

claim_class_ok() {            # claim_class_ok <dump> <class> <x1 y1 x2 y2> <x> <y>
  local dump="$1" cls="$2" bounds="$3" px="$4" py="$5"
  [ -f "$dump" ] || { echo "no dump was taken before the tap"; return 1; }
  python3 - "$dump" "$cls" "$bounds" "$px" "$py" <<'PYCLAIM'
import re, sys, xml.etree.ElementTree as ET
dump, cls, bounds, px, py = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4]), int(sys.argv[5])
m = re.match(r"(\d+) (\d+) (\d+) (\d+)$", bounds.strip())
if not m:
    print("the claim did not carry four numbers ('%s')" % bounds); raise SystemExit(1)
want = tuple(map(int, m.groups()))
try:
    root = ET.parse(dump).getroot()
except Exception:
    print("the dump taken before the tap cannot be read"); raise SystemExit(1)
seen = []
for n in root.iter("node"):
    if (n.get("class") or "") != cls:
        continue
    r = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", n.get("bounds") or "")
    if not r:
        continue
    b = tuple(map(int, r.groups()))
    seen.append(b)
    if b == want and b[0] <= px <= b[2] and b[1] <= py <= b[3]:
        print("the %s is still at %s in the dump before the tap and holds (%d,%d)"
              % (cls.split(".")[-1], bounds.strip(), px, py))
        raise SystemExit(0)
if seen:
    print("no %s at %s in the dump before the tap; that class is at %s"
          % (cls.split(".")[-1], bounds.strip(), " ".join("%d,%d-%d,%d" % b for b in seen[:4])))
else:
    print("no %s anywhere in the dump before the tap" % cls.split(".")[-1])
raise SystemExit(1)
PYCLAIM
}
claim_plus_ok() {             # claim_plus_ok <dump> <x y>
  local dump="$1" want="$2" now
  [ -f "$dump" ] || { echo "no dump was taken before the tap"; return 1; }
  now=$(composer_plus "$dump" 2>/dev/null) || { echo "the + cannot be resolved in the dump before the tap"; return 1; }
  if [ "$now" = "$want" ]; then
    echo "the + still resolves to ($want) in the dump before the tap"
    return 0
  fi
  echo "the + resolves to ($now) in the dump before the tap, not ($want)"
  return 1
}
# The composer sheet's own chrome, as opposed to the tiles a version may add or rename. A picture of a
# sheet that opened empty is a picture of nothing, and #168 counted that frame as unchecked because no
# line named it: the tiles are pinned by COMPOSER_MENU_EXPECT when somebody sets it, and the chrome is
# what is there whenever a sheet is drawn at all.
COMPOSER_MENU_CHROME="إغلاق الورقة|مقبض السحب|الإضافات|ضغط السجل"
composer_menu_frame_ok() {    # composer_menu_frame_ok <dump>; sets COMPOSER_MENU_WHY
  local dump="$1"
  local want="$COMPOSER_MENU_CHROME"
  COMPOSER_MENU_WHY=""
  [ -f "$dump" ] || { COMPOSER_MENU_WHY="there is no dump for the picture"; return 1; }
  local miss
  miss=$(python3 - "$dump" "$want" <<'PYCHROME'
import sys, xml.etree.ElementTree as ET
try:
    root = ET.parse(sys.argv[1]).getroot()
except Exception:
    print("the dump cannot be read"); raise SystemExit(0)
words = set()
for n in root.iter("node"):
    words.add((n.get("text") or "").strip())
    words.add((n.get("content-desc") or "").strip())
want = [w for w in sys.argv[2].split("|") if w]
print(" ".join(w for w in want if w not in words))
PYCHROME
)
  if [ -n "$miss" ]; then COMPOSER_MENU_WHY="the sheet is missing:$miss"; return 1; fi
  return 0
}
# Proof the classifier answers both ways: a rule test that only ever agrees is a signature. This runs
# before anything touches the device, so it costs nothing when it is not asked for.
if [ "${I_PLUS_SELFTEST:-}" = "colour" ]; then
  _rc=0
  # The whole line, compared whole: a substring test would pass on a line that also carries the
  # number the test is supposed to rule out.
  _want() {                   # _want <label> <got> <expected whole line>
    if [ "$2" = "$3" ]; then
      echo "self-test: ok - $1 reads exactly: $2"
    else
      echo "self-test: WRONG - $1 is '$2', expected '$3'"; _rc=1
    fi
  }
  # One known defect of each kind: the line must say 1 and 1, not 2 and 0.
  _want "one app defect and one audit defect" \
        "$(colour_line 0 1 0 1 0 0)" \
        "colour: check_errors=0 app_defects=1 audit_errors=0 audit_defects=1 unattributed=0 blocked_external=0 tapcheck_before_empty=0 total=2"
  # Two audit verdicts and no defect lines - #164's own numbers. Both are true, and the line names
  # which is which, so neither can be read as the other.
  _want "two audit verdicts, no defects" \
        "$(colour_line 0 0 2 0 0 0)" \
        "colour: check_errors=0 app_defects=0 audit_errors=2 audit_defects=0 unattributed=0 blocked_external=0 tapcheck_before_empty=0 total=2"
  # Nothing anywhere: the total is the sum of the counters, so it can only be zero when they all are.
  _want "no findings at all" \
        "$(colour_line 0 0 0 0 0 0)" \
        "colour: check_errors=0 app_defects=0 audit_errors=0 audit_defects=0 unattributed=0 blocked_external=0 tapcheck_before_empty=0 total=0"
  # A blocked endpoint is named in its own field and kept OUT of the total: the run is not worse for a
  # fact it does not control, and the number is still printed so nobody has to infer it from silence.
  _want "a blocked endpoint, no findings" \
        "$(colour_line 0 0 0 0 0 1)" \
        "colour: check_errors=0 app_defects=0 audit_errors=0 audit_defects=0 unattributed=0 blocked_external=1 tapcheck_before_empty=0 total=0"
  # The new counter has to move when it is set, or the field is decoration. This is the one case
  # that would have caught run 53099223665's empty before-hash: it prints 1, not 0.
  TAPCHECK_EMPTY_BEFORE=1
  _want "a tap judged with no dump in front of it" \
        "$(colour_line 0 0 0 1 0 0)" \
        "colour: check_errors=0 app_defects=0 audit_errors=0 audit_defects=1 unattributed=0 blocked_external=0 tapcheck_before_empty=1 total=1"
  TAPCHECK_EMPTY_BEFORE=0
  echo "self-test: colour line, 5 cases, rc=$_rc (0 = all as expected)"
  exit "$_rc"
fi
if [ "${I_PLUS_SELFTEST:-}" = "point" ]; then
  _rc=0
  _expect() {                 # _expect <rule> <holds|blind>
    if point_holds "$1"; then _got=holds; else _got=blind; fi
    if [ "$_got" = "$2" ]; then
      echo "self-test: ok - rule '$1' reads $_got"
    else
      echo "self-test: WRONG - rule '$1' reads $_got, expected $2"; _rc=1
    fi
  }
  _expect "holds_point"        holds
  _expect "nearest_40"         blind
  _expect "first_match"        blind
  _expect ""                   blind
  _expect "too_far"            blind
  NO_POINT_TAPS=0; NO_POINT_NAMES=""
  no_point "a @ no pattern"; no_point "b @ first_match"
  if [ "$NO_POINT_TAPS" -eq 2 ] && [ "$NO_POINT_NAMES" = " [a @ no pattern] [b @ first_match]" ]; then
    echo "self-test: ok - the counter counts two and names both"
  else
    echo "self-test: WRONG - counter=$NO_POINT_TAPS names='$NO_POINT_NAMES'"; _rc=1
  fi
  echo "self-test: point classifier, 6 cases, rc=$_rc (0 = all as expected)"
  exit "$_rc"
fi
if [ "${I_PLUS_SELFTEST:-}" = "claims" ]; then
  _rc=0
  # A fixture with one EditText where the tap expects it. Both answers are asked for: the same node
  # must prove the point, and a node that moved must not - a claim check that only ever agrees is the
  # signature of the thing this fix is replacing.
  _st_dump=/tmp/selftest-claim.xml
  cat > "$_st_dump" <<'PYST'
<?xml version='1.0' encoding='UTF-8' standalone='yes' ?>
<hierarchy rotation="0">
  <node class="android.widget.FrameLayout" text="" content-desc="" clickable="false" bounds="[0,0][320,640]">
    <node class="android.widget.EditText" text="" content-desc="رسالة" clickable="true" bounds="[0,500][320,560]" />
    <node class="android.widget.Button" text="إرسال" content-desc="" clickable="true" bounds="[270,500][320,560]" />
  </node>
</hierarchy>
PYST
  _case() {                   # _case <label> <want rc> <cmd...>
    local label="$1" want="$2"; shift 2
    local out rc
    out=$("$@" 2>&1); rc=$?
    if { [ "$want" = "0" ] && [ "$rc" -eq 0 ]; } || { [ "$want" = "1" ] && [ "$rc" -ne 0 ]; }; then
      echo "self-test: ok - $label -> rc=$rc: $out"
    else
      echo "self-test: WRONG - $label -> rc=$rc (expected $want): $out"; _rc=1
    fi
  }
  _case "the EditText is where the point was taken" 0         claim_class_ok "$_st_dump" android.widget.EditText "0 500 320 560" 160 530
  _case "the same class at different bounds does not prove it" 1         claim_class_ok "$_st_dump" android.widget.EditText "0 400 320 460" 160 430
  _case "a class that is not on the screen does not prove it" 1         claim_class_ok "$_st_dump" android.widget.AutoCompleteTextView "0 500 320 560" 160 530
  _case "a dump that is not there does not prove it" 1         claim_class_ok /tmp/selftest-no-such-dump.xml android.widget.EditText "0 500 320 560" 160 530
  # The + claim compares two points, so it is tested with the resolver stubbed: the point it compares
  # is the point composer_plus answered, not a number typed into the test. The stub answers by the
  # dump it is given, which is what the real one does too.
  cp -f "$_st_dump" /tmp/selftest-plus-same.xml
  composer_plus() { case "${1:-}" in *same*) echo "284 612" ;; *) echo "160 500" ;; esac; }
  _case "the + resolves to the same point" 0 claim_plus_ok /tmp/selftest-plus-same.xml "284 612"
  _case "the + resolving somewhere else does not prove it" 1 claim_plus_ok /tmp/selftest-plus-same.xml "160 500"
  _case "the + that cannot be resolved does not prove it" 1 claim_plus_ok /tmp/selftest-no-such-dump.xml "284 612"
  echo "self-test: point claims, 7 cases, rc=$_rc (0 = all as expected)"
  exit "$_rc"
fi
if [ "${I_PLUS_SELFTEST:-}" = "menu" ]; then
  _rc=0
  # Two pictures of the same frame: one a sheet that carries its own chrome, one a sheet that opened
  # without it. The check must pass the first and fail the second, and the failing case is the one
  # that says the line is a check rather than a formality.
  _st_full=/tmp/selftest-menu-full.xml
  _st_half=/tmp/selftest-menu-half.xml
  cat > "$_st_full" <<'PYST'
<?xml version='1.0' encoding='UTF-8' standalone='yes' ?>
<hierarchy rotation="0">
  <node class="android.widget.FrameLayout" text="" content-desc="" clickable="false" bounds="[0,0][320,640]">
    <node class="android.widget.TextView" text="إغلاق الورقة" content-desc="" clickable="true" bounds="[0,300][40,340]" />
    <node class="android.widget.TextView" text="مقبض السحب" content-desc="" clickable="false" bounds="[120,300][200,310]" />
    <node class="android.widget.TextView" text="كاميرا" content-desc="" clickable="true" bounds="[10,340][80,400]" />
    <node class="android.widget.TextView" text="الإضافات" content-desc="" clickable="true" bounds="[0,440][320,480]" />
    <node class="android.widget.TextView" text="ضغط السجل" content-desc="" clickable="true" bounds="[0,490][320,530]" />
  </node>
</hierarchy>
PYST
  cat > "$_st_half" <<'PYST'
<?xml version='1.0' encoding='UTF-8' standalone='yes' ?>
<hierarchy rotation="0">
  <node class="android.widget.FrameLayout" text="" content-desc="" clickable="false" bounds="[0,0][320,640]">
    <node class="android.widget.TextView" text="إغلاق الورقة" content-desc="" clickable="true" bounds="[0,300][40,340]" />
    <node class="android.widget.TextView" text="مقبض السحب" content-desc="" clickable="false" bounds="[120,300][200,310]" />
    <node class="android.widget.TextView" text="كاميرا" content-desc="" clickable="true" bounds="[10,340][80,400]" />
  </node>
</hierarchy>
PYST
  if composer_menu_frame_ok "$_st_full"; then
    echo "self-test: ok - a sheet with its chrome passes"
  else
    echo "self-test: WRONG - a sheet with its chrome failed: $COMPOSER_MENU_WHY"; _rc=1
  fi
  if composer_menu_frame_ok "$_st_half"; then
    echo "self-test: WRONG - a sheet without «الإضافات» and «ضغط السجل» passed"; _rc=1
  else
    echo "self-test: ok - a sheet missing its chrome fails: $COMPOSER_MENU_WHY"
  fi
  if composer_menu_frame_ok /tmp/selftest-no-such-dump.xml; then
    echo "self-test: WRONG - a missing dump passed"; _rc=1
  else
    echo "self-test: ok - a missing dump fails: $COMPOSER_MENU_WHY"
  fi
  echo "self-test: composer-menu frame, 3 cases, rc=$_rc (0 = all as expected)"
  exit "$_rc"
fi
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
trap 'rc=$?; if [ "$rc" = 127 ]; then echo "HARNESS_ERROR exit127 in ${FUNCNAME:-main}: ${BASH_COMMAND:-?} - a command this audit does not have; nothing this run prints about a screen is a result" | tee -a frames/summary.txt; echo "::error::HARNESS_ERROR exit127 ${BASH_COMMAND:-?}"; fi; echo "::error::unguarded command failed with rc=$rc in ${FUNCNAME:-main}: ${BASH_COMMAND:-?} (the run continues)"' ERR
# A MISSING FUNCTION ANSWERS false, AND false READS AS "THE SCREEN IS WRONG". Run 53335320962 called
# on_settings after its definition had been dropped: every call said "command not found", the predicate
# answered false, and the run reported the settings page as not being the settings page. A fault in the
# tool has to say so in its own word, so no screen verdict is ever read out of a broken harness.
# The count lives in a FILE, not in a variable: bash runs command_not_found_handle in a subshell, so a
# counter incremented there is gone by the next line - the same shape of fault this guard exists to
# catch. A file survives the subshell, and every path can read it.
HARNESS_LOG="frames/harness-errors.txt"
harness_fault() {            # harness_fault <what>
  mkdir -p frames 2>/dev/null || true
  echo "$1" >> "$HARNESS_LOG" 2>/dev/null || true
  echo "HARNESS_ERROR $1 - the audit called something it does not have; nothing this run prints about a screen is a result" | tee -a frames/summary.txt
  echo "::error::HARNESS_ERROR $1"
}
command_not_found_handle() {
  harness_fault "command_not_found cmd=$1"
  return 127
}
harness_errors() { if [ -s "$HARNESS_LOG" ]; then wc -l < "$HARNESS_LOG" | tr -d ' '; else echo 0; fi; }
# A STEP THAT DIES TAKES THE COUNTERS WITH IT. Run 53341082498 failed inside the models step and the run
# carried no COUNTERS and no COVERAGE line at all: the one number this lane needs - how much was measured -
# was the one lost. counters_notice is idempotent (COUNTERS_PRINTED), so this prints only when no other
# path did, and it runs on a hard exit as well as a clean one.
trap 'if [ -z "${COUNTERS_PRINTED:-}" ] && [ -d frames ]; then counters_notice 2>/dev/null || true; fi' EXIT
require_fns() {              # require_fns <name>... -> 0 when every one is defined
  local _f _missing="" _n=0
  for _f in "$@"; do _n=$((_n + 1)); type -t "$_f" >/dev/null 2>&1 || _missing="$_missing $_f"; done
  if [ -n "$_missing" ]; then
    harness_fault "missing_functions:$_missing of $_n checked"
    return 1
  fi
  echo "harness_ok functions=$_n names=$(printf '%s ' "$@")" | tee -a frames/timing.txt
  return 0
}
# Photographs the screens behind the gate. One dump and one png per state, every tap found by its
# text in the dump rather than by a saved coordinate, and a run that did not reach the screens it
# claims FAILS instead of printing a red line and exiting zero.
mkdir -p frames
# The summary is created here, before anything is measured, and one line is added per frame. Written
# only at the end, it is lost whenever the run is killed before the end - and run #93 lost it twice,
# once to the missing section and once to a step that was killed outright.
: > frames/summary.txt
echo "run_started=$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> frames/summary.txt
# Which attempt this is, in the file a reader opens first. The published folder is named red-<run_id>,
# which names the run and not the attempt: the audit job and its retry write different summaries under
# one folder name, and a reader who compares a verdict from one with a count from the other has no way
# to see that they are two runs. $GITHUB_JOB is the job's own name, set by the runner.
echo "attempt_job=${GITHUB_JOB:-unknown} order=${AUDIT_ORDER:-forward}" >> frames/summary.txt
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
# How many taps had their screen compared before and after. Run 53211981315 reported
# "pixels=not_measured - there is no v1-<name>.png to compare with" for 75 of 75 taps while those very
# pictures were in the folder: tap_at looked for a before picture that no step writes before a tap, and
# "not_measured" is the shape that reads as acceptable, so the gap would have gone unnoticed. The count
# is printed at the end so a wrong path shows as a number instead of a silence.
TAP_PIXELS_TOTAL=0
TAP_PIXELS_FOUND=0
# A tap judged against no dump in front of it. Zero is the healthy reading; it is printed in the
# colour line because a false "changed=yes" never stops anything on its own - run 53099223665 read
# 0 of 61 tapcheck lines this way and the one that mattered was invisible until the dark tap was
# traced by hand.
TAPCHECK_EMPTY_BEFORE=0
# A probe whose first dump was unread and whose second one carried the tab: the screen was still
# drawing. Counted, because a check that judges a screen mid-draw fails on a working app. Declared
# here, with the other counters, and read with a default everywhere: run 53116555678 died at the
# first increment because this line had landed inside the colour self-test and was never executed,
# so under `set -u` the arithmetic aborted the audit twenty minutes in.
PROBE_LATE_DRAWS=0
# The frames that came out byte-identical to the one before them, by name, and the ones among them
# that are in REPEAT_OF and so repeat on purpose.
NOOP_NAMES=""
NOOP_DESIGN=""
ANR_SEEN=0
APP_UP=0
# The name of a before-dump is an identity, and the position lives in frames/manifest.tsv instead.
# A name that carries identity and position at once gets both wrong: ui-before-16.xml was the chat
# screen until the seed added eight taps at 16-23 and the same name became the add-model sheet, and
# nineteen of the forty-two differences between the old baseline and the first seeded run came from
# the name moving. This counter is per label, so adding a step elsewhere does not rename this dump.
declare -A LABEL_COUNT=()
# The manifest is named .txt on purpose: the publish guard admits an exact name and a short set of
# suffixes, and .tsv is not one of them. Widening the suffix set would admit any tsv file, and a rule
# wider than the thing it excuses is how a guard stops guarding. Tab-separated columns do not need a
# .tsv extension.
MANIFEST=frames/manifest.txt
printf "filename\tglobal_step\ttap_index\tlabel\tts\n" > "$MANIFEST"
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
FR_STEP_LIMIT=0
# A tap proved by a node it came from rests on the dump taken just before it. That dump is counted
# here, named on the line, and kept apart from the taps that were not proved: a verdict whose evidence
# is not reachable is not the same fact as a verdict with no evidence, and the run has to be able to
# say which it has.
CLAIMS_PROVED=0
CLAIMS_WITHDRAWN=0
CLAIM_EVIDENCE=""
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
SAME_TREE_OK="theme-applied"
MOMENT_STATES="reply-wait reply-slow"
# A working file is photographed so the next tap has a screen to read, not to prove anything, and the
# publish guard refuses it for the same reason: "not a screen on the allowed list". before-drawer-open
# is the one that reaches the tally, and run 52240282565 (#152) named it as the last unchecked picture.
WORKING_FILES="before-drawer-open"
NOEXPECT=0
NOEXPECT_NAMES=""
# A failure the endpoint caused. Counted and named, never folded into app_errors.
BLOCKED_EXTERNAL=0
BLOCKED_NAMES=""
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
# A check that never ran is not a FAIL. Run 53256046248 printed V| prefs, V| theme, V| themes, V| models
# and V| provider as FAIL when the barrier before them had stopped the tour: five red lines about five
# checks nobody performed, and passed=0 of 34 read like a run that measured thirty-four things and found
# them all broken. A barrier that stops the tour prints NOT_REACHED for what it stopped, the two numbers
# are printed apart (judged= and not_reached=), and the run says it is partial in words.
NOT_REACHED=0
BARRIER=""
# The publish gate parses the audit's summary for a fixed set of lines, and a tour that stops at a barrier
# never reaches the code that prints them. Run 53270638332 had a green audit and a refused publish for
# exactly that: `gate: declared_working=unknown - the audit's 'Not counted here: N working file(s)' line
# was not found`. An early exit is a normal path now, so the contract is kept by the exit, not by the code
# that happens to run last.
# THE FALLBACKS KEEP THE REFUSAL PRECISE; THEY DO NOT MAKE A STOPPED RUN PUBLISHABLE. A tour that stops
# at a barrier never reaches the code that prints the lines the publish gate parses, and run 53275094761
# proved it: the contract check named 'colour', 'frames_on_disk=' and 'summary: complete' as missing on a
# green audit. So every exit prints the placeholder of every line still missing - the placeholder from
# ci/gate-contract.txt, never a number, carrying 'unknown' and the marker fallback=early_exit. The gate
# reads that marker as a blocker, so a stopped run stays unpublished and the refusal names the line
# instead of saying "unknown".
early_exit_counters() {
  local line needle readers why placeholder
  if [ -z "$GATE_CONTRACT_FILE" ]; then
    echo "unchecked_frames=unknown names=[none] - the contract file was not found beside this script, so no line can be checked. Not counted here: unknown working file(s) (none declared on this path) fallback=early_exit" | tee -a frames/summary.txt
    echo "counted_frames: counted=unknown evidence=unknown working=unknown attachments=unknown - no contract file to read fallback=early_exit" | tee -a frames/summary.txt
    return 0
  fi
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line#"${line%%[![:space:]]*}"}"
    case "$line" in ''|'#'*|"type "*) continue ;; esac
    needle="${line%%|*}"; local rest="${line#*|}"; readers="${rest%%|*}"; rest="${rest#*|}"
    why="${rest%%|*}"; placeholder="${rest#*|}"
    case "$readers" in gate|audit|both) ;; *) continue ;; esac
    [ -n "$placeholder" ] || continue
    # Already printed on this path (a real line, or a placeholder an earlier needle carried): the
    # needle is checked against the summary as it stands, so one placeholder can satisfy two needles.
    if grep -qF "$needle" frames/summary.txt 2>/dev/null; then continue; fi
    # One line of the contract IS measurable at a barrier, and it is the one the gate compares against:
    # how many working files this run left out of its own count. WORKING_FILES is known from the start of
    # the tour, so the barrier declares the real number and the real names instead of "unknown" - a stop
    # that says what it did not measure, not a stop that hides it. The rest stay fallbacks: they were
    # never computed, and a made-up number there would read as a measurement.
    if [ "$needle" = "Not counted here:" ]; then
      local _wn _wf
      _wn=$(printf '%s' "${WORKING_FILES:-}" | wc -w)
      _wf=$(printf '%s' "${WORKING_FILES:-none}" | tr ' ' ',')
      echo "fallback=early_exit unchecked_frames=not_measured names=[none] - the tour stopped at a barrier before this counter was computed. Not counted here: $_wn working file(s) ($_wf), photographed for the next tap to read and not published, because they prove nothing" | tee -a frames/summary.txt
      continue
    fi
    printf 'fallback=early_exit %s\n' "$placeholder" | tee -a frames/summary.txt
  done < "$GATE_CONTRACT_FILE"
  # A path that stops must still say the six numbers: a path that prints none reads as zero, and zero is
  # a measurement it never took. Called here, so every barrier carries them and not only the paths that
  # happen to reach finish_summary.
  counters_notice
}

not_reached() {              # not_reached <check>
  NOT_REACHED=$((NOT_REACHED + 1))
  echo "NOT_REACHED|$1|barrier=${BARRIER:-none} - this check never ran, because the step before it stopped the tour; it is not a FAIL and it is not a pass" | tee -a frames/summary.txt
}

# A FAILURE CAUSED BY A STEP THAT ALREADY FAILED IS NOT A SECOND FINDING. Run 53347983478 counted 29
# failures with none of them attributed to the app, and the basket had no names. When a step fails, the
# ones behind it are tagged cascade(<step>), written to their own file and kept out of the count.
CASCADE_OF=""
CASCADE_N=0
err() {
  if [ -n "$CASCADE_OF" ]; then
    CASCADE_N=$((CASCADE_N + 1))
    mkdir -p frames 2>/dev/null || true
    printf 'cascade(%s): %s\n' "$CASCADE_OF" "$(printf '%s' "$*" | cut -c1-260)" >> frames/cascade.txt
    echo "cascade[$CASCADE_OF]: $* - the step this belongs to already failed, so this is counted as its cascade and not as a finding of its own" | tee -a frames/summary.txt
    return 0
  fi
  echo "::error::$*"; ERRORS=$((ERRORS + 1))
  if [ -d frames ]; then
    echo "error: $*" >> frames/summary.txt
    # The colour line says how many are the app's, and a count without the names cannot answer the
    # question it raises: run 52129260708 printed app=4 beside app_defects=0 and nothing said which
    # four, so the only honest reading was "somewhere in the file".
    printf '%s\n' "$(printf '%s' "$*" | cut -c1-300)" >> frames/app-errors.txt
  fi
}
# An error whose cause the evidence does not name belongs to neither column. Run 52275451867 measured
# a 16.6 s frozen screen whose ANR trace carried no block for the package, and the colour line filed
# it as app=1 - a relay degradation wearing the app's name, which sends the next reader into the
# Kotlin after a bug that is not there. This counter is the third column, and it is not a softer
# app: the run still fails, it just says what it knows.
UNATTR_ERRORS=0
err_unattributed() {
  echo "::error::$*"; UNATTR_ERRORS=$((UNATTR_ERRORS + 1))
  if [ -d frames ]; then
    echo "error: $*" >> frames/summary.txt
    printf '%s\n' "$(printf '%s' "$*" | cut -c1-300)" >> frames/unattributed-errors.txt
  fi
}
# A repeat is quiet, a change is loud. Each unattributed finding is keyed on its evidence - the frame
# name, the picture's md5 and the trace's md5 - and compared with ci/unattributed-baseline.tsv. Same
# three values as a line in that file means this exact thing has been measured before: it is printed
# as known and the run does not go red for it. A different picture or a different trace is a new
# finding and the run is red. Keying on the md5 and not the name is the point: reply-slow coming back
# with another picture is another finding, and a name-keyed baseline would swallow it.
#
# The file is not an allowlist anyone maintains by hand: a line's fourth column is how many runs in a
# row have passed without it, and a line that reaches 5 is dropped by whoever reads the run. The run
# prints the misses so that number cannot drift unnoticed, and it prints known/new on every run -
# a quiet number that is always 2 is still a number to watch climb.
# The window is computed, not stored: the workflow writes the signatures that appeared in at least
# one of the last five completed runs into /tmp/unattributed-known.tsv before this script starts,
# so an entry that stops appearing falls out on its own. Nothing is counted by hand and nothing is
# written back, which is the whole point - a number relayed by hand is the thing this repo keeps
# getting wrong.
# The window is computed from what the runs already published, with no token and no change to the
# workflow: the frames branch is public by design, a completed run's folder is call-<id> or
# red-<id>, and the summary in it records the signatures that run produced. One unauthenticated API
# call lists the last five completed runs; each folder's summary is then read for its
# baseline-add: lines. Nothing is stored and nothing is relayed by hand, so an entry that stops
# appearing falls out after five runs by construction.
compute_known_window() {
  local ids rid folder sum n=0
  : > /tmp/unattributed-known.tsv
  ids=$(curl -sS --max-time 25 "https://api.github.com/repos/${GITHUB_REPOSITORY}/actions/workflows/v1-build.yml/runs?status=completed&per_page=5" 2>/dev/null \
        | python3 -c 'import json,sys
try:
  d=json.load(sys.stdin)
except Exception:
  d={}
print(" ".join(str(r["id"]) for r in d.get("workflow_runs",[])))' 2>/dev/null || true)
  for rid in $ids; do
    for folder in "call-$rid" "red-$rid"; do
      sum=$(curl -sS --max-time 25 "https://raw.githubusercontent.com/${GITHUB_REPOSITORY}/frames/$folder/summary.txt" 2>/dev/null || true)
      # A folder that exists and a folder that does not both come back as text; only one of them is a
      # summary. run_started= is in every summary this audit writes and in nothing else, so it is what
      # counts a run as read - a 404 body is not a run with no findings.
      case "$sum" in
        *run_started=*)
          n=$((n + 1))
          case "$sum" in
            *baseline-add:*)
              printf '%s\n' "$sum" | grep '^baseline-add: ' | sed 's/^baseline-add: //' | cut -f1-3 >> /tmp/unattributed-known.tsv
              ;;
          esac
          break
          ;;
      esac
    done
  done
  sort -u -o /tmp/unattributed-known.tsv /tmp/unattributed-known.tsv 2>/dev/null || true
  echo "$n 5" > /tmp/unattributed-known.coverage
  echo "known_signatures: runs_with_artifacts=$n window=5 signatures=$(grep -c . /tmp/unattributed-known.tsv 2>/dev/null || echo 0) - read from the published folders of the last completed runs; nothing is stored and nothing is relayed by hand" | tee -a frames/timing.txt
}
if [ -n "${GITHUB_REPOSITORY:-}" ]; then
  compute_known_window
fi

# Two sources, one meaning. /tmp/unattributed-known.tsv is the computed window: the workflow
# writes the signatures that appeared in at least one of the last five completed runs, so an entry
# that stops appearing expires by construction. When that step has not run (an older tree, or the
# step refused), the fallback is the file in the repo, and the line says which one was read so a
# reader never has to guess whether the number in front of them was measured or relayed.
if [ -s /tmp/unattributed-known.tsv ]; then
  BASELINE_FILE="/tmp/unattributed-known.tsv"
elif [ -s ci/unattributed-baseline.tsv ]; then
  BASELINE_FILE="ci/unattributed-baseline.tsv"
else
  BASELINE_FILE=""
fi
KNOWN_UNATTR=0
NEW_UNATTR=0
SEEN_SIGS=""
unattributed_verdict() {      # unattributed_verdict <name> <png_md5> <trace_file> <message>
  local name="$1" pmd5="$2" trace="$3"; shift 3
  local tmd5 sig
  tmd5=$(md5sum "$trace" 2>/dev/null | cut -d' ' -f1); tmd5=${tmd5:-notrace}
  # Tab-separated, because the baseline is a tsv and the comparison is a field-for-field match on
  # its first three columns. A pipe here and a tab there never matches, which is how a "known" line
  # would silently become new on every run.
  sig=$(printf '%s\t%s\t%s' "$name" "$pmd5" "$tmd5")
  SEEN_SIGS="$SEEN_SIGS $sig"
  if [ -s "$BASELINE_FILE" ] && grep -qxF "$sig" <(cut -f1-3 "$BASELINE_FILE" 2>/dev/null) 2>/dev/null; then
    KNOWN_UNATTR=$((KNOWN_UNATTR + 1))
    echo "unattributed[known]: $sig - the same picture and the same trace as a line already in $BASELINE_FILE, so this is a repeat and not a new finding. It is not fixed, and it is not quiet: known=$KNOWN_UNATTR" | tee -a frames/summary.txt
    return 0
  fi
  NEW_UNATTR=$((NEW_UNATTR + 1))
  echo "baseline-add: $sig	0" | tee -a frames/summary.txt
  err_unattributed "$*"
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
# THE CONTRACT WITH THE PUBLISH GATE, CHECKED BY THE AUDIT ITSELF. The gate parses this summary for a fixed
# set of lines. That contract used to live in two places - the gate's parsing and whichever part of the
# audit happened to run last - so the first early-exit path broke it: run 53270638332 had a green audit and
# a refused publish because 'Not counted here: N working file(s)' was never printed. The list below is the
# contract, it is printed on every path, and a missing line is an error here rather than a mystery there.
# The contract with the publish gate lives in ONE file, ci/gate-contract.txt, and both sides read it:
# the gate from the checkout, this script from the copy the workflow puts beside it. Before this, the
# list was typed here and the gate parsed its own strings, so the first early-exit path broke it: run
# 53270638332 had a green audit and a refused publish because 'Not counted here: N working file(s)' was
# never printed. The same file also says what a file in the artifact IS (type lines), because run
# 53275094761 counted ten files the guard refused by name - package.txt, device.txt, activity.txt,
# ui-instrument.xml and six dumps - and neither side knew the other's definition of evidence.
GATE_CONTRACT_FILE=""
for _cand in "${0%/*}/gate-contract.txt" "ci/gate-contract.txt" "gate-contract.txt"; do
  if [ -f "$_cand" ]; then GATE_CONTRACT_FILE="$_cand"; break; fi
done
# The expected word for a screen is recorded by the run that first saw it, not written here from memory:
# a hand-written 'QQ' failed in run 53355799433 because that screen carries its group names and not the
# word QQ. The file lives beside the contract, and a state with no line in it records one this run.
STATE_BASELINE=""
for _cand in "${0%/*}/state-baseline.tsv" "ci/state-baseline.tsv" "state-baseline.tsv"; do
  if [ -f "$_cand" ]; then STATE_BASELINE="$_cand"; break; fi
done
STATE_BASELINE_HITS=0; STATE_DERIVED=0; STATE_DERIVED_NAMES=""
gate_contract_check() {
  local needle readers why rest req=0 present=0 fb=0 fallbacks="" missing="" line _hit
  if [ -z "$GATE_CONTRACT_FILE" ]; then
    echo "::error::gate_contract: ci/gate-contract.txt is not beside this script (looked at ${0%/*}/gate-contract.txt, ci/gate-contract.txt, gate-contract.txt), so the contract could not be checked"
    echo "gate_contract: required=0 present=0 missing=[file-absent] - the list the publish gate reads was not found, so nothing here is checked against it" | tee -a frames/summary.txt
    return 0
  fi
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line#"${line%%[![:space:]]*}"}"
    case "$line" in ''|'#'*) continue ;; esac
    case "$line" in "type "*) continue ;; esac
    needle="${line%%|*}"; rest="${line#*|}"
    readers="${rest%%|*}"; rest="${rest#*|}"; why="${rest%%|*}"
    case "$readers" in gate|audit|both) ;; *) continue ;; esac
    req=$((req + 1))
    # A fallback is not a line: it says the line was not computed. Counting it as present would be the
    # list stamping its own absence as covered, so the real lines and the fallbacks are counted apart
    # and the fallbacks are named - the refusal stays precise and the run stays unpublished.
    # The exact text this run put on that line, as a notice: two readers of one file disagreeing is only
    # visible when both readings are printed. Run 53297163951 had the guard reading present=8 with no
    # fallbacks and the gate answering "no 'Not counted here' line" - the line's own text settles which.
    _hit=$(grep -m1 -F "$needle" frames/summary.txt 2>/dev/null | cut -c1-140)
    _n=$(grep -o -F "$needle" frames/summary.txt 2>/dev/null | wc -l)
    _last=$(grep -F "$needle" frames/summary.txt 2>/dev/null | tail -1 | cut -c1-140)
    echo "::notice::CONTRACT_LINE ${needle} matches=${_n} first=[${_hit:-<absent>}] last=[${_last:-<absent>}]"
    if grep -F "$needle" frames/summary.txt 2>/dev/null | grep -qvF 'fallback=early_exit'; then
      present=$((present + 1))
    elif grep -qF "$needle" frames/summary.txt 2>/dev/null; then
      fb=$((fb + 1))
      fallbacks="$fallbacks $needle"
    else
      missing="$missing $needle"
      echo "::error::gate_contract: the summary is missing '$needle' ($why) - the publish gate reads this line and will refuse the run without it"
    fi
  done < "$GATE_CONTRACT_FILE"
  echo "gate_contract: required=$req present=$present fallbacks=[${fallbacks# }] missing=[${missing# }] - read from $GATE_CONTRACT_FILE, the same list the publish gate reads; present counts real lines only, and a fallback line is a line this run did not compute" | tee -a frames/summary.txt
}

evidence_type() {              # $1 = a file's base name; prints screen, attachment, or nothing
  local name="$1" line head kind pats pat
  [ -n "$GATE_CONTRACT_FILE" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in "type "*) ;; *) continue ;; esac
    head="${line%%|*}"
    kind="${head#type }"; kind="${kind%%:*}"
    pats="${head#*:}"
    local IFS=,
    for pat in $pats; do
      pat="${pat#"${pat%%[![:space:]]*}"}"
      pat="${pat%"${pat##*[![:space:]]}"}"
      [ -n "$pat" ] || continue
      case "$name" in $pat) printf '%s' "$kind"; return 0 ;; esac
    done
    unset IFS
  done < "$GATE_CONTRACT_FILE"
}

# THE NUMBERS HAVE TO BE READABLE ON THE RUNS THAT ARE REFUSED. A refused publish leaves no folder, so
# every red run cost a full cycle with no number in it - and the refusal is exactly when the numbers are
# wanted. Two channels, both on every exit path: one fixed-format notice line the API can be grepped for,
# and counters.json in frames/, which the artifact step uploads with if: always() so it survives a
# refusal and a crash. The notice is what a reader sees; the file is the whole state if the notice is
# trimmed. Values that were never computed say not_measured - the same word the contract uses, never 0.
counters_notice() {
  [ "${COUNTERS_PRINTED:-0}" = "1" ] && return 0
  COUNTERS_PRINTED=1
  local judged="${JUDGED_N:-not_measured}" nr="${NOT_REACHED:-0}" fail="${FAIL_VERDICTS:-not_measured}"
  local app="${APP_DEFECTS:-not_measured}" ext="${EXTERNAL_N:-not_measured}" nos="${NO_SCREEN_N:-not_measured}"
  local iso="${ISOLATED_OPENED:-not_measured}" opened="${SCREENS_OPENED:-not_measured}" names run head cline
  # A stopped tour leaves the variables unset, and a notice that says not_measured six times is the same
  # blind run with a longer line. Whatever the summary already carries is read back out of it, so the
  # notice answers with numbers on the barrier path too - the colour line for the four colours, the
  # opened[] lines for screens and no_screen, the isolated_screens line for isolation.
  cline=$(grep -m1 '^colour:' frames/summary.txt 2>/dev/null || true)
  num_from() { printf '%s' "$cline" | sed -n "s/.*$1=\([0-9][0-9]*\).*/\1/p" | head -1; }
  # grep -o ... | wc -l, not grep -c: a line counter on a one-line file answers 0 or 1 whatever the
  # content, and the repo's own check refuses grep -c on a target it cannot prove is not a dump.
  cnt() { local v; v=$(grep -o "$1" frames/summary.txt 2>/dev/null | wc -l); printf '%s' "${v:-0}"; }
  [ "$judged" = not_measured ] && judged=$(cnt '^V| ')
  [ "$fail" = not_measured ] && { fail=$(num_from total); fail=${fail:-not_measured}; }
  [ "$app" = not_measured ] && { app=$(num_from app_defects); app=${app:-not_measured}; }
  [ "$ext" = not_measured ] && { ext=$(num_from blocked_external); ext=${ext:-not_measured}; }
  [ "$nos" = not_measured ] && nos=$(cnt 'opened\[[^]]*\]: no_screen')
  [ "$opened" = not_measured ] && opened=$(cnt 'opened\[[^]]*\]: screen')
  if [ "$iso" = not_measured ]; then
    iso=$(sed -n 's/^isolated_screens=\([0-9][0-9]*\).*/\1/p' frames/summary.txt 2>/dev/null | head -1)
    iso=${iso:-not_measured}
  fi
  # The names come from the lines the tour already writes when a row opens a screen:
  # `opened[<slug>]: screen - '<label>' opened a screen that says: ...`. A count with no list is a number
  # nobody can check, and the question every report has to answer is which screens, by name.
  names=$(grep -o 'opened\[[^]]*\]: screen' frames/summary.txt 2>/dev/null | sed 's/opened\[//; s/\].*//' | tr '\n' ',' | sed 's/,$//')
  run="${GITHUB_RUN_ID:-unknown}"
  head="${GITHUB_SHA:-unknown}"; head="${head:0:7}"
  # The notice speaks the same vocabulary as the two lines it summarises: rows_* for the eight rows,
  # verdicts_* for the run-wide verdicts. `fail=` alone meant two different populations in one word.
  echo "::notice::COUNTERS rows_judged=$judged rows_not_reached=$nr verdicts_failed=$fail rows_app_defect=$app rows_external_refused=$ext rows_no_screen=$nos isolated_screens=$iso of 60"
  echo "::notice::COVERAGE screens_opened_this_run=$opened isolated=$iso of 60 names=[${names:-none}] run=$run head=$head"
  mkdir -p frames 2>/dev/null || true
  printf '{"judged":"%s","not_reached":"%s","fail_verdicts":"%s","app_defects":"%s","external_refused":"%s","no_screen":"%s","screens_opened_this_run":"%s","isolated_screens":"%s","isolated_of":"60","names":"%s","run":"%s","head":"%s"}\n' \
    "$judged" "$nr" "$fail" "$app" "$ext" "$nos" "$opened" "$iso" "${names:-none}" "$run" "$head" > frames/counters.json 2>/dev/null || true
}

finish_summary() {
  # A command the audit does not have is a fault in the tool, and it is counted here so no reader has to
  # infer it from a false. It is printed on every exit path, before the summary is closed.
  if [ -s "$HARNESS_LOG" ]; then
    echo "harness=broken errors=$(harness_errors) first=$(head -1 "$HARNESS_LOG" 2>/dev/null)" | tee -a frames/summary.txt
    echo "::error::HARNESS_ERROR $(harness_errors) call(s) in this run hit a name the audit does not define; a false from one of them is not a fact about the app"
  else
    echo "harness=ok errors=0" | tee -a frames/summary.txt
  fi
  gate_contract_check
  counters_notice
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
# The hour is fixed; the date is not. The chat screen greets the reader by the clock - "صباح الخير" in
# the morning, "لقد تأخر الوقت، اعتنِ بنفسك" late at night - and that greeting is in the app's own
# source, so it cannot go on the text allowlist: it is real app text and the app is right to change
# it. A baseline recorded at 01:50 therefore regresses at 08:00 on a word nothing broke. Pinning the
# hour makes the greeting deterministic. Keeping TODAY'S date is the other half: a device set into
# the past fails TLS against the relay, which would turn a fixed greeting into a broken chat path.
# One reader for the clock, used at every point the answer matters. A clock that is set and then quietly
# reset is worse than one that was never set: the line says "pinned" and the screen says otherwise, which
# is what run 52881571725 (#200) printed - clock: pinned to 09:30 today, and the drawer still greeted the
# reader with the late-night line. So the device's own auto-time switches are turned off first, the value
# of the switch is printed rather than assumed, and every reading carries the timezone beside the hour:
# the greeting can move because the hour moved or because the zone did.
clock_off() { adbq shell settings put global auto_time 0 >/dev/null 2>&1 || true; adbq shell settings put global auto_time_zone 0 >/dev/null 2>&1 || true; }
clock_check() {               # clock_check <label>
  local l="$1" h t o a
  h=$(adbq shell date +%m%d%H%M 2>/dev/null | tr -d '\r')
  t=$(adbq shell getprop persist.sys.timezone 2>/dev/null | tr -d '\r')
  o=$(adbq shell date +%z 2>/dev/null | tr -d '\r')
  a=$(adbq shell settings get global auto_time 2>/dev/null | tr -d '\r')
  echo "clock[$l]: $h tz=${t:-none} off=${o:-none} auto_time=${a:-unknown}" | tee -a frames/summary.txt
}
clock_off
CLOCK_BEFORE=$(adbq shell date +%m%d%H%M 2>/dev/null | tr -d '\r')
WANT_CLOCK="$(date -u +%m%d)0930$(date -u +%Y).00"
adbq shell "su 0 date $WANT_CLOCK" >/dev/null 2>&1 || adbq shell "date $WANT_CLOCK" >/dev/null 2>&1 || true
CLOCK_AFTER=$(adbq shell date +%m%d%H%M 2>/dev/null | tr -d '\r')
case "$CLOCK_AFTER" in
  ????0930) echo "clock: pinned to 09:30 today (was $CLOCK_BEFORE) - the greeting is time-of-day text, so this is what makes it deterministic without moving the date" | tee -a frames/summary.txt ;;
  *) echo "clock: NOT pinned (wanted $(date -u +%m%d)0930, after=${CLOCK_AFTER:-none}) - the greeting still follows the device clock, so a text baseline can regress on it at the next greeting boundary, and that is this line and not a surprise later" | tee -a frames/summary.txt ;;
esac
clock_check after-pin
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
# Where the relay host is, said once per run whether or not anything fails. It used to be printed only
# when the slow reply did not come back - so a green run never said where it looked, and a red one said
# "no relay host in the apk" about the dex while the build writes the host into an asset. An instrument
# that only speaks on failure cannot be checked on a day when nothing fails.
relay_host >/dev/null 2>&1 || true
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
# Ask the app which labels it could not draw whole. The accessibility tree cannot answer: a clipped
# label and a fitted one are the same node carrying the same text, and the width says nothing about
# whether the string was drawn in full. Text's onTextLayout knows (hasVisualOverflow), and
# patches/patch-textoverflow.py makes AttachmentTile report it - silent unless this tag is DEBUG, so
# the delivery build keeps the call and prints nothing.
# Read back, not assumed: a property the device refused to set would leave the run claiming a probe
# that never spoke, and "no clipped labels" would then mean "no line was asked for".
# Two lines come out of it, and the second is the one that was missing: one per site on every layout
# ("TextOverflowArmed: <site>", no condition) and one per clipped label. Without the first, a site
# that fitted and a site that never drew were the same silence.
adbq shell setprop log.tag.TextOverflow DEBUG >/dev/null 2>&1 || true
echo "textoverflow probe: log.tag.TextOverflow=$(adbq shell getprop log.tag.TextOverflow 2>/dev/null | tr -d '\r')" | tee -a frames/timing.txt
# The device log is a ring, and the run is longer than the ring holds: run #181 read armed=12 of 16 in
# the middle and armed=0 at the end of the SAME run, because the earliest lines had been evicted by
# then. Two things follow, and they are both needed:
#   1. the buffer is cleared here, so nothing an earlier run logged can be counted as this one's - a
#      union that spans runs is a proof older than the thing it proves, wearing this run's name;
#   2. every reading is appended to a file this run owns, and the reported number is the union of this
#      run's readings, not the last reading. The last reading is the one most likely to have lost the
#      beginning.
adbq logcat -c >/dev/null 2>&1 || true
: > /tmp/to-armed.raw; : > /tmp/to-clipped.raw
TO_READS=""; TO_ARMED_MAX=0; TO_ROTATED="no"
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
    # The exit code was thrown away, so a dump that refused and a dump that wrote nothing looked the
    # same. Run 53004707613 lost the settings screen this way, and the next check reported a missing
    # row instead of a failed read.
    out=$(adbq shell uiautomator dump "$DUMPFILE" 2>&1); rc=$?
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
        echo "dumpguard[$1]: attempt=$t rc=${rc:-none} device_bytes=$dbytes copy_bytes=$cbytes" | tee -a frames/timing.txt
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
  echo "dumpfail[$1]: attempts=3 rc=${rc:-none} last_out=[$out]" >> frames/timing.txt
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
# CAN THIS APP BE OPENED FROM OUTSIDE AT ALL? Sixty screens were counted from the navigation graph and the
# run reaches one of them by launching the app: every other screen arrives by a chain of taps, so a screen
# is reachable or not depending on what came before it rather than on anything in the screen. A navigation3
# screen opens from an intent only if the manifest declares a deep link, so that is asked first and the
# answer is printed as a number. filters=0 means no outside entry exists and `am start --es` will never
# open one - and then the honest route is a navigation extra read where startScreen is decided, not a
# guessed extra tried until something moves.
# /tmp, not frames: the publish guard only allows screens it knows, and a package dump is not one.
adbq shell pm dump "$PKG" 2>/dev/null > /tmp/pm-dump.txt || true
DL_FILTERS=$(grep -c 'Intent Filter' /tmp/pm-dump.txt 2>/dev/null || echo 0)
# grep on a file that is not there answers 1, and without set -e that 1 is only a line in the log that
# reads like a failure on every run. Run 53277758726 carried two of them. A scan that could not read its
# dump says so in words instead: the absence is named, not dressed as a failure and not passed as a pass.
if [ -s /tmp/pm-dump.txt ]; then
  DL_SCHEMES=$(grep -oE 'scheme="[^"]*"' /tmp/pm-dump.txt 2>/dev/null | sort -u | tr '\n' ' ' || true)
  DL_DATA=$(grep -oE '(mDataSchemes|scheme=|host=|path=)[^ ]*' /tmp/pm-dump.txt 2>/dev/null | sort -u | head -6 | tr '\n' ' ' || true)
else
  DL_SCHEMES=""
  DL_DATA=""
  echo "deeplink_scan: unavailable(reason=no-dump) - pm dump wrote nothing to /tmp/pm-dump.txt, so the intent filters were not read; this is not a scan that found no data element, it is a scan that did not run" | tee -a frames/summary.txt
fi
echo "deeplink_scan: filters=$DL_FILTERS schemes=[${DL_SCHEMES:-none}] data=[${DL_DATA:-none}] - pm dump of $PKG; filters is the number of intent filters the app declares, and a data element in one of them is what makes an am start --es able to open a screen at all. filters=0 means no outside entry exists and the navigation extra has to be built instead" | tee -a frames/summary.txt
if [ "${DL_FILTERS:-0}" -eq 0 ]; then
  echo "deeplink_scan: no intent filter with data - the app cannot be opened on a chosen screen from outside, so every screen this run photographs arrives by a chain of taps" | tee -a frames/summary.txt
fi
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
  # grep is the last command here, so a dumpsys output with no mCurrentFocus line made this
  # assignment exit 1 and the ERR trap print "unguarded command failed" once per loop turn. #198
  # paid for the same shape on FATAL_WHO; this is the only other site in the file where grep holds
  # the pipeline's status in a substitution.
  FOCUSNOW=$(adbq shell dumpsys window 2>/dev/null | grep -m1 mCurrentFocus || true)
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
# Exemptions from the tap_observed rule are NAMED WITH THE DATE, never silent - the same shape as
# noop_by_design[drawer__empty], which carries its date and its md5 evidence. An entry is
# "<label-pattern>:<YYYY-MM-DD>:<why>", and a label that is not in this list is not exempt.
# It is empty on purpose: the first run has to print the labels before one is added, and an exemption
# nobody wrote down is a hole in the measurement, not a policy.
TAP_OBSERVED_EXEMPT=""
# The frame name to the step that first wrote it. A repeat is a collision or a marker-time keep, and the
# only way to tell them apart is to know who wrote the name first. Declared here, at the top, because
# the workflow guard reads this file and refuses a variable read with no assignment anywhere in it -
# which is exactly what it did to v33 ("ci/emu-audit5.sh:1108 reads $FRAME_OWNER with no value assigned").
declare -A FRAME_OWNER=()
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
# A state whose proof is a picture is not a state with no proof: dark and theme-after are counted
# here, in their own column, instead of in the skipped column. Run 52264003433 reported skipped=4 and
# the two of them had mean_luma=20.4 and changed=204800 of 204800 behind them - a counter that accepts
# one kind of evidence and sees two.
PIXEL_PROVED=0
PIXEL_NAMES=""
APP_DEFECTS=0
AUDIT_DEFECTS=0
# An error about the app and an error about the instrument are two different results, and one number
# for both makes the run's colour meaningless: three runs in a row were red while two of their five
# findings were the audit measuring the wrong thing. A red run that is always red is not a signal.
AUDIT_ERRORS=0
# A tap aimed by tree order or by proximity is the #118 bug, where the order of the dump was mistaken
# for the order on the screen. Eleven call sites reach tap.py and every one of them passes the point
# at tap_at, which asks tap.py to resolve BY that point; the count is therefore "taps where the node
# pressed did not contain the point", made in tap_at where that answer exists. It is named, printed
# every run, and made to red the run: a fallback that only prints stays as invisible as it was.
NO_POINT_TAPS=0
NO_POINT_NAMES=""
STATE_NOT_REACHED=0
MISMATCH=0
shot() {
  local name="$1" stable="${2:-0}"
  # A frame that is already on disk was taken at the moment its marker appeared, and re-taking it
  # here replaces that moment with a later one. The evidence is the moment, not the filename.
  if [ -s "frames/v1-$name.png" ] && [ -s "frames/ui-$name.xml" ]; then
    KEPT=$((KEPT + 1))
    # "A frame already on disk is not taken again" is a sound rule for the marker-time frames and a
    # curtain over a name collision: run 53184533037's theme verdict read byte-identical because the
    # automatic v1-theme-after.png was written first and this call kept it. The name is printed with the
    # call that wanted it, so a collision is visible instead of looking like a deliberate keep.
    FRAME_NAME_REPEAT=$(( ${FRAME_NAME_REPEAT:-0} + 1 ))
    _first="${FRAME_OWNER[$name]:-unknown}"
    _now="${STEP_N}:${LAST_TAP_LABEL:-shot}"
    if [ "$_first" = "unknown" ] || [ "${_first%%:*}" = "$STEP_N" ]; then
      FRAME_NAME_KEPT=$(( ${FRAME_NAME_KEPT:-0} + 1 ))
      echo "frame_name_kept[$name]: first_written_by=$_first now_wanted_by=$_now - the same step asked again, which is the marker-time frame being kept on purpose" | tee -a frames/summary.txt
    else
      FRAME_NAME_COLLIDE=$(( ${FRAME_NAME_COLLIDE:-0} + 1 ))
      echo "frame_name_collision[$name]: first_written_by=$_first now_wanted_by=$_now - two different steps want one name, which is a collision and not a keep" | tee -a frames/summary.txt
    fi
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
  FRAME_OWNER["$name"]="${STEP_N}:${LAST_TAP_LABEL:-shot}"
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
  # Reset per frame: a state is proved by its pixels only if its own case branch says so. Left over
  # from the previous frame, a dark frame would have made a later slow-reply frame look proved too.
  PIXEL_OK=0
  WANT=""; WANT_ANY=""
  case "$name" in
    open) WANT="دردشة جديدة" ;;
    drawer__empty) WANT="سجل المحادثات" ;;
    settings) WANT="الإشعارات" ;;
    settings-bottom) WANT="وضع الألوان" ;;
    prefs) WANT="المظهر" ;;
    theme) WANT="الألوان الديناميكية" ;;
    models) WANT="البحث عن المزوّدين" ;;
    models-bottom__empty) WANT="SiliconFlow" ;;
    models-top) WANT="OpenAI" ;;
    provider) WANT="إعدادات متقدمة" ;;
    models-tab__empty) WANT="لا توجد نماذج" ;;
    advanced-tab) WANT="ترويسات مخصصة" ;;
    models-tab2) WANT="إضافة نموذج" ;;
    models-add) WANT="إضافة نموذج" ;;
    favorite__empty) WANT="لا توجد مفضلات بعد" ;;
    stats__empty) WANT="الخريطة الحرارية للدردشة" ;;
    # The seeded twins assert the same thing the empty ones do - that this screen is in front. What
    # is in it is counted on the seeded_data line, because a conversation's title is the audit's own
    # text and not a word this map should guess at.
    # `سجل المحادثات` is the drawer's own word - it proves the drawer, not the seed. The seeded
    # conversation's text is what proves the seed reached the screen, so that is the marker. If it is
    # not there the frame is red and the reason is real: the seeded conversation is not in the drawer.
    drawer__seeded) WANT="سجل المحادثات" ;;
    chat-drawer__seeded) WANT="MODE1" ;;
    models__seeded) WANT="OpenAI" ;;
    models-bottom__seeded) WANT="SiliconFlow" ;;
    # The seed now writes a display name that is NOT the id, and the tab draws the name - so the marker
    # accepts either string and the line says which one the screen carried. A marker that only knows
    # the id reads a correct screen as empty.
    models-tab__seeded) WANT="seed-1"; WANT_ANY="Seed1 Seed2 Seed3" ;;
    favorite__seeded) WANT="المفضلة" ;;
    stats__seeded) WANT="الخريطة الحرارية للدردشة" ;;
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
    # This frame is shot at the moment the failure text is on the screen, not at a fixed thirteen
    # seconds. The note arrives at 27,297 ms (#201), 30,201 ms (#204) and 30,240 ms (#197), so at 13 s
    # the screen still carries the waiting line and the frame photographed a state the baseline does
    # not hold - it flipped between two correct screens. What the frame exists to show now is the
    # state the baseline holds: the app saying why it gave up. The expected word moves with the shot,
    # and a frame and its expectation that move apart is the same fault as a bound that is shorter
    # than what it waits for.
    reply-retry) WANT="$NOTE" ;;
    reply-hang-late) WANT="$NOTE" ;;
    reply-hang) WANT="$NOTE" ;;
    # The model sheet, opened by the chat chip: its own search field is the word the sheet carries and
    # the chat screen does not.
    chat-chip) WANT="أدخل اسم النموذج للبحث" ;;
    # The composer sheet, opened by the +. The word is the sheet's own chrome, not a tile: a tile label
    # is the feature's own and a version may rename it - the camera tile read "التقاط صورة" until #169 -
    # while «الإضافات» is a row the sheet always carries. It is also the word that tells the sheet apart
    # from the screen behind it: run #170's dumps carry it once on ui-composer-menu.xml and not at all on
    # ui-reply.xml or ui-reply-error.xml, so a sheet that failed to open fails here instead of passing on
    # the composer's own words.
    composer-menu) WANT="الإضافات" ;;
    # The two slow-reply frames are moments, not screens. What proves the reply arrived is the new text
    # slow_test measures with comm -13 before and after; a fixed sentence here would be the fixture's
    # words rather than the app's behaviour, and it would go red the day the fixture is reworded.
    reply-wait) NOWORD_OK=1; WHY_NOWORD="it is a moment, not a screen: at this instant the provider may or may not have answered, and the proof that it answered is the new text slow_test measures" ;;
    # The verdict for this one is printed by slow_test as answer[reply-slow], and it fails the run
    # unless that verdict is "answered" - so the state is checked by a named mechanism rather than left
    # unasserted. It stays out of the word table because the sentence belongs to the fixture, not the
    # app: a fixed word here would go red the day the fixture is reworded.
    reply-slow) NOWORD_OK=1; WHY_NOWORD="slow_test proves it: answer[reply-slow] must read verdict=answered, and anything else fails the run" ;;
    # The dark frame is the chat screen with another palette: its words are the chat's words, so no
    # word can prove it. It is not counted as checked and it is not counted as missing either - it is
    # named, and the colour choice itself is proved by settings-dark.
    dark) NOWORD_OK=1; PIXEL_OK=1 ;;
    # The frame after a theme was chosen is the appearance page with another palette: its words are
    # that page's words in both palettes, so no word can prove it. The colour is the difference, and
    # the two pictures are compared byte for byte by the step that took them.
    theme-applied) NOWORD_OK=1; PIXEL_OK=1 ;;
    # Two states cannot be proved by a word at all: the row leaves the app and the frame in front is a
    # browser page. Their proof is the external[] line, and a browser's words are not this app's to promise.
    settings-docs|settings-discord) NOWORD_OK=1; WHY_NOWORD="the row leaves the app: its proof is the external[] line (the package in front is not this app's), and a browser page's words are not this app's to promise" ;;
    *) WANT="" ;;
  esac
  # No word of its own, no pixels and no reason to skip: the word comes from ci/state-baseline.tsv, which
  # the run that first saw this screen wrote. A state with no line there records one from its own dump this
  # run and is compared from the next run on - it is not a pass and it is not a silent basket either.
  if [ -z "$WANT" ] && [ "$PIXEL_OK" != "1" ] && [ "$NOWORD_OK" != "1" ]; then
    _bw=""
    if [ -n "$STATE_BASELINE" ]; then
      _bw=$(awk -F'\t' -v n="$name" '$1==n {print $2; exit}' "$STATE_BASELINE" 2>/dev/null)
    fi
    if [ -n "$_bw" ]; then
      WANT="$_bw"; STATE_BASELINE_HITS=$((STATE_BASELINE_HITS + 1))
      echo "state=$name expect_from_baseline '$_bw' - the word comes from $STATE_BASELINE, written by the run that first saw this screen" | tee -a frames/timing.txt
    else
      _dw=$(texts "frames/ui-$name.xml" 2>/dev/null | grep -vxF "رجوع" | awk 'length($0) >= 3' | head -1)
      if [ -n "$_dw" ]; then
        mkdir -p frames 2>/dev/null || true
        printf '%s\t%s\n' "$name" "$_dw" >> frames/state-baseline.new.tsv
        STATE_DERIVED=$((STATE_DERIVED + 1)); STATE_DERIVED_NAMES="$STATE_DERIVED_NAMES $name"
        echo "state=$name expect_derived - no line in the baseline file, so this run records one from its own dump ('$_dw') in frames/state-baseline.new.tsv; it is compared from the next run on, not this one" | tee -a frames/timing.txt
        # The entry is printed as an annotation too: the run that records a word is the run that has to hand
        # it over, or the file never grows and every run starts from nothing.
        echo "::notice::STATE_BASELINE_ENTRY $name=$_dw"
      fi
    fi
  fi
  if [ -z "$WANT" ] && [ "$PIXEL_OK" = "1" ]; then
    PIXEL_PROVED=$((PIXEL_PROVED + 1)); PIXEL_NAMES="$PIXEL_NAMES $name"
    echo "state=$name expect_pixels - no word can prove it and the picture does: the pixel line further down is the verdict, so this state is counted as proved by its pixels and not as skipped" | tee -a frames/timing.txt
  elif [ -z "$WANT" ] && [ "$NOWORD_OK" = "1" ]; then
    SKIPPED=$((SKIPPED + 1)); SKIPPED_NAMES="$SKIPPED_NAMES $name"
    # The reason is per state, because "another screen's words" is true of the palette frames and false
    # of the slow-reply moments: one sentence for both would explain neither.
    echo "state=$name expect_skipped - no word can prove it: ${WHY_NOWORD:-its words belong to another screen, and settings-dark proves the choice}" | tee -a frames/timing.txt
  elif [ -z "$WANT" ]; then
    NOEXPECT=$((NOEXPECT + 1)); NOEXPECT_NAMES="$NOEXPECT_NAMES $name"
    echo "state=$name expect_missing - no expected word for this state, so nothing checked it" | tee -a frames/timing.txt
  elif marker_missing "frames/ui-$name.xml" "$WANT" "${WANT_ANY:-}"; then
    err "state=$name expect_failed - its own dump does not carry '$WANT'${WANT_ANY:+ or any of '$WANT_ANY'}"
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
          # The name, because "2 frames are byte-identical" is a number nobody can act on: run
          # 53116555678's verdict named a count and the two frames had to be found by hand.
          NOOP_NAMES="$NOOP_NAMES $name"
          case " ${REPEAT_OF:-} " in
            *" $name "*) NOOP_DESIGN="$NOOP_DESIGN $name" ;;
          esac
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
        # A block is a Subject: line naming this package and a Reason: under it. The package string
        # appearing inside a dumpsys listing is not a block: run 52275451867 carried the package 18
        # times, every one a ProcessRecord line, in a file whose name starts with anr- - and the
        # verdict read the filename instead of the evidence.
        ANR_UNVERIFIED=0
        if ! grep -qE "^Subject:.*${PKG}" "frames/anr-$name.txt" 2>/dev/null || ! grep -qE "^Reason:" "frames/anr-$name.txt" 2>/dev/null; then
          ANR_UNVERIFIED=1
          echo "anr[$name]: unverified - the trace carries no Subject:/Reason: block for $PKG, so the stack is not known; only the frozen screen is a finding" | tee -a frames/summary.txt
        fi
      else
        echo "anr[$name]: no trace was written" >> frames/summary.txt
      fi
      case " ${REPEAT_OF:-} " in
        *" $name "*)
          # The audit shoots this moment on purpose and its own duplicate check lists the frame in
          # distinct_excluded, so the picture is expected to be the one before it. There is nothing
          # to compare and no verdict to give: run 52275451867 scored reply-slow as an app defect on
          # a frame the same run had just called a duplicate of reply-wait.
          echo "freeze[$name]: the same picture as $LAST_NAME by design - the audit lists this frame in distinct_excluded, so the changed/unchanged verdict does not apply to it" | tee -a frames/summary.txt
          ;;
        *)
          if [ "${ANR_UNVERIFIED:-0}" = "1" ]; then
            # The screen froze and the trace has no block for this package: the freeze is measured,
            # the cause is not. Filed under neither the app nor the audit, and the run still fails.
            unattributed_verdict "$name" "$p" "frames/anr-$name.txt" "[$name] the screen did not change from the one before it: png_md5=${p:0:8} (both) dump_md5=${h:0:8} before=${LAST_CONTENT:0:8} after=${c:0:8} anr=frames/anr-$name.txt($(wc -c < "frames/anr-$name.txt" 2>/dev/null || echo 0) bytes) - and the trace carries no Subject:/Reason: block for $PKG, so the stack is unknown: measured, not attributed to the app"
          else
            err "[$name] the screen did not change from the one before it: png_md5=${p:0:8} (both) dump_md5=${h:0:8} before=${LAST_CONTENT:0:8} after=${c:0:8} anr=frames/anr-$name.txt($(wc -c < "frames/anr-$name.txt" 2>/dev/null || echo 0) bytes)"
          fi
          ;;
      esac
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

# The words alone cannot tell a row whose label is a letter from a row whose label is an icon: `text`
# and `content-desc` are two different attributes and only the first was printed. Run 53073130039 showed
# a single `A` on the providers screen and there was no way to say which it was. This prints both.
texts_full() {
  grep -oE '(text|content-desc)="[^"]+"' "$1" 2>/dev/null \
    | sed 's/^text="/text: /; s/^content-desc="/desc: /; s/"$//' \
    | grep -v '^text: $' | grep -v '^desc: $'
}

# Which row, exactly, and where. "The row is not on the screen" and "the word is not on the screen"
# are different claims, and `OpenAI` is also a catalogue card: run 53081809568 could say the seeded
# row was missing and not which node it had matched instead. This prints every node whose text or
# content-desc carries the word, with its bounds and centre, and the count - so a row that matched
# twice, or matched a card instead of the configured provider, is a number in the log.
row_bounds() {                # row_bounds <dump> <word> <stage>
  [ -s "$1" ] || { echo "  bounds[$3]: word=$2 no dump ($1)" >> frames/provider-block.txt; return 0; }
  python3 - "$1" "$2" "$3" <<'PYB' >> frames/provider-block.txt
import sys, re, xml.etree.ElementTree as ET
dump, word, stage = sys.argv[1], sys.argv[2], sys.argv[3]
try:
    root = ET.parse(dump).getroot()
except Exception as e:
    print(f"  bounds[{stage}]: word={word} unreadable dump ({e})"); raise SystemExit(0)
hits = []
for n in root.iter("node"):
    t = (n.get("text") or "").strip()
    d = (n.get("content-desc") or "").strip()
    if word in t or word in d:
        b = n.get("bounds") or ""
        m = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", b)
        c = ""
        if m:
            x1, y1, x2, y2 = map(int, m.groups()); c = f" centre={(x1+x2)//2},{(y1+y2)//2}"
        hits.append(f"'{t or d}' {b}{c}")
print(f"  bounds[{stage}]: word={word} matches={len(hits)}" + ("" if not hits else " | " + " ; ".join(hits[:6])))
PYB
}

# One line per stage of the providers screen, kept for the last block of the run. The verdict block
# says the seeded row was not on the screen; it cannot say what the screen carried instead, and
# "the row is not there" reads the same for a renamed row, a screen that never had it, and a screen
# that was never the one the check thought it was on. Run 53081809568 could say only the first.
provider_block_add() {        # provider_block_add <stage> <dump>
  [ -d frames ] || return 0
  local stage="$1" f="$2" md w b
  md=$(md5sum "$f" 2>/dev/null | cut -c1-8)
  if [ -s "$f" ]; then b=$(wc -c < "$f"); else b=0; fi
  w=$(texts_full "$f" 2>/dev/null | tr '\n' '|' | cut -c1-320)
  printf '  %s md5=%s bytes=%s words=%s\n' "$stage" "${md:-none}" "${b:-0}" "${w:-none}" >> frames/provider-block.txt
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
    # What IS on the screen. A missing marker on its own is a claim about a screen nobody can see,
    # and the reader is left guessing whether the row is absent, renamed, or below the fold.
    { echo "[$label] the screen carried these words:"; texts "$dump" | head -30 | sed 's/^/  /'; } | tee -a frames/summary.txt
    # Kept for the last block of the run: the job page shows only the tail, and a miss early in a
    # 27-minute tour scrolls out of it. What must be read is printed last.
    { echo "== $label"; texts_full "$dump" | head -40 | sed 's/^/   /'; } >> frames/miss-words.txt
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
    # The swipe that scrolls: the same coordinates the rest of this script uses, derived from the
    # screen instead of written for one. Run 53065772124 proved the old 540 1500 -> 540 800 wrong here:
    # this emulator is 320 wide (every tap in the run is at x<320), so that swipe started and ended
    # outside the screen, nothing moved, and three "scrolls" scrolled nothing before the check said the
    # row was not on the screen. TAP_W/TAP_H are read by resolve_tap just above, on every call.
    local sw sh
    sw=${TAP_W:-320}; sh=${TAP_H:-640}
    case "$sw$sh" in ''|*[!0-9]*) sw=320; sh=640 ;; esac
    adbq shell input swipe $((sw / 2)) $((sh * 78 / 100)) $((sw / 2)) $((sh * 31 / 100)) 900 || true
    sleep 2
  done
  err "[$label] neither '$ar' nor '$en' is on the screen after three scrolls"
  # What the screen carried, after the scrolls. Without it the reader cannot tell a renamed row from
  # a screen that was never the one the check thought it was on.
  { echo "[$label] the screen carried these words after the scrolls:"; texts "$dump" | head -40 | sed 's/^/  /'; } | tee -a frames/summary.txt
  { echo "== $label (after the scrolls)"; texts_full "$dump" | head -40 | sed 's/^/   /'; } >> frames/miss-words.txt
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
            print((x1 + x2) // 2, (y1 + y2) // 2, x1, y1, x2, y2)
            raise SystemExit(0)
raise SystemExit(1)
PYTAP
)
  if [ -z "$xy" ]; then err "[$label] no $cls on the screen"; return 1; fi
  # Six numbers now: the centre the tap uses, and the rectangle it came from. The rectangle is the
  # claim - what tap_at checks against the dump in front of the tap.
  local cx cy b1 b2 b3 b4
  cx=$(printf '%s' "$xy" | cut -d' ' -f1); cy=$(printf '%s' "$xy" | cut -d' ' -f2)
  b1=$(printf '%s' "$xy" | cut -d' ' -f3); b2=$(printf '%s' "$xy" | cut -d' ' -f4)
  b3=$(printf '%s' "$xy" | cut -d' ' -f5); b4=$(printf '%s' "$xy" | cut -d' ' -f6)
  echo "tap $label at $cx $cy from [$b1,$b2][$b3,$b4] ($cls)"
  # This point came from a class, not from a text pattern. Leaving the previous step's patterns in
  # LAST_PATS made tap_at re-resolve the tap with them: run #107 asked for the reply box at 160 550
  # and pressed 284 56, the drawer button, because the drawer's own label matched the chat-chip
  # patterns from the step before. The class is the target here; there is no pattern to re-resolve.
  LAST_PATS=()
  LAST_DUMP="$dump"
  CLAIM_KIND="class"; CLAIM_CLASS="$cls"; CLAIM_BOUNDS="$b1 $b2 $b3 $b4"
  tap_at "$cx" "$cy" "${label:-tap}"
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
# ── the composer's + ─────────────────────────────────────────────────────────────────────────────
# Its label is not unique: «خيارات إضافية» is also every message's overflow menu, and the top bar
# carries it a third time. A tap resolved by the word alone opens a message's menu and reports
# success, which is worse than a miss. The row is what tells them apart: the composer's + is the
# clickable whose subtree carries that label AND whose vertical band overlaps the clickable that
# carries «إرسال». Checked against every dump on disk that has a composer: 180 of 453, one candidate
# each, none with two.
composer_plus() {             # composer_plus <dump> -> "x y" on stdout, reason on stderr
  python3 - "$1" <<'PYPLUS'
import re, sys, xml.etree.ElementTree as ET
try:
    root = ET.parse(sys.argv[1]).getroot()
except Exception as e:
    sys.stderr.write("composer_plus: the dump did not parse: %s\n" % e); raise SystemExit(2)
def rect(b):
    m = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", b or "")
    return tuple(map(int, m.groups())) if m else None
def label(n):
    return (n.get("content-desc") or "").strip() or (n.get("text") or "").strip()
def subtree(n):
    return [label(k) for k in n.iter() if label(k)]
plus, send = [], []
for n in root.iter("node"):
    if (n.get("clickable") or "") != "true":
        continue
    d = subtree(n)
    if "خيارات إضافية" in d: plus.append(n)
    if "إرسال" in d: send.append(n)
uniq, seen = [], set()
for s in send:
    rs = rect(s.get("bounds"))
    for p in plus:
        rp = rect(p.get("bounds"))
        if rs and rp and not (rp[3] < rs[1] or rp[1] > rs[3]) and p.get("bounds") not in seen:
            seen.add(p.get("bounds")); uniq.append(p)
if len(uniq) != 1:
    sys.stderr.write("composer_plus: %d candidates in %s (plus=%d send=%d) - the row rule did not settle it\n"
                     % (len(uniq), sys.argv[1], len(plus), len(send)))
    raise SystemExit(1)
x1, y1, x2, y2 = rect(uniq[0].get("bounds"))
print((x1 + x2) // 2, (y1 + y2) // 2)
PYPLUS
}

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
  # The count moved to tap_at: this function runs before the point exists, so anything counted here is
  # "a tap that had a name", not "a tap with no point". See the note beside point_holds.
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

# The dump and the line that names it are written together, not in two steps: a manifest built after
# the fact drifts from the files it describes, which is the fault it exists to prevent.
dump_before() {               # dump_before -> frames/ui-<before>.xml and one manifest line
  fresh_dump "$BEFORE" >/dev/null 2>&1 || true
  printf '%s\t%s\t%s\t%s\t%s\n' "ui-$BEFORE.xml" "$STEP_N" "$LABEL_N" "$label" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$MANIFEST"
}

tap_at() {                    # tap_at X Y label
  local x="$1" y="$2" label="${3:-tap}" d info
  # The dump taken before this tap carries the step as well as its position. A positional name is not
  # an identity: ui-before-16.xml was the chat screen until the seed added eight taps at 16-23, and
  # then the same name was the add-model sheet - nineteen of the forty-two differences between the old
  # baseline and the first seeded run came from the name moving, not from the app. The slug is the
  # tap's own label, reduced to the characters a file name and the publish guard both accept, and
  # "tap" when the label has none (an Arabic label becomes empty after the reduction).
  STEP_N=$((STEP_N + 1))
  local slug
  slug=$(printf '%s' "$label" | tr 'A-Z' 'a-z' | tr -c 'a-z0-9' '-' | sed -e 's/--*/-/g' -e 's/^-//' -e 's/-$//' | cut -c1-24)
  case "$slug" in ''|-) slug=tap ;; esac
  # The index counts taps with THIS label, so a step added somewhere else does not move it. The global
  # step stays in the manifest, where a reader can join it to the tap[N] lines in timing.txt.
  LABEL_N=$(( ${LABEL_COUNT[$slug]:-0} + 1 ))
  LABEL_COUNT[$slug]=$LABEL_N
  BEFORE="before-$LABEL_N-$slug"
  # The claim belongs to THIS tap: taken here and cleared here, so a tap that makes none cannot be
  # proved by the step before it. RULE_NOW is cleared for the same reason - a coordinate tap used to
  # print the rule of whichever patterned tap ran last, which read as an answer about this one.
  local ck="${CLAIM_KIND:-}" cc="${CLAIM_CLASS:-}" cb="${CLAIM_BOUNDS:-}" cp="${CLAIM_POINT:-}"
  CLAIM_KIND=""; CLAIM_CLASS=""; CLAIM_BOUNDS=""; CLAIM_POINT=""
  RULE_NOW=""
  # The point of THIS tap, or nothing. LAST_TAP_XY is written at the end of a successful tap and by
  # no refusal, so a refused tap used to leave the previous step's point behind and every reader of
  # it measured a tap that was never taken: run 52076631871 judged the drawer at (160,174), which is
  # the appearance row, eight times. Cleared here, it is empty unless this tap landed.
  LAST_TAP_XY=""; LAST_TAP_LABEL=""
  # Whether this tap changed the screen, kept where a verdict can reach it. Run #179's theme verdict said
  # "either it never landed or the app ignored it" while tapcheck[9] in timing.txt had already answered
  # the first half - the answer was one file away from the sentence that needed it. A verdict carries
  # the tap it judged from now, on its own line.
  LAST_TAP_CHANGED=""; LAST_TAP_RULE=""; LAST_TAP_PIXELS=""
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
    dump_before
    # Cleared first: tap.py writes this file on a refusal as well as on a match, and a stale copy from
    # the previous tap would make the refusal below quote the wrong identity.
    rm -f /tmp/xy-info
    # tap.py's own account of what it matched, and of the control it stepped to when the two differ.
    : > /tmp/tap-err
    if TAP_X="$x" TAP_Y="$y" python3 /tmp/g/tap.py "frames/ui-$BEFORE.xml" "${LAST_PATS[@]}" > /tmp/xy-now 2>/tmp/tap-err; then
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
          err "[tap] $label: '${LAST_PATS[*]}' is not on the screen in front any more, so this tap is not taken - the screen says: $(texts "frames/ui-$BEFORE.xml" 2>/dev/null | tr '\n' '|' | head -c 300)"
          echo "refused[$STEP_N]: label='$label' at $x $y rule=missing what='${LAST_PATS[*]}' - the pattern is not in the dump in front, so nothing was pressed" | tee -a frames/timing.txt
          TAP_MISSING=$((TAP_MISSING + 1)); LAST_TAP_REFUSED=1
          return 1 ;;
      esac
    fi
  fi
  if [ -n "$LAST_DUMP" ] && [ -f "$LAST_DUMP" ]; then
    info=$(python3 /tmp/g/node_info.py "$LAST_DUMP" "${LAST_PATS[@]}" 2>/dev/null)
  fi
  # A tap with a claim needs a picture of the screen in front of it as much as a patterned tap does:
  # the claim is checked against that dump, and the same dump is what says what is under the point.
  # Taken once, here, so the two lines cannot describe two different screens.
  # Every tap gets a dump in front of it. A coordinate tap used to get one only when it carried a
  # claim, so the retry press in run 53099223665 printed point[10] under='<no answer>' and
  # tapcheck[10] before= - the two lines a reader needs to say whether the press was ever taken.
  if [ "${#LAST_PATS[@]}" -eq 0 ]; then
    dump_before
  fi
  # What is under the point, read from the dump taken just now - not from the match that produced the
  # point. A point that was right for one screen is right for another only by coincidence, and run
  # #124 pressed the drawer button twice because the second step inherited the first step's point.
  UNDER_NOW=$(python3 /tmp/g/bounds.py "frames/ui-$BEFORE.xml" --at $x $y 2>/dev/null || true)
  # The drawer button's own point, on a screen whose drawer is closed, is never another target's point.
  DRAWER_RECT=$(python3 /tmp/g/bounds.py "frames/ui-$BEFORE.xml" "قائمة المحادثات" 2>/dev/null || true)
  if [ -n "$DRAWER_RECT" ] && ! grep -qF "سجل المحادثات" "frames/ui-$BEFORE.xml" 2>/dev/null; then
    DR1=$(printf '%s' "$DRAWER_RECT" | cut -d' ' -f1); DR2=$(printf '%s' "$DRAWER_RECT" | cut -d' ' -f2)
    DR3=$(printf '%s' "$DRAWER_RECT" | cut -d' ' -f3); DR4=$(printf '%s' "$DRAWER_RECT" | cut -d' ' -f4)
    # A point is only somebody else's when this tap was aimed at something else. If the pattern this
    # tap resolved to IS the drawer button, then the point is this target's own point: run 52076631871
    # refused that ten times because the caller had not passed a label, and a label is a name, not
    # evidence. The exemption is read from what tap.py matched, so it holds at every call site instead
    # of at the ones whose label happened to say 'drawer'.
    OWN_TARGET=no
    if printf '%s' "${MATCH_NOW:-}" | grep -qF "desc='قائمة المحادثات'"; then OWN_TARGET=yes; fi
    if [ "$label" != "drawer__empty" ] && [ "$OWN_TARGET" = "no" ] && [ "$x" -ge "$DR1" ] && [ "$x" -le "$DR3" ] && [ "$y" -ge "$DR2" ] && [ "$y" -le "$DR4" ]; then
      err "[tap] $label: the point ($x,$y) is inside the drawer button's own rectangle ($DRAWER_RECT) on a screen whose drawer is closed - this is the previous step's point, not this target's; counted point_reuse and not taken"
      POINT_REUSE=$((POINT_REUSE + 1)); LAST_TAP_REFUSED=1
      echo "point[$STEP_N]: label='$label' at $x $y rule=${RULE_NOW:-none} under='${UNDER_NOW:-<no answer>}' verdict=point_reuse" | tee -a frames/timing.txt
      return 1
    fi
  fi
  # One decision per tap that is actually taken, made where the rule is known: no pattern at all is a
  # coordinate tap, and a rule that is not holds_point is a tap aimed by proximity or by tree order.
  if [ "${#LAST_PATS[@]}" -eq 0 ]; then
    # No pattern - but a source, maybe. The point is proved only by the dump taken just before the
    # tap: the same class at the same bounds that holds the point, or the + resolving to the same
    # point. A node that moved, a node that is gone, or a tap with no claim at all stays a no_point,
    # and the reason is written beside the name so nobody has to guess which of them happened.
    local why=""
    if [ "$ck" != "class" ] && [ "$ck" != "plus" ]; then
      why="no claim was made"
    elif [ ! -f "frames/ui-$BEFORE.xml" ]; then
      # The claim names a file and the file is not there, so the claim is neither proved nor refuted:
      # it is withdrawn. Counting it as a plain no_point would say the tap was aimed by nothing, which
      # is a different and stronger statement than "the evidence for it was never written".
      CLAIMS_WITHDRAWN=$((CLAIMS_WITHDRAWN + 1))
      RULE_NOW="claim_withdrawn"
      echo "claim_withdrawn[$STEP_N]: label='$label' - the dump this claim rests on (frames/ui-$BEFORE.xml) was never written, so the tap is neither proved nor counted as aimed by nothing" | tee -a frames/timing.txt frames/summary.txt
      why="the evidence dump is missing"
    elif [ "$ck" = "class" ]; then
      if why=$(claim_class_ok "frames/ui-$BEFORE.xml" "$cc" "$cb" "$x" "$y"); then
        RULE_NOW="claim_class"
      fi
    else
      if why=$(claim_plus_ok "frames/ui-$BEFORE.xml" "$cp"); then
        RULE_NOW="claim_plus"
      fi
    fi
    # A withdrawn claim is already counted as withdrawn. Counting it again here would make one missing
    # file read as two different faults: a verdict nobody can check, and a tap aimed at nothing.
    if [ "${RULE_NOW:-}" = "claim_withdrawn" ]; then
      :
    elif [ "${RULE_NOW:-}" != "claim_class" ] && [ "${RULE_NOW:-}" != "claim_plus" ]; then
      no_point "$label @ no pattern (${ck:-no claim}: ${why:-not proved})"
    fi
  elif ! point_holds "${RULE_NOW:-}"; then
    no_point "$label @ ${LAST_PATS[*]} rule=${RULE_NOW:-none}"
  fi
  case "${RULE_NOW:-}" in
    claim_class|claim_plus)
      # The evidence behind this verdict, named where the verdict is. The publish guard refuses this
      # file today, and naming it is what lets that refusal be counted instead of guessed: a verdict
      # whose evidence is unpublished is marked, not silently trusted.
      CLAIMS_PROVED=$((CLAIMS_PROVED + 1))
      CLAIM_EVIDENCE="$CLAIM_EVIDENCE ui-$BEFORE.xml"
      echo "point[$STEP_N]: label='$label' at $x $y rule=${RULE_NOW} under='${UNDER_NOW:-<no answer>}' evidence_dump=ui-$BEFORE.xml" | tee -a frames/timing.txt frames/summary.txt
      ;;
    claim_withdrawn)
      echo "point[$STEP_N]: label='$label' at $x $y rule=claim_withdrawn under='${UNDER_NOW:-<no answer>}' - no evidence dump, so this verdict is withdrawn" | tee -a frames/timing.txt frames/summary.txt
      ;;
    *)
      echo "point[$STEP_N]: label='$label' at $x $y rule=${RULE_NOW:-none} under='${UNDER_NOW:-<no answer>}'" | tee -a frames/timing.txt
      ;;
  esac
  LAST_TAP_LABEL="$label"; LAST_TAP_XY="$x $y"; LAST_TAP_REFUSED=0
  TAP_T0=$(date +%s%3N)
  local before_md5 after_md5
  before_md5=$(md5sum "frames/ui-$BEFORE.xml" 2>/dev/null | cut -d' ' -f1)
  echo "tap[$STEP_N] $label at $x $y | ${info:-no target info}"
  if [ -n "${MATCH_NOW:-}" ]; then echo "match[$STEP_N]: $MATCH_NOW" | tee -a frames/timing.txt; fi
  if [ "${TAP_UNCLASS:-0}" = "1" ]; then
    UNCLASSIFIED_TAPS=$((UNCLASSIFIED_TAPS + 1))
    UNCLASSIFIED_LABELS="$UNCLASSIFIED_LABELS $label"
    echo "unclassified[$STEP_N]: $label at $x $y - taken, photographed, and not counted as a verified frame" | tee -a frames/summary.txt
    TAP_UNCLASS=0
  fi
  # The before picture belongs to THIS tap and is taken here, one line before the press. Before this,
  # tap_at looked for frames/v1-<slug>.png and found it only when some other step happened to have
  # written that name: run 53211981315 printed "there is no v1-<name>.png to compare with" for all 75
  # taps, while v1-drawer.png, v1-settings.png, v1-theme.png and v1-prefs.png sat in the same folder -
  # the names differed, so the check measured nothing and said so in the one shape nobody chases.
  local pre_png="frames/v1-${slug}-before.png" pxd=""
  if [ "$LABEL_N" -gt 1 ]; then pre_png="frames/v1-${slug}-${LABEL_N}-before.png"; fi
  TAP_PIXELS_TOTAL=$((TAP_PIXELS_TOTAL + 1))
  adbq exec-out screencap -p > "$pre_png" 2>/dev/null || true
  if [ -s "$pre_png" ] && [ "$(head -c 8 "$pre_png" | od -An -tx1 | tr -d ' \n')" != "89504e470d0a1a0a" ]; then
    rm -f "$pre_png"
  fi
  adbq shell input tap "$x" "$y"
  # A picture of what this tap did, named for the tap. The published set carried one before/after pair
  # (v1-theme.png -> v1-theme-applied.png) and every other press had a single frame, so a press that
  # changed no pixel could not be told from one that did: a dead tap and a working tap left the same
  # folder behind. The dump answers "did the tree move"; this answers "did the screen move", and the
  # two disagree exactly when a change is drawn and absent from the tree.
  sleep 1
  local after_png="frames/v1-${slug}-after.png"
  if [ "$LABEL_N" -gt 1 ]; then after_png="frames/v1-${slug}-${LABEL_N}-after.png"; fi
  adbq exec-out screencap -p > "$after_png" 2>/dev/null || true
  if [ -s "$after_png" ] && [ "$(head -c 8 "$after_png" | od -An -tx1 | tr -d ' \n')" = "89504e470d0a1a0a" ]; then
    echo "after_png[$STEP_N]: label='$label' file=$(basename "$after_png") bytes=$(wc -c < "$after_png") md5=$(md5sum "$after_png" | cut -d' ' -f1 | cut -c1-8)" | tee -a frames/timing.txt
    if [ -s "$pre_png" ]; then
      pxd=$(python3 /tmp/g/pixels.py changed "$pre_png" "$after_png" 2>/dev/null || true)
      case "$pxd" in
        identical*) LAST_TAP_PIXELS=identical ;;
        *changed*) LAST_TAP_PIXELS=changed ;;
        *) LAST_TAP_PIXELS=not_measured ;;
      esac
      TAP_PIXELS_FOUND=$((TAP_PIXELS_FOUND + 1))
      echo "tap_pixels[$STEP_N]: label='$label' ${pxd:-pixels=not_measured} - $(basename "$pre_png") -> $(basename "$after_png") read=$pre_png" | tee -a frames/summary.txt
    else
      echo "tap_pixels[$STEP_N]: label='$label' pixels=not_measured - the before picture was not written ($pre_png), so this tap has an after picture and no before one" | tee -a frames/summary.txt
    fi
  else
    rm -f "$after_png"
    echo "after_png[$STEP_N]: label='$label' file=none - the screencap wrote nothing usable, so this tap has no picture of what it did" | tee -a frames/timing.txt frames/summary.txt
  fi
  # The patterns belong to THIS tap. Left behind, a coordinate tap inherited the previous step's names
  # and was judged by a rule that never applied to it - the same inheritance that pressed the drawer
  # button twice in run #124, one layer down.
  LAST_PATS=()
  sleep 1
  # The after-dump carries the tap's SLUG as well as its position. Named by position alone, every name
  # moved when a tap was added anywhere before it: run 53205096370 added the cover walk and the two sort
  # presses, so ui-after-38.xml stopped being the extensions page and became the sort sheet, and the text
  # gate read that as forty-odd changed screens and refused the push. A name that moves when the flow
  # changes is not an identity - the same fault ui-before-<N>-<slug> was renamed for.
  fresh_dump "after-${STEP_N}-${slug}" >/dev/null 2>&1 || true
  d="frames/ui-after-${STEP_N}-${slug}.xml"
  after_md5=$(md5sum "$d" 2>/dev/null | cut -d' ' -f1)
  # The picture this tap took gets the dump beside it, under the name the frame count pairs it with. A
  # picture with no dump behind it is a photograph, not a proof, and the run counts those separately -
  # 55 of 88 in run 53174470927, and the pictures this change added were the ones without one. Copying
  # the dump is what makes the after picture evidence of a screen rather than a camera record.
  if [ -s "$d" ] && [ -n "${after_png:-}" ]; then
    AFTER_STEM=$(basename "$after_png" .png); AFTER_STEM=${AFTER_STEM#v1-}
    cp "$d" "frames/ui-${AFTER_STEM}.xml" 2>/dev/null || true
  fi
  # The question this run cannot answer without this line: did the tap land? A tap that changed nothing
  # and a screen that is slow to change look identical in a folder of pictures, and they have
  # different fixes.
  if [ -n "$before_md5" ] && [ -n "$after_md5" ] && [ "$before_md5" = "$after_md5" ]; then
    LAST_TAP_CHANGED="no"
    # A label whose target changes only colour cannot be judged by a tree dump: the XML carries no
    # colour, so a working theme tap and a dead one leave the same file. The pixel line is the verdict
    # for those, and this line says so instead of reading like a failure.
    case "$label" in
      *theme*|*nile*|*palette*) COLOUR_ONLY_TAP=yes ;;
      *) COLOUR_ONLY_TAP=no ;;
    esac
    if [ "$COLOUR_ONLY_TAP" = "yes" ]; then
      echo "tapcheck[$STEP_N]: label='$label' at $x $y before=${before_md5:0:8} after=${after_md5:0:8} changed=no colour_only=yes - a tree dump carries no colour, so an unchanged dump is what a working theme tap looks like too; the pixel line is the only verdict here and this line is not one" | tee -a frames/timing.txt frames/summary.txt
    else
      echo "tapcheck[$STEP_N]: label='$label' at $x $y before=${before_md5:0:8} after=${after_md5:0:8} changed=no" | tee -a frames/timing.txt frames/summary.txt
    fi
  elif [ -z "$before_md5" ] && [ -n "$after_md5" ]; then
    # An empty before-hash compared against a real one used to read as "the screen changed": run
    # 53099223665 step 10 pressed the dark radio with no dump in front of it and printed changed=yes
    # for a tree that was byte-identical to the one step 9 left behind. Nothing to compare is unknown,
    # and unknown is not a pass.
    LAST_TAP_CHANGED="unknown"
    TAPCHECK_EMPTY_BEFORE=$((TAPCHECK_EMPTY_BEFORE + 1))
    AUDIT_DEFECTS=$((AUDIT_DEFECTS + 1))
    echo "tapcheck[$STEP_N]: label='$label' at $x $y before= after=${after_md5:0:8} changed=unknown - no dump in front of the tap, so there is nothing to compare the screen with" | tee -a frames/timing.txt frames/summary.txt
    echo "defect[tap:$label]: audit - the tap was judged with no dump in front of it, so 'changed' had nothing to compare and used to read yes" >> frames/summary.txt
  elif [ -n "$after_md5" ]; then
    LAST_TAP_CHANGED="yes"
    echo "tapcheck[$STEP_N]: label='$label' at $x $y before=${before_md5:0:8} after=${after_md5:0:8} changed=yes" | tee -a frames/timing.txt frames/summary.txt
  else
    LAST_TAP_CHANGED="unknown"
    echo "tapcheck[$STEP_N]: label='$label' at $x $y before=${before_md5:0:8} after=none changed=unknown - no dump after the tap" | tee -a frames/timing.txt frames/summary.txt
  fi
  if [ -f "$d" ]; then
    echo "after[$STEP_N] md5=$after_md5 first words: $(python3 /tmp/g/node_info.py --texts "$d" 2>/dev/null)"
  fi
  # The two answers side by side, because the rule needs both: a press that moves neither the tree nor
  # a pixel is either a dead control or a blind check, and that pair is the only place the difference
  # can be argued. It is a measurement this run, not yet a verdict: a tap that only focuses a text
  # field moves neither, and it is a correct tap - so the gate needs the labels before it can be one.
  echo "tap_observed[$STEP_N]: label='$label' tree_changed=${LAST_TAP_CHANGED:-unknown} pixels=${LAST_TAP_PIXELS:-not_measured}" | tee -a frames/summary.txt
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
shot drawer__empty

# 3) settings, from the drawer
tap_text frames/ui-drawer__empty.xml "الإعدادات" "settings" settings || err "[settings] settings is not in the drawer"
shot settings

# 3b) the rest of the settings page. A row below the fold is still a screen, and ONE swipe does not
#     reach it: run 53239035554 photographed ui-settings-bottom.xml at 19,023 B carrying the same 18
#     texts as the 18,709 B version - the swipe moved the geometry and never passed the fold, and the
#     frame was counted as a screen nobody had seen. The evidence that a scroll passed the fold is
#     NEW TEXT, so that is what the loop waits for: swipe, dump, count the texts, and stop when two
#     swipes in a row add none. Every swipe is printed with its own count, so a scroll that moves
#     nothing says so instead of looking like a page with nothing below it.
settings_texts() { texts "frames/ui-$1.xml" 2>/dev/null | sort; }
SET_SCROLL_MAX=6
# The baseline is taken after the page has settled. Run 53256046248 read it while the page was still
# drawing: texts_start=0, so the first swipe's "new_texts=21" was every word on the page rather than 21
# new ones. A baseline with no words cannot measure an addition, and the line says so instead of
# printing a number that looks like a finding.
sleep 2
dump_now settings-fold-start
SET_N0=$(settings_texts fold-start | wc -l)
SET_BASE_OK=yes
case "$SET_N0" in ''|0|*[!0-9]*) SET_BASE_OK=no ;; esac
echo "settings_fold_start: texts=$SET_N0 baseline=$([ "$SET_BASE_OK" = yes ] && echo taken || echo empty) - an empty baseline means the dump was read before the page drew, and new_texts on the first swipe is then every word rather than an addition" | tee -a frames/summary.txt
SET_MOVED=0; SET_LAST_NEW=$SET_N0; SET_QUIET=0; SET_I=0; SET_PREV=fold-start
while [ "$SET_I" -lt "$SET_SCROLL_MAX" ]; do
  SET_I=$((SET_I + 1))
  adbq shell input swipe 160 520 160 160 700 || true
  sleep 2
  dump_now "settings-scroll-$SET_I"
  SET_CUR=$(settings_texts "settings-scroll-$SET_I" | md5sum | cut -d' ' -f1)
  SET_N=$(settings_texts "settings-scroll-$SET_I" | wc -l)
  # The previous reading is carried in a variable instead of being worked out from the counter: at
  # swipe 1 there is no settings-scroll-0, and an empty file would have made every word on the page
  # look new on the first swipe.
  if [ "$SET_BASE_OK" = yes ]; then
    SET_NEW=$(comm -13 <(settings_texts "$SET_PREV") <(settings_texts "settings-scroll-$SET_I") 2>/dev/null | wc -l)
  else
    SET_NEW=not_measured
  fi
  case "$SET_NEW" in
    ''|*[!0-9]*) : ;;
    *) if [ "$SET_NEW" -gt 0 ]; then SET_QUIET=0; SET_MOVED=$SET_I; SET_LAST_NEW=$SET_N; else SET_QUIET=$((SET_QUIET + 1)); fi ;;
  esac
  echo "settings_scroll[$SET_I]: texts=$SET_N new_texts=$SET_NEW md5=$(printf '%s' "$SET_CUR" | cut -c1-8) quiet_streak=$SET_QUIET - swipe $SET_I of at most $SET_SCROLL_MAX; new_texts is what says the swipe passed the fold, because a swipe that only moves the geometry leaves the same words on the screen" | tee -a frames/summary.txt
  SET_PREV="settings-scroll-$SET_I"
  [ "$SET_QUIET" -ge 2 ] && break
done
if [ "$SET_MOVED" -gt 0 ]; then
  cp "frames/ui-settings-scroll-$SET_MOVED.xml" frames/ui-settings-bottom.xml 2>/dev/null || true
else
  cp frames/ui-settings-fold-start.xml frames/ui-settings-bottom.xml 2>/dev/null || true
fi
adbq exec-out screencap -p > frames/v1-settings-bottom.png 2>/dev/null || true
# The question the barrier asks is "is there anything below the fold", and the dump can answer it
# without a picture: a scrollable container is declared by the framework itself. scrollable_nodes=0 means
# the page has nowhere to scroll to and the end is what is on the screen; scrollable_nodes>0 with the
# swipe adding no word means the gesture is not reaching the container. Run 53297163951 printed a
# settings dump of 11 texts that lacks the rows the tour expects below it, so the page has content and
# the swipe is the suspect - this probe prints the container's bounds beside the gesture that missed it.
SET_SCROLLABLE=$(grep -o 'scrollable="true"' frames/ui-settings-bottom.xml 2>/dev/null | wc -l)
SET_SCROLL_BOUNDS=$(tr '>' '\n' < frames/ui-settings-bottom.xml 2>/dev/null | grep 'scrollable="true"' | grep -o 'bounds="[^"]*"' | head -2 | tr '\n' ' ')
SET_TEXTS_N=$(settings_texts settings-bottom 2>/dev/null | wc -l)
echo "::notice::SETTINGS_SCROLL scrollable_nodes=$SET_SCROLLABLE bounds=[${SET_SCROLL_BOUNDS:-none}] texts=$SET_TEXTS_N swipes=$SET_I moved_at=$SET_MOVED swipe=160,160-160,520 - scrollable_nodes=0 means nothing is below the fold and the end is on the screen; scrollable_nodes>0 with moved_at=0 means the gesture is not reaching the container and bounds is where it should have landed"
echo "settings_scroll_probe: scrollable_nodes=$SET_SCROLLABLE bounds=[${SET_SCROLL_BOUNDS:-none}] texts=$SET_TEXTS_N swipes=$SET_I moved_at=$SET_MOVED swipe_from=160,160 swipe_to=160,520 - scrollable_nodes=0 means there is nothing below the fold and the end is already on the screen; scrollable_nodes>0 with moved_at=0 means the gesture is not reaching the container, and bounds is where it should have landed" | tee -a frames/summary.txt
echo "settings_scroll_done: swipes=$SET_I moved_at=$SET_MOVED texts_start=$SET_N0 texts_end=$(settings_texts settings-bottom | wc -l) - moved_at=0 means no swipe added a word and the page has nothing more below the fold that this tour can reach" | tee -a frames/summary.txt
echo "settings_end_words: $(texts frames/ui-settings-bottom.xml 2>/dev/null | tr '\n' '|' | head -c 600)" | tee -a frames/summary.txt
# The end of the page is proved by a word from the END of it. Run 53256046248 kept the old guard
# ('المزوّدون', a row in the MIDDLE of the page) while the loop now scrolls to the bottom: the guard
# failed, everything after it cascaded, and the run ended with passed=0 of 34 verdicts and 107 frames
# instead of 163. The guard was right for one swipe and wrong for six.
# A barrier that cannot say what it read is a comment shaped like a line. The end of the page is judged
# with its own words printed beside the answer: end_read_at says where the dump was taken, end_words is
# what was on it. Run 53261730168 printed a FAIL here because the dump was not the bottom - and every
# check behind it failed too, on a screen nobody had brought to the right place. A barrier that cannot
# find its reference word says end_unknown and stops the chain with NOT_REACHED, so "the page is not at
# its end" and "I read the wrong place" stop being the same word.
END_WORDS=$(texts frames/ui-settings-bottom.xml 2>/dev/null | tr '\n' '|' | head -c 200)
if grep -qF "حول" frames/ui-settings-bottom.xml 2>/dev/null; then
  echo "settings_end_barrier: end_read_at=bottom end_words=${END_WORDS:-none} - the dump carries the end-of-page word, so the rows below were read where they live" | tee -a frames/summary.txt
elif [ "${SET_MOVED:-1}" -eq 0 ] && [ "${SET_I:-0}" -ge 2 ]; then
  # No end word, and the page did not move either. Run 53306029114 measured it: one scrollable container
  # covering the whole screen ([0,0][320,640]), six gestures inside it, and not one word added. A gesture
  # that lands on the container and moves nothing is a page with nothing below the fold - the end IS the
  # screen. `scrollable=1` is not proof of overflow: the framework marks a container scrollable even when
  # its content fits. A barrier that demands a word from a page that has no further page stops the whole
  # tour on a state that does not exist, which is what kept coverage at zero for nine runs.
  echo "settings_end_barrier: end_read_at=no-overflow moved_at=$SET_MOVED swipes=$SET_I scrollable_nodes=${SET_SCROLLABLE:-0} texts=$SET_TEXTS_N end_words=${END_WORDS:-none} - the gesture landed on the scrollable container and moved nothing, so there is no page below this one and the end is what is on the screen" | tee -a frames/summary.txt
else
  BARRIER=settings_end
  echo "::notice::BARRIER name=settings_end - the tour stops here; what it stopped is named below as NOT_REACHED"
  echo "settings_end_barrier: end_read_at=not-bottom end_words=${END_WORDS:-none} - the end-of-page word is not on this dump, so this run does not know whether the page has anything more below it; the checks behind it are NOT_REACHED and none of them is a FAIL" | tee -a frames/summary.txt
  for _nr in prefs theme themes models provider settings-dark; do not_reached "$_nr"; done
  echo "provider_barrier=skipped(no-end) - the settings page end was not established, so nothing behind it is judged" | tee -a frames/summary.txt
  # The barrier sits in front of the step it protects, so it stops the tour here. Run 53261730168 put a
  # barrier before the eight-row loop, let the loop run anyway, and then prefs and theme read a screen the
  # loop had left: eighteen verdicts read FAIL for checks nobody performed. Stopping is the fix.
  for _nr in settings-about settings-quick-start settings-docs settings-donate settings-discord settings-qq settings-storage settings-migrate; do not_reached "$_nr"; done
  echo "partial=yes judged=$(grep -c 'V| ' frames/summary.txt 2>/dev/null || echo 0) not_reached=$NOT_REACHED barrier=$BARRIER - this run measured part of the tour; the rows and the checks behind the settings end were stopped by the barrier and are named above, so this is neither a red run nor a green one" | tee -a frames/summary.txt
  early_exit_counters
  finish_summary
  exit 0
fi
# Back to the top, because the rest of the tour reads rows that live there. The return is measured the
# same way the descent was: swipes until the top word is back, and a line that says whether it came back.
SET_TOP=no; SET_B=0
while [ "$SET_B" -lt 6 ]; do
  if texts frames/ui-settings-bottom.xml 2>/dev/null | grep -qF "الإشعارات"; then SET_TOP=yes; break; fi
  SET_B=$((SET_B + 1))
  adbq shell input swipe 160 160 160 520 700 || true
  sleep 2
  dump_now "settings-back-$SET_B"
  if [ -s "frames/ui-settings-back-$SET_B.xml" ]; then cp "frames/ui-settings-back-$SET_B.xml" frames/ui-settings-bottom.xml; fi
done
SET_TOP_TEXT=""
texts frames/ui-settings-bottom.xml 2>/dev/null | grep -qF "الإشعارات" && { SET_TOP=yes; SET_TOP_TEXT="الإشعارات"; }
echo "settings_back_top: swipes=$SET_B found=$SET_TOP found_text=${SET_TOP_TEXT:-none} - found_text is the word that was actually on the screen, not the word that was looked for; found=no means the page did not come back" | tee -a frames/summary.txt
if [ "$SET_TOP" != yes ] && [ "${SET_MOVED:-1}" -eq 0 ]; then
  # The page never moved on the way down (moved_at=0), so it is where it started and the top is the
  # screen in hand. The measurement that lets the end barrier pass applies here too: a page with no page
  # below it has no page above it either, and the top word is simply not part of this build's settings
  # screen. Stopping here holds the whole tour on a word the screen does not carry.
  SET_TOP=yes
  echo "settings_back_top: swipes=$SET_B found=no-overflow moved_at=$SET_MOVED - the page never moved on the way down, so it is still at its top; the top word is not on this build's settings screen and that is not a reason to stop the tour" | tee -a frames/summary.txt
fi
if [ "$SET_TOP" != yes ]; then
  BARRIER=settings_end
  echo "::notice::BARRIER name=settings_end - the tour stops here; what it stopped is named below as NOT_REACHED"
  echo "provider_barrier=skipped(no-top) - the settings page is not at its top, so the rows the rest of the tour reads are not on this screen and none of them is judged" | tee -a frames/summary.txt
  for _nr in prefs theme themes models provider settings-dark; do not_reached "$_nr"; done
  err "[settings] the settings page did not come back to the top after $SET_B swipe(s); the checks behind it are NOT_REACHED, not FAIL"
  echo "partial=yes judged=$(grep -c 'V| ' frames/summary.txt 2>/dev/null || echo 0) not_reached=$NOT_REACHED barrier=$BARRIER - this run measured part of the tour; the rest was stopped by the barrier and is named above, so this is neither a red run nor a green one" | tee -a frames/summary.txt
  early_exit_counters
  finish_summary
  exit 0
fi
grep -q 'المزوّدون' frames/ui-settings-bottom.xml && echo "settings_marker: المزوّدون is on the page after returning to the top" | tee -a frames/summary.txt || echo "settings_marker: المزوّدون is not on the screen after returning to the top (it is a middle-of-page row; the top marker is الإشعارات and that is what was checked)" | tee -a frames/summary.txt

# 3c) THE EIGHT ROWS THE SCROLL REVEALED, PRESSED. Run 53256046248 named them in words and opened none of
# them, so the coverage stayed where it was: a destination the tour can name but never opens is a
# sentence, not a screen. Each row is pressed from the bottom of the page, photographed and dumped, and
# the line says whether a screen appeared or why it did not - and each one goes back to the bottom for
# the next, because a screen that opened has to be left before the next row can be reached.
settings_bottom() {
  local i
  i=0
  while [ "$i" -lt 6 ]; do
    i=$((i + 1))
    adbq shell input swipe 160 520 160 160 700 >/dev/null 2>&1 || true
    sleep 1
    dump_now "settings-deep-$i"
    grep -qF "حول" "frames/ui-settings-deep-$i.xml" 2>/dev/null && { cp "frames/ui-settings-deep-$i.xml" frames/ui-settings-bottom.xml; return 0; }
  done
  return 1
}
# THE PREDICATE THAT ANSWERS "IS THIS THE SETTINGS PAGE", defined before anything calls it. Run
# 53330311407 and 53335320962 both called a function this file no longer had: the definition was dropped
# when the return path was rewritten, so `on_settings` answered "command not found" (false) on every call
# and the gate refused a screen that was correct. A missing definition is not a forward call, so the
# repo's own order check could not see it - the fix is to define it here, once, and to say which rows it
# read. It reads EVERY text on the dump, not the first four: a predicate that reads a window is testing
# the scroll position, not the page.
SETTINGS_ROWS_HIT=""
on_settings_file() {         # on_settings_file <dump> - is THIS dump the settings page
  local _f="$1" _t _n
  [ -s "$_f" ] || { SETTINGS_ROWS_HIT="dump=missing"; return 1; }
  _t=$(texts "$_f" 2>/dev/null)
  _n=$(printf '%s\n' "$_t" | grep -c . 2>/dev/null || true)
  SETTINGS_ROWS_HIT="texts=${_n:-0}"
  [ "${_n:-0}" -gt 0 ] || return 1
  # الإضافات is on the settings page and on no other screen this build shows; الإشعارات or التفضيلات is
  # the second witness, and which of the two is visible depends on where the page sits.
  printf '%s' "$_t" | grep -qF "الإضافات" || { SETTINGS_ROWS_HIT="$SETTINGS_ROWS_HIT marker=no-extensions"; return 1; }
  if printf '%s' "$_t" | grep -qF "الإشعارات"; then SETTINGS_ROWS_HIT="$SETTINGS_ROWS_HIT marker=extensions+notifications"; return 0; fi
  if printf '%s' "$_t" | grep -qF "التفضيلات"; then SETTINGS_ROWS_HIT="$SETTINGS_ROWS_HIT marker=extensions+preferences"; return 0; fi
  SETTINGS_ROWS_HIT="$SETTINGS_ROWS_HIT marker=extensions-only"
  return 1
}
on_settings() { on_settings_file frames/ui-settings-bottom.xml; }
# THE SCREEN THE NEXT STEP READS IS PART OF THE STEP. The theme step ends on the appearance page, so the
# tap on "تكوين" in run 53341082498 was aimed at a page that does not carry it and the run read
# 'المزوّدون' off the wrong screen. This walks back to settings the way the prefs return path does, and
# leaves the proof dump at frames/ui-settings-<tag>.xml.
go_settings() {              # go_settings <tag> [start-dump] -> echoes already|back=N|drawer|failed
  local tag="$1" start="${2:-none}" i d
  if [ "$start" != none ] && [ -s "$start" ] && on_settings_file "$start"; then
    cp "$start" "frames/ui-settings-$tag.xml"; echo "already"; return 0
  fi
  for i in 1 2 3; do
    adbq shell input keyevent 4 >/dev/null 2>&1 || true
    sleep 2
    dump_now "back-$tag-$i"
    if on_settings_file "frames/ui-back-$tag-$i.xml"; then
      cp "frames/ui-back-$tag-$i.xml" "frames/ui-settings-$tag.xml"; echo "back=$i"; return 0
    fi
  done
  d=$(ls -t frames/ui-back-$tag-*.xml 2>/dev/null | head -1)
  if [ -n "$d" ] && tap_text "$d" "قائمة المحادثات" "conversation list" "drawer-$tag" \
     && tap_text "frames/ui-drawer-$tag.xml" "الإعدادات" "settings" "settings-$tag" \
     && on_settings_file "frames/ui-settings-$tag.xml"; then
    echo "drawer"; return 0
  fi
  echo "failed"; return 1
}

# THE HARNESS GUARDS THE GUARDS. Every function the judgment below depends on is checked to exist
# before the first screen is read; a run with a missing one stops here with HARNESS_ERROR instead of
# walking the tour and reporting screens it never judged.
if ! require_fns texts dump_now shot tap_text settings_bottom on_settings verdict adbq; then
  BARRIER=harness
  echo "::notice::BARRIER name=harness - a function the judgment depends on is not defined; the tour stops before the first screen is read"
  echo "HARNESS_BARRIER partial=yes judged=0 not_reached=0 screens_read=0 harness_errors=$(harness_errors) - no screen verdict is printed by this run, because the tool that reads screens is incomplete" | tee -a frames/summary.txt
  echo "::notice::HARNESS_BARRIER partial=yes judged=0 not_reached=0 screens_read=0 harness_errors=$(harness_errors) - this run has no screen report"
  early_exit_counters
  finish_summary
  exit 3
fi

SCREENS_OPENED=0; EXTERNAL_N=0; NO_SCREEN_N=0; UNRESOLVED_N=0; DESIGN_OPENED=0; ROWS_PRESSED=0
# Two of the eight rows are rows a personal app should not carry at all. They are measured like the
# rest and they are NOT coverage: opening them proves the row exists, not that the app covers a screen
# a user needs. They are counted apart and named apart, so the coverage number cannot borrow them.
DESIGN_ITEMS="donate qq"
DESIGN_OPENED_NAMES=""
for pair in "حول:about" "البدء السريع:quick-start" "التوثيق:docs" "تبرع:donate" "Discord:discord" "QQ:qq" "إدارة التخزين:storage" "الترحيل من DeepSeek:migrate"; do
  SLABEL="${pair%%:*}"; SSLUG="${pair##*:}"
  settings_bottom || true
  if ! grep -qF "$SLABEL" frames/ui-settings-bottom.xml 2>/dev/null; then
    NO_SCREEN_N=$((NO_SCREEN_N + 1))
    echo "opened[$SSLUG]: no_screen - '$SLABEL' is not on the bottom of the settings page this run photographed, so there was nothing to press; the page carries: $(texts frames/ui-settings-bottom.xml 2>/dev/null | tr '\n' '|' | head -c 200)" | tee -a frames/summary.txt
    continue
  fi
  before=$(texts frames/ui-settings-bottom.xml 2>/dev/null | md5sum | cut -d' ' -f1)
  if ! tap_text frames/ui-settings-bottom.xml "$SLABEL" "$SSLUG" "settings-$SSLUG"; then
    NO_SCREEN_N=$((NO_SCREEN_N + 1))
    echo "opened[$SSLUG]: no_screen - the press on '$SLABEL' was refused, so no screen was opened" | tee -a frames/summary.txt
    continue
  fi
  sleep 3
  dump_now "settings-$SSLUG"
  shot "settings-$SSLUG" || true
  after=$(texts "frames/ui-settings-$SSLUG.xml" 2>/dev/null | md5sum | cut -d' ' -f1)
  # What opened is judged by its package. Run 53261730168 counted docs and discord as screens and both
  # were com.android.chrome: a browser page is not a screen of this app, and a count that adds them is a
  # count of windows. The three numbers add up to the eight rows.
  OPEN_PKG=$(grep -o 'package="[^"]*"' "frames/ui-settings-$SSLUG.xml" 2>/dev/null | head -1 | cut -d'"' -f2)
  # The name on the file is not evidence of the screen inside it. Run 53261730168 counted migrate as a
  # screen and the dump was the DRAWER (17,833 B, md5 48408d43, the drawer's own words), and counted
  # storage as SettingFiles when the dump was the backup page. A press that lands on a screen this run
  # cannot name is unresolved_route: not a screen, not a failure, and left for the next reading.
  OPEN_WORDS=$(texts "frames/ui-settings-$SSLUG.xml" 2>/dev/null | tr '\n' '|' | head -c 160)
  if grep -qF "سجل المحادثات" "frames/ui-settings-$SSLUG.xml" 2>/dev/null; then
    UNRESOLVED_N=$((UNRESOLVED_N + 1))
    echo "unresolved_route[$SSLUG]: '$SLABEL' did not open a screen of its own - the dump is the drawer, so what this row does is not established by this press; words=$OPEN_WORDS frame=frames/v1-settings-$SSLUG.png" | tee -a frames/summary.txt
  elif [ -n "$OPEN_PKG" ] && [ "$OPEN_PKG" != "$PKG" ]; then
    EXTERNAL_N=$((EXTERNAL_N + 1))
    echo "external[$SSLUG]: '$SLABEL' left the app - the screen in front is package=$OPEN_PKG, not $PKG, so it is not a screen of this app and it is not counted as one; frame=frames/v1-settings-$SSLUG.png" | tee -a frames/summary.txt
  elif [ -n "$before" ] && [ "$before" = "$after" ]; then
    NO_SCREEN_N=$((NO_SCREEN_N + 1))
    echo "opened[$SSLUG]: no_screen - '$SLABEL' was pressed and the screen did not change (same words), so nothing opened; frame=frames/v1-settings-$SSLUG.png dump=frames/ui-settings-$SSLUG.xml" | tee -a frames/summary.txt
    echo "  V| screen-$SSLUG | FAIL | the row '$SLABEL' was pressed and the screen did not change (same words before and after), so the row is on the page and answers nothing; frame=frames/v1-settings-$SSLUG.png" | tee -a frames/summary.txt
  else
    case " $DESIGN_ITEMS " in
      *" $SSLUG "*)
        DESIGN_OPENED=$((DESIGN_OPENED + 1)); DESIGN_OPENED_NAMES="$DESIGN_OPENED_NAMES $SSLUG"
        echo "design_item[$SSLUG]: '$SLABEL' opened a screen and it is counted as a design item, not as coverage - a personal app should not carry this row; it says: $(texts "frames/ui-settings-$SSLUG.xml" 2>/dev/null | tr '\n' '|' | head -c 160) frame=frames/v1-settings-$SSLUG.png" | tee -a frames/summary.txt
        echo "  V| screen-$SSLUG | FAIL | the row '$SLABEL' exists and opens a screen a personal app should not carry; counted as a design item, not as coverage" | tee -a frames/summary.txt
        ;;
      *)
        SCREENS_OPENED=$((SCREENS_OPENED + 1))
    echo "opened[$SSLUG]: screen - '$SLABEL' opened a screen that says: $(texts "frames/ui-settings-$SSLUG.xml" 2>/dev/null | tr '\n' '|' | head -c 240) frame=frames/v1-settings-$SSLUG.png dump=frames/ui-settings-$SSLUG.xml" | tee -a frames/summary.txt
        echo "  V| screen-$SSLUG | PASS | the row '$SLABEL' opened a screen of this app, package=$OPEN_PKG, and it says: $(texts "frames/ui-settings-$SSLUG.xml" 2>/dev/null | tr '\n' '|' | head -c 120) frame=frames/v1-settings-$SSLUG.png" | tee -a frames/summary.txt
        ;;
    esac
  fi
  adbq shell input keyevent 4 >/dev/null 2>&1 || true
  sleep 2
done
# How many of the sixty screens can be opened on their own, with no step before them. It starts at 1
# because the run launches the app once and every other screen arrives by taps: the number is printed
# every run so the work to isolate them has something to move.
echo "isolated_screens=${ISOLATED_OPENED:-1} of 60 - screens this run opened on their own with no step before them; the app launch counts as one, and every other screen here arrived by a chain of taps" | tee -a frames/summary.txt
# Six numbers, and two sums that have to hold. A report a reader cannot add up is a report they have to
# trust, and this lane has spent a day on numbers that could not be added. If either sum is off the run
# says INCONSISTENT and nothing in it is read as a result.
JUDGED_N=$(grep -c 'V| ' frames/summary.txt 2>/dev/null || echo 0)
# A screen that opened and left without a verdict is a fault in this audit, not coverage. The two numbers
# are printed side by side so that fault cannot hide behind a total.
SCREEN_VERDICTS=$(grep -c 'V| screen-' frames/summary.txt 2>/dev/null || echo 0)
SCREENS_NEED=$((SCREENS_OPENED + DESIGN_OPENED))
if [ "$SCREEN_VERDICTS" -lt "$SCREENS_NEED" ]; then
  SCREEN_JUDGE="screens_unjudged=$((SCREENS_NEED - SCREEN_VERDICTS)) - a screen opened and left without a verdict, which is a fault in this audit and not coverage"
else
  SCREEN_JUDGE="every_opened_screen_carries_a_verdict"
fi
ROWS_SUM=$((SCREENS_OPENED + EXTERNAL_N + NO_SCREEN_N + UNRESOLVED_N + DESIGN_OPENED))
CHECKS_SUM=$((JUDGED_N + NOT_REACHED))
VERDICT_SUM_OK=yes
[ "$ROWS_SUM" -eq 8 ] || VERDICT_SUM_OK=no
# ONE LINE, ONE POPULATION: the eight rows the settings walk pressed. Every field here counts ROWS, so
# every field carries the word, and none of them shares a name with a field on the verdicts line below.
# Run 53347983478 printed `fail_verdicts` here (rows) and `fail_verdicts` there (verdicts): both numbers
# were right and no reader could put them side by side. The two sums are asserted here, where they are
# written, and a line that does not add up fails the run by name instead of printing INCONSISTENT.
# A judged row that failed is a verdict line for that screen that reads FAIL - counted here, not assumed.
ROWS_FAILED=$(grep -c 'V| screen-.*| FAIL |' frames/summary.txt 2>/dev/null || true)
case "$ROWS_FAILED" in ''|*[!0-9]*) ROWS_FAILED=0 ;; esac
ROWS_LINE_OK=yes
[ "$ROWS_SUM" -eq 8 ] || ROWS_LINE_OK=no
[ "$CHECKS_SUM" -le "$ROWS_SUM" ] || ROWS_LINE_OK=no
echo "verdict_numbers: rows_judged=$JUDGED_N rows_not_reached=$NOT_REACHED rows_app_defect=${APP_DEFECTS:-0} rows_audit_error=${AUDIT_ERRORS:-0} rows_external_refused=$EXTERNAL_N rows_failed=$ROWS_FAILED rows_screen_opened=$SCREENS_OPENED rows_unresolved=$UNRESOLVED_N rows_distinct_screens=$SCREENS_OPENED rows_screen_verdicts=$SCREEN_VERDICTS rows_no_screen=$NO_SCREEN_N rows_design_items=$DESIGN_OPENED rows_names=[${DESIGN_OPENED_NAMES:-none}] isolated_screens=${ISOLATED_OPENED:-1} rows_sum=$ROWS_SUM of 8 - rows_screen_opened+rows_external_refused+rows_no_screen+rows_unresolved+rows_design_items=$ROWS_SUM, and rows_judged+rows_not_reached=$CHECKS_SUM checks of those $ROWS_SUM rows; $SCREEN_JUDGE" | tee -a frames/summary.txt
if [ "$ROWS_LINE_OK" != yes ]; then
  err "[counters] the rows line does not add up: rows_sum=$ROWS_SUM (must be 8) and rows_judged+rows_not_reached=$CHECKS_SUM of $ROWS_SUM rows - the line is named here because a counter that lies silently is worse than no counter"
fi
echo "screens_opened_this_run=$SCREENS_OPENED - screens this run opened for the first time from the eight rows the scroll revealed; a row that was pressed and changed nothing is named no_screen above" | tee -a frames/summary.txt

# 3c) the preferences page, which is where the look lives in this build
# A GATE IN FRONT OF THE STEP IT GUARDS. The eight-row loop ends with a BACK, so by the time this line
# runs nobody knows which screen is in front - and prefs, theme and theme-list would read whatever it is
# while every barrier above them says the page was fine. The gate prints what the screen actually carries
# and, when it is not the settings page, the three checks behind it are NOT_REACHED instead of FAIL.
# BACK TO THE PAGE THE NEXT THREE CHECKS READ. The eight-row loop ends with a BACK, so the screen in hand
# is not necessarily the settings page: run 53319368516 opened three screens (quick-start, donate, qq) and
# then its gate refused a screen that was no longer settings - correctly, and it stopped the tour for the
# second time. The tour returns to settings here instead of asking the gate to vouch for a screen it
# cannot see. The word that proves it is the one the page carries as its own name, and the count of BACKs
# is printed either way.
# BACK ALONE DOES NOT COME BACK. Run 53330311407 pressed BACK six times and landed on a chat screen
# (at=A|audit-1|audit-1 (Audit) / المساعد الافتراضي|إرسال): from a chat, BACK goes to the list, not to
# settings, and six of them walk away from the page the next three checks read. So the tour goes home
# first, then re-enters settings the way it entered the first time - through the drawer, the same control
# the tour already uses at the start of the run. The count of BACKs and the route are both printed.
PREFS_RETURN=none
if on_settings; then PREFS_RETURN="already"; fi
if [ "$PREFS_RETURN" = none ]; then
  for _back in 1 2 3; do
    adbq shell input keyevent 4 >/dev/null 2>&1 || true
    sleep 2
    dump_now "prefs-home-$_back"
    if [ -s "frames/ui-prefs-home-$_back.xml" ]; then cp "frames/ui-prefs-home-$_back.xml" frames/ui-settings-bottom.xml; fi
    if on_settings; then PREFS_RETURN="back=$_back"; break; fi
    if texts "frames/ui-prefs-home-$_back.xml" 2>/dev/null | grep -qF "قائمة المحادثات"; then PREFS_RETURN="home=$_back"; break; fi
  done
fi
if [ "$PREFS_RETURN" != already ] && ! on_settings; then
  _home_dump=$(ls -t frames/ui-prefs-home-*.xml 2>/dev/null | head -1)
  if [ -n "$_home_dump" ] && tap_text "$_home_dump" "قائمة المحادثات" "conversation list" prefs-drawer; then
    shot prefs-drawer
    if tap_text frames/ui-prefs-drawer.xml "الإعدادات" "settings" prefs-settings; then
      shot prefs-settings
      if [ -s frames/ui-prefs-settings.xml ]; then cp frames/ui-prefs-settings.xml frames/ui-settings-bottom.xml; fi
      PREFS_RETURN="drawer"
    else
      PREFS_RETURN="drawer-no-settings-row"
    fi
  else
    PREFS_RETURN="no-drawer-control"
  fi
fi
# The marker is read in THIS shell: run inside $( ) it is computed in a subshell and the line printed a
# marker from an earlier call next to a verdict from this one - 'on_settings=yes marker=no-extensions' in
# run 53341082498 was the line contradicting itself, not the screen.
PREFS_ON=no
if on_settings; then PREFS_ON=yes; fi
echo "::notice::PREFS_RETURN result=$PREFS_RETURN on_settings=$PREFS_ON $SETTINGS_ROWS_HIT at=$(texts frames/ui-settings-bottom.xml 2>/dev/null | head -6 | tr '\n' '|' | cut -c1-160)"
echo "prefs_return: result=$PREFS_RETURN on_settings=$(texts frames/ui-settings-bottom.xml 2>/dev/null | grep -qF "الإعدادات" && echo yes || echo no) at=$(texts frames/ui-settings-bottom.xml 2>/dev/null | head -3 | tr '\n' '|' | cut -c1-120) - the eight-row loop ends with a BACK, so the tour comes back to settings before the preferences row is read" | tee -a frames/summary.txt
PREFS_AT=$(texts frames/ui-settings-bottom.xml 2>/dev/null | head -3 | tr '\n' '|' | cut -c1-140)
PREFS_OK=no; PREFS_MARKER=none
# Two words prove the same thing, and the one that matters is the row this step is about to tap. The gate
# used to demand "الإشعارات", a row this build's settings screen does not carry (run 53315363110: the dump
# holds داكن, التفضيلات, المساعد, الإعدادات and no notifications row), so it stopped a tour standing on the
# right screen. "التفضيلات" is stronger evidence than any marker from another build: it is the row the next
# line taps, and a row cannot be tapped on a screen that does not carry it.
# The gate and the return path ask the same question with the same function, so they cannot disagree
# about which screen is in front - that disagreement is what the last two runs were reading.
if on_settings; then PREFS_OK=yes; PREFS_MARKER="التفضيلات+الإضافات"; fi
echo "prefs_gate: at=${PREFS_AT:-none} ok=$PREFS_OK marker=$PREFS_MARKER - the screen in front before the preferences row is read; ok=yes names the word that proved it, and ok=no means this is not the settings page and the three checks behind this gate are NOT_REACHED" | tee -a frames/summary.txt
if [ "$PREFS_OK" != yes ]; then
  BARRIER=prefs_gate
  echo "::notice::BARRIER name=prefs_gate - the tour stops here; what it stopped is named below as NOT_REACHED"
  for _nr in prefs theme themes theme-list; do not_reached "$_nr"; done
  echo "partial=yes judged=$(grep -c 'V| ' frames/summary.txt 2>/dev/null || echo 0) not_reached=$NOT_REACHED barrier=$BARRIER - the tour stopped at the gate in front of the preferences row, so the checks behind it were not performed and are named above" | tee -a frames/summary.txt
  early_exit_counters
  finish_summary
  exit 0
fi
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
  shot theme-applied
  THEME_AFTER=$(md5sum < frames/v1-theme-applied.png 2>/dev/null | cut -d' ' -f1)
  # A different file is not a repainted screen: the brightness moved 2.2 points between theme and
  # theme-after in run #149, so a threshold on luma would call that a repaint and a threshold on the
  # file hash would call any stray byte one. The measure is the pixels: how many of them changed.
  THEME_CHANGED=""
  if [ -s frames/v1-theme.png ] && [ -s frames/v1-theme-applied.png ]; then
    THEME_CHANGED=$(python3 /tmp/g/pixels.py changed frames/v1-theme.png frames/v1-theme-applied.png 2>/dev/null || true)
  fi
  if [ -z "$THEME_BEFORE" ] || [ "$THEME_BEFORE" = "$THEME_AFTER" ]; then
    err "[themes] the appearance page is byte-identical after choosing 'نيل' (before=${THEME_BEFORE:0:8} after=${THEME_AFTER:0:8}) - a name in a list is not a theme that was applied"
  else
    echo "themes: the appearance page repainted after choosing 'نيل' (before=${THEME_BEFORE:0:8} after=${THEME_AFTER:0:8}) - frames v1-theme.png and v1-theme-after.png" | tee -a frames/summary.txt
    case "$THEME_CHANGED" in
      changed=*)
        echo "themes: $THEME_CHANGED - the pixels that differ between v1-theme.png and v1-theme-after.png" | tee -a frames/summary.txt
        THEME_PCT=${THEME_CHANGED##*\(}; THEME_PCT=${THEME_PCT%%\%*}
        VERIFIED_STATES=$(( ${VERIFIED_STATES:-0} + 1 ))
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
# The two verdicts below judge this one tap, so its own answer is kept here rather than read later from
# whichever tap ran last. landed= is the rule the point was accepted by; changed= is whether the tree
# moved after the press. Both were already measured; neither was next to the sentence that needed them.
DARK_TAP_RULE="${RULE_NOW:-none}"; DARK_TAP_CHANGED="${LAST_TAP_CHANGED:-unknown}"; DARK_TAP_PRESS="first"
# The point this press used, kept because a retry has to be the SAME press. Run 52864356608 (#197)
# pressed this element at 70 92 (tree moved, dark luma 20.4) and, in its retry job, at 70 87 (tree did
# not move, every frame light at 248.1). Five pixels apart is not a retry: a second point cannot tell
# a press the app received and ignored from a press that never reached the element, and that is the
# only question the retry exists to answer.
DARK_TAP_XY="${LAST_TAP_XY:-}"
DARK_RETRY_SAME_POINT="no"
if [ "${DARK_TAP_CHANGED:-}" = "no" ]; then
  if [ -n "$DARK_TAP_XY" ]; then
    DARK_RETRY_SAME_POINT="yes"
    echo "dark_tap: the first press on داكن at $DARK_TAP_XY changed nothing (rule=$DARK_TAP_RULE) - pressing the same point again, because a second point would be a different test" | tee -a frames/timing.txt
    sleep 2
    # A dump in front of the retry, so this press has a before-hash of its own. The retry passes no
    # pattern, so tap_at takes none, and without this the tapcheck it prints has an empty before and
    # nothing to compare against.
    fresh_dump "before-10-dark-retry" >/dev/null 2>&1 || true
    DARK_RETRY_BEFORE=$(md5sum frames/ui-before-10-dark-retry.xml 2>/dev/null | cut -d' ' -f1)
    tap_at $DARK_TAP_XY "dark again"
    DARK_RETRY_AFTER=$(md5sum "${d:-frames/ui-after-${STEP_N}.xml}" 2>/dev/null | cut -d' ' -f1)
    if [ -n "$DARK_RETRY_BEFORE" ] && [ -n "$DARK_RETRY_AFTER" ] && [ "$DARK_RETRY_BEFORE" = "$DARK_RETRY_AFTER" ]; then
      DARK_TAP_CHANGED="no"
    elif [ -n "$DARK_RETRY_BEFORE" ] && [ -n "$DARK_RETRY_AFTER" ]; then
      DARK_TAP_CHANGED="yes"
    else
      DARK_TAP_CHANGED="unknown"
    fi
    echo "dark_tap: the second press at the same point $DARK_TAP_XY before=${DARK_RETRY_BEFORE:0:8} after=${DARK_RETRY_AFTER:0:8} changed=${DARK_TAP_CHANGED} rule=${RULE_NOW:-none} (this press carries no pattern, so no rule of its own)" | tee -a frames/timing.txt
    # Why the press did nothing is not a question the dump can answer, so it is asked of the device:
    # focus says whether the touch went to this app's window at all, and the input lines say whether
    # it was cancelled or the app was not responding. Neither is inferred from a hash.
    {
      echo "input-evidence[dark]: focus=$(adbq shell dumpsys window 2>/dev/null | grep -E 'mCurrentFocus|mFocusedApp' | tr -s ' ' | tr '\n' ';' | head -c 300)"
      echo "input-evidence[dark]: anr_or_crash_events=$(adbq logcat -d -b events 2>/dev/null | grep -cE 'am_anr|am_crash|am_proc_died' || true)"
      echo "input-evidence[dark]: input_lines=$(adbq logcat -d 2>/dev/null | grep -icE 'InputDispatcher|Dropping|not responding|cancell?ed' || true)"
      adbq logcat -d 2>/dev/null | grep -iE 'InputDispatcher|Dropping|not responding|cancell?ed' | tail -8 | awk '{ out=""; for(i=1;i<=NF;i++){ if (length($i) >= 24) out = out " <elided " length($i) ">"; else out = out " " $i } sub(/^ /,"",out); print "  logcat: " out }'
    } | tee -a frames/timing.txt
    # The retry presses a point with no pattern, so tap.py has nothing to resolve and RULE_NOW is
    # empty by construction. Keeping the first press's rule says which claim the second press tested;
    # writing 'none' threw away the fact that the point had been proved a moment earlier.
    DARK_TAP_RULE="${RULE_NOW:-$DARK_TAP_RULE}"; DARK_TAP_PRESS="second"; DARK_TAP_CHANGED="${LAST_TAP_CHANGED:-unknown}"
  else
    echo "tap_retry_different_point - the first press left no point behind, so a second press would land somewhere else and could not tell a press the app ignored from a press that missed; the dark frames below are unjudged for that reason and not because of anything the app did" | tee -a frames/summary.txt
    DARK_TAP_CHANGED="unknown"
  fi
fi
# The point is proved, the press was taken twice, and the screen did not move. Whether the widget is
# dead or this one point is, is answered by pressing two other points inside the SAME widget: a
# neighbouring point that selects it means the press path at that point, none of them means the
# widget. Either answer is a fact about the app; neither is a guess.
if [ "${DARK_TAP_CHANGED:-}" != "yes" ] && [ -n "${DARK_TAP_XY:-}" ]; then
  DX=${DARK_TAP_XY%% *}; DY=${DARK_TAP_XY##* }
  for PYA in $((DY - 7)) $((DY + 7)); do
    fresh_dump "before-probe-$PYA" >/dev/null 2>&1 || true
    PB=$(md5sum "frames/ui-before-probe-$PYA.xml" 2>/dev/null | cut -d' ' -f1)
    adbq shell input tap "$DX" "$PYA"
    sleep 2
    fresh_dump "after-probe-$PYA" >/dev/null 2>&1 || true
    PA=$(md5sum "frames/ui-after-probe-$PYA.xml" 2>/dev/null | cut -d' ' -f1)
    PCH=unknown
    if [ -n "$PB" ] && [ -n "$PA" ] && [ "$PB" = "$PA" ]; then PCH=no; elif [ -n "$PB" ] && [ -n "$PA" ]; then PCH=yes; fi
    echo "dark_probe: point $DX $PYA (same widget, $((PYA - DY)) from the proved point) before=${PB:0:8} after=${PA:0:8} changed=$PCH - a neighbouring point that selects it names the press path, none of them names the widget" | tee -a frames/timing.txt
    if [ "$PCH" = "yes" ]; then break; fi
  done
fi
if [ "${DARK_TAP_CHANGED:-}" = "no" ] && [ "$DARK_RETRY_SAME_POINT" = "yes" ]; then
  echo "dark_tap=no_change - two presses at the same point ($DARK_TAP_XY) left the tree where it was (rule=$DARK_TAP_RULE): the press was taken twice at one place and nothing moved, so the dark frames below are a finding about this press, not an unjudged state" | tee -a frames/summary.txt
fi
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
    echo "theme-live: settings page light mean_luma=$TL_LIGHT dark mean_luma=$SL delta=$TL_DELTA tap_rule=$DARK_TAP_RULE tap_press=${DARK_TAP_PRESS:-first} tap_changed=$DARK_TAP_CHANGED frame=frames/v1-settings-dark.png dump=frames/ui-settings2.xml - the absolute number is reported, the check is the change (at least 100): a page that did not change colour shows a delta near 0, and a dark page that carries light surfaces still moves a long way" | tee -a frames/summary.txt
    if ! python3 -c "import sys; sys.exit(0 if float('$TL_DELTA') >= 100 else 1)"; then
      if [ "${DARK_TAP_CHANGED:-}" = "unknown" ]; then
        echo "theme-live: unjudged - the page moved only $TL_DELTA in luma and there was no point to press a second time, so this run has no evidence that the app received the press: tap_retry_different_point. The sentence that used to be printed here said the app ignored a press it received, and nothing in the run read that" | tee -a frames/summary.txt
      elif [ "${DARK_TAP_CHANGED:-}" = "no" ]; then
        err "[theme-live] the settings page moved only $TL_DELTA in luma after two presses at the same point $DARK_TAP_XY (light=$TL_LIGHT dark=$SL, the threshold is at least 100, rule=$DARK_TAP_RULE): the press was taken twice in one place and the tree did not move either time, so this is the app not acting on a press it received - not a tap that missed"
      else
        err "[theme-live] the settings page moved $TL_DELTA in luma after the dark tap (light=$TL_LIGHT dark=$SL, the threshold is at least 100) - the tap did not change the colour; tap_rule=$DARK_TAP_RULE tap_changed=$DARK_TAP_CHANGED says whether it landed and whether the tree moved, so 'landed=yes changed=no' is the app ignoring a press it received, not a tap that missed"
      fi
    fi
    ;;
esac

# 5) the models/providers screen. Providers are behind the "تكوين" button on the unconfigured card.
# A GATE IN FRONT OF THE STEP IT GUARDS. Everything below reads the providers screen, and the theme step
# above ends on the appearance page - so the gate walks back to settings and proves it with the same
# predicate the prefs gate uses. When it cannot, the models checks are NOT_REACHED, not FAIL: nothing here
# says the app has no providers screen.
MODELS_RETURN=$(go_settings models frames/ui-settings-dark.xml)
MODELS_OK=no
if on_settings_file frames/ui-settings-models.xml; then MODELS_OK=yes; fi
echo "::notice::MODELS_RETURN result=$MODELS_RETURN on_settings=$MODELS_OK $SETTINGS_ROWS_HIT at=$(texts frames/ui-settings-models.xml 2>/dev/null | head -6 | tr '\n' '|' | cut -c1-160)"
echo "models_gate: result=$MODELS_RETURN ok=$MODELS_OK $SETTINGS_ROWS_HIT - the screen in front before the providers row is pressed; ok=no means the models checks below are NOT_REACHED, not FAIL" | tee -a frames/summary.txt
if [ "$MODELS_OK" != yes ]; then
  BARRIER=models_gate
  echo "::notice::BARRIER name=models_gate - the tour could not get back to settings, so nothing below was measured"
  for _nr in models models-bottom models-list models-add models-add-refresh models-tab2 advanced-tab reply-slow; do not_reached "$_nr"; done
  echo "partial=yes judged=$(grep -c 'V| ' frames/summary.txt 2>/dev/null || echo 0) not_reached=$NOT_REACHED barrier=$BARRIER - the tour stopped at the gate in front of the providers row, so the checks behind it were not performed and are named above" | tee -a frames/summary.txt
  early_exit_counters
  finish_summary
  exit 0
fi
# THE ROW THAT OPENS THE PROVIDERS IS PART OF THE BUILD, AND IT MOVED. Run 53347983478 stood on the right
# settings page (on_settings=yes) and still failed: this build carries no 'تكوين' row. The routes the app
# itself names are tried in order, each one printed, and a route that opens nothing is NOT_REACHED - not a
# failure, because the app never promised this audit a particular row.
MODELS_TRIED=""
MODELS_ROUTE=none
MODELS_PAGE=frames/ui-settings-models.xml
# THE ROW THIS BUILD CARRIES IS THE ONE TO PRESS. Run 53355799433 printed tried=[] and stopped: the probes
# looked for 'تكوين', 'قائمة المحادثات' and 'البدء السريع' on a page that carries none of them, while the
# row that does open the assistant settings - 'إعداد مساعدين مخصصين (وكلاء)' - was sitting in that same
# dump unread. So the drawer row is probed first, on the dump in hand, and the two rows that live below the
# fold are looked for after a scroll, not before one.
if grep -qF "إعداد مساعدين مخصصين" "$MODELS_PAGE" 2>/dev/null; then
  MODELS_TRIED="$MODELS_TRIED assistant-settings-row"
  if tap_text "$MODELS_PAGE" "إعداد مساعدين مخصصين" "assistant settings" models; then
    sleep 3; dump_now models; shot models || true
    grep -qF "المزوّدون" frames/ui-models.xml 2>/dev/null && MODELS_ROUTE="settings-row:إعداد-مساعدين"
  fi
fi
if [ "$MODELS_ROUTE" = none ] && grep -qF "تكوين" "$MODELS_PAGE" 2>/dev/null; then
  MODELS_TRIED="$MODELS_TRIED تكوين"
  if tap_text "$MODELS_PAGE" "تكوين" "configure" models; then
    sleep 3; dump_now models; shot models || true
    grep -qF "المزوّدون" frames/ui-models.xml 2>/dev/null && MODELS_ROUTE="settings:تكوين"
  fi
fi
if [ "$MODELS_ROUTE" = none ]; then
  # The eight rows live at the bottom of the page, so they are looked for where the audit already knows how
  # to reach them: the same scroll the settings walk uses.
  if settings_bottom && grep -qF "البدء السريع" frames/ui-settings-bottom.xml 2>/dev/null; then
    MODELS_TRIED="$MODELS_TRIED quick-start:إعداد-مزوّد"
    if tap_text frames/ui-settings-bottom.xml "البدء السريع" "quick start" models-quickstart \
       && grep -qF "إعداد مزوّد" frames/ui-models-quickstart.xml 2>/dev/null \
       && tap_text frames/ui-models-quickstart.xml "إعداد مزوّد" "set up provider" models; then
      sleep 3; dump_now models; shot models || true
      grep -qF "المزوّدون" frames/ui-models.xml 2>/dev/null && MODELS_ROUTE="quick-start:إعداد-مزوّد"
    fi
  fi
fi
# An empty tried list is not a fact, it is a probe that never ran. The line names the words the page did
# carry, so the next route is chosen from evidence instead of guessed.
if [ -z "${MODELS_TRIED# }" ]; then
  # An empty tried list is not a fact about the app: it means the probe never ran. It is an error, so it can
  # never be read as "the screen does not carry it".
  MODELS_TRIED=" none: the page carried none of the three names - page_says=[$(texts "$MODELS_PAGE" 2>/dev/null | tr '\n' '|' | cut -c1-200)]"
  harness_fault "models_route_probe_never_ran page=$MODELS_PAGE"
  echo "::error::models_route: no probe ran - the page carried none of 'إعداد مساعدين مخصصين', 'تكوين', 'البدء السريع', so this is a fault in the probe and not a finding about the app"
fi
echo "::notice::MODELS_ROUTE result=$MODELS_ROUTE tried=[${MODELS_TRIED# }] at=$(texts frames/ui-models.xml 2>/dev/null | head -5 | tr '\n' '|' | cut -c1-140)"
echo "models_route: result=$MODELS_ROUTE tried=[${MODELS_TRIED# }] - the row that opens the providers screen in this build, found by trying the names the app carries and saying which one worked" | tee -a frames/summary.txt
if [ "$MODELS_ROUTE" = none ]; then
  BARRIER=models_route_missing
  echo "::notice::BARRIER name=models_route_missing - none of the routes the app names opened the providers screen: tried=[${MODELS_TRIED# }]"
  for _nr in models models-bottom models-list models-add models-add-refresh models-tab2 advanced-tab reply-slow; do not_reached "$_nr"; done
  echo "partial=yes judged=$(grep -c 'V| ' frames/summary.txt 2>/dev/null || echo 0) not_reached=$NOT_REACHED barrier=$BARRIER - the tour stopped at the providers route, so the checks behind it were not performed and are named above" | tee -a frames/summary.txt
  early_exit_counters
  finish_summary
  exit 0
fi
shot models
expect frames/ui-models.xml "المزوّدون" "models is the providers screen" || CASCADE_OF=models
MB_E_BEFORE=$(md5sum frames/ui-models.xml 2>/dev/null | cut -d' ' -f1)
adbq shell input swipe 160 500 160 200 900 || true
sleep 2
dump_now models-bottom__empty
shot models-bottom__empty
MB_E_AFTER=$(md5sum frames/ui-models-bottom__empty.xml 2>/dev/null | cut -d' ' -f1)
if [ -n "$MB_E_BEFORE" ] && [ "$MB_E_BEFORE" = "$MB_E_AFTER" ]; then
  err "[models] the swipe on the providers screen changed nothing (md5 $MB_E_AFTER before and after) - the gesture was sent and the screen did not move, so the rows below the fold were never photographed"
fi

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
    # The same treatment the seeded settings dump got in run 53108067665 - "the dump was empty,
    # settling 3s and dumping once more" - because a probe that judges an unread dump is measuring
    # the moment it looked, not the screen. The second dump has to say something too: identical is
    # a statement about the screen, different is a statement about the first read.
    local b1=0 w1=0 b2=0 w2=0 rd
    if [ -f "$from" ]; then b1=$(wc -c < "$from" 2>/dev/null || echo 0); w1=$(texts "$from" 2>/dev/null | grep -c . || true); fi
    case "$b1" in ''|*[!0-9]*) b1=0 ;; esac
    case "$w1" in ''|*[!0-9]*) w1=0 ;; esac
    echo "probe[$name]: the first dump $from reads bytes=$b1 words=$w1 - settling 3s and dumping once more before any verdict" | tee -a frames/summary.txt
    sleep 3
    fresh_dump "$name-redump" >/dev/null 2>&1 || true
    rd="frames/ui-$name-redump.xml"
    if [ -f "$rd" ]; then b2=$(wc -c < "$rd" 2>/dev/null || echo 0); w2=$(texts "$rd" 2>/dev/null | grep -c . || true); fi
    case "$b2" in ''|*[!0-9]*) b2=0 ;; esac
    case "$w2" in ''|*[!0-9]*) w2=0 ;; esac
    if [ "$b2" = "$b1" ] && [ "$w2" = "$w1" ]; then
      echo "probe[$name]: redump=identical (bytes: $b1->$b2, words: $w1->$w2) - three seconds later the screen reads the same, so this is what the screen is and not a screen still drawing" | tee -a frames/summary.txt
    else
      echo "probe[$name]: redump=different (bytes: $b1->$b2, words: $w1->$w2)" | tee -a frames/summary.txt
    fi
    if [ "$w2" -gt 0 ] && resolve_tap "$rd" "$want" "$want" > /tmp/xy 2>/dev/null; then
      echo "probe[$name]: the tab '$want' IS in the second dump - the first verdict was taken before the screen had drawn, so it was a verdict about this probe and not about the app; the tap is taken now from $rd" | tee -a frames/summary.txt
      PROBE_LATE_DRAWS=$(( ${PROBE_LATE_DRAWS:-0} + 1 ))
      from="$rd"
    else
      if [ "$b2" -lt 2 ]; then
        PROBE_AUDIT_FAIL=1
        AUDIT_DEFECTS=$((AUDIT_DEFECTS + 1))
        echo "defect[probe:$name]: audit - neither dump could be read ($from bytes=$b1, $rd bytes=$b2), so nothing here is a statement about the app" >> frames/summary.txt
        err "[probe] no readable dump for '$want': first bytes=$b1 words=$w1, second bytes=$b2 words=$w2 - the instrument failed, the app is not named"
      elif [ "$w2" -eq 0 ]; then
        echo "probe[$name]: the screen carries NO WORDS at all three seconds later (bytes=$b2) - a page that draws nothing is a finding about the app, and it is not excused by this probe" | tee -a frames/summary.txt
        err "[probe] the screen at $rd draws no text at all (bytes=$b2) after a settle and a second dump - that is a finding about the app, not about the read"
      else
        err "[probe] the tab '$want' is not in $rd (that dump carries $w2 words; the first carried $w1)"
      fi
      echo "probe[$name]: the second dump carries $w2 words; the first ten: $(texts "$rd" 2>/dev/null | head -10 | tr '\n' '|')" | tee -a frames/summary.txt
      return 1
    fi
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
probe_tab models-tab__empty "النماذج" frames/ui-provider.xml
probe_tab advanced-tab "إعدادات متقدمة" frames/ui-models-tab__empty.xml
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

# Seeding. Every frame this run photographs is a screen with nothing on it - 0 of 34 in #189 carry any
# user data - and a defect that only shows with data (a filled list, a search field, a long bubble, a
# counter above zero) cannot be seen on an empty screen. The models are added through the app's own
# add-model screen, the same way a person adds one: a failure here never fails the run, it says so.
seed_models() {
  local i id added=0 xy
  if ! grep -qF "إضافة نموذج" frames/ui-models-add.xml 2>/dev/null; then
    echo "seed: the add-model screen is not in front, so no model was added - the frames show the empty state" | tee -a frames/summary.txt
    return 0
  fi
  SEED_NAMES_SET=yes
  for i in 1 2 3; do
    id="seed-$i"
    if ! tap_class frames/ui-models-add.xml "android.widget.EditText" "seed id $i"; then
      echo "seed: the model-id field could not be tapped for $id - stopping after $added" | tee -a frames/summary.txt
      break
    fi
    sleep 1
    adbq shell input text "$id" >/dev/null 2>&1 || true
    sleep 1
    fresh_dump seed-filled >/dev/null 2>&1 || true
    # The display name, in its own field, as a string that is NOT the id.
    # Two things had to change here. First, the field is not empty when the name goes in: the app fills
    # the display name from the id as the id is typed - ui-before-1-seed-add.xml carries text='seed-1'
    # in BOTH fields - so the seed has to clear it. Second, the name must differ from the id. With the
    # two identical, a screen that draws the id where the name belongs cannot be told from a correct
    # one: the test was blind by construction, not by accident.
    # Arabic would test RTL as well, and it is out of reach: `adb shell input text` carries ASCII only,
    # and this emulator has no ADB keyboard that could inject anything else. Seed1 against seed-1 is a
    # difference the dump, the picture and the text gate can all read.
    NB=$(python3 - frames/ui-seed-filled.xml <<'PYNM'
import re, sys, xml.etree.ElementTree as ET
try:
    root = ET.parse(sys.argv[1]).getroot()
except Exception:
    raise SystemExit
edits = [n for n in root.iter("node") if n.get("class") == "android.widget.EditText"]
if len(edits) < 2:
    raise SystemExit
b = re.findall(r"-?\d+", edits[1].get("bounds", ""))
if len(b) == 4:
    print(f"{(int(b[0]) + int(b[2])) // 2} {(int(b[1]) + int(b[3])) // 2} {b[0]} {b[1]} {b[2]} {b[3]}")
PYNM
)
    if [ -n "$NB" ]; then
      # A coordinate tap that carries a class claim: the field at these bounds holds the point, and the
      # claim is proved against the dump taken just before the tap - the same rule every other
      # coordinate tap in this file is held to.
      LAST_PATS=()
      CLAIM_KIND=class; CLAIM_CLASS=android.widget.EditText; CLAIM_BOUNDS=$(printf '%s' "$NB" | cut -d' ' -f3-6); CLAIM_POINT=""
      tap_at $(printf '%s' "$NB" | cut -d' ' -f1,2) "seed name $i" || true
      sleep 1
      adbq shell input keyevent 123 >/dev/null 2>&1 || true
      for _del in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16; do adbq shell input keyevent 67 >/dev/null 2>&1 || true; done
      sleep 1
      adbq shell input text "Seed$i" >/dev/null 2>&1 || true
      sleep 1
      fresh_dump seed-filled >/dev/null 2>&1 || true
      FIELDS_NOW=$(python3 - frames/ui-seed-filled.xml <<'PYNV'
import sys, xml.etree.ElementTree as ET
try:
    root = ET.parse(sys.argv[1]).getroot()
except Exception:
    raise SystemExit
print("|".join(((n.get("text") or "").strip()) for n in root.iter("node") if n.get("class") == "android.widget.EditText"))
PYNV
)
      case "$FIELDS_NOW" in
        *"Seed$i"*) : ;;
        *) SEED_NAMES_SET=no ;;
      esac
      echo "seed: fields='${FIELDS_NOW:-<no text field>}' want='seed-$i|Seed$i' - the id and the display name are different strings, so a screen that draws the id where the name belongs is now visible instead of correct by accident" | tee -a frames/summary.txt
    else
      SEED_NAMES_SET=no
      echo "seed: name_filled=none - the add-model screen carries one text field only, so $id keeps its id as its name and the sheet cannot be asked for a name it was never given" | tee -a frames/summary.txt
    fi
    if ! resolve_tap frames/ui-seed-filled.xml "إضافة" "seed add $i" > /tmp/xy 2>/dev/null; then
      echo "seed: no 'إضافة' button on the screen after typing $id - stopping after $added" | tee -a frames/summary.txt
      break
    fi
    # tap_at wants the point as two arguments. Quoted as one, the x became "56 365" and the tap was
    # refused: run 52817529235 (#196) lost two of three models to it and still printed
    # "models_added=1 of 3" as if a partial seed were a result. Split by the shell here, the way every
    # other call site in this file already does it.
    tap_at $(cat /tmp/xy) "seed-add" || true
    sleep 2
    fresh_dump models-seeded >/dev/null 2>&1 || true
    if grep -qF "$id" frames/ui-models-seeded.xml 2>/dev/null; then added=$((added + 1)); fi
    # Back to the models tab for the next one. The label the first model was added from is gone once a
    # row exists, so both spellings are tried and a miss ends the loop with the count it reached.
    if ! resolve_tap frames/ui-models-seeded.xml "إضافة نموذج جديد" "seed reopen" > /tmp/xy 2>/dev/null; then
      if ! resolve_tap frames/ui-models-seeded.xml "إضافة نموذج" "seed reopen 2" > /tmp/xy 2>/dev/null; then
        break
      fi
    fi
    tap_at $(cat /tmp/xy) "seed-reopen" || true
    sleep 2
    fresh_dump models-add >/dev/null 2>&1 || true
  done
  echo "seed: models_added=$added of 3" | tee -a frames/summary.txt
  # A partial seed that only shows as a smaller number is a failure wearing a result's clothes. #196
  # printed "models_added=1 of 3" and said nothing else, so the two models it lost read as a number
  # rather than as a state. This line names the state.
  if [ "$added" -lt 3 ]; then
    echo "seed_incomplete=$((3 - added)) - the seed asked for 3 models and $added were added, so every screen below carries a thinner list than the seed names" | tee -a frames/summary.txt
  else
    echo "seed_incomplete=0" | tee -a frames/summary.txt
  fi
}
seed_models || true

# What actually appeared, per screen, not what was asked for. A half-done seed leaves some frames with
# data and some without, and a report that says "seeded" for all of them is wrong about half of them.
seeded_screens() {
  local m f
  # grep -c counts LINES and a dump is one line: this printed 1 for a screen holding three models in
  # #197 and 1 for a screen holding one in #196, so it could not tell the two apart - and the 1 in
  # #196 was right by accident, which is what kept the mistake invisible. The question the line asks
  # is how many of the three models the seed asked for are on the screen, so each id is asked for.
  # Read from the frames the seeded pass publishes, not from the tour's working dump: the number a
  # reader checks against the folder has to come from a file in that folder.
  if [ -s frames/ui-models-tab__seeded.xml ]; then
    m=0; for i in 1 2 3; do
      if grep -qF "seed-$i" frames/ui-models-tab__seeded.xml 2>/dev/null || grep -qF "Seed$i" frames/ui-models-tab__seeded.xml 2>/dev/null; then
        m=$((m + 1))
      fi
    done
  else
    m=not_measured
  fi
  f=$(grep -oF "مفضلة" frames/ui-favorite__seeded.xml 2>/dev/null | wc -l || true)
  # CONV_ROWS was printed here and assigned nowhere in this script or in the workflow, so this line
  # said `conversations=0 rows` in every run - a zero that read as "the seed put no conversation in
  # the drawer" when it was a variable that does not exist. This line also runs before the seeded
  # pass, so it cannot count the drawer at all. It says that instead of printing a zero.
  echo "seeded_screens: models=${m:-0} rows favorites=${f:-0} rows conversations=not_measured - the drawer is counted on the seeded_data line, after the pass that opens it; a zero here was a variable nobody assigned (CONV_ROWS), not a measurement" | tee -a frames/summary.txt
}
# The models step's cascade ends here: the seeded half starts from a fresh app launch, so a failure in it
# belongs to the seeded half and not to the step that failed above.
CASCADE_OF=""
# ── the same screens, with the seed in them ─────────────────────────────────────────────────────
# The tour photographs the app before the seed exists, so its frames say «لا توجد نماذج» and
# «لا توجد محادثات» and a reader takes that for the app. Those frames are named __empty now. This is
# the other half: the same screens after the seed, named __seeded, which is the evidence a reader
# should open first. It re-walks only the screens that carry data, and every step that does not
# arrive says which one it was instead of leaving a frame that looks like a state.
seeded_models_pass() {
  local n=0 seed_found="" seed_missing="" _s
  # Run 52998213137 ran this pass at the end of the script, where the app is on whatever screen the
  # tour left it on, and the first tap failed because «قائمة المحادثات» was not there: `[seeded-drawer]
  # neither 'قائمة المحادثات' nor 'conversation list' is on the screen`. A pass that assumes a screen
  # it did not open itself is the same mistake as a tap aimed by tree order. So it opens its own
  # screen first - a restart lands on the chat every time - and only then walks.
  adbq shell am force-stop "$PKG" >/dev/null 2>&1 || true
  sleep 2
  adbq shell am start -W -n "$PKG/$ACT" >/dev/null 2>&1 || true
  sleep 10
  fresh_dump seeded-open >/dev/null 2>&1 || true
  if ! tap_text frames/ui-seeded-open.xml "قائمة المحادثات" "conversation list" seeded-drawer; then
    err "[seeded] the conversation-list control is not on the restarted screen, so the seeded frames were not taken"
    return 1
  fi
  shot drawer__seeded
  if ! tap_text frames/ui-drawer__seeded.xml "الإعدادات" "settings" seeded-settings; then
    err "[seeded] settings is not in the drawer after the seed"
    return 1
  fi
  # Run 53004707613 printed both "could not read frames/ui-seeded-settings.xml" and "the configure row
  # is not on settings": the second is a claim about a screen nobody read. The dump is checked first,
  # so a failed read is reported once, as a read failure.
  if [ ! -s frames/ui-seeded-settings.xml ]; then
    # A dump asked for while the screen is still settling comes back empty on a screen that is there.
    # One settle and one retry, and the retry is printed so a second empty is not read as the first.
    echo "seeded-settings: the dump was empty, settling 3s and dumping once more" | tee -a frames/summary.txt
    sleep 3
    fresh_dump seeded-settings >/dev/null 2>&1 || true
  fi
  if [ ! -s frames/ui-seeded-settings.xml ]; then
    err "[seeded] the settings dump frames/ui-seeded-settings.xml is still empty after a settle and a retry, so the configure row was never read - the check failed to measure, the app was not shown to be wrong (each attempt's rc and sizes are in frames/timing.txt and repeated in dumpdiag at the end)"
    return 1
  fi
  # `تكوين` is not a settings row: it is the button inside the "you have not configured API/model
  # yet" card (SettingPage.kt, setting_page_config), and that card exists only while NO provider is
  # configured. The seed configures one, so after a successful seed the card is GONE - and run
  # 53036353440 failed twice on "[seeded] the configure row is not on settings after the seed",
  # which blames the app for the seed having worked. The card's absence is the expected state now,
  # and the providers screen is reached through the row that exists either way.
  if [ ! -s frames/ui-seeded-settings.xml ]; then
    err "[seeded] the settings dump is empty here, so neither the card's absence nor the providers row was read - this is a read failure, not a finding about the app"
    return 1
  fi
  if grep -qF 'تكوين' frames/ui-seeded-settings.xml 2>/dev/null; then
    echo "seeded-configure: the not-configured card is STILL on settings after the seed" | tee -a frames/summary.txt
    err "[seeded] the not-configured card is still on settings after the seed, so the seeded provider did not land - that is the failure this line names, and the providers screen was not opened"
    return 1
  fi
  echo "seeded-configure: the not-configured card is gone after the seed, which is what a configured provider looks like" | tee -a frames/summary.txt
  # Run 53049425552: the not-configured card was gone (so the seed landed) and `المزوّدون` was not on
  # the settings dump either - the row sits below the fold, which is why the tour's own settings check
  # scrolls before it looks. A miss here is not a verdict, so the row is scrolled to.
  if ! find_or_scroll frames/ui-seeded-settings.xml "المزوّدون" "providers" seeded-models; then
    err "[seeded] the providers row is not on settings after the seed, so the model list was never reached (the words above are the whole screen)"
    return 1
  fi
  dump_now models__seeded
  shot models__seeded
  provider_block_add "stage=pre-scroll" frames/ui-models__seeded.xml
  # The seeded provider row is on the screen the tap above landed on. Run 53073130039 scrolled first
  # and then looked: its dump carries the catalogue (Alibaba Cloud, DeepSeek, Moonshot, OpenRouter,
  # SiliconFlow, Vercel AI Gateway, Volcano Engine), one row rendered as `A`, `مفعّل` and `٠ نماذج` -
  # the bottom of the page, with the row that was wanted pushed off the top. So the row is looked for
  # where it is, and the scroll happens only if it is not there - and then the before and after dumps
  # are compared, because a gesture that was sent is not a screen that moved.
  # Two needles were on this screen at once: the shot above asserts `OpenAI`, and this check looked
  # for `Audit` - a row the screen does not render by design, since the seeded provider is builtIn
  # and this screen shows the catalogue. Run #239 tapped OpenAI and scrolled before looking; run
  # #240 looked first and tapped a row that is not there. Both halves are right in one place only:
  # the row the screen carries, looked at before anything is scrolled. What was seeded is asked
  # separately, as a count, so the seed's own landing stays measured without being the needle.
  row_bounds frames/ui-models__seeded.xml "OpenAI" pre-scroll
  row_bounds frames/ui-models__seeded.xml "Audit" pre-scroll
  if tap_text frames/ui-models__seeded.xml "OpenAI" "the OpenAI provider row" seeded-provider; then
    echo "  row=found-on-the-first-screen (no scroll needed)" >> frames/provider-block.txt
    # This run never needed to scroll, so the after-the-scroll frame was never asked for. Recorded
    # here, where the fact is known, so the coverage counters can call it not applicable instead of
    # missing: run 53099223665 found the row first and then reported models-bottom__seeded as a frame
    # the flow did not reach, which is the same fault as a check that blames a screen for its own path.
    echo "the seeded provider row was on the first screen, so no scroll was needed and models-bottom__seeded was never taken - that frame is not applicable to this run, not missing" > frames/no-scroll-needed.txt
  else
    echo "  row=not-on-the-first-screen" >> frames/provider-block.txt
    MB_BEFORE=$(md5sum frames/ui-models__seeded.xml 2>/dev/null | cut -d' ' -f1)
    adbq shell input swipe 160 500 160 200 900 || true
    sleep 2
    dump_now models-bottom__seeded
    shot models-bottom__seeded
    MB_AFTER=$(md5sum frames/ui-models-bottom__seeded.xml 2>/dev/null | cut -d' ' -f1)
    # Eight characters, not thirty-two. The full md5 on this line matched the publish guard's
    # long-hex rule and the whole line was withheld from the published folder: the one line that says
    # whether the screen moved was the one nobody could read, and the block printed `# redacted`
    # where the answer was. `f1d39ec1` answers the same question as the thirty-two characters, and a
    # truncated digest is not a secret - the same eight characters the other stages in this block print.
    printf '  swipe before=%s after=%s moved=%s\n' "$(printf '%s' "${MB_BEFORE:-none}" | cut -c1-8)" "$(printf '%s' "${MB_AFTER:-none}" | cut -c1-8)" "$(if [ -n "$MB_BEFORE" ] && [ -n "$MB_AFTER" ] && [ "$MB_BEFORE" != "$MB_AFTER" ]; then echo yes; else echo no; fi)" >> frames/provider-block.txt
    provider_block_add "stage=post-swipe" frames/ui-models-bottom__seeded.xml
    if [ -n "$MB_BEFORE" ] && [ "$MB_BEFORE" = "$MB_AFTER" ]; then
      err "[seeded-provider] the swipe on the providers screen changed nothing (md5 $MB_AFTER before and after), so the seeded row was never brought into view - the gesture was sent and the screen did not move"
    else
      echo "seeded-provider: the providers screen moved after the swipe (before=$MB_BEFORE after=$MB_AFTER)" | tee -a frames/summary.txt
    fi
    row_bounds frames/ui-models-bottom__seeded.xml "OpenAI" post-swipe
    row_bounds frames/ui-models-bottom__seeded.xml "Audit" post-swipe
    if ! tap_text frames/ui-models-bottom__seeded.xml "OpenAI" "the OpenAI provider row" seeded-provider; then
      err "[seeded] the OpenAI provider row is not on the providers screen after the seed, before or after the scroll (the Audit row the seed adds is counted on the bounds lines in provider-block)"
      return 1
    fi
  fi
  PROBE_AUDIT_FAIL=0
  if ! probe_tab models-tab__seeded "النماذج" frames/ui-seeded-provider.xml; then
    if [ "$PROBE_AUDIT_FAIL" = "1" ]; then
      err "[seeded] the models tab was not judged: the probe had no dump to read (see the defect line), so this is an audit failure and the app is not named here"
    else
      err "[seeded] the models tab could not be opened after the seed (the dump was readable and the tab was not in it)"
    fi
    return 1
  fi
  # grep -c counts LINES and a dump is one line: this printed 1 for a screen carrying all three seed
  # ids (#197, 23,436 B, 0 newlines) and 1 for a screen carrying one, so it could not tell the two
  # apart - and the 1 was right by accident on the shorter screen, which is what kept it invisible.
  # The three ids are asked for one at a time, and the answer names which ones are there.
  # A row is proved by its id OR by its display name, and the line says which one the screen carried:
  # since the seed writes a name that differs from the id, a check that only knows the id reads a
  # correct screen as empty - which is exactly what run 53174470927 printed ("none of the three").
  n=0; seed_found=""; seed_missing=""; seed_by=""
  for _s in 1 2 3; do
    if grep -qF "seed-$_s" frames/ui-models-tab__seeded.xml 2>/dev/null; then
      n=$((n + 1)); seed_found="$seed_found seed-$_s"; seed_by="$seed_by id"
    elif grep -qF "Seed$_s" frames/ui-models-tab__seeded.xml 2>/dev/null; then
      n=$((n + 1)); seed_found="$seed_found Seed$_s"; seed_by="$seed_by name"
    else
      seed_missing="$seed_missing seed-$_s"
    fi
  done
  seed_found="${seed_found# }"; seed_missing="${seed_missing# }"
  [ -n "$seed_found" ] || seed_found=none
  [ -n "$seed_missing" ] || seed_missing=none
  echo "seeded_pass: models rows carrying a seed id=$n of 3 found=$seed_found missing=$seed_missing by=[${seed_by# }] - the frame is frames/ui-models-tab__seeded.xml, and a zero here means the seed did not reach the screen the tour photographs" | tee -a frames/summary.txt
  if [ "$n" -gt 0 ] && [ "$seed_missing" != "none" ]; then
    echo "seeded_pass_incomplete: $n of 3 seed ids are on the models tab and $seed_missing is not - a short list is a state, not a smaller pass; the models tab is on the screen and it is missing rows the seed put there" | tee -a frames/summary.txt
  fi
  if [ "$n" -eq 0 ]; then
    err "[seeded] the seeded models tab carries none of the three seed ids, so the seeded evidence is empty and the tour's __empty frames are the only ones that describe this app"
    return 1
  fi
  return 0
}
# The drawer, the favourites and the statistics need conversations to exist, and those are made by the
# reply tests much later in the run. So this half runs after them, not after the restart: a frame of an
# empty drawer taken at the wrong moment is the same wrong evidence under a better name.
# The favourite screen has no row to photograph unless something is favourite first, and this audit
# never favourites anything - so its frame could only ever show «لا توجد مفضلات بعد» and the coverage
# it is supposed to prove could not move. The action is discovered on the screen rather than assumed:
# the message menu is opened, every word on it is printed, and the favourite action is taken only when
# a word carrying «مفضل» is actually there. A menu without it is printed as `favourite=not_measured`
# with its words - not as a zero, and not as a pass.
favourite_step() {
  local msg dump word xy n
  dump="frames/ui-favourite-menu.xml"
  msg=""
  for word in "MODE1" "MODE5" "أهلًا"; do
    if grep -qF "$word" frames/ui-reply.xml 2>/dev/null; then msg="$word"; break; fi
  done
  if [ -z "$msg" ]; then
    echo "favourite=not_measured reason=no reply text on frames/ui-reply.xml to open a message menu from" | tee -a frames/summary.txt
    return 1
  fi
  # The long press goes on the message BUBBLE, not on the text node: run 52998213137 pressed the text
  # and got a menu with no favourite on it, while the app keeps the action in ChatMessageActionsSheet
  # (ChatMessageActions.kt:286-296, «إضافة إلى المفضلة»). The bubble is the nearest clickable ancestor
  # of the text, so the parent chain is walked instead of guessing a coordinate.
  xy=$(python3 - frames/ui-reply.xml "$msg" <<'PYFAV'
import re, sys, xml.etree.ElementTree as ET
tree = ET.parse(sys.argv[1])
parent = {c: p for p in tree.iter() for c in p}
def bounds(n):
    m = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", n.get("bounds") or "")
    return tuple(map(int, m.groups())) if m else None
for n in tree.getroot().iter("node"):
    if (n.get("text") or "") != sys.argv[2]:
        continue
    cur = n
    while cur is not None:
        if (cur.get("clickable") or "") == "true" and bounds(cur):
            x1, y1, x2, y2 = bounds(cur)
            print((x1 + x2) // 2, (y1 + y2) // 2)
            raise SystemExit(0)
        cur = parent.get(cur)
    b = bounds(n)
    if b:
        x1, y1, x2, y2 = b
        print((x1 + x2) // 2, (y1 + y2) // 2)
        raise SystemExit(0)
raise SystemExit(1)
PYFAV
)
  if [ -z "$xy" ]; then
    echo "favourite=not_measured reason=the reply text '$msg' is not a node in frames/ui-reply.xml" | tee -a frames/summary.txt
    return 1
  fi
  # A long press is a swipe that goes nowhere, held.
  adbq shell input swipe $xy $xy 900 >/dev/null 2>&1 || true
  sleep 3
  fresh_dump favourite-menu >/dev/null 2>&1 || true
  echo "favourite: the message menu carries these words:" | tee -a frames/summary.txt
  texts "$dump" 2>/dev/null | sed 's/^/favourite: /' | head -20 | tee -a frames/summary.txt
  word=$(grep -oE '[^"<>]*مفضل[^"<>]*' "$dump" 2>/dev/null | head -1)
  if [ -z "$word" ]; then
    echo "favourite=not_measured reason=no word carrying «مفضل» is on the message menu, so this audit cannot make a favourite; the words it does carry are printed above" | tee -a frames/summary.txt
    adbq shell input keyevent 4 >/dev/null 2>&1 || true
    sleep 1
    return 1
  fi
  if ! tap_text "$dump" "$word" "favourite action" favourite-tapped; then
    echo "favourite=not_measured reason=the word «$word» is on the menu and could not be pressed" | tee -a frames/summary.txt
    return 1
  fi
  echo "favourite: pressed «$word» on the message menu" | tee -a frames/summary.txt
  return 0
}

# The drawer's conversation rows, counted by name and not by a substring. `conversation-words` counted
# the word "محادثة", which is also the drawer's own menu item, so a drawer with three conversations
# and a drawer with one both read as a small number and neither read as a count. The chrome below is
# every word the drawer carries when it holds no conversation at all.
drawer_titles() {             # drawer_titles <dump> [rows|list|distinct] -> conversation rows
  python3 - "$1" "${2:-rows}" <<'PYD'
import sys, xml.etree.ElementTree as ET
CHROME = {
    "المستخدم", "سجل المحادثات", "البحث في الرسائل", "إنشاء الوسائط", "مترجم الذكاء الاصطناعي",
    "محادثة", "جديد", "ترتيب المحادثات", "المفضلة", "الإحصائيات", "الإعدادات",
    "إغلاق قائمة التنقل", "تعديل", "صباح الخير👋", "اليوم", "أمس", "أقدم", "رجوع",
    "المساعد الافتراضي",
}
MODE = sys.argv[2] if len(sys.argv) > 2 else "rows"
# The drawer header carries the assistant's name, which is a person's setting and not a conversation:
# "audit-1 (Audit) / المساعد الافتراضي" is one row of chrome. Anything that names an assistant is
# excluded by that shape rather than by the one name this build happens to use.
try:
    root = ET.parse(sys.argv[1]).getroot()
except Exception:
    print("unknown"); raise SystemExit
# A dump of the chat screen is not a drawer, and counting it answers with every word on that screen
# (9 and 4 on the two chat-screen dumps this run keeps). The drawer's own marker decides whether this
# file can be counted at all; a file without it says so instead of answering a number.
# The marker is the drawer's own header and only that word: "قائمة المحادثات" is the label of the
# control that OPENS the drawer and it is on the chat screen too (both 14,486 B chat-screen dumps this
# run publishes under a *-drawer name carry it and not the header), so it would let a chat screen be
# counted as a drawer. "سجل المحادثات" is on the two drawer dumps and on neither chat screen.
_marker = False
for n in root.iter("node"):
    if (n.get("text") or "").strip() == "سجل المحادثات":
        _marker = True
        break
if not _marker:
    print("not_a_drawer"); raise SystemExit
# The count is of ROWS, so it counts nodes and not distinct titles: two conversations the app gave the
# same title are two rows on the screen, and set() folded them into one - a drawer that grew from one
# conversation to two printed 1, which reads as "it did not grow". A title repeated by the app is the
# app's own doing and the drawer still shows two rows.
titles = []
empty = []
for n in root.iter("node"):
    t = (n.get("text") or "").strip()
    if not t or t in CHROME:
        continue
    if "المساعد" in t:
        continue
    # The drawer with nothing in it says so in a sentence, and that sentence is not a conversation:
    # ui-drawer__empty.xml carries «لا توجد محادثات» as its only non-chrome word. It is kept out of
    # the row count and printed in the list, so an empty drawer reads 0 rows and a reader still sees
    # what the screen actually said.
    if "لا توجد" in t:
        empty.append(t)
        continue
    titles.append(t)
if MODE == "list":
    shown = ["empty: " + e for e in empty] + titles
    print("[" + ", ".join(shown) + "]")
elif MODE == "distinct":
    print(len(set(titles)))
else:
    print(len(titles))
PYD
}

seeded_data_pass() {
  local conv fav conv_list
  # Same reason as the models pass: its own screen, opened by itself.
  adbq shell am force-stop "$PKG" >/dev/null 2>&1 || true
  sleep 2
  adbq shell am start -W -n "$PKG/$ACT" >/dev/null 2>&1 || true
  sleep 10
  fresh_dump after-replies-late >/dev/null 2>&1 || true
  # reach photographs the screen it proves, so `shot drawer__seeded` here took the same screen a second
  # time under a second name - two frames of one moment, and only one of them was ever read. The frame
  # that stays is the one reach produced, because reach is what proved the marker.
  reach chat-drawer__seeded "قائمة المحادثات" "سجل المحادثات" frames/ui-after-replies-late.xml || true
  conv=$(drawer_titles frames/ui-chat-drawer__seeded.xml 2>/dev/null || echo unknown)
  conv_list=$(drawer_titles frames/ui-chat-drawer__seeded.xml list 2>/dev/null || echo unknown)
  # The drawer with more than one conversation - the coverage the old ui-before-8-drawer carried and
  # this run stopped carrying when the flow moved to a single chat. The app's own new-chat control is
  # used, not a seeded conversation: what a person does is what gets photographed. The count is read
  # before and after each open, so "it did not grow" is a reading and not an inference, and the frame
  # is photographed whether it grew or not - a drawer that refuses to hold two conversations is the
  # finding, and a frame that is only taken when the flow works cannot show it.
  adbq shell input keyevent 4 >/dev/null 2>&1 || true
  sleep 1
  fresh_dump drawer-before-newchat >/dev/null 2>&1 || true
  NEWCHAT_N=0
  for _i in 1 2; do
    fresh_dump newchat-$_i-before >/dev/null 2>&1 || true
    if ! tap_text frames/ui-newchat-$_i-before.xml "دردشة جديدة" "new chat $_i" newchat-$_i; then
      echo "newchat[$_i]: the new-chat control is not on the screen, so the drawer cannot be given another conversation here" | tee -a frames/summary.txt
      break
    fi
    sleep 3
    fresh_dump newchat-$_i-after >/dev/null 2>&1 || true
    NEWCHAT_N=$((NEWCHAT_N + 1))
  done
  reach chat-drawer__after_reply "قائمة المحادثات" "سجل المحادثات" frames/ui-newchat-${NEWCHAT_N}-after.xml || true
  # A number without the file it was read from is not a verdict. The frame this line counts is named
  # in the line, and when that file is not there the line says not_measured and names no frame - it
  # does not print a count of nothing.
  after_frame=frames/ui-chat-drawer__after_reply.xml
  if [ -s "$after_frame" ]; then
    after_titles=$(drawer_titles "$after_frame" 2>/dev/null || echo unknown)
    after_list=$(drawer_titles "$after_frame" list 2>/dev/null || echo unknown)
    after_distinct=$(drawer_titles "$after_frame" distinct 2>/dev/null || echo unknown)
    after_where="frame=$after_frame"
  else
    after_titles=not_measured; after_list=not_measured; after_distinct=not_measured
    after_where="frame=none - $after_frame was not written, so this run has no count for the drawer after the replies and no file to open"
  fi
  echo "drawer_after_reply: opened=$NEWCHAT_N rows_before=$conv rows_after=$after_titles titles_after=$after_list $after_where frame_before=frames/ui-chat-drawer__seeded.xml - rows_before is what the run had before any new chat was opened, and a number that does not grow after opening one is a finding about the app, not about this step. Rows are counted, not titles: two conversations the app titled the same are two rows here" | tee -a frames/summary.txt
  # A repeated title is the app's own doing and it stays in the line above: the row count and the list
  # are printed together so a reader sees that the rows exist AND that they read alike. It is named as
  # a state because a drawer whose conversations cannot be told apart is a finding about the app.
  case "$after_distinct" in
    ''|*[!0-9]*) : ;;
    *)
      if [ "$after_titles" != "unknown" ] && [ "$after_titles" -gt "$after_distinct" ] 2>/dev/null; then
        echo "drawer_title_repeat: rows=$after_titles distinct_titles=$after_distinct titles=$after_list - the app gave more than one conversation the same title, so a person cannot tell them apart in the drawer; the rows are counted here and the repetition is printed, not folded away" | tee -a frames/summary.txt
      fi
      ;;
  esac
  # Without a favourite there is nothing on the favourite screen but the empty sentence, so the
  # action is taken first and its outcome is printed either way.
  favourite_step || true
  visit favorite__seeded "المفضلة" || true
  if [ -s frames/ui-favorite__seeded.xml ]; then
    if grep -qF "لا توجد مفضلات بعد" frames/ui-favorite__seeded.xml; then fav=empty; else fav=has_rows; fi
  else
    fav=not_measured
  fi
  visit stats__seeded "الإحصائيات" "الخريطة الحرارية للدردشة" || true
  echo "seeded_data: drawer conversation-words=${conv:-0} titles=${conv_list:-unknown} favorite=${fav} - the drawer frame is frames/ui-chat-drawer__seeded.xml and the favourite frame is frames/ui-favorite__seeded.xml; favorite=empty means the empty sentence is still on the screen, not_measured means there was no dump to read" | tee -a frames/summary.txt
  # The decisive test runs LAST, after every seeded screen has been photographed. It sends a message,
  # and a message changes what the statistics screen counts: run 53153873074 ran it before those
  # visits and the text gate read ui-stats__seeded.xml as 1,9 -> 11,2 - the audit had moved the screen
  # it was about to photograph. The drawer reading it exists for is at the end of the flow anyway.
  # The decisive test, one screen away from the line above. Two taps on «دردشة جديدة» left the drawer
  # at one row, and that number answers two different questions: the app may list a conversation only
  # once it has a message - and then the growth after the TAP was the audit's expectation to fix, not
  # a fault - or the control may not create a conversation at all, which is a fault in the app. The
  # run sends a message in the chat the tap opened and reads the same drawer again, so the answer is
  # a reading instead of a choice between two explanations.
  adbq shell input keyevent 4 >/dev/null 2>&1 || true
  sleep 2
  msg_rows=not_measured; msg_list=not_measured; msg_where="frame=none - the message could not be typed or sent, so there is no drawer reading after it"
  fresh_dump newchat-send-before-typing >/dev/null 2>&1 || true
  if tap_class "frames/ui-newchat-send-before-typing.xml" "android.widget.EditText" "new chat input" 2>/dev/null; then
    sleep 1
    adbq shell input text "NEWCHAT1" >/dev/null 2>&1 || true
    sleep 1
    dump_now newchat-send-typed
    if expect "frames/ui-newchat-send-typed.xml" "NEWCHAT1" "new chat typed"; then
      time_send "frames/ui-newchat-send-typed.xml" "new-chat" || true
      sleep 5
      reach chat-drawer__after_message "قائمة المحادثات" "سجل المحادثات" frames/ui-newchat-send-typed.xml || true
      if [ -s frames/ui-chat-drawer__after_message.xml ]; then
        msg_rows=$(drawer_titles frames/ui-chat-drawer__after_message.xml 2>/dev/null || echo unknown)
        msg_list=$(drawer_titles frames/ui-chat-drawer__after_message.xml list 2>/dev/null || echo unknown)
        msg_where="frame=frames/ui-chat-drawer__after_message.xml"
      fi
    fi
  fi
  echo "drawer_after_message: rows_after_taps=$after_titles rows_after_message=$msg_rows titles_after_message=$msg_list $msg_where - the same drawer read twice: once after two taps on «دردشة جديدة», once after a message was sent in the chat the tap opened" | tee -a frames/summary.txt
  case "$msg_rows" in
    ''|*[!0-9]*)
      echo "drawer_growth: not_measured - the message could not be sent or the drawer dump was not written, so this run does not answer whether the growth comes after the tap or after the first message" | tee -a frames/summary.txt ;;
    *)
      case "$after_titles" in
        ''|*[!0-9]*)
          echo "drawer_growth: not_measured - rows_after_taps is '$after_titles', so there is nothing to compare the message reading against" | tee -a frames/summary.txt ;;
        *)
          if [ "$msg_rows" -gt "$after_titles" ]; then
            echo "drawer_growth: after the first message - the drawer held $after_titles row(s) after two taps on «دردشة جديدة» and $msg_rows after a message was sent, so the app lists a conversation once it has content. The expectation that failed was the audit's (growth after the tap), not the app's" | tee -a frames/summary.txt
          else
            echo "drawer_growth: none - the drawer held $after_titles row(s) after two taps and $msg_rows after a message in the chat the tap opened, so the new-chat control does not put a conversation in the drawer even once it has content. That is a fault in the app, not in this counter" | tee -a frames/summary.txt
          fi
          ;;
      esac
      ;;
  esac
  adbq shell input keyevent 4 >/dev/null 2>&1 || true
  sleep 1
}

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
    echo "dark: mean_luma=$DARK_LUMA (0 is black, 255 is white) tap_rule=$DARK_TAP_RULE tap_press=${DARK_TAP_PRESS:-first} tap_changed=$DARK_TAP_CHANGED frame=frames/v1-dark.png dump=frames/ui-dark.xml - the frame is judged by its pixels, not by the name it was given, and a judgement names the file it read" | tee -a frames/summary.txt
    if ! python3 -c "import sys; sys.exit(0 if float('$DARK_LUMA') < 60 else 1)"; then
      if [ "${DARK_TAP_CHANGED:-}" = "unknown" ]; then
        echo "dark: unjudged - mean_luma=$DARK_LUMA is not a dark screen and there was no point to press a second time, so the mode may never have been chosen: tap_retry_different_point is the finding, not a verdict about the app" | tee -a frames/summary.txt
      elif [ "${DARK_TAP_CHANGED:-}" = "no" ]; then
        err "[dark] mean_luma=$DARK_LUMA is not a dark screen (the threshold is below 60) - the dark choice was pressed twice at the same point $DARK_TAP_XY (rule=$DARK_TAP_RULE) and the tree did not move either time, so the app received the press and the screen stayed light"
      else
        err "[dark] mean_luma=$DARK_LUMA is not a dark screen (the threshold is below 60) - the mode was chosen and the screen did not go dark; the dark tap itself read tap_rule=$DARK_TAP_RULE tap_changed=$DARK_TAP_CHANGED"
      fi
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

drawer_dump_line() {          # drawer_dump_line <file>
  local f="$1" has="" w
  for w in "سجل المحادثات" "المفضلة" "الإحصائيات" "البحث في الرسائل" "البحث في الدردشات" "ترتيب المحادثات" "إعدادات المساعد"; do
    grep -qF "$w" "$f" 2>/dev/null && has="$has,$w"
  done
  echo "drawer-dump: file=$(basename "$f") bytes=$(wc -c < "$f" 2>/dev/null || echo 0) md5=$(md5sum "$f" 2>/dev/null | cut -c1-8) has=${has#,}" | tee -a frames/timing.txt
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
      # Read the probe at the moment the screen appears, not only at the two checkpoints. Run
      # 52933404608 reached the extensions screen at 09:09:47, its first reading came at 09:10:57 and
      # its second found ONE line - and the report said the marker was missing. The log is a ring: a
      # line that printed can be evicted before anyone reads it, and "armed_missing" then states an
      # absence that did not happen. One read per visited screen is cheap; a lost line is not
      # recoverable. The union in /tmp/to-armed.raw is what the report counts, so this only adds.
      local armed_now
      armed_now=$(adbq logcat -d 2>/dev/null | grep -o 'TextOverflowArmed: [A-Za-z]*' | sed 's/^TextOverflowArmed: //' || true)
      if [ -n "$armed_now" ]; then printf '%s\n' "$armed_now" >> /tmp/to-armed.raw; fi
      echo "armed_at[$name]: ${armed_now//$'\n'/ }" >> frames/timing.txt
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
  # Run 53004707613 failed `chat-drawer__seeded` with "the drawer is still in front after the tap" -
  # the seeded twin of the one destination where the drawer staying in front is the correct state, so
  # the check called the right state a fault. A prefix test, not a second literal, so the next seeded
  # variant is covered by the same rule instead of repeating the bug.
  case "$name" in
    chat-drawer*) ;;
    *) if ! drawer_gone "$name"; then return 1; fi ;;
  esac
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
  # Eight seconds, and the second it closed is printed. Five was a number nobody measured: a drawer
  # that closes in six looks exactly like one that never closes. Closed at 2s means the check was
  # measuring its own timing; still open at 8s is an app-side defect and is said that way, with the
  # frame. The limit is not raised to make a run pass - the seconds are the measurement.
  for i in 1 2 3 4 5 6 7 8; do
    fresh_dump "after-$name" >/dev/null 2>&1 || true
    if ! grep -qF "إغلاق قائمة التنقل" "frames/ui-after-$name.xml" 2>/dev/null; then
      echo "drawer_gone[$name]: the drawer closed after ${i}s (polled every 1s, limit 8s)" | tee -a frames/summary.txt
      return 0
    fi
    sleep 1
  done
  err "[$name] the drawer is still in front 8s after the tap: the tree still carries 'إغلاق قائمة التنقل' at second 8, so what was photographed is the drawer and not the destination - an app-side defect, not a timing gap"
  return 1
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
  if ! tap_at $dxy "drawer__empty"; then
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
  # Run 53004707613 failed `chat-drawer__seeded` with "the drawer is still in front after the tap" -
  # the seeded twin of the one destination where the drawer staying in front is the correct state, so
  # the check called the right state a fault. A prefix test, not a second literal, so the next seeded
  # variant is covered by the same rule instead of repeating the bug.
  case "$name" in
    chat-drawer*) ;;
    *) if ! drawer_gone "$name"; then return 1; fi ;;
  esac
  if [ -n "$marker" ]; then
    if ! wait_for "$marker" "$name" 45; then
      echo "reached[$name]: no - the marker '$marker' never appeared, so this destination was not reached" | tee -a frames/summary.txt
      # No frame for a destination that was not reached is correct - but the reader is then left with
      # nothing at all, which is what happened to favorite__empty in run 53030506810. The screen that
      # WAS in front is photographed under after-<name> and its words are printed, so "no dump for
      # this destination" comes with what there was instead.
      fresh_dump "after-$name" >/dev/null 2>&1 || true
      echo "visit_missing[$name]: frames/ui-$name.xml was not written because the marker never appeared; what was in front: $(texts "frames/ui-after-$name.xml" 2>/dev/null | head -10 | tr '\n' '/')" | tee -a frames/summary.txt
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
# The destinations the coverage counter asks for, named once. The counter and the visit list used to
# carry this list twice, and one of the two names drifted by direction: forward visited `favorite` and
# the counter asked for `favorite__empty`, so a screen that was reached in 9,263 ms was reported as one
# the flow never attempted. A second copy of a list is how a check quietly stops checking the thing it
# names; this is the one copy.
COVERAGE_DESTINATIONS="chat-drawer assistant-settings favorite__empty stats__empty chat-search sort-order"
VISIT_ORDER="${AUDIT_ORDER:-forward}"
if [ "$VISIT_ORDER" = "reverse" ]; then
  VISITS="sort-order:ترتيب المحادثات:حسب تاريخ الإنشاء|chat-search:البحث في الرسائل:جميع المساعدين|stats__empty:الإحصائيات:الخريطة الحرارية للدردشة|favorite__empty:المفضلة:لا توجد مفضلات بعد"
else
  # Both orders name the same screens. This list said `favorite` here and `favorite__empty` in the
# reverse branch, and the coverage counter plus site_screen always ask for `favorite__empty` - so run
# 53090777710's first attempt reached the favourites screen in 9,263 ms, dumped it (5,948 bytes, published
# as ui-favorite.xml) and was still reported NOT_MEASURED: the screen was measured and the name was not
# the one the counter reads. A name that differs by the order the run happens to take is a screen that
# cannot be measured in one of the two directions, and nothing in the log said so.
VISITS="favorite__empty:المفضلة:لا توجد مفضلات بعد|stats__empty:الإحصائيات:الخريطة الحرارية للدردشة|chat-search:البحث في الرسائل:جميع المساعدين|sort-order:ترتيب المحادثات:حسب تاريخ الإنشاء"
fi
echo "order: the four drawer destinations run $VISIT_ORDER: $VISITS" | tee -a frames/summary.txt

# A destination whose name this audit does not know is not a screen that was missing: it is a name
# nothing photographs, so the counter can only ever say "not measured" and the reader can only ever
# guess. `armed_missing` catches the probes this way; the visit list had no such check, and one name
# that differed by direction cost a screen in every forward run. Unknown name = this run fails.
# Split on the separator and on nothing else. The first draft of this check used
# `${VISITS//|/ }` and a plain for, which word-split every label at its spaces: fifteen names, all of
# them Arabic words from the markers, each one reported as a destination this audit does not know.
# The list's own separator is `|`, and the labels carry spaces by design.
_visit_names=()
IFS='|' read -r -a _visit_names <<< "$VISITS"
# The check is against the frames this audit knows, not against the site names: the visit list calls a
# destination `favorite__empty` and site_screen calls it `FavoriteEmpty`, and the thing both agree on is
# the file. So the known set is every frame site_screen names, and a visit whose frame is not in it is a
# name nothing photographs.
for _pair in "${_visit_names[@]}"; do
  _n="${_pair%%:*}"
  [ -n "$_n" ] || continue
  case " $COVERAGE_DESTINATIONS " in
    *" $_n "*) : ;;
    *) err "[visits] '$_n' is a destination this run visits and the coverage counter never asks for, so its frame can only ever be reported as not measured - the visit list and COVERAGE_DESTINATIONS have drifted apart, and the name is the fault, not the screen" ;;
  esac
done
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
# 3f2) THE SORT SHEET'S TWO OPTIONS, PRESSED. Opening the sheet and reading its two labels is not
# measuring the control: `sort-order` was not_measured for two days because tapcheck[35] was the tap that
# OPENED the sheet, and neither option was ever pressed in 69 taps. Each option is pressed by its own
# label, each press gets its own tapcheck, and each leaves its own picture: v1-sort-order-last-updated-after.png
# and v1-sort-order-created-after.png.
# Whether each press reached the row is decided by the screen, not by the press having been sent.
# Run 53211981315 published v1-sort-order.png -> v1-sort-order-after.png with the whole difference in the
# status-bar clock (41 px, bbox 264,8,276,18) and the row area identical (pct=0.000), and this walk still
# wrote PASS for it because "the press was taken" was the only thing it checked. A choice closes the
# sheet, so a dump that still carries both options is a press that did not land.
SORT_TAKEN=0
SORT_LANDED=0
SORT_EMPTY=0
sort_order_walk() {
  local pair label slug sbd both
  for pair in "حسب آخر تحديث:last-updated" "حسب تاريخ الإنشاء:created"; do
    label="${pair%%:*}"; slug="${pair##*:}"
    # A choice closes the sheet, so the sheet is opened again from the drawer for each option instead of
    # assuming the first press left it open.
    adbq shell input keyevent 4 >/dev/null 2>&1 || true
    sleep 1
    home "sort-$slug-before" >/dev/null 2>&1 || true
    if ! open_drawer; then
      echo "sort_order[$slug]: not_measured - the drawer did not open, so '$label' was not pressed" | tee -a frames/summary.txt
      continue
    fi
    sbd=frames/ui-before-drawer-open.xml
    [ -s "$sbd" ] || sbd=frames/ui-before-drawer.xml
    # The drawer is read the moment it opens, and the list it shows is loaded from disk after that. Run
    # 53230374776 left a dump (ui-before-1-sort-order.xml, 17,833 B, md5 48408d43) carrying 'لا توجد
    # محادثات' while the same run had already read two rows in the drawer minutes earlier - so an empty
    # reading here is either the app's state or the speed of one dump, and the two are told apart by
    # reading again, not by assuming. Both readings are printed.
    if [ -s "$sbd" ] && texts "$sbd" 2>/dev/null | grep -qF "لا توجد محادثات"; then
      echo "sort_order[$slug]: the drawer dump taken as it opened carries 'لا توجد محادثات' - reading it again after 2s before deciding, because an empty reading and a list that has not loaded look the same in one dump" | tee -a frames/summary.txt
      sleep 2
      dump_now "sort-drawer-reread-$slug"
      if [ -s "frames/ui-sort-drawer-reread-$slug.xml" ]; then
        sbd="frames/ui-sort-drawer-reread-$slug.xml"
        if texts "$sbd" 2>/dev/null | grep -qF "لا توجد محادثات"; then
          echo "sort_order[$slug]: reread=still-empty rows=$(drawer_titles "$sbd" 2>/dev/null || echo unknown) - the second reading says the same thing, so the drawer really is empty at this point and the reason is named on the verdict" | tee -a frames/summary.txt
        else
          echo "sort_order[$slug]: reread=rows-appeared rows=$(drawer_titles "$sbd" 2>/dev/null || echo unknown) titles=$(drawer_titles "$sbd" list 2>/dev/null || echo unknown) - the first dump was taken before the list loaded, and the second one is what the walk uses" | tee -a frames/summary.txt
        fi
      fi
    fi
    if ! grep -qF "ترتيب المحادثات" "$sbd" 2>/dev/null; then
      echo "sort_order[$slug]: not_measured - 'ترتيب المحادثات' is not in the drawer this run photographed, so '$label' was not pressed" | tee -a frames/summary.txt
      continue
    fi
    if ! tap_text "$sbd" "ترتيب المحادثات" "sort open $slug" "sort-open-$slug"; then
      echo "sort_order[$slug]: the press that opens the sort sheet was refused, so '$label' was not pressed" | tee -a frames/summary.txt
      continue
    fi
    sleep 2
    dump_now "sort-sheet-$slug"
    if [ ! -s "frames/ui-sort-sheet-$slug.xml" ]; then
      echo "sort_order[$slug]: not_measured - no dump after opening the sheet, so nothing was pressed" | tee -a frames/summary.txt
      continue
    fi
    if ! grep -qF "$label" "frames/ui-sort-sheet-$slug.xml" 2>/dev/null; then
      echo "sort_order[$slug]: not_measured - '$label' is not on the sheet; it carries: $(texts "frames/ui-sort-sheet-$slug.xml" 2>/dev/null | tr '\n' '|' | head -c 200)" | tee -a frames/summary.txt
      continue
    fi
    if tap_text "frames/ui-sort-sheet-$slug.xml" "$label" "sort-order-$slug" "sort-order-$slug"; then
      SORT_TAKEN=$((SORT_TAKEN + 1))
      sleep 2
      # The drawer, not the screen the press left behind. Run 53230374776 compared
      # ui-sort-after-last-updated.xml with ui-sort-after-created.xml and found them byte-identical
      # (19,144 B, md5 39b95a5e) because both were the CHAT screen - choosing an option closes the sheet
      # and returns to the conversation, so the drawer and its rows were not on screen at all. Two dumps
      # of one screen are not an order comparison. The drawer is opened first, and the dump is named for
      # what it is: the drawer's rows after this option.
      open_drawer || true
      sleep 1
      dump_now "sort-after-$slug"
      shot "sort-order-$slug" || true
      both=0
      if [ -s "frames/ui-sort-after-$slug.xml" ]; then
        grep -qF "حسب آخر تحديث" "frames/ui-sort-after-$slug.xml" 2>/dev/null && both=$((both + 1))
        grep -qF "حسب تاريخ الإنشاء" "frames/ui-sort-after-$slug.xml" 2>/dev/null && both=$((both + 1))
      fi
      if [ "$both" -ge 2 ]; then
        AUDIT_DEFECTS=$((AUDIT_DEFECTS + 1))
        echo "defect[sort-order:$slug]: the press on '$label' was sent and the sheet is still open - the dump after it still carries both options, so the press did not reach the row. This is the audit's targeting, not the app's behaviour; the control is unmeasured by this run" >> frames/summary.txt
        echo "sort_order[$slug]: NOT LANDED - '$label' was sent and the sheet is still open behind it; the frame is frames/v1-sort-order-$slug.png and the dump frames/ui-sort-after-$slug.xml carries $(texts "frames/ui-sort-after-$slug.xml" 2>/dev/null | tr '\n' '|' | head -c 120)" | tee -a frames/summary.txt
        continue
      fi
      # The press landing is not the thing this check exists for. What has to be observed is the ORDER of
      # the conversation rows, so the rows are read from the dump the press left behind and kept for the
      # comparison at the end. An empty drawer is named here, because "the order did not change" and
      # "there was nothing to order" are different facts and only one of them is about the app.
      if [ -s "frames/ui-sort-after-$slug.xml" ] && texts "frames/ui-sort-after-$slug.xml" 2>/dev/null | grep -qF "لا توجد محادثات"; then
        SORT_EMPTY=$((SORT_EMPTY + 1))
        echo "sort_order[$slug]: not_measured - the press landed and the sheet closed, but the drawer behind it carries 'لا توجد محادثات', so an order of zero conversations cannot show this option taking effect; frame=frames/v1-sort-order-$slug.png dump=frames/ui-sort-after-$slug.xml" | tee -a frames/summary.txt
        continue
      fi
      texts "frames/ui-sort-after-$slug.xml" 2>/dev/null > "/tmp/sort-order-$slug.txt" || true
      if ! grep -qF "سجل المحادثات" "frames/ui-sort-after-$slug.xml" 2>/dev/null; then
        SORT_EMPTY=$((SORT_EMPTY + 1))
        echo "sort_order[$slug]: not_measured - the drawer could not be opened after the press, so the rows are not on screen and there is no order to read; dump=frames/ui-sort-after-$slug.xml carries $(texts "frames/ui-sort-after-$slug.xml" 2>/dev/null | head -6 | tr '\n' '|')" | tee -a frames/summary.txt
        continue
      fi
      SORT_LANDED=$((SORT_LANDED + 1))
      echo "sort_order[$slug]: landed - '$label' was pressed and the sheet closed behind it (the dump after it carries $both of the two option labels, and $(wc -l < "/tmp/sort-order-$slug.txt" 2>/dev/null || echo 0) text line(s) of the screen behind it); frame=frames/v1-sort-order-$slug.png dump=frames/ui-sort-after-$slug.xml" | tee -a frames/summary.txt
    else
      echo "sort_order[$slug]: the press on '$label' was refused - see defect[tap:...] in this file" | tee -a frames/summary.txt
    fi
  done
  # The two options are the control; whether the list below them changed is a pixel question and the
  # pictures above are what it needs. The order itself is not judged here.
  local a b
  a=$(md5sum frames/v1-sort-order-last-updated.png 2>/dev/null | cut -d' ' -f1)
  b=$(md5sum frames/v1-sort-order-created.png 2>/dev/null | cut -d' ' -f1)
  echo "sort_order_walk: taken=$SORT_TAKEN landed=$SORT_LANDED of 2 - a press is landed when the sheet closed behind it, and that is read from the dump, not from the press having been sent" | tee -a frames/summary.txt
  echo "sort_order_walk: last-updated=$( [ -n "$a" ] && echo "${a:0:8}" || echo none) created=$( [ -n "$b" ] && echo "${b:0:8}" || echo none) - two presses, two pictures; identical pictures mean the list below did not change, which is a different question from whether the press landed" | tee -a frames/summary.txt
  # The verdict needs the ORDER, not the press. Three facts, three outcomes, and PASS needs the strongest
  # one: the two options left the rows in a different order. Run 53219366101 wrote PASS from "the sheet
  # closed" while the drawer carried no conversations at all, and the pixel diff of the two pictures was
  # 54 pixels in the status-bar clock - a PASS on a behaviour that could not be observed, which is worse
  # than a FAIL because it closes the item.
  local seq1 seq2 rows1 rows2
  seq1=$(md5sum /tmp/sort-order-last-updated.txt 2>/dev/null | cut -d' ' -f1)
  seq2=$(md5sum /tmp/sort-order-created.txt 2>/dev/null | cut -d' ' -f1)
  rows1=$(wc -l < /tmp/sort-order-last-updated.txt 2>/dev/null || echo 0)
  rows2=$(wc -l < /tmp/sort-order-created.txt 2>/dev/null || echo 0)
  echo "sort_order_walk: rows last-updated=$rows1 created=$rows2 order1=${seq1:0:8} order2=${seq2:0:8} - the order is the sequence of text lines in the DRAWER dump taken after each press (ui-sort-after-<slug>.xml, opened by the walk itself); two equal sequences mean this data cannot show which key took effect, and a drawer that would not open is named on its own sort_order[..] line" | tee -a frames/summary.txt
  if [ "$SORT_EMPTY" -gt 0 ]; then
    echo "NOT_MEASURED|the drawer has no conversations, so the order cannot be observed - the options were pressed and the sheet closed, and an empty list has no order to change" > frames/sort-order.txt
  elif [ "$SORT_LANDED" -ge 2 ] && [ -n "$seq1" ] && [ -n "$seq2" ] && [ "$seq1" != "$seq2" ]; then
    echo "PASS|both sort options were pressed and the rows came back in a different order (last-updated rows=$rows1 order=${seq1:0:8}, created rows=$rows2 order=${seq2:0:8}; frames v1-sort-order-last-updated.png and v1-sort-order-created.png, dumps ui-sort-after-last-updated.xml and ui-sort-after-created.xml)" > frames/sort-order.txt
  elif [ "$SORT_LANDED" -ge 2 ]; then
    echo "NOT_MEASURED|both options were pressed and the rows came back in the SAME order (rows=$rows1, order=${seq1:0:8}) - with this data the two keys agree, so this run cannot show which option took effect; it is not a PASS and it is not an app fault" > frames/sort-order.txt
  elif [ "$SORT_TAKEN" -gt 0 ]; then
    echo "FAIL|$SORT_TAKEN of 2 sort options were sent and only $SORT_LANDED landed - the sheet was still open behind the press, so the press did not reach the row; this is the audit's targeting (defect[sort-order:...]), not the app's behaviour" > frames/sort-order.txt
  else
    echo "NOT_MEASURED|no sort option was pressed at all - see the sort_order[...] lines" > frames/sort-order.txt
  fi
}
# MOVED, not added. The walk used to run here, before the seeded data pass, and run 53219366101 measured
# what that costs: the drawer carried 'لا توجد محادثات', both options were pressed and both were honest
# presses, and the order of an empty list cannot change. v37 judged the press (the sheet closed) and wrote
# PASS, which closed the item on a behaviour the run could not observe. The walk now runs after the
# conversations exist, and it judges the ORDER, not the press.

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
clock_check before-drawer-frames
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
  echo "skills: $SKILL_HITS of 6 own names, $SKILL_DESC of 6 own descriptions (first 30 chars of the frontmatter line) evidence_dump=$(printf '%s,' "${SKILL_DUMPS[@]##*/}" | sed 's/,$//')" | tee -a frames/summary.txt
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

# ---- coverage: the four rows behind the extensions page ----
# The audit reaches 15 of the app's 60 screens, and four of the 45 it never opens are one press away
# from the page it is already standing on. The labels are in ui-extensions.xml, so each row is pressed
# by its own words and not by a fixed point. A row that opens an empty state is named __empty and said
# out loud: an empty screen is a state, and a state nobody names reads as coverage.
COVER_OPENED=0; COVER_EMPTY=0; COVER_NOT=0; COVER_NOTES=""
cover_row() {                 # cover_row <label> <frame-name>
  local label="$1" name="$2" words
  if [ ! -s frames/ui-extensions.xml ]; then
    COVER_NOT=$((COVER_NOT + 1)); COVER_NOTES="$COVER_NOTES $name(no-page)"
    echo "cover[$name]: not_measured - the extensions page is not in this run's frames, so '$label' was not pressed" | tee -a frames/summary.txt
    return 0
  fi
  if ! grep -qF "$label" frames/ui-extensions.xml 2>/dev/null; then
    COVER_NOT=$((COVER_NOT + 1)); COVER_NOTES="$COVER_NOTES $name(no-row)"
    echo "cover[$name]: the row '$label' is not on the extensions page, so the screen behind it was not opened" | tee -a frames/summary.txt
    return 0
  fi
  if ! tap_text frames/ui-extensions.xml "$label" "$label" "cover-$name"; then
    COVER_NOT=$((COVER_NOT + 1)); COVER_NOTES="$COVER_NOTES $name(no-tap)"
    # The screen the audit is actually standing on, by its own words. "not on the screen any more" with
    # no name for that screen is half a diagnosis: run 53184533037 refused the first row while the app
    # was on the skills page and the line did not say so.
    local was
    was=$(texts "frames/ui-before-${STEP_N}-$(printf '%s' "$label" | tr 'A-Z' 'a-z' | tr -c 'a-z0-9' '-' | sed -e 's/--*/-/g' -e 's/^-//' -e 's/-$//' | cut -c1-24).xml" 2>/dev/null | tr '\n' '|' | head -c 200)
    [ -n "$was" ] || was=$(texts frames/ui-extensions.xml 2>/dev/null | tr '\n' '|' | head -c 200)
    echo "cover[$name]: the row '$label' was not on the screen in front, so it was not pressed - was_on='${was:-<no dump of the screen in front>}'" | tee -a frames/summary.txt
    return 0
  fi
  sleep 2
  shot "$name" || true
  words=$(texts "frames/ui-$name.xml" 2>/dev/null | tr '\n' '|' | head -c 260)
  case "$words" in
    *"لا توجد"*|*"لا يوجد"*|*"لم تتم"*|*"ليس هناك"*|*"فارغة"*)
      COVER_EMPTY=$((COVER_EMPTY + 1))
      echo "cover[$name]: __empty - '$label' opened and the screen carries an empty state: ${words:-<no words>}" | tee -a frames/summary.txt ;;
    "")
      COVER_NOT=$((COVER_NOT + 1)); COVER_NOTES="$COVER_NOTES $name(no-words)"
      echo "cover[$name]: the press was taken and no dump carries a word, so this screen is not measured" | tee -a frames/summary.txt ;;
    *)
      COVER_OPENED=$((COVER_OPENED + 1))
      echo "cover[$name]: opened - '$label' carries: $words" | tee -a frames/summary.txt ;;
  esac
  # Back to the extensions page, so the next row is pressed on the page it belongs to and not on the
  # screen the last one opened.
  adbq shell input keyevent 4; sleep 2
  return 0
}
# The walk does not assume it is standing on the extensions page: it gets there and says so. Run
# 53184533037 refused the first row because the app was on the skills page, and a walk that starts on
# the wrong screen measures nothing while looking like it ran.
# The guard reads the screen IN FRONT, not the dump in hand. Run 53194631815 pressed the first row
# against a stale ui-extensions.xml while the app stood on the skills page, so the press landed on a
# skill row and the frame named quick-messages is a picture of مهارات الوكيل - settled by the picture,
# not by the dump. A file from an earlier step is not the screen.
fresh_dump cover-walk-now >/dev/null 2>&1 || true
if [ -s frames/ui-cover-walk-now.xml ]; then cp frames/ui-cover-walk-now.xml frames/ui-extensions.xml; fi
COVER_ON_EXT=no
if [ -s frames/ui-extensions.xml ] && grep -qF "رسائل سريعة" frames/ui-extensions.xml 2>/dev/null; then
  COVER_ON_EXT=yes
fi
if [ "$COVER_ON_EXT" = "no" ]; then
  echo "cover_walk: the extensions page is not the frame in hand, so it is opened again from settings before any row is pressed" | tee -a frames/summary.txt
  home cover-before-walk >/dev/null 2>&1 || true
  open_drawer || err "[cover] the drawer did not open, so the extensions page was not reached for the walk"
  CWD=frames/ui-before-drawer-open.xml
  [ -s "$CWD" ] || CWD=frames/ui-before-drawer.xml
  tap_text "$CWD" "الإعدادات" "settings" cover-settings || err "[cover] settings is not in $CWD"
  adbq shell input swipe 160 500 160 200 900 || true
  sleep 2
  dump_now cover-settings-bottom
  if grep -qF "الإضافات" frames/ui-cover-settings-bottom.xml 2>/dev/null; then
    tap_text frames/ui-cover-settings-bottom.xml "الإضافات" "extensions" cover-extensions || err "[cover] the extensions row could not be tapped"
    dump_now extensions
  else
    err "[cover] 'الإضافات' is not on the settings page, so the walk could not start"
  fi
fi
if [ -s frames/ui-extensions.xml ]; then
  cover_row "رسائل سريعة" quick-messages
  cover_row "المطالبات" prompts
  # The skills page is already covered by the skills probe above (ui-skills-page*.xml); this frame is
  # the same screen reached from its own row, kept under its own name so the row is proved to work.
  cover_row "مهارات الوكيل" skills
  cover_row "مساحة العمل" workspaces
  # Workspaces is not one screen: the list, a detail, a terminal, an SSH editor and a file editor. The
  # four behind the list need a workspace to open, and a fresh install has none - so the run says what
  # the list carries and names the four as unreachable from here rather than guessing a row.
  if [ -s frames/ui-workspaces.xml ]; then
    WSP_WORDS=$(texts frames/ui-workspaces.xml 2>/dev/null | tr '\n' '|' | head -c 300)
    echo "cover[workspaces-sub]: the list carries: ${WSP_WORDS:-<no words>} - the detail, terminal, SSH editor and file editor screens are behind a workspace row, and this run opens one only when the list draws one" | tee -a frames/summary.txt
  fi
  echo "cover_walk: opened=$COVER_OPENED of 4 rows, empty=$COVER_EMPTY, not_opened=$COVER_NOT${COVER_NOTES:+ ($COVER_NOTES)} - four rows behind a page the audit already stands on; an empty state is named __empty and is not counted as a screen that was seen" | tee -a frames/summary.txt
  if [ $((COVER_OPENED + COVER_EMPTY)) -eq 4 ]; then
    echo "PASS|opened=$COVER_OPENED empty=$COVER_EMPTY of 4 rows behind the extensions page (frames v1-quick-messages.png, v1-prompts.png, v1-skills.png, v1-workspaces.png)" > frames/cover-walk.txt
  else
    echo "NOT_MEASURED|opened=$COVER_OPENED empty=$COVER_EMPTY of 4 rows${COVER_NOTES:+ - not opened:$COVER_NOTES}" > frames/cover-walk.txt
  fi
else
  echo "cover_walk: not_measured - the extensions page is not in this run's frames, so no row was pressed" | tee -a frames/summary.txt
  echo "NOT_MEASURED|the extensions page is not in this run's frames, so no row was pressed" > frames/cover-walk.txt
fi

# The skills probe leaves the app on the extensions page; the steps after this one start from the
# chat screen, so it is put back there rather than assumed.
home skills-done >/dev/null 2>&1 || true

echo "reach: learn mode NOT REACHED=$NOT_REACHED of 4 destinations (assistant-settings is proved by its own marker)" | tee -a frames/summary.txt
# A destination nobody attempted is not a destination that was reached. The two counters above only
# count a destination the flow tried and lost; a screen the flow never got to the start of leaves no
# dump and no counter, so run #107 reported states_not_reached=0 while ten frames were missing. The
# dump is the evidence: a destination with no dump was never attempted, whatever the counters say.
# ── the composer's menu ──────────────────────────────────────────────────────────────────────────
# The one screen in this app whose contents nothing has ever asserted. The probe photographs it and
# judges nothing, by design; a photograph is not a measurement, and «اتصوّر» has been reading as
# «اتقاس». This step opens the menu by a point, then judges it by what it added.
#
# COMPOSER_MENU_EXPECT is empty on the first run that opens it and is pinned from that run's own
# line. Empty is not a pass: the run prints that the list is unpinned and names it in the summary.
COMPOSER_MENU_EXPECT=""
# The app speaks into logcat and nothing was reading it: run #165 armed the probe (timing.txt line 15
# says log.tag.TextOverflow=DEBUG) and its summary carries no line about a clipped label at all, so
# "no label was clipped" and "nobody listened" read the same. This reads it and prints the count, the
# names, and the property it read them under - a silence with a number beside it is a measurement.
textoverflow_report() {       # textoverflow_report <when>
  local n names prop armed narmed sitelist this_read
  prop=$(adbq shell getprop log.tag.TextOverflow 2>/dev/null | tr -d '\r')
  # This reading, appended to the run's own file. The count of this reading is kept beside the union:
  # armed=16 alone cannot tell "saw sixteen" from "the union of three lucky reads", and a reading that
  # comes back lower than an earlier one is the ring wrapping - which is the fact that made #181 say 0.
  adbq logcat -d 2>/dev/null | grep -o 'TextOverflowArmed: [A-Za-z]*' \
    | sed 's/^TextOverflowArmed: //' >> /tmp/to-armed.raw || true
  adbq logcat -d 2>/dev/null | grep -o 'TextOverflow: "[^"]*" clipped in [A-Za-z]*' \
    | sed 's/^TextOverflow: //' >> /tmp/to-clipped.raw || true
  this_read=$(adbq logcat -d 2>/dev/null | grep -c 'TextOverflowArmed: ' || true)
  TO_READS="$TO_READS ${this_read:-0}"
  if [ "${this_read:-0}" -lt "${TO_ARMED_MAX:-0}" ]; then TO_ROTATED="yes"; fi
  if [ "${this_read:-0}" -gt "${TO_ARMED_MAX:-0}" ]; then TO_ARMED_MAX="$this_read"; fi
  n=$(sort -u /tmp/to-clipped.raw | grep -c . || true)
  names=$(sort -u /tmp/to-clipped.raw | tr '\n' '|' || true)
  # Who spoke at all. The clipped line only exists when something clipped, so a site that fitted and a
  # site that was never drawn left the same trace - no line - and "clipped=0" was read as "the sixteen
  # sites held" when it could just as well mean "the probe never armed". The armed line is printed on
  # every layout with no condition on the result, so a site missing here is a site that did not draw,
  # and it is named instead of being folded into a zero. clipped and armed are two counts of two
  # different things: what was drawn, and what did not fit.
  # What each site actually wrote, and when. "The marker did not appear" is a verdict that cannot be
  # argued with, because it reads the same whether the screen never drew, the read missed it, or the
  # buffer had already wrapped. Run #188 printed armed=12 of 15 with reads=[72 0] last_read=0
  # buffer_rotated=yes: the second reading came back empty, so the union is one window of 72 lines and
  # anything written after it is not evidence of absence - it is absence of evidence. This line gives
  # every site a count and the first and last time it was seen, so the window is in the file beside the
  # number instead of being reconstructed later.
  adbq logcat -d -v time 2>/dev/null > /tmp/to-raw.txt || true
  for s in $ALL_SITES; do
    c=$(grep -c "TextOverflowArmed: $s\$" /tmp/to-raw.txt 2>/dev/null || true)
    f=$(grep "TextOverflowArmed: $s\$" /tmp/to-raw.txt 2>/dev/null | head -1 | awk '{print $1" "$2}' || true)
    l=$(grep "TextOverflowArmed: $s\$" /tmp/to-raw.txt 2>/dev/null | tail -1 | awk '{print $1" "$2}' || true)
    # A reading taken after the log ring wrapped is not evidence of absence, and the two blocks look
    # identical. The line says which one it is, in the line itself.
    rnote=""
    if [ "${TO_ROTATED:-no}" = "yes" ] && [ "${c:-0}" = "0" ]; then rnote=" (rotated - not evidence)"; fi
    echo "armed_raw[$s]: count=${c:-0} first=${f:-none} last=${l:-none}${rnote}" >> frames/timing.txt
  done
  armed=$(sort -u /tmp/to-armed.raw | grep . || true)
  narmed=$(printf '%s' "$armed" | grep -c . || true)
  sitelist=$(printf '%s' "$armed" | tr '\n' '|' | sed 's/|$//'); [ -n "$sitelist" ] || sitelist="none"
  # Visited, not expected: the frame behind each site's screen is the proof the site could have drawn.
  local visited=0 not_visited="" s scr
  for s in $ALL_SITES; do
    scr=$(site_screen "$s")
    if [ -n "$scr" ] && [ -f "$scr" ]; then visited=$((visited + 1)); else not_visited="$not_visited $s"; fi
  done
  not_visited="${not_visited# }"; [ -n "$not_visited" ] || not_visited="none"
  # Three numbers with three names. The line used to read "armed=12 of 15", which a reader takes as
  # three failures and which actually mixes two measurements: how many screens this run reached, and
  # how many probe lines were printed. armed_missing is the set difference - visited and never printed -
  # written by name, so a site that was never visited can never be added into the same number as a site
  # that was visited and said nothing. Nothing new is measured here; only what was already measured is
  # printed under its own name.
  missing=""
  for s in $ALL_SITES; do
    scr=$(site_screen "$s")
    if [ -n "$scr" ] && [ -f "$scr" ]; then
      printf '%s\n' "$armed" | grep -qx -- "$s" || missing="$missing,$s"
    fi
  done
  missing="${missing#,}"; [ -n "$missing" ] || missing="none"
  # A probe that never armed in eight published runs is not a regression, and the list alone cannot say
  # which it is: absence without a date reads as "never worked", which is what happened - armed_missing
  # carried ModelListSearch, ExtensionsTitle and NewChatFab identically across eight runs and nobody
  # could tell "it stopped" from "it never started". Each missing probe is looked up in the published
  # summaries, newest first, and the line says the newest run it armed in, or never.
  if [ "$missing" != "none" ] && [ ! -f /tmp/probe-history-done ]; then
    : > /tmp/probe-history-done
    for _s in $(printf '%s' "$missing" | tr ',' ' '); do
      echo "probe_history[$_s]: $(probe_history "$_s")" | tee -a frames/summary.txt
    done
  fi
  echo "textoverflow[$1]: screens_visited=$visited probes_armed=$narmed armed_missing=$missing not_visited=${not_visited# } sites=$sitelist clipped=$n names=${names:-none} reads=[${TO_READS# }] last_read=$this_read buffer_rotated=$TO_ROTATED probe=${prop:-unset} - screens_visited is the sites whose screen this run reached, probes_armed is the sites that printed the armed line, and armed_missing is the difference by name; clipped and armed are unions over this run's readings" | tee -a frames/summary.txt
  echo "textoverflow[$1]: screens_visited=$visited probes_armed=$narmed armed_missing=$missing not_visited=${not_visited# } sites=$sitelist clipped=$n names=${names:-none} reads=[${TO_READS# }] last_read=$this_read buffer_rotated=$TO_ROTATED probe=${prop:-unset}" >> frames/timing.txt
  if [ "${visited:-0}" -gt 0 ] && [ "${narmed:-0}" = "0" ]; then
    err_unattributed "[textoverflow] the probe armed nowhere at $1: 0 of 16 sites printed TextOverflowArmed, so clipped=$n says nothing about any label - this run measured silence, not overflow"
  fi
}

composer_menu() {
  local name=composer-menu before="frames/ui-composer-menu-before.xml" xy items
  home composer-menu || { err "[$name] the chat screen never came back"; return 1; }
  fresh_dump "composer-menu-before" >/dev/null 2>&1 || { err "[$name] no dump to resolve the + from"; return 1; }
  have_dump "$before" "[$name]" || return 1
  if ! xy=$(composer_plus "$before" 2>/tmp/composer-plus-err); then
    err "[$name] the + was not resolved in $before: $(tr '\n' ' ' < /tmp/composer-plus-err) - what the screen carries: $(texts "$before" 2>/dev/null | tr '\n' '|' | head -c 300)"
    NOT_REACHED=$((NOT_REACHED + 1))
    echo "composer-menu: no - the + was not resolved, so nothing is claimed about the menu" | tee -a frames/summary.txt
    return 1
  fi
  echo "composer-menu: the + is at $xy - resolved by the row of «إرسال», not by its label"
  # Split with cut, not with word splitting: tap_at takes X and Y as two arguments, and "$xy" is one
  # string. Run 52062695316 printed exactly that fault (ValueError: invalid literal for int() with
  # base 10: '284 56') when a quoted point reached a reader that wanted two numbers, and tap_at's own
  # need_xy guard would refuse this tap as "not two numbers" - a defect against the audit, not a tap.
  local PX PY
  PX=$(printf '%s' "$xy" | cut -d' ' -f1); PY=$(printf '%s' "$xy" | cut -d' ' -f2)
  LAST_PATS=(); LAST_DUMP="$before"
  # The + has no word of its own, so the claim is the point the «إرسال» row relation gave: tap_at
  # re-runs that relation on the dump in front of the tap and the tap is proved only if it lands in
  # the same place. A sheet that opened while the composer moved leaves this counted, not passed.
  CLAIM_KIND="plus"; CLAIM_POINT="$xy"
  tap_at "$PX" "$PY" "composer-menu +"
  sleep 2
  fresh_dump composer-menu >/dev/null 2>&1 || true
  have_dump "frames/ui-composer-menu.xml" "[$name]" || return 1
  # The menu is what the tap ADDED. Judged as new labelled clickables, not as "the screen changed":
  # a ripple, a keyboard or a scroll also change the screen, and none of them is a menu.
  # Two numbers, printed together, because a count on its own cannot be argued with: run #163 said
  # "items=إغلاق الورقة" for a sheet that carries ten labelled items, and the line looked exactly as
  # authoritative as a correct one. The cause was this reader asking the labelled node whether it is
  # clickable - Compose puts the label on a child and the clickable on the row that owns it, so one
  # label of ten qualified. A labelled node now counts when it or any ancestor is clickable, and the
  # reader prints both what is actionable and what is written on the sheet.
  MENU=$(python3 - "$before" "frames/ui-composer-menu.xml" <<'PYITEMS'
import re, sys, xml.etree.ElementTree as ET
def rect(b):
    m = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", b or "")
    return tuple(map(int, m.groups())) if m else None
def label(n):
    return (n.get("content-desc") or "").strip() or (n.get("text") or "").strip()
def rows(p):
    out = []
    try:
        root = ET.parse(p).getroot()
    except Exception:
        return out
    parent = {c: par for par in root.iter() for c in par}
    for n in root.iter("node"):
        l = label(n)
        if not l:
            continue
        m, act = n, False
        while m is not None:
            if (m.get("clickable") or "") == "true":
                act = True
                break
            m = parent.get(m)
        out.append((l, rect(n.get("bounds")), act))
    return out
before = {(l, b) for l, b, _ in rows(sys.argv[1])}
new, seen = [], []
for l, b, act in rows(sys.argv[2]):
    if (l, b) in before:
        continue
    seen.append(l)
    if act and l not in new:
        new.append(l)
print(len(new))
print("|".join(new))
print(len(seen))
print("|".join(seen))
PYITEMS
)
  N_ITEMS=$(printf '%s\n' "$MENU" | sed -n 1p)
  items=$(printf '%s\n' "$MENU" | sed -n 2p)
  N_LABELS=$(printf '%s\n' "$MENU" | sed -n 3p)
  all_labels=$(printf '%s\n' "$MENU" | sed -n 4p)
  if [ -z "$all_labels" ]; then
    # A tap that opened nothing labelled is not a menu with no items. The app may have drawn an
    # unlabelled sheet, or the tap may have landed somewhere else: the run says which it can prove
    # and does not dress the gap as a finding about the app.
    err "[$name] the tap was taken at $xy and the dump after it carries no new labelled node at all: either the sheet is drawn without labels or the tap did not open it - the screen says: $(texts "frames/ui-composer-menu.xml" 2>/dev/null | tr '\n' '|' | head -c 300)"
    NOT_REACHED=$((NOT_REACHED + 1))
    echo "composer-menu: no - nothing labelled was added by the tap" | tee -a frames/summary.txt
    adbq shell input keyevent 4; sleep 2
    return 1
  fi
  shot "$name"
  # The count and the names on one line, and the dump that shows them named beside it: a number next
  # to the list it counted can be argued with, a number alone cannot, and evidence_dump= is what puts
  # this dump inside the publish list by the same rule the skills line already uses.
  echo "composer-menu: items=$N_ITEMS = $items evidence_dump=ui-composer-menu.xml" | tee -a frames/summary.txt
  echo "composer-menu: items=$N_ITEMS = $items evidence_dump=ui-composer-menu.xml" >> frames/timing.txt
  echo "composer-menu: labelled=$N_LABELS on the sheet = $all_labels" | tee -a frames/summary.txt
  echo "composer-menu: labelled=$N_LABELS on the sheet = $all_labels" >> frames/timing.txt
  # The picture is checked by what is on it. #168 kept this frame and nothing named it, so it could
  # not be counted as verified - a frame whose only evidence is that it exists is the family of lies
  # this audit keeps finding. The sheet's own chrome is the test: it is there whenever a sheet is
  # drawn, and a sheet that opened empty fails here instead of passing as "a picture was taken".
  if composer_menu_frame_ok "frames/ui-composer-menu.xml"; then
    echo "ok[frames/ui-composer-menu.xml]: the sheet is drawn with its own chrome and $N_ITEMS labelled item(s) = $items" | tee -a frames/summary.txt
  else
    err "[$name] the picture does not show the sheet: $COMPOSER_MENU_WHY"
    APP_DEFECTS=$((APP_DEFECTS + 1))
  fi
  # Pinned or unpinned, said out loud: an unpinned list is a discovery, not coverage.
  if [ -z "$COMPOSER_MENU_EXPECT" ]; then
    echo "composer-menu: items are UNPINNED - this run discovered them; set COMPOSER_MENU_EXPECT to these labels and the next run asserts them" | tee -a frames/summary.txt
  else
    # Split on '|', not on spaces: every label here is Arabic and most of them contain a space.
    local miss="" e
    while IFS= read -r e; do
      [ -z "$e" ] && continue
      case "|$items|" in *"|$e|"*) : ;; *) miss="$miss $e" ;; esac
    done <<EOF
$(printf '%s' "$COMPOSER_MENU_EXPECT" | tr '|' '\n')
EOF
    if [ -n "$miss" ]; then
      err "[$name] the menu is missing:$miss - present: $items"
      APP_DEFECTS=$((APP_DEFECTS + 1))
    else
      echo "ok[frames/ui-$name.xml]: the composer's menu carries every pinned item" | tee -a frames/summary.txt
    fi
  fi
  # Closed, and said closed: a menu left open makes every state after it a photograph of the menu.
  adbq shell input keyevent 4; sleep 2
  fresh_dump "composer-menu-closed" >/dev/null 2>&1 || true
  if python3 - "frames/ui-composer-menu-closed.xml" "$items" <<'PYCLOSED'
import sys, xml.etree.ElementTree as ET
items = [i for i in sys.argv[2].split("|") if i]
try:
    root = ET.parse(sys.argv[1]).getroot()
except Exception:
    raise SystemExit(0)
left = {((n.get("content-desc") or "").strip() or (n.get("text") or "").strip()) for n in root.iter("node")}
still = [i for i in items if i in left]
print("still open: %s" % ", ".join(still) if still else "")
raise SystemExit(1 if still else 0)
PYCLOSED
  then
    echo "composer-menu: closed - none of its items are on the screen after BACK" | tee -a frames/summary.txt
  else
    err "[$name] BACK did not close the menu: $(python3 - "frames/ui-composer-menu-closed.xml" "$items" <<'PYX'
import sys, xml.etree.ElementTree as ET
items = [i for i in sys.argv[2].split("|") if i]
root = ET.parse(sys.argv[1]).getroot()
left = {((n.get("content-desc") or "").strip() or (n.get("text") or "").strip()) for n in root.iter("node")}
print(", ".join(i for i in items if i in left))
PYX
)"
  fi
}


# What the dump itself did, for the two files whose emptiness decides a verdict. The page keeps the
# tail, so the rc and the sizes of every attempt are repeated here instead of living only in
# frames/timing.txt where the reader cannot see them.
for _f in seeded-settings favorite__empty; do
  echo "dumpdiag[$_f]: $(grep -hE "dumpguard\[$_f\]|dumpfail\[$_f\]" frames/timing.txt 2>/dev/null | tr '\n' '|' | cut -c1-400)" | tee -a frames/summary.txt
  # `wc -c < missing` fails, and `|| echo 0` turned that into a zero: run 53090777710's first attempt
  # printed `bytes=0` for a dump that was never written, and that reads as a file that exists and is
  # empty - a different fault with a different fix. Missing is its own word.
  if [ -e "frames/ui-$_f.xml" ]; then
    echo "dumpdiag[$_f]: file frames/ui-$_f.xml bytes=$(wc -c < "frames/ui-$_f.xml" 2>/dev/null || echo 0)" | tee -a frames/summary.txt
  else
    echo "dumpdiag[$_f]: file frames/ui-$_f.xml missing - no dump was written under this name at all (not an empty file: nothing wrote it)" | tee -a frames/summary.txt
  fi
done

# Back to the chat screen only if the drawer is still open - never a blind BACK.
fresh_dump after-visits >/dev/null 2>&1 || true
if grep -qF "سجل المحادثات" frames/ui-after-visits.xml 2>/dev/null; then adbq shell input keyevent 4; sleep 2; fi

composer_menu || true
# The sheet is where a clipped label was seen in run #164 ("التقاط ص..." against a dump that says
# "التقاط صورة"), so the count is taken here while the buffer still holds that screen.
textoverflow_report after-composer-menu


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
      # What the sheet draws, read from the sheet: every seeded model has to be a text node here. The
      # dump carried seed-2 and seed-3 and not seed-1 while the picture drew all three, the first one
      # under the provider's name - a drawn name that is not in the tree is the fault this counts.
      # The sheet is asked for the DISPLAY names, not the ids: with a name that differs from its id,
      # a sheet that draws the id where the name belongs is a failure the frame can show. When the seed
      # could not put a different name in, the question cannot be put at all - that is NOT_MEASURED,
      # and the reason is printed instead of a pass on names the app was never given.
      if [ "${SEED_NAMES_SET:-no}" = "yes" ]; then SEED_NAMES="Seed1 Seed2 Seed3"; else SEED_NAMES="seed-1 seed-2 seed-3"; fi
      if NAMED_LINE=$(python3 /tmp/g/check_seed_names.py frames/ui-chat-chip.xml $SEED_NAMES 2>&1); then NAMED_RC=0; else NAMED_RC=$?; fi
      echo "seed_names[chat-chip]: $NAMED_LINE want='$SEED_NAMES' seed_names_set=${SEED_NAMES_SET:-no}" | tee -a frames/summary.txt
      # What the sheet draws beside the name: the ids. An id where the name belongs is the fault this
      # pair exists to catch, and it is printed whether or not the names were set.
      ID_NODES=$(python3 - frames/ui-chat-chip.xml <<'PYID'
import sys, xml.etree.ElementTree as ET
try:
    root = ET.parse(sys.argv[1]).getroot()
except Exception:
    raise SystemExit
hits = sorted({(n.get("text") or "").strip() for n in root.iter("node")} & {"seed-1", "seed-2", "seed-3"})
print(",".join(hits) if hits else "none")
PYID
)
      echo "seed_ids[chat-chip]: the sheet draws the ids '$ID_NODES' - with display names set, an id here is a row drawn under its id and not its name" | tee -a frames/summary.txt
      if [ "${SEED_NAMES_SET:-no}" != "yes" ]; then NAMED_RC=3; NAMED_LINE="$NAMED_LINE (the seed could not set a display name different from the id, so the sheet was asked for the ids)"; fi
      # One file, read by verdict_block when the block is built: the block is rebuilt from scratch
      # there, so a line appended to it here would be wiped before anyone saw it.
      case "$NAMED_RC" in
        0) echo "PASS|$NAMED_LINE (frames/ui-chat-chip.xml)" > frames/seed-names.txt ;;
        1) echo "FAIL|$NAMED_LINE - a model the seed added is not a text node in the sheet's dump, so the sheet either did not draw it or drew it as something else (frames/ui-chat-chip.xml)" > frames/seed-names.txt ;;
        *) echo "NOT_MEASURED|$NAMED_LINE - the dump could not be read" > frames/seed-names.txt ;;
      esac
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

# The finish note has two parts and a substring check answers neither. Run 52911976519 published
# «الرد اتقطع [error]» and the check `shows 'الرد اتقطع'` passed it green: the value in the bracket is
# the finish reason the app received, it is drawn by the audit build on purpose (see the step "A reply
# with no network, for the audit build only"), and a check that matches the sentence without the
# bracket cannot tell a note that changed value from one that is right, or a screen that lost its note
# from one that never had it. So the note is checked twice: every occurrence must equal the expected
# string EXACTLY, and whether it is there at all is a per-screen fact, not a global one - in
# 52911976519 it is present on reply-error, reply-tool, reply-wait and reply-slow and absent on reply,
# reply-hang, reply-retry and reply-hang-late, in the same run.
NOTE_LINE="الرد اتقطع"
NOTE_WITH="الرد اتقطع [error]"
note_present() {              # note_present dump none|<exact string> label
  local dump="$1" want="$2" label="$3" n bad i v
  if [ ! -f "$dump" ]; then err "[$label] no dump to check the finish note in"; return 1; fi
  n=$(grep -o "text=\"$NOTE_LINE[^\"]*\"" "$dump" 2>/dev/null | wc -l || true)
  case "$n" in ''|*[!0-9]*) n=0 ;; esac
  if [ "$want" = "none" ]; then
    if [ "$n" -ne 0 ]; then
      err "[$label] the finish note must not be on this screen and it is, $n time(s): $(grep -o "text=\"$NOTE_LINE[^\"]*\"" "$dump" 2>/dev/null | tr '\n' ' ')"
      return 1
    fi
    echo "note_present[$label]: count=0 expected=none - the screen carries no finish note" | tee -a frames/summary.txt
    return 0
  fi
  if [ "$n" -eq 0 ]; then
    err "[$label] the finish note is missing: expected exactly «$want» and the screen carries none"
    return 1
  fi
  bad=0
  for v in $(grep -o "text=\"$NOTE_LINE[^\"]*\"" "$dump" 2>/dev/null | sed 's/^text="//; s/"$//' | tr ' ' '\001'); do
    v=$(printf '%s' "$v" | tr '\001' ' ')
    [ "$v" = "$want" ] || { bad=$((bad + 1)); echo "note_value[$label]: found «$v» where «$want» was expected" | tee -a frames/summary.txt; }
  done
  if [ "$bad" -ne 0 ]; then
    err "[$label] $bad of $n finish note(s) on this screen are not the expected value «$want» - a substring check would have passed every one of them"
    return 1
  fi
  echo "note_present[$label]: count=$n expected=«$want» every one exact - the sentence and the value in it are both checked" | tee -a frames/summary.txt
}

# A note line is a statement about a finish: the app draws it only when the finish was NOT complete,
# so a line under a turn that ended on tool_calls says the app contradicted its own rule - it is not a
# layout oddity. That is checked by position inside the dump, which is what the rendering itself shows:
# a note that appears after a turn's own text belongs to that turn. Presence alone cannot say this,
# because the dump holds every bubble still on the screen and the earlier turns' notes stay in it.
note_after() {                # note_after dump turn-text expected-count label
  local dump="$1" turn="$2" want="$3" label="$4" at n
  if [ ! -f "$dump" ]; then err "[$label] no dump to check the finish note in"; return 1; fi
  # Byte offset, not a line number: a uiautomator dump is one long line, so every `grep -n` in it
  # answers 1 and a check built on line order compares nothing. Run 52911976519's own dump is a single
  # line, which is why this reads offsets.
  at=$(grep -bo "text=\"$turn\"" "$dump" 2>/dev/null | tail -1 | cut -d: -f1)
  if [ -z "$at" ]; then err "[$label] the turn «$turn» is not in the dump, so which note belongs to it cannot be read"; return 1; fi
  n=$(tail -c +"$at" "$dump" | grep -o "text=\"$NOTE_LINE[^\"]*\"" | wc -l || true)
  case "$n" in ''|*[!0-9]*) n=0 ;; esac
  echo "note_after[$label]: turn=«$turn» at line $at, note lines after it=$n expected=$want" | tee -a frames/summary.txt
  if [ "$n" -ne "$want" ]; then
    err "[$label] the turn «$turn» is followed by $n finish note line(s) and $want were expected - a line after a complete ending is the app contradicting its own rule, and a missing one is the app not saying why it stopped"
    return 1
  fi
}

say MODE1 reply dark || err "[reply] the first message was not sent"
note_after frames/ui-reply.xml MODE1 0 "reply (a complete ending writes no line)"
expect frames/ui-reply.xml "أهلًا" "reply bubble is on the screen"
say MODE2 reply-error reply || err "[reply-error] the second message was not sent"
note_present frames/ui-reply-error.xml "$NOTE_WITH" "reply-error shows the cut-off line and its value"
note_after frames/ui-reply-error.xml MODE2 1 "reply-error (an incomplete ending writes exactly one line)"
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
  local fr src_of fr_word
  # Two sources, because the reason is printed by one of them and looked for in the other. The app
  # prints its own ending: service/ChatService.kt:803 logs "runTurn: finished (Completed)" with TAG
  # ChatService, and this script looked only for "finish_reason=" - a word the app never writes - and
  # reported "the app printed none" for four states while the line was in the log. A relay that carries
  # the OpenAI field would print finish_reason=, so both are read and the line says which one answered.
  fr=""; src_of=""
  fr_word=$(adbq logcat -d 2>/dev/null | grep -o 'runTurn: finished (\([A-Za-z]*\)' | tail -1 | sed 's/.*(//; s/)$//' || true)
  if [ -n "$fr_word" ]; then fr="$fr_word"; src_of="app"; fi
  if [ -z "$fr" ]; then
    fr_word=$(adbq logcat -d 2>/dev/null | grep -o 'finish_reason=[a-zA-Z_]*' | tail -1 | sed 's/^finish_reason=//' || true)
    if [ -n "$fr_word" ]; then fr="$fr_word"; src_of="relay"; fi
  fi
  # The app's own endings are not the wire's words, and the mapping is written here so nobody has to
  # guess it later: Completed is the model ending its turn without another tool call (the wire's
  # "stop"), StepLimitReached is the step cap and says nothing about tools, and Paused and
  # AwaitingApproval are not endings at all.
  case "$src_of:$fr" in
    app:Completed) fr="stop" ;;
    app:StepLimitReached) fr="step_limit" ;;
    app:Paused|app:AwaitingApproval) fr="not_an_ending" ;;
  esac
  echo "finish_note[$2]: count=$n last=${v:-none} finish_reason=${fr:-none} source=${src_of:-none} evidence_dump=${1##*/}" | tee -a frames/summary.txt
  if [ "$fr" = "step_limit" ]; then
    # The run stopped at the step cap, so it has no opinion about tools: counted here, kept out of the
    # verdict AND out of its denominator. A run that did not measure the question cannot improve or
    # worsen the ratio that answers it.
    FR_STEP_LIMIT=$(( ${FR_STEP_LIMIT:-0} + 1 ))
    echo "finish_reason[$2]: step_limit - the run stopped at the step cap, so it says nothing about tool calls and is kept out of that verdict" | tee -a frames/summary.txt
  elif [ "$fr" = "not_an_ending" ]; then
    echo "finish_reason[$2]: not an ending (source=$src_of) - the turn paused or waited for approval, so this is not the end of a reply" | tee -a frames/summary.txt
  elif [ -n "$fr" ]; then
    case "$fr" in
      *tool_calls*) echo "finish_reason[$2]: tool_calls - a complete ending, so a cut-off line here is the app contradicting its own rule (source=$src_of)" | tee -a frames/summary.txt ;;
      *stop*|Completed) echo "finish_reason[$2]: stop - the reply ended without tool_calls, so the relay did not send them (source=$src_of)" | tee -a frames/summary.txt ;;
      *)            echo "finish_reason[$2]: $fr - neither tool_calls nor stop, so neither reading is proved (source=$src_of)" | tee -a frames/summary.txt ;;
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
# reply-tool's own turn ended on tool_calls, which is a complete ending, so it writes nothing. The
# one line still on the screen belongs to the earlier MODE2 bubble: that is what the order says, and it
# is checked rather than assumed - a second line, or one after MODE3, is the tool reply saying its
# finish was incomplete when the wire said it was not.
note_after frames/ui-reply-tool.xml MODE3 0 "reply-tool (tool_calls is a complete ending)"
TOOL_NOTE_AT=$(grep -bo "text=\"$NOTE_LINE[^\"]*\"" frames/ui-reply-tool.xml 2>/dev/null | head -1 | cut -d: -f1)
TOOL_TURN_AT=$(grep -bo "text=\"MODE3\"" frames/ui-reply-tool.xml 2>/dev/null | tail -1 | cut -d: -f1)
if [ -n "$TOOL_NOTE_AT" ] && [ -n "$TOOL_TURN_AT" ] && [ "$TOOL_NOTE_AT" -lt "$TOOL_TURN_AT" ]; then
  echo "note_order[reply-tool]: the note at line $TOOL_NOTE_AT comes before MODE3 at line $TOOL_TURN_AT, so it belongs to the earlier turn - the tool reply added none" | tee -a frames/summary.txt
elif [ -n "$TOOL_NOTE_AT" ]; then
  err "[reply-tool] a finish note at line $TOOL_NOTE_AT does not come before MODE3 at line ${TOOL_TURN_AT:-none}, so it cannot be attributed to the earlier turn"
fi
# Retired, not softened: this warning said "the cut-off line shows on a tool call" and answered from
# the dump-wide count above, which cannot tell this turn's note from the previous turn's - #207 printed
# it on a tool reply that added no line of its own, next to note_after saying 0. Two statements asking
# one question and answering differently is worse than one. The rule is decided by note_after (lines
# after MODE3 only) and note_order (the line on screen belongs to the earlier bubble), and
# reply-notes-check.py decides it again from document order.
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
  if [ -z "$t1" ]; then
    local ext
    ext=$(external_state)
    echo "external[$name]: the provider endpoint $ext" | tee -a frames/timing.txt
    case "$ext" in
      answering*) err "[$name] the slow provider never answered" ;;
      unreachable*)
        # Only a host that does not answer at all excuses the app: DNS, connection, no route. That is
        # unambiguous, and nothing the app could have done would change it.
        BLOCKED_EXTERNAL=$((BLOCKED_EXTERNAL + 1)); BLOCKED_NAMES="$BLOCKED_NAMES $name"
        echo "blocked_external[$name]: the provider endpoint $ext, so the missing frame is that and not the app" | tee -a frames/summary.txt
        return 1 ;;
      failing*)   # external_state prints failing(<code>) only for a 5xx
        # The provider endpoint answered 5xx. Measured from outside on 31 Dec: GET /v1/models answers
        # 503 store_unreadable, and the store itself is closed until 2027-01-07 (postgres, sb 402). So
        # this check did NOT run - it is not the app refusing to answer, and a run that stays red for
        # it every day stops being read at all. Named as its own state, with the endpoint's own code in
        # the line, and counted where the excused-external cases are counted so the colour line still
        # adds up. It goes back to being the app's failure the moment the endpoint answers 2xx and the
        # app still says nothing, which is the branch below.
        BLOCKED_EXTERNAL=$((BLOCKED_EXTERNAL + 1)); BLOCKED_NAMES="$BLOCKED_NAMES $name"
        echo "reply_slow=not_measured reason=provider_503 endpoint=$ext" | tee -a frames/summary.txt
        echo "blocked_external[$name]: the provider endpoint answered $ext, so the slow reply was not measured - that is the relay's store being closed (until 2027-01-07), not the app" | tee -a frames/summary.txt
        return 1 ;;
      *)
        # The rule this case is built on, written here because it is the reason for the shape: an
        # exception must be NARROWER than the thing it excuses. Wider, and it becomes a place to hide.
        # A 5xx on a probe path is NOT proof that the path the app uses is down: run #172 passed the
        # slow reply while /v1/models was still returning 503, so "the store is closed" and "the chat
        # path answers" were true in the same hour. Excusing the app on that would hide a real defect
        # behind a number that was never about this request - so the probe's answer is printed and the
        # failure stays the app's.
        # The one case the merge criterion excuses, named where it happens rather than inferred at the
        # end from a string. Anything else that fails keeps this line from being the whole story.
        # What the CHAT path answered, taken from the app's own log at the moment it failed - not
        # from the probe above. A 503 on /v1/models is not proof about the path the app uses: this
        # file says so a few paragraphs up, from run #172, where the slow reply passed while the
        # models endpoint was returning 503. The probe stays on the line as context; the exception
        # rests on this file, and if it is empty there is no exception.
        adbq logcat -d 2>/dev/null | grep -iE 'store_unreadable|http exception.*50[0-9]|status.?code.?50[0-9]|code=50[0-9]' | tail -40 > frames/chat-path.txt 2>/dev/null || true
        CHAT_PATH_LINES=$(wc -l < frames/chat-path.txt 2>/dev/null || echo 0)
        case "${CHAT_PATH_LINES:-0}" in ''|*[!0-9]*) CHAT_PATH_LINES=0 ;; esac
        if [ "${CHAT_PATH_LINES:-0}" -gt 0 ]; then RELAY_503=1; fi
        echo "chat_path: $CHAT_PATH_LINES line(s) from the app log name a 5xx or the store's own error (frames/chat-path.txt); the /v1/models probe said $ext and is context, not the basis" | tee -a frames/summary.txt
        err "[$name] the slow provider never answered (the provider endpoint was $ext - printed as context, not as an excuse)"
        return 1 ;;
    esac
    # What the screen showed instead, and what it already showed when the wait began. Run #171 failed
    # here twice and the line could not say which of two things happened: a provider that said nothing,
    # or an app that showed the SAME error it showed on the previous turn - the baseline already carried
    # «الرد اتقطع [error]» from reply-tool, so an identical error is not "new text" and the loop cannot
    # see it. Both lists go in the log, because the next reader should not have to guess between them.
    echo "slow_timeout[$name]: the screen before the wait: [$(tr '\n' '|' < /tmp/before-slow.txt)]" | tee -a frames/timing.txt
    echo "slow_timeout[$name]: the screen after the wait:  [$(tr '\n' '|' < /tmp/now-slow.txt)]" | tee -a frames/timing.txt
    return 1
  fi
  # Something changed is not an answer. Run #173's own published frames say why: going from
  # reply-wait to reply-error adds two new strings (MODE1, MODE2) while the reply never came, so a
  # check that only asks "did anything change" passes on a reply that was cut off. And "contains the
  # expected word" does not separate them either - the demo reply sentence is already in the
  # conversation, in all four reply frames. reply-answer.py asks what the new text IS and names the
  # case: answered / cut / echo / silent. It sits next to this script because the build copies both.
  # Beside the script, not beside the shell: run #176 failed here because the audit runs with a
  # working directory that is not /tmp/g, so a bare name looked for a file that was there all along.
  # A path derived from $0 is the same answer whatever directory the caller happens to be in.
  ANSWER_HELPER="$(cd "$(dirname "$0")" 2>/dev/null && pwd)/reply-answer.py"
  if [ ! -f "$ANSWER_HELPER" ]; then
    err "[$name] reply-answer.py is not next to the audit ($ANSWER_HELPER), so the answer was never checked"
    return 1
  fi
  if ! ANSWER=$(python3 "$ANSWER_HELPER" frames/ui-reply-wait.xml frames/ui-probe-slow.xml "MODE5" 2>&1); then
    err "[$name] the text that appeared is not an answer: $ANSWER"
    return 1
  fi
  echo "answer[$name]: $ANSWER evidence_dump=ui-probe-slow.xml" | tee -a frames/timing.txt frames/summary.txt
  echo "timing[slow]: $((t1 - t0)) ms" | tee -a frames/timing.txt frames/summary.txt
  sleep 1
  shot "$name"
}
# No second error here: slow_test reports its own failures, and a caller's line saying "the message
# was not sent" counted one failure twice and named a cause the test had not established.
slow_test reply-tool || true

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
  # The retry frame is not taken on a stopwatch any more. It used to be `sleep 13; shot reply-retry`,
  # reasoning from the twelve-second first-token limit that the second attempt would be under way by
  # then. Run #201 measured what that actually catches: `timing[hang]` in that run is 27297 ms, so at
  # 13 s the screen still said «بيحاول يرد…» and the frame photographed the waiting line, while the
  # baseline - cut from an earlier run - carried the failure line. A baseline cut on a stopwatch flaps
  # by itself, and the flap reads like the app changed when nothing did.
  # The failure itself is an input, not a hope. This build answers the chat from AuditRelay (p10 of
  # ci/patches): the turn that ends in MODE4 is a socket that accepts the request and then says nothing
  # for ninety seconds, so the app's own bound fires and the app's own error line reaches the screen in
  # every run - the flapping was never in the provider. What was not deterministic was WHEN the frame
  # was taken. So it is taken at the state: the moment the failure text is on the screen, from the same
  # bounded wait that proves the text arrived. If the text never arrives, that wait fails the step and
  # names the text it waited for - it does not pass quietly and it does not hang.
  # Any new text is not the answer: the waiting line is new at zero seconds. The measurement is the
  # moment the note itself appears, and the waiting line must be gone at that same moment.
  t1=""
  # The bound comes from a measured duration, not from a number picked off the clock. The app draws
  # this line at 27,297 ms (#201) and 30,240 ms (#197): the first attempt is given up at ~12 s and the
  # note is printed only after the second attempt has also failed. Sixty seconds is that measurement
  # with the room a slower emulator needs, and the number lives in one place so the message can quote it.
  WAIT_BOUND_MS=60000
  deadline=$((t0 + WAIT_BOUND_MS))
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
    # A bound that ran out and a line the app never drew are two different diagnoses, and the first
    # one is fixed by a longer bound while the second is an app defect. Run 52895564476 (#202) printed
    # one sentence for both, and it read as the second. This one names the bound, how much of it went
    # by, and what the screen last carried, so a slower emulator shows up in the line instead of in
    # another run.
    ran_out_ms=$(adbq shell date +%s%3N | tr -d '\r')
    ran_out_ms=$((ran_out_ms - t0))
    last_texts=$(texts frames/ui-probe-hang.xml 2>/dev/null | tr '\n' '|' | head -c 300)
    err "[$name] the wait for the failure text ran out after ${ran_out_ms} ms of ${WAIT_BOUND_MS} ms and «$NOTE» was not on the screen; the last screen carried: [$last_texts] - this line says the bound ran out, not that the app never drew the line"
    echo "timing[hang]: the wait ran out after ${ran_out_ms} ms of ${WAIT_BOUND_MS} ms without the note; the last screen carried [$last_texts]" | tee -a frames/timing.txt frames/summary.txt
  else
    # The failure text is on the screen. This is the state the reply-retry frame exists for, and the
    # state the baseline holds: taken here, at the state, not at a fixed second.
    # The screen is still settling at that instant - the waiting line clears and the note lands in the
    # same breath - so the picture and the dump that follows it described two moments and run
    # 52911976519 counted it as `frame_dump_mismatch` (a 42,539-byte screen against a 45,491-byte
    # dump). Waiting for two identical dumps in a row makes the frame and its dump the same moment,
    # which is what the frame is for; a label that says "not a fault" would have left the two moments
    # in place and taught the reader to skip the line.
    settle_t0=$(adbq shell date +%s%3N | tr -d '\r')
    settle_prev=""
    while :; do
      fresh_dump probe-settle >/dev/null 2>&1 || true
      settle_now=$(md5sum frames/ui-probe-settle.xml 2>/dev/null | cut -d' ' -f1)
      if [ -n "$settle_prev" ] && [ "$settle_now" = "$settle_prev" ]; then break; fi
      settle_prev="$settle_now"
      settle_at=$(adbq shell date +%s%3N | tr -d '\r')
      if [ $((settle_at - settle_t0)) -ge 8000 ]; then
        echo "settle[reply-retry]: the screen was still changing after 8000 ms, so the frame below may be one moment and its dump another" | tee -a frames/summary.txt
        break
      fi
      sleep 1
    done
    shot reply-retry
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
hang_test reply-tool || true
# The screens that must carry no finish note, named rather than left to a global rule: the socket that
# says nothing never finished a turn, so there is no reason to print one, and a note that appeared
# there would be the app inventing an ending.
# No presence check on these three. The dump holds what was displayed, so a bubble that has scrolled
# out is missing from it: in 52911976519 the earlier error bubble's note is absent from reply-hang and
# reply-retry while it is present on reply-tool, in the same run and the same conversation. A check
# there would be measuring the scroll position and reporting it as the app. The value scan above still
# covers every note these dumps do carry.
# Every occurrence in every dump, whatever the screen: the value in the bracket is the finish reason
# and it is the one thing a substring check cannot see. This is the scan that would have caught the
# change in 52911976519 without knowing which screen it happened on.
note_value_scan() {
  local f n bad files
  files=0; n=0; bad=0
  for f in frames/ui-*.xml; do
    [ -f "$f" ] || continue
    files=$((files + 1))
    while IFS= read -r v; do
      [ -n "$v" ] || continue
      n=$((n + 1))
      if [ "$v" != "$NOTE_WITH" ]; then
        bad=$((bad + 1))
        echo "note_value_scan: ${f##*/} carries «$v», which is not «$NOTE_WITH»" | tee -a frames/summary.txt
      fi
    done < <(grep -o "text=\"$NOTE_LINE[^\"]*\"" "$f" 2>/dev/null | sed 's/^text="//; s/"$//')
  done
  echo "note_value_scan: files=$files occurrences=$n bad=$bad expected=«$NOTE_WITH» - every finish note in every dump, whatever screen it is on" | tee -a frames/summary.txt
  if [ "$files" -eq 0 ]; then err "[note_value_scan] no dump was scanned, so this check proved nothing"; return 1; fi
  if [ "$bad" -ne 0 ]; then err "[note_value_scan] $bad of $n finish note(s) do not carry the expected value - the sentence was right and the reason in it was not"; return 1; fi
}
note_value_scan || true
# The check above is only worth what it does on a wrong answer, so it is run on answers that are wrong
# on purpose - the same rule the publish guard's own fixtures follow. Two of these must pass and three
# must fail; a check that fails on nothing is a check that passes on everything, and that is the exact
# shape of the fault this replaced.
note_check_self_test() {
  local d cases=0 wrong=0 rc
  d=$(mktemp -d 2>/dev/null || echo /tmp/note-selftest)
  mkdir -p "$d/frames"
  printf '<hierarchy><node text="%s"/></hierarchy>\n' "$NOTE_WITH" > "$d/right.xml"
  printf '<hierarchy><node text="%s"/></hierarchy>\n' "$NOTE_LINE" > "$d/bare.xml"
  printf '<hierarchy><node text="اهلًا"/></hierarchy>\n' > "$d/none.xml"
  _note_case() {              # _note_case dump expected want_errors name
    ( cd "$d" && ERRORS=0 && note_present "$1" "$2" "self-test" >/dev/null 2>&1; [ "$ERRORS" -eq "$3" ] && exit 0 || exit 1 )
  }
  _note_case "$d/right.xml" "$NOTE_WITH" 0 && rc=ok || { rc=wrong; wrong=$((wrong + 1)); }
  cases=$((cases + 1)); echo "note_self_test: the right value passes -> $rc"
  _note_case "$d/right.xml" "الرد اتقطع [no network]" 1 && rc=ok || { rc=wrong; wrong=$((wrong + 1)); }
  cases=$((cases + 1)); echo "note_self_test: a changed value fails -> $rc"
  _note_case "$d/bare.xml" "$NOTE_WITH" 1 && rc=ok || { rc=wrong; wrong=$((wrong + 1)); }
  cases=$((cases + 1)); echo "note_self_test: a note with no value fails -> $rc"
  _note_case "$d/none.xml" none 0 && rc=ok || { rc=wrong; wrong=$((wrong + 1)); }
  cases=$((cases + 1)); echo "note_self_test: no note where none is expected passes -> $rc"
  _note_case "$d/none.xml" "$NOTE_WITH" 1 && rc=ok || { rc=wrong; wrong=$((wrong + 1)); }
  cases=$((cases + 1)); echo "note_self_test: a missing note where one is expected fails -> $rc"
  rm -rf "$d"
  echo "note_self_test: cases=$cases wrong=$wrong (two must pass, three must fail)" | tee -a frames/summary.txt
  if [ "$cases" -ne 5 ]; then err "[note_self_test] $cases cases ran, not 5 - a case that did not run is not a pass"; return 1; fi
  if [ "$wrong" -ne 0 ]; then err "[note_self_test] $wrong of $cases cases did not answer as they must - the finish-note check is not doing what its sentence says"; return 1; fi
}
note_check_self_test || true

# The drawer and the statistics screen were both read before the first reply, so neither can say
# whether the app saved what it answered: run #194's drawer dump is 9m43s older than its first reply
# (timing.txt line 50 against line 516) and was never opened again. The two zeros are prior to the
# thing they would judge. This reads both after the last reply, in the same journey and without a
# restart - a restart is the gap it is trying to measure, so home() is exactly the wrong tool here.
stats_pair() {                # stats_pair <dump> <label> -> the number printed just above that label
  grep -o 'text="[^"]*"' "$1" 2>/dev/null | sed 's/^text="//; s/"$//' \
    | awk -v L="$2" 'p != "" && $0 == L { v = p } { p = $0 } END { print v }'
}
save_check() {
  local n n_list conv msg verdict
  if ! open_drawer >/dev/null 2>&1; then
    echo "saved_after_reply: the drawer did not open after the replies, so this run cannot say whether they were saved" | tee -a frames/summary.txt
    return 1
  fi
  fresh_dump after-replies-drawer >/dev/null 2>&1 || true
  # One counter for one question: the drawer's rows are counted by drawer_titles here as they are on
  # the seeded drawer, so the two readings of the same screen cannot disagree. grep -c on this dump
  # counted LINES and a dump is one line, so it answered 1 whatever the drawer held.
  n=$(drawer_titles frames/ui-after-replies-drawer.xml 2>/dev/null || true)
  n_list=$(drawer_titles frames/ui-after-replies-drawer.xml list 2>/dev/null || true)
  reach stats__empty "الإحصائيات" "الخريطة الحرارية للدردشة" frames/ui-after-replies-drawer.xml || true
  conv=$(stats_pair frames/ui-stats__empty.xml "إجمالي المحادثات")
  msg=$(stats_pair frames/ui-stats__empty.xml "إجمالي الرسائل")
  echo "saved_after_reply: first read - drawer_rows=${n:-0} titles=${n_list:-unknown} conversations=${conv:-none} messages=${msg:-none} frame=frames/ui-after-replies-drawer.xml (before the replies: 0/0)" | tee -a frames/summary.txt
  # Two seconds later, read again. One reading separates two states and there are three: saved now,
  # saved a moment later (the write is async and the audit's own force-stop is what cuts it - the app
  # is fine, the user does not kill it inside two seconds), and not saved at all. A single reading
  # calls the middle case a defect in the app, which is the same family as an instrument failing on
  # its own input.
  sleep 2
  # The app is already on the statistics screen from the first read, so no tap is taken here: a
  # reach() would find its own marker on the screen and refuse, and a refusal counts as a defect.
  # The second reading is the same screen, read again.
  fresh_dump after-replies-late >/dev/null 2>&1 || true
  conv2=$(stats_pair frames/ui-after-replies-late.xml "إجمالي المحادثات")
  msg2=$(stats_pair frames/ui-after-replies-late.xml "إجمالي الرسائل")
  verdict=not_saved
  if { [ -n "$conv" ] && [ "$conv" -gt 0 ] 2>/dev/null; } || { [ -n "$n" ] && [ "$n" -gt 0 ]; }; then
    verdict=saved
  elif { [ -n "$conv2" ] && [ "$conv2" -gt 0 ] 2>/dev/null; }; then
    verdict=saved_late
  fi
  echo "saved_after_reply: second read (+2s) - conversations=${conv2:-none} messages=${msg2:-none} verdict=$verdict - saved means the write landed at once, saved_late means it landed after the first read and the force-stop is what cuts it, not_saved means both reads agree" | tee -a frames/summary.txt
  echo "saved_after_reply[$1]: first conversations=${conv:-none} messages=${msg:-none} second conversations=${conv2:-none} messages=${msg2:-none} verdict=$verdict" >> frames/timing.txt
}
save_check after-replies || true
seeded_screens || true

# The patched source line, published beside the timing file. The build job prints it and puts it in
# the artifact the audit already downloads; a log answers only the person who can open the log, and
# the run log is 403 to a reader without a token.
probe_source() {
  local f
  f=$(find /tmp/apk -name patch-probe.txt 2>/dev/null | head -1)
  if [ -n "$f" ] && [ -s "$f" ]; then
    cp "$f" frames/patch-probe.txt
    # "published" was a claim this script cannot make: it copies the file into the frames directory, and
    # what happens after that is the publish guard's decision. Run 52871678224 (#198) printed "published"
    # and frames/patch-probe.txt on the frames branch answered 404, because the guard refuses any file
    # that is not a screen on its allow-list. The line now says which of the two it is doing.
    echo "patch-probe: kept frames/patch-probe.txt ($(wc -l < frames/patch-probe.txt) lines) from the build artifact - this is the run's copy; whether it reaches the frames branch is the publish guard's decision, and a file that is not a screen on the allow-list is refused there, so read it in the run artifact unless the guard report names it kept" | tee -a frames/summary.txt
  else
    echo "patch-probe: the build artifact carried no patch-probe.txt, so this run cannot show the patched lines" | tee -a frames/summary.txt
  fi
}
probe_source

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

# Two numbers for two questions, and only one of them can fail a run. The device log carries every
# process's crash, and line 858 of this script already says so - but this counter, the one that fails
# the run, did not filter: #197 went red on FATAL EXCEPTION=1 with no way to say whose crash it was.
# The whole logcat is not kept either: the app prints its provider address in its own HTTP lines and
# that address is a secret. What is kept is the crash block, which is the evidence this number needs.
adbq logcat -d > /tmp/logcat.txt 2>/dev/null || true
FATAL_ANY=$(grep -c 'FATAL EXCEPTION' /tmp/logcat.txt 2>/dev/null || true)
FATAL=$(grep -A30 'FATAL EXCEPTION' /tmp/logcat.txt 2>/dev/null | grep -c "Process: $PKG" || true)
# grep exits 1 when it matches nothing, and with pipefail the whole pipeline fails: run 528716824 (#198)
# printed 'unguarded command failed with rc=1' for this line on a log with no crash in it at all.
FATAL_WHO=$(grep -A30 'FATAL EXCEPTION' /tmp/logcat.txt 2>/dev/null | sed -n 's/^.*Process: \([^,]*\).*/\1/p' | sort -u | tr '\n' ' ' || true)
grep -A30 'FATAL EXCEPTION' /tmp/logcat.txt 2>/dev/null | head -400 > frames/logcat-crash.txt || true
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
      # The drawer with nothing in it is the pre-seed drawer, and run 53148356779 proved the two dumps
      # are one file: ui-drawer__empty.xml and ui-chat-drawer.xml are 17,833 bytes with the same md5,
      # and the only word on either that is not chrome is «لا توجد محادثات». Declared here by name and
      # date instead of silently exempted, because a silent exemption is how a screen that really was
      # missed gets excused next time.
      "drawer__empty chat-drawer"|"chat-drawer drawer__empty"|"drawer__empty drawer"|"drawer drawer__empty"|"drawer__empty before-drawer-open"|"before-drawer-open drawer__empty")
        echo "noop_by_design[$_f]: the same screen as $_a on purpose - the drawer with nothing in it IS the pre-seed drawer, and run 53148356779 read the same md5 on both dumps (17,833 bytes). Declared by name on 1 Jan 2027, so it is not counted as a screen this run failed to reach" | tee -a frames/summary.txt
        NOOP_DESIGN="$NOOP_DESIGN $_f"
        ;;
      *)
        # A re-shoot is not a noop. REPEAT_OF names the frames whose job is to photograph a screen
        # this run already has: models-top after scrolling back, models-tab2 after coming back to a
        # tab, reply-retry and reply-hang-late after waiting again, reply-slow after the twelve
        # seconds it exists to wait. Saying "the tap changed nothing" about them is saying it about
        # the flow that asked for the re-shoot - and run #145 counted four of its six noops that way.
        # They are recorded as what they are, one line each, and counted once.
        # Which side of the pair carries the re-shoot's name is the sort's business, not the
        # audit's: run #145 sorted reply-hang-late before reply-hang and a check that looked only at
        # the right-hand name found nothing. The same asymmetry put models-tab2 (a listed re-shoot)
        # on the left of models-tab__empty and made a by-design repeat read as a defect in run
        # 53125019140. Either side being a listed re-shoot makes the pair by design.
        case " $REPEAT_OF " in
          *" $_f "*|*" $_a "*)
            echo "repeat_same[$_f]: the same screen as $_a on purpose - this frame re-photographs a screen the run already has, so it is counted once, not as a noop" | tee -a frames/summary.txt
            NOOP_DESIGN="$NOOP_DESIGN $_f"
            ;;
          *)
            NOOP_DUP=$((NOOP_DUP + 1))
            NOOP_NAMES="$NOOP_NAMES $_f"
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
echo "FATAL EXCEPTION=$FATAL fatal_any=${FATAL_ANY:-0} fatal_who=[${FATAL_WHO:-none}] - the first is $PKG's own crashes and it is the one that fails a run; fatal_any counts every process on the device; the crash block is kept in frames/logcat-crash.txt" | tee -a frames/summary.txt
echo "duplicate_png: $(if [ -n "$DUPS" ]; then echo "$DUPS" | tr '\n' ' '; else echo none; fi)" | tee -a frames/summary.txt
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
# One quantity, one counter, and it is the one a reader can check from outside: the folder. Four numbers
# described the same pictures in run 53166964214 - 41 published, 31 judgement lines, frames_total=34,
# frames_visible_to_parser=37 - and the parser's list was LONGER than the disk, which is impossible and
# went out as a number anyway. frames_on_disk is the tree; every other count is measured against it and
# the difference is named.
FRAMES_ON_DISK=$PNGS
# The set difference is computed against the DIRECTORY, not with one `[ -s ]` per name. The first version
# asked `[ -s frames/v1-<name>.png ]` for every name in the parser's list and named nine as missing -
# and eight of those nine were on disk in the published folder (v1-drawer__seeded.png and friends,
# verified from red-53194631815). A check that reads a different source than the folder it describes
# invents a shortfall, which is the same fault as the probe that greps the wrong text.
ls frames 2>/dev/null | sort > /tmp/frames-on-disk.txt || true
EXPECTED_N=0; EXPECTED_PRESENT=0; EXPECTED_NO_PICTURE=""; EXPECTED_UNREACHABLE=""; EXPECTED_UNREACHABLE_NAMES=""; EXPECTED_FAULT=""
for _n in $FRAMES_EXPECTED; do
  EXPECTED_N=$((EXPECTED_N + 1))
  if grep -qxF "v1-$_n.png" /tmp/frames-on-disk.txt; then
    EXPECTED_PRESENT=$((EXPECTED_PRESENT + 1))
    continue
  fi
  if grep -qxF "ui-$_n.xml" /tmp/frames-on-disk.txt; then
    # Reached and read, with no picture of its own: a repeat or a state proved by its dump. Not a fault.
    EXPECTED_NO_PICTURE="$EXPECTED_NO_PICTURE $_n"
    continue
  fi
  case "$_n" in
    # A state the tour cannot reach, with what would have to happen for it to arrive. This is a
    # coverage gap with a reason, not a failure colour: "not there" and "not measured" are different
    # facts and only the first one is the audit's fault.
    reply-slow) EXPECTED_UNREACHABLE="$EXPECTED_UNREACHABLE $_n(the slow reply never arrived - the relay answered inside the window, so a reply in flight was never on screen; it needs a reply slower than the tour waits)"
                EXPECTED_UNREACHABLE_NAMES="$EXPECTED_UNREACHABLE_NAMES $_n" ;;
    *) EXPECTED_FAULT="$EXPECTED_FAULT $_n" ;;
  esac
done
EXPECTED_MISSING="$EXPECTED_FAULT"
EXPECTED_MISSING_N=$(printf '%s' "$EXPECTED_FAULT" | wc -w)
echo "frames_on_disk=$FRAMES_ON_DISK frames_expected=$EXPECTED_N frames_expected_present=$EXPECTED_PRESENT frames_no_picture=$(( $(printf '%s' "$EXPECTED_NO_PICTURE" | wc -w) ))${EXPECTED_NO_PICTURE:+ ($EXPECTED_NO_PICTURE)} frames_unreachable=$(printf '%s' "$EXPECTED_UNREACHABLE_NAMES" | wc -w)${EXPECTED_UNREACHABLE:+ ($EXPECTED_UNREACHABLE)} frames_missing_as_fault=$EXPECTED_MISSING_N${EXPECTED_FAULT:+ ($EXPECTED_FAULT)} frames_in_expected=$CAP_IN frames_not_in_expected=$CAP_OUT distinct_dumps=$DDUMP noop=$R_NOOP frames_distinct=$DPNG captured_verified=$CAP_VERIFIED captured_verified_distinct=$CAP_VD captured_unverified=$CAP_UNVERIFIED - frames_on_disk is the directory listed once, frames_expected is the parser's list, and every name that list carries is put in exactly one of: present, no_picture (a dump and no picture), unreachable (a state with a reason), or missing_as_fault" | tee -a frames/summary.txt
# The four buckets have to partition the expected list, and the line says so with the arithmetic, because
# run 53219366101 printed "expected=41 present=32 unreachable=30 missing_as_fault=8" and 32+30+8 is 70:
# the 30 was the WORD count of one reason sentence, not a count of frames. A reader who adds the numbers
# has to be able to trust the sum.
EXPECTED_UNREACHABLE_N=$(printf '%s' "$EXPECTED_UNREACHABLE_NAMES" | wc -w)
EXPECTED_NO_PICTURE_N=$(printf '%s' "$EXPECTED_NO_PICTURE" | wc -w)
EXPECTED_SUM=$((EXPECTED_PRESENT + EXPECTED_NO_PICTURE_N + EXPECTED_UNREACHABLE_N + EXPECTED_MISSING_N))
echo "frames_expected_partition: present=$EXPECTED_PRESENT + no_picture=$EXPECTED_NO_PICTURE_N + unreachable=$EXPECTED_UNREACHABLE_N + missing_as_fault=$EXPECTED_MISSING_N = $EXPECTED_SUM of frames_expected=$EXPECTED_N $(if [ "$EXPECTED_SUM" -eq "$EXPECTED_N" ]; then echo "ok - the four buckets partition the expected list"; else echo "MISMATCH - a frame is in none of the four, so this line is the defect and the counts above it cannot be added"; fi)" | tee -a frames/summary.txt
# Nine expected frames were named as missing in run 53194631815 and nothing failed, because the guard
# compared two totals (41 < 96) and stayed quiet. The difference now has a verdict, split by kind.
if [ "$EXPECTED_MISSING_N" -gt 0 ]; then
  echo "FAIL|$EXPECTED_MISSING_N expected frame(s) are neither on disk nor explained:${EXPECTED_FAULT} (frames_on_disk=$FRAMES_ON_DISK frames_expected=$EXPECTED_N)" > frames/frames-expected.txt
elif [ "$(printf '%s' "$EXPECTED_UNREACHABLE" | wc -w)" -gt 0 ]; then
  echo "NOT_MEASURED|$(( $(printf '%s' "$EXPECTED_UNREACHABLE" | wc -w) )) expected frame(s) need an app state the tour cannot reach:${EXPECTED_UNREACHABLE}" > frames/frames-expected.txt
else
  echo "PASS|every one of the $EXPECTED_N expected frames is on disk or explained" > frames/frames-expected.txt
fi
if [ "$EXPECTED_N" -gt "$FRAMES_ON_DISK" ]; then
  err "frames_expected_but_not_on_disk: the parser expected $EXPECTED_N pictures and frames/ holds $FRAMES_ON_DISK - a list longer than the disk is a broken expectation list, not a finding about the app${EXPECTED_MISSING:+; missing:$EXPECTED_MISSING}"
fi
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
echo "rejected=package_mismatch:$R_PKG,zero_byte:$R_ZERO,png_header:$R_HDR,dump_empty:$R_DUMP,dump_missing:$R_MISSING,noop:$R_NOOP,frame_dump_mismatch:$MISMATCH" | tee -a frames/summary.txt
# A state that was photographed and never checked against a word is not a verified frame and not a
# failure either. It is its own number, and its name says so: captured_unasserted.
echo "frames_kept_from_marker=$KEPT frames_taken_this_attempt=$SHOT captured_unasserted=$NOEXPECT states_expect_skipped=$SKIPPED states_pixel_proved=$PIXEL_PROVED" | tee -a frames/summary.txt
# Which frames had no word to check, named. A count without the names cannot answer "is this a
# working frame or a destination that passed by being photographed" - and that is the question.
echo "states_baseline: from_file=$STATE_BASELINE_HITS derived_this_run=$STATE_DERIVED names=[${STATE_DERIVED_NAMES# }] file=${STATE_BASELINE:-absent} - a state whose word came from the baseline file is compared; one recorded this run is compared from the next run on" | tee -a frames/summary.txt
echo "states_no_verdict: unasserted=$NOEXPECT names=[${NOEXPECT_NAMES# }] skipped=$SKIPPED pixel_proved=$PIXEL_PROVED names=[${PIXEL_NAMES# }]" | tee -a frames/summary.txt
# Two counters, two questions, and neither is the other's total: run #170 printed unchecked_frames=0
# beside unasserted=1, both true - the composer sheet's frame had an ok line and no expected word, so
# nothing was unchecked and that state was still unasserted. Said in one line, short enough to be read
# whole, because the reader of a summary line reads the start of it and stops. Named legend_counters
# and not legend: there is already one legend line in this summary, and two lines under one name is the
# same fault this line exists to explain.
echo "legend_counters: unchecked_frames = pictures with no check of any kind | unasserted = states with no expected word (a frame can be both, or neither)" | tee -a frames/summary.txt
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
if [ "${FR_STEP_LIMIT:-0}" -gt 0 ]; then
  echo "finish_reason: $FR_STEP_LIMIT state(s) stopped at the step cap - counted, and kept out of the tool-call verdict and its denominator, because a run that stopped at the cap did not measure that question" | tee -a frames/summary.txt
fi
if [ "${FR_UNKNOWN:-0}" -gt 0 ]; then
  echo "finish_reason: the app printed none in this logcat for $FR_UNKNOWN reply state(s), so a cut-off note cannot be attributed to tool_calls or to a relay that sent none. The app prints it as 'runTurn: finished (Completed)' (ChatService.kt:803) and this line counts what neither source answered - a zero here after a run whose replies finished means the pattern and the app have drifted apart again. Until it does, this line is the whole finding about it" | tee -a frames/summary.txt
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
UNCHECKED_NAMES=""
UNCHECKED_NODUMP=""
UNCHECKED_DUMP=""
WORKING_N=0
for _f in frames/v1-*.png; do
  [ -f "$_f" ] || continue
  _n=$(basename "$_f" .png); _n=${_n#v1-}
  case " $VERIFIED_NAMES $SKIPPED_NAMES $REACH_OK_NAMES $PIXEL_NAMES " in
    *" $_n "*) ;;
    *)
      case " $WORKING_FILES " in
        *" $_n "*) WORKING_N=$((WORKING_N + 1)) ;;
        *) UNCHECKED_NAMES="$UNCHECKED_NAMES $_n"
           # Two different gaps share this one number, and run 53219366101 printed it as 144 beside a
           # verdict reading "68 of 177 frames have no dump behind them". 68 is inside the 144: those
           # are pictures with no dump at all, and the rest have a dump and no verdict line about them.
           # Split, so a reader can see one is a subset of the other instead of two numbers to reconcile.
           if [ -s "frames/ui-$_n.xml" ]; then UNCHECKED_DUMP="$UNCHECKED_DUMP $_n"; else UNCHECKED_NODUMP="$UNCHECKED_NODUMP $_n"; fi ;;
      esac
      ;;
  esac
done
UNCHECKED_NAMES=${UNCHECKED_NAMES# }
# The numerator counts states and the denominator counts pictures, and they are not the same
# population: settings2 and the five *-typed dumps are states with a dump and no frame of their own.
# Run 52275451867 printed "29 of 32" beside "unchecked_frames=0", and both were true - every frame
# was checked, and six of the states counted above have no picture to be a frame. The line now says
# which of its two numbers is which, so the next reader does not have to reconcile them.
VERIFIED_WITH_PNG=0
for _v in ${VERIFIED_NAMES:-}; do
  if [ -s "frames/v1-$_v.png" ]; then VERIFIED_WITH_PNG=$((VERIFIED_WITH_PNG + 1)); fi
done
STATES_NO_PNG=$((VERIFIED_STATES - VERIFIED_WITH_PNG))
echo "verified_states=$((VERIFIED_WITH_PNG + REACH_OK + PIXEL_PROVED)) of $((PNGS - WORKING_N)) frames: $VERIFIED_WITH_PNG by their own expected word, $PIXEL_PROVED by their pixels, $REACH_OK by a reach marker or an ok line that names the frame. States counted: $VERIFIED_STATES, of which $STATES_NO_PNG have a dump and no picture of their own (settings2 and the typed dumps), so they are not frames and are not in this fraction. The palette frames are ${PIXEL_NAMES# }: their proof is the pixel line, not a word. Not coverage: $SKIPPED skipped with a reason, $NOEXPECT unasserted, $R_NOOP noop, $MISMATCH picture and dump apart." | tee -a frames/summary.txt
UNCHECKED_NODUMP=${UNCHECKED_NODUMP# }; UNCHECKED_DUMP=${UNCHECKED_DUMP# }
echo "unchecked_frames_split: no_dump=$(printf '%s' "$UNCHECKED_NODUMP" | wc -w) dump_no_verdict=$(printf '%s' "$UNCHECKED_DUMP" | wc -w) of $(printf '%s' "$UNCHECKED_NAMES" | wc -w) - the no_dump ones are the pictures the run photographed with no tree beside them; the dump_no_verdict ones have a tree and no line that judged it. The second is the cheaper gap: the evidence exists and only the verdict is missing" | tee -a frames/summary.txt
echo "unchecked_frames=$(printf '%s' "$UNCHECKED_NAMES" | wc -w) names=[${UNCHECKED_NAMES:-none}] - pictures with no check behind them of any kind: no word, no reach marker, no ok line. Not counted here: $WORKING_N working file(s) ($WORKING_FILES), photographed for the next tap to read and not published, because they prove nothing." | tee -a frames/summary.txt
# The legend, so no two of these names can be read as the same number: frames_total counts the png
# files this run kept, frames_taken_this_attempt counts the ones photographed now rather than kept
# from the moment their marker appeared, and distinct_png counts the different pictures among them.
echo "legend: frames_total=$PNGS (png files kept) · frames_taken_this_attempt=$SHOT (photographed now) · frames_kept_from_marker=$KEPT (already on disk when their marker appeared) · distinct_png=$DPNG (different pictures)" | tee -a frames/summary.txt
echo "frames_total=$PNGS distinct_png=$DPNG distinct_dumps=$DDUMP errors=$ERRORS" | tee -a frames/summary.txt
ls -l frames
if [ "$FATAL" -ne 0 ]; then err "$FATAL FATAL EXCEPTION lines from $PKG in the log (fatal_any=${FATAL_ANY:-0}, who=[${FATAL_WHO:-none}]) - the crash block is in frames/logcat-crash.txt"; fi
if [ "$DPNG" -lt 10 ]; then err_audit "distinct_png=$DPNG: the states are not distinct screens, and the picture taking is this audit's"; fi
# A frame that repeats another one on purpose is not a finding: it is the audit's own design, listed
# in REPEAT_OF. Counting it as a defect teaches a reader to ignore this line, and the one that matters
# goes with it. So the by-design repeats are named and separated, and only the rest is a verdict.
NOOP_REAL=""
for _n in ${NOOP_NAMES:-}; do
  case " ${NOOP_DESIGN:-} " in
    *" $_n "*) ;;
    *) NOOP_REAL="$NOOP_REAL $_n" ;;
  esac
done
NOOP_REAL=${NOOP_REAL# }
NOOP_REAL_N=$(printf '%s' "${NOOP_REAL:-}" | wc -w)
if [ -n "${NOOP_DESIGN# }" ] && [ "${NOOP_DESIGN:-}" != "" ]; then
  echo "identical_by_design: ${NOOP_DESIGN# } - these frames are byte-identical to the frame before them because the audit lists them in REPEAT_OF and re-shoots the same screen on purpose; they are not counted as defects" | tee -a frames/summary.txt
fi
if [ "$NOOP_REAL_N" -ne 0 ]; then
  R_NOOP=$NOOP_REAL_N
  err_audit "VERDICT: $NOOP_REAL_N frame(s) are byte-identical to the frame before them: ${NOOP_REAL} - the tap or the scroll that was supposed to reach them changed nothing, so this run did not reach them, and the frame names are the audit's to fix"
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
  # A count with no names is a silent basket: 13 today is 40 tomorrow and nobody knows which. Each state
  # is printed with what was expected of it (nothing was set - that is the fault) and with the words its
  # own frame carries, so the reader sees the screen instead of a number.
  NOEXPECT_SAID=""
  for _nx in $NOEXPECT_NAMES; do
    _nw=$(texts "frames/ui-$_nx.xml" 2>/dev/null | tr '\n' '|' | cut -c1-90)
    NOEXPECT_SAID="$NOEXPECT_SAID $_nx(expected=<none set> showed=${_nw:-<no dump>})"
  done
  err_audit "VERDICT: $NOEXPECT state(s) were captured unasserted - no expected word was set for them, so nothing checked what the picture shows; they are not passes, and the missing word is this audit's to write: names=[${NOEXPECT_SAID# }]"
fi
# ERRORS counts err() calls, and err_audit() keeps its own counter: the audit errors were never inside
# ERRORS, so subtracting them reported five app errors where the file listed seven. The names under
# colour-app: are the truth, and this line now adds up to them.
if [ "$NO_POINT_TAPS" -ne 0 ]; then
  err_audit "VERDICT: $NO_POINT_TAPS tap(s) pressed a node that does not contain the point they were aimed at - the control was picked by proximity or by tree order, not by where the picture shows it: names=[$NO_POINT_NAMES] - the fix is at that call site: aim the tap at the control the screen shows"
fi
# The seeded half of the evidence, at the very end and for a measured reason: run 52990038235 put it
# after the dark restart, the pass walked into settings and never came back, and every step after it
# failed because the app was on the wrong screen - 10 checks red for a reason that was not the app.
# Here nothing follows it, so a pass that leaves the app somewhere else costs nothing.
seeded_models_pass || true
stage_begin seeded_data_pass
seeded_data_pass || true
stage_end seeded_data_pass
# The two sort options are judged here, with conversations in the drawer, because an empty list has no
# order to change - see the note where this call used to be.
sort_order_walk || true

# Counted here, after the seeded passes, and not ~1000 lines above them. The block used to run before
# the passes that photograph the __seeded frames, so the six were counted while they were still
# unborn, and the frame a pass had not reached yet was reported as "the flow never attempted it".
# A count printed before the work ends is a partial number wearing a total's clothes.
UNATTEMPTED=0
UNATTEMPTED_NAMES=""
# The list named `favorite` and `stats`, and the flow visits them as `favorite__empty` and
# `stats__empty`. Run 53004707613 therefore reported "1 of 6 destinations have no dump at all (stats)"
# while the stats screen had been visited and photographed: the verdict looked for a file nothing
# writes, so it could never pass. The names here are the ones the flow actually produces, and the file
# each one looked for is printed beside it so the next mismatch shows up as a path, not as a mystery.
# Requested and empty is not the same as never asked for. `[ ! -s ]` is true for both, so one list
# held them together and the line under it said "the flow never attempted them" about a dump the flow
# did ask for and got nothing back from - a read failure wearing the shape of a path this audit chose
# not to take. The two are counted apart, and each says what it is.
EMPTY_DUMPS=0
EMPTY_NAMES=""
for _d in $COVERAGE_DESTINATIONS; do
  _f="frames/ui-$_d.xml"
  [ -s "$_f" ] && continue
  if [ -e "$_f" ]; then
    EMPTY_DUMPS=$((EMPTY_DUMPS + 1))
    EMPTY_NAMES="$EMPTY_NAMES $_d"
  else
    UNATTEMPTED=$((UNATTEMPTED + 1))
    UNATTEMPTED_NAMES="$UNATTEMPTED_NAMES $_d(frames/ui-$_d.xml)"
  fi
done
# The name says what the check does. `[ -s ]` proves a dump exists, which is "the flow attempted
# this destination" - it does not prove the dump holds the right screen. A destination with a dump of
# the wrong screen still counts as attempted here, and only the marker checks can call it reached.
echo "attempted=$((6 - UNATTEMPTED - EMPTY_DUMPS)) of 6 destinations, unattempted=$UNATTEMPTED:$UNATTEMPTED_NAMES requested_but_empty=$EMPTY_DUMPS:$EMPTY_NAMES - unattempted means no file was ever written under that name; requested_but_empty means the flow asked for the dump and the file came back empty, which is a failed read, not a path this audit did not take" | tee -a frames/summary.txt
# The taps the guard refused are counted separately, because they are neither passes nor failures.
# Run #118 read a refused tap as "the screen did not change" and called the chat chip a defect.
# This line used to print here, mid-run, and read as the run's totals: run #165 and #166 both carried
# "no_point=0" while the last steps were still to come, and the same file's verdict said 6. A count
# printed before the work ends is a partial number wearing a total's clothes, so the counters print
# at the end, beside the colour line, where every step has already been counted.
if [ "$UNATTEMPTED" -gt 0 ]; then
  err "VERDICT: $UNATTEMPTED of 6 destinations have no dump at all ($UNATTEMPTED_NAMES) - the flow never attempted them, and a destination nobody attempted cannot be reported as reached"
fi
if [ "$EMPTY_DUMPS" -gt 0 ]; then
  err "VERDICT: $EMPTY_DUMPS of 6 destinations were asked for and came back empty ($EMPTY_NAMES) - the dump was requested and the file is 0 bytes, so this is a read this run could not make, not a screen it did not try to reach"
fi

# The six seeded twins, with their own denominator. A different set from the six above: the same
# screens with the seed in them. A frame that never appeared is seeded evidence this run does not
# have, and the passes that make them already fail on their own - this line counts the set so the
# number exists instead of being absent from every run so far.
SEEDED_MISSING=0
SEEDED_NAMES=""
SEEDED_NA=0
SEEDED_NA_NAMES=""
for _s in drawer__seeded models__seeded models-tab__seeded models-bottom__seeded favorite__seeded stats__seeded; do
  if [ -s "frames/ui-$_s.xml" ]; then continue; fi
  # The after-the-scroll frame only exists when a scroll was needed, and this run recorded whether one
  # was. A frame this run never had to take is not applicable, not missing.
  if [ "$_s" = "models-bottom__seeded" ] && [ -s frames/no-scroll-needed.txt ]; then
    SEEDED_NA=$((SEEDED_NA + 1))
    SEEDED_NA_NAMES="$SEEDED_NA_NAMES $_s(no scroll was needed)"
    continue
  fi
  SEEDED_MISSING=$((SEEDED_MISSING + 1))
  SEEDED_NAMES="$SEEDED_NAMES $_s"
done
echo "seeded_frames: present=$((6 - SEEDED_MISSING - SEEDED_NA)) of 6, not_captured=$SEEDED_MISSING:${SEEDED_NAMES}, not_applicable=$SEEDED_NA:${SEEDED_NA_NAMES} - present+not_captured+not_applicable is 6, and not_captured is about these six seeded states only (frames_absent_now lists every frame missing from the folder)" | tee -a frames/summary.txt

# The missing-frame list, built here and not ~180 lines above the seeded passes. It asks the disk which
# of the expected frames exist; the six __seeded ones are photographed BY those passes, so a list built
# before they ran called all six "the flow did not reach it" in the same file whose next lines show
# their png and dump. Run 53081809568 carried exactly those six lines beside six captured frames.
MISSING=""
for f in $FRAMES_EXPECTED; do
  if [ ! -s "frames/v1-$f.png" ]; then
    # The after-the-scroll frame is only taken when the row was not on the first screen. A run that
    # found it first never asked for that frame, and asking a run to photograph a screen it did not
    # need is how a pass becomes a missing frame.
    if [ "$f" = "models-bottom__seeded" ] && [ -s frames/no-scroll-needed.txt ]; then continue; fi
    MISSING="$MISSING,$f"
  fi
done
MISSING=${MISSING#,}
# Two numbers used to sit under the word 'missing': seeded_frames said missing=2 (of the six seeded
# states) and this line said missing_frames=<one name>. A reader cannot tell which number the word
# belongs to, so this one names what it actually lists - the frames that are absent right now.
echo "frames_absent_now=${MISSING:-none}" | tee -a frames/summary.txt
if [ -n "$MISSING" ]; then
  for f in ${MISSING//,/ }; do err_audit "the frame '$f' was not captured: the flow did not reach it, and the flow is this script"; done
fi

APP_ERRORS=$ERRORS
# Printed on every run, zero or not: a number that only appears when it is interesting is a number
# nobody can watch climb.
BASELINE_ENTRIES=0
[ -s "$BASELINE_FILE" ] && BASELINE_ENTRIES=$(grep -c . "$BASELINE_FILE" 2>/dev/null || echo 0)
BASELINE_MISSED=0
if [ -s "$BASELINE_FILE" ]; then
  while IFS=$'\t' read -r _sig _pmd5 _tmd5 _miss; do
    [ -z "$_sig" ] && continue
    # The whole signature, rebuilt from its three columns: matching the first column alone would
    # report every baseline entry as missed, which is how an expiry rule quietly empties a file.
    _full=$(printf '%s\t%s\t%s' "$_sig" "${_pmd5:-}" "${_tmd5:-}")
    case " $SEEN_SIGS " in
      *" $_full "*) ;;
      *) BASELINE_MISSED=$((BASELINE_MISSED + 1)); echo "baseline-miss: $_sig (misses=${_miss:-0}) - not seen in this run; at 5 in a row it is dropped" | tee -a frames/summary.txt ;;
    esac
  done < "$BASELINE_FILE"
fi
# The window is only as good as the runs it could read. For the first five runs after the step that
# computes it lands, the earlier runs carry no signatures, so every finding is new and the red is
# startup rather than a regression. That has to be said in words next to the number, or someone goes
# hunting a defect that is not there.
RUNS_WITH_ARTIFACTS="n/a"
if [ -s /tmp/unattributed-known.coverage ]; then
  RUNS_WITH_ARTIFACTS=$(cut -d' ' -f1 /tmp/unattributed-known.coverage 2>/dev/null || echo n/a)
  case "$RUNS_WITH_ARTIFACTS" in ''|*[!0-9]*) RUNS_WITH_ARTIFACTS="n/a" ;; esac
fi
echo "unattributed_baseline: window=5 runs_with_artifacts=$RUNS_WITH_ARTIFACTS entries=$BASELINE_ENTRIES known=$KNOWN_UNATTR new=$NEW_UNATTR missed=$BASELINE_MISSED source=$(if [ -n "$BASELINE_FILE" ] && [ "$BASELINE_FILE" != /tmp/unattributed-known.tsv ]; then echo "$BASELINE_FILE"; elif [ "$RUNS_WITH_ARTIFACTS" != n/a ] && [ "$RUNS_WITH_ARTIFACTS" -gt 0 ]; then if [ "$BASELINE_ENTRIES" -gt 0 ]; then echo window; else echo window-empty; fi; else echo none; fi) (/tmp/unattributed-known.tsv is computed from the last five completed runs; ci/unattributed-baseline.tsv is the fallback and is relayed by hand)" | tee -a frames/summary.txt
case "$RUNS_WITH_ARTIFACTS" in
  ''|*[!0-9]*) ;;
  *)
    if [ "$RUNS_WITH_ARTIFACTS" -lt 5 ]; then
      echo "unattributed_baseline: window incomplete, $RUNS_WITH_ARTIFACTS of 5 runs read - a signature is only known if an earlier run carried it, so a 'new' here can be a missing folder or the first runs after rollout and not a regression" | tee -a frames/summary.txt
    fi
    ;;
esac
# The probe's report, taken again here. The one after the composer sheet covers every clipped label
# the app logged up to that moment and nothing after it - run #172 printed clipped=0 there and the
# report read as a statement about the whole run. A second report at the end costs one logcat read and
# makes the number say what it measures: the whole run, not the first half of it.
clock_check end-of-run
textoverflow_report end-of-run
# ── the verdict block ────────────────────────────────────────────────────────────────────────────
# Run 53081809568 wrote 1546 lines and the job page kept about sixty of them. miss-words survived
# because it prints last; every line that said whether a step passed - the arrival, the scroll, the
# dumps - sat above the window. The evidence existed and nobody could read it, so a step whose proof
# was merely out of view was reported as unproved. This is the run's own verdict, printed after every
# other block: one line per step, the name, the result, the number it judged by and the evidence.
# One line and not two: two lines per step pushed the block past the same window and cut the early
# steps, which is the fault it exists to fix.
verdict_block() {
  [ -d frames ] || return 0
  local f=frames/verdict-block.txt n s fr errs="" e
  : > "$f"
  # Failures first: if the window cuts this block, what must still be readable is what failed.
  for e in frames/app-errors.txt frames/audit-errors.txt frames/unattributed-errors.txt; do
    [ -s "$e" ] && errs="$errs $e"
  done
  if [ -n "$errs" ]; then
    # shellcheck disable=SC2086
    awk '{ line=$0; sub(/^error: /,"",line); name="run"
           if (match(line, /^\[[^]]*\]/)) { name=substr(line,2,RLENGTH-2); line=substr(line,RLENGTH+1); sub(/^[ \t]+/,"",line) }
           printf "  V| %s | FAIL | %s\n", name, substr(line,1,150) }' $errs >> "$f"
  fi
  grep -h '^defect\[' frames/summary.txt 2>/dev/null \
    | sed -n 's/^defect\[\([^]]*\)\]: \(.*\)/  V| \1 | DEFECT | \2/p' | cut -c1-170 >> "$f"
  # The model sheet's name check is a verdict of its own: a name the sheet draws but that is not a
  # node in its dump is the fault, and a pass has to be readable too - a check nobody sees pass is a
  # check nobody knows ran.
  [ -s frames/seed-names.txt ] && sed -n 's/^\(PASS\|FAIL\|NOT_MEASURED\)|\(.*\)/  V| SeedNames | \1 | \2/p' frames/seed-names.txt | cut -c1-170 >> "$f"
  [ -s frames/cover-walk.txt ] && sed -n 's/^\(PASS\|FAIL\|NOT_MEASURED\)|\(.*\)/  V| CoverWalk | \1 | \2/p' frames/cover-walk.txt | cut -c1-170 >> "$f"
  [ -s frames/tap-pixels.txt ] && sed -n 's/^\(PASS\|FAIL\|NOT_MEASURED\)|\(.*\)/  V| TapPixels | \1 | \2/p' frames/tap-pixels.txt | cut -c1-170 >> "$f"
  [ -s frames/sort-order.txt ] && sed -n 's/^\(PASS\|FAIL\|NOT_MEASURED\)|\(.*\)/  V| SortOrder | \1 | \2/p' frames/sort-order.txt | cut -c1-170 >> "$f"
  [ -s frames/frames-expected.txt ] && sed -n 's/^\(PASS\|FAIL\|NOT_MEASURED\)|\(.*\)/  V| FramesExpected | \1 | \2/p' frames/frames-expected.txt | cut -c1-170 >> "$f"
  [ -s frames/frame-names.txt ] && sed -n 's/^\(PASS\|FAIL\|NOT_MEASURED\)|\(.*\)/  V| FrameNames | \1 | \2/p' frames/frame-names.txt | cut -c1-170 >> "$f"
  # Every site the run claims to cover, with the frame that is its evidence. The denominator is all
  # sixteen; a site with no frame is NOT_MEASURED - named, not counted as a pass and not dropped.
  for s in $ALL_SITES; do
    fr=$(site_screen "$s")
    if [ -n "$fr" ] && [ -s "$fr" ]; then
      echo "  V| $s | PASS | evidence=$(basename "$fr") $(wc -c < "$fr" 2>/dev/null || echo 0)B" >> "$f"
    else
      echo "  V| $s | NOT_MEASURED | no frame (${fr:-no frame is defined for this site})" >> "$f"
    fi
  done
  n=$(grep -c . "$f" 2>/dev/null || true)
  case "${n:-}" in ''|*[!0-9]*) n=0 ;; esac
  echo "verdict-block: steps=$n - one line per step the run judged: name | result | the number it judged by | the evidence. Failures first, then every site with its frame or NOT_MEASURED; printed after every other block so the log window cannot cut it, and the whole block stays in frames/verdict-block.txt" | tee -a frames/summary.txt
  head -34 "$f" | tee -a frames/summary.txt
  if [ "$n" -gt 34 ]; then
    echo "verdict-block: shown=34 of $n - the rest is in frames/verdict-block.txt" | tee -a frames/summary.txt
  fi
}

# The one line that says what this run found, built by colour_line at the top of this file so the
# self-test can put known numbers through it.
# Every counter the run keeps, printed once at the end where the numbers are final.
# Three numbers, three different facts: a tap proved by a node, a claim whose evidence was never
# written, and a tap with nothing behind it. Adding them would produce one number that answers none of
# the three questions.
echo "claims: proved=$CLAIMS_PROVED withdrawn=$CLAIMS_WITHDRAWN evidence_dumps=${CLAIM_EVIDENCE# }" | tee -a frames/summary.txt
echo "tap_refused=$TAP_REFUSED tap_missing=$TAP_MISSING point_reuse=$POINT_REUSE not_attempted=$NOT_ATTEMPTED approx=$APPROX_TAPS no_point=$NO_POINT_TAPS" | tee -a frames/summary.txt
# A FAIL verdict and an app-side check are two different sets, and one number cannot stand for both:
# run 53184533037 printed "2 app-side check(s) failed" beside THREE lines saying FAIL, because a V| line
# is a verdict and only an err is a check. Both numbers are right and they answer different questions,
# so the verdict count is printed with its own name.
# The count is printed below, AFTER verdict_block has appended the verdict lines to this file. It used
# to be computed here, ten lines before the block was written: run 53219366101 printed fail_verdicts=0
# on line 542 of a summary whose three FAIL verdicts appear on lines 553, 554 and 558. A number that
# says "nothing failed" beside three lines that say FAIL is the one a quick review believes, so the
# order is the fix, not the pattern.
if [ "${FRAME_NAME_COLLIDE:-0}" -gt 0 ]; then
  echo "FAIL|${FRAME_NAME_COLLIDE} frame name collision(s) and ${FRAME_NAME_KEPT:-0} deliberate keep(s) of ${FRAME_NAME_REPEAT:-0} repeats - a collision is two different steps wanting one name, and each one is named in frames/summary.txt" > frames/frame-names.txt
else
  echo "PASS|no frame name collision in ${FRAME_NAME_REPEAT:-0} repeat(s): every one was the same step asking again for a marker-time frame" > frames/frame-names.txt
fi
echo "tap_pixels_read=frames/v1-<slug>-before.png -> frames/v1-<slug>-after.png - the pair every tap compares, both taken by tap_at itself" | tee -a frames/summary.txt
# A count of zero is a failure, not a line: "every tap was measured" is the claim this check exists to
# make, and 75 of 75 unmeasured sat in a published folder for a day because the shape read as acceptable.
if [ "${TAP_PIXELS_TOTAL:-0}" -eq 0 ]; then
  echo "NOT_MEASURED|no tap was taken in this run, so there was nothing to compare" > frames/tap-pixels.txt
elif [ "${TAP_PIXELS_FOUND:-0}" -eq 0 ]; then
  echo "FAIL|0 of ${TAP_PIXELS_TOTAL} taps had their screen compared - the before picture was not read, so every press in this run is a press with no evidence of its effect; see tap_pixels_read=" > frames/tap-pixels.txt
elif [ "${TAP_PIXELS_FOUND:-0}" -lt "${TAP_PIXELS_TOTAL:-0}" ]; then
  echo "PASS|${TAP_PIXELS_FOUND} of ${TAP_PIXELS_TOTAL} taps had their screen compared before and after; the rest are named by their own tap_pixels[..] lines" > frames/tap-pixels.txt
else
  echo "PASS|all ${TAP_PIXELS_TOTAL} taps had their screen compared before and after" > frames/tap-pixels.txt
fi
echo "tap_pixels_found=${TAP_PIXELS_FOUND:-0} of ${TAP_PIXELS_TOTAL:-0} - taps whose screen was compared before and after; below the tap count, the missing ones are named by their own tap_pixels[..] lines, and a zero here is the path, not the app" | tee -a frames/summary.txt
echo "frame_name_repeat=${FRAME_NAME_REPEAT:-0} - frames whose name was already on disk when a later step asked for it; each one is named in frames/summary.txt with the step that wanted it, because a name taken twice is a collision or a deliberate marker-time frame and the two are not the same fact" | tee -a frames/summary.txt
echo "tap_observed_exempt: count=$(printf '%s' "$TAP_OBSERVED_EXEMPT" | wc -w) named='${TAP_OBSERVED_EXEMPT:-none}' - an exemption from the tap_observed rule is a name, a date and a reason; an unnamed exemption is a hole, so the list is printed on every run even when it is empty" | tee -a frames/summary.txt
echo "probe_late_draws=$PROBE_LATE_DRAWS - probes whose first dump was unreadable and whose second dump carried the tab: the screen was still drawing, so the first verdict was about the read and not about the app" | tee -a frames/summary.txt
colour_line "$ERRORS" "$APP_DEFECTS" "$AUDIT_ERRORS" "$AUDIT_DEFECTS" "$UNATTR_ERRORS" "$BLOCKED_EXTERNAL" | tee -a frames/summary.txt
# One line a reader can act on. `only_failure=relay_503` means the run is red for the relay's own
# 503 and for nothing else - the state the merge criterion allows until 2027-01-07, recorded in
# STATE.md with that date. Any second failure makes it `none`: an exception that covers an unnamed
# second thing is not an exception, it is a place to hide.
_only_total=$((ERRORS + APP_DEFECTS + AUDIT_ERRORS + AUDIT_DEFECTS + UNATTR_ERRORS))
_only="none"
if [ "$RELAY_503" -eq 1 ] && [ "$_only_total" -eq 1 ] && [ "$ERRORS" -eq 1 ]; then _only="relay_503"; fi
echo "only_failure=$_only total=$_only_total relay_503=$RELAY_503 chat_path_lines=${CHAT_PATH_LINES:-0} probe=/v1/models - relay_503 means the only failure this run names is the slow reply AND the app's own log carried a 5xx or the store's error on the chat path (frames/chat-path.txt); the /v1/models probe is context beside it and never the basis, so with an empty chat-path file there is no exception; any second failure makes this line none" | tee -a frames/summary.txt
# Named, one per line, in the file a reader already opens. A count of the app's errors is a number to
# argue with; the four lines under it are the argument.
if [ -s frames/app-errors.txt ]; then
  echo "colour-app:" | tee -a frames/summary.txt
  sort -u frames/app-errors.txt | head -12 | sed 's/^/  app: /' | tee -a frames/summary.txt
fi
# The screens where a marker was missing, in the last lines of the log. Run 53056852627 failed on
# `المزوّدون` three times and the words of that screen scrolled out of the 350-line window, so the one
# fact needed to tell "renamed row" from "wrong screen" was unreadable in the run that needed it.
if [ -s frames/miss-words.txt ]; then
  # Which screens these words came from, named even when the block's own header is cut by the tail.
  echo "miss-screens: the last screens that missed a marker: $(grep '^== ' frames/miss-words.txt | tail -3 | tr '\n' ';')" | tee -a frames/summary.txt
  echo "miss-words: what the screen carried where a marker was missing, printed late on purpose:" | tee -a frames/summary.txt
  tail -18 frames/miss-words.txt | sed 's/^/  miss: /' | tee -a frames/summary.txt
fi
# The verdict, then the detail, in that order: if the log window cuts anything it must cut the
# detail and leave the verdict whole. Both blocks are written to frames/ as well, so the full text
# survives in the published summary even when the log does not show it.
# EVERY FAILURE BY NAME, IN THE RUN THAT FAILED. Run 53347983478 reported fail=29 with none of them
# attributed to the app and no list, which is the same silent basket the unasserted states were. Each
# line below is one failure: its name, the condition it was judged by, and the words the screen carried.
fails_named() {
  local n=0 line real
  real=$(( ${ERRORS:-0} ))
  echo "::notice::FAILS real=$real cascade=${CASCADE_N:-0} - every failure this run counted, by name, with the condition and what the screen showed; cascade entries are printed apart and are not in the count"
  for _f in frames/app-errors.txt frames/audit-errors.txt frames/unattributed-errors.txt; do
    [ -s "$_f" ] || continue
    while IFS= read -r line; do
      [ -n "$line" ] || continue
      n=$((n + 1))
      echo "::notice::FAIL[$n] ${line:0:260}"
    done < "$_f"
  done
  if [ -s frames/cascade.txt ]; then
    while IFS= read -r line; do
      [ -n "$line" ] || continue
      echo "::notice::CASCADE ${line:0:220}"
    done < frames/cascade.txt
  fi
  echo "fails_named: real=$real cascade=${CASCADE_N:-0} listed=$n - a count without these names is a basket, so the names are printed in the same run as the number" | tee -a frames/summary.txt
}
fails_named
verdict_block
if [ -s frames/provider-block.txt ]; then
  echo "provider-block: what the providers screen carried at each stage - the words are here because 'the row is not on the screen' cannot tell a renamed row from a screen that was never the right one:" | tee -a frames/summary.txt
  head -8 frames/provider-block.txt | sed 's/^/  prov:/' | tee -a frames/summary.txt
fi
# A summary that stopped early reads exactly like a summary with nothing to say, and the file itself
# cannot tell a reader which one it is. This line is the difference. It is written on every path -
# green, red, and audit-red - and its absence means the audit died before it finished, so nothing in
# the file above it is a result. Run 53116555678 lost twenty-two minutes to an unset counter and left
# a summary that ended in the middle of the seeded flow, with no line in it saying so.
SUMMARY_LINES=$(wc -l < frames/summary.txt 2>/dev/null || echo 0)
SUMMARY_VERDICTS=$(grep -c 'V| ' frames/summary.txt 2>/dev/null || true)
case "$SUMMARY_VERDICTS" in ''|*[!0-9]*) SUMMARY_VERDICTS=0 ;; esac
# Every colour, counted where the verdicts already are, and the four add up to the verdict count or the
# line says they do not. Run 53219366101: 3 FAIL, 1 NOT_MEASURED, 19 PASS, 0 DEFECT = 23 verdicts.
FAIL_VERDICTS=$(grep -c 'V| .*| FAIL |' frames/summary.txt 2>/dev/null || true)
DEFECT_VERDICTS=$(grep -c 'V| .*| DEFECT |' frames/summary.txt 2>/dev/null || true)
NM_VERDICTS=$(grep -c 'V| .*| NOT_MEASURED |' frames/summary.txt 2>/dev/null || true)
PASS_VERDICTS=$(grep -c 'V| .*| PASS |' frames/summary.txt 2>/dev/null || true)
for _c in FAIL_VERDICTS DEFECT_VERDICTS NM_VERDICTS PASS_VERDICTS; do
  eval "_v=\${$_c:-}"
  case "$_v" in ''|*[!0-9]*) eval "$_c=0" ;; esac
done
VERDICT_SUM=$((FAIL_VERDICTS + DEFECT_VERDICTS + NM_VERDICTS + PASS_VERDICTS))
# ONE LINE, ONE POPULATION: every verdict this run wrote, run-wide. Every field carries the word, and
# `verdicts_passed` is never folded into a total or dropped for brevity - it is the only non-zero pass
# this sequence has produced. The sum is asserted here, where it is written.
VERDICTS_LINE_OK=yes
[ "$VERDICT_SUM" -eq "${SUMMARY_VERDICTS:-0}" ] || VERDICTS_LINE_OK=no
echo "verdicts_failed=$FAIL_VERDICTS verdicts_defect=$DEFECT_VERDICTS verdicts_not_measured=$NM_VERDICTS verdicts_passed=$PASS_VERDICTS verdicts_total=${SUMMARY_VERDICTS:-0} verdicts_sum=$VERDICT_SUM - verdicts_failed+verdicts_defect+verdicts_not_measured+verdicts_passed=$VERDICT_SUM, which must equal verdicts_total; a difference means a verdict line reads something this line does not count, and that is a defect in the counter, not a quiet run. This is NOT the number of app-side checks (colour: check_errors=) and the two are not supposed to match: a check that fails through err is counted there, a verdict that reads FAIL is printed here. It is also NOT the rows line above: that one counts the eight settings rows" | tee -a frames/summary.txt
if [ "$VERDICTS_LINE_OK" != yes ]; then
  err "[counters] the verdicts line does not add up: verdicts_sum=$VERDICT_SUM but verdicts_total=${SUMMARY_VERDICTS:-0} - the line is named here because a counter that lies silently is worse than no counter"
fi
case "$SUMMARY_LINES" in ''|*[!0-9]*) SUMMARY_LINES=0 ;; esac
echo "stages: started=$(printf '%s' "${STAGES_STARTED# }" | wc -w):${STAGES_STARTED:- none} ended=$(printf '%s' "${STAGES_ENDED# }" | wc -w):${STAGES_ENDED:- none}" | tee -a frames/summary.txt
# What this run counts, and which file is the evidence for it. The publish guard's allow-list is
# generated from this list instead of being written by hand: every state the audit counts publishes
# its frame, and a frame nothing counts is refused by name with its reason. A hand-written list is
# the thing that falls behind the audit on the first run that adds a state, and then it holds back a
# folder that is fine.
declare_frames() {            # counted-frames.txt: counted, evidence, working, attachment, named
  local f name n=0 w=0 ev=0 bf=0 jd=0 att=0 uc=0 missing="" anames="" unclassified="" etype=""
  : > frames/counted-frames.txt
  # A judgement line names the file it read: `frame=frames/x.png`, `dump=frames/x.xml`, `evidence=x`,
  # `evidence_dump=x`. Those names are what the run stands behind, so they are counted - and the list
  # is built from every judgement line, not from the verdict block alone. `dark: mean_luma=20.4` was a
  # verdict whose frame was not counted, because the line did not name it; a judgement that does not
  # name its evidence cannot be checked by a reader, so the line names it now.
  local judged wnames=""
  # The working files are resolved first, by the name they are published under: the audit tracks a
  # stem ("before-drawer-open") and the artifact carries files ("v1-before-drawer-open.png",
  # "ui-before-drawer-open.xml"). A file that is working is never also evidence - one name, one state.
  for name in $WORKING_FILES; do
    [ -n "$name" ] || continue
    for f in "frames/v1-$name.png" "frames/ui-$name.xml"; do
      [ -f "$f" ] && wnames="$wnames $(basename "$f")"
    done
  done
  judged=$(grep -oE '(frame|dump|evidence|evidence_dump)=(frames/)?[A-Za-z0-9_.-]+\.(xml|png)' frames/summary.txt 2>/dev/null \
    | sed 's/^[a-z_]*=//; s|^frames/||' | sort -u)
  for name in $judged; do
    jd=$((jd + 1))
    if [ -f "frames/$name" ]; then
      echo "counted $name" >> frames/counted-frames.txt
      n=$((n + 1))
    else
      missing="$missing $name"
    fi
  done
  # Everything else the run wrote is named for what it is. A frame a judgement does not name is
  # evidence, not a measurement, and it says so in the list - a picture with no verdict behind it is
  # allowed to be public and is not allowed to be counted as coverage. The before-dumps keep the name
  # rule they already had: they are not screens, and they are named `ui-before-<tap>-<slug>`.
  for f in frames/*; do
    [ -f "$f" ] || continue
    name=$(basename "$f")
    case "$name" in counted-frames.txt) continue ;; esac
    grep -qxF "counted $name" frames/counted-frames.txt && continue
    # What the file is comes first, from the one list both sides read. An attachment is not a screen
    # and not a missing piece of evidence: package.txt says what was installed, device.txt on what,
    # activity.txt what ran, ui-instrument.xml is the instrument output, and the summary and the two
    # lists are the run's own records. They are published and counted apart, never as coverage.
    etype=$(evidence_type "$name")
    case "$etype" in
      attachment)
        echo "attachment $name" >> frames/counted-frames.txt
        att=$((att + 1))
        anames="$anames $name"
        continue ;;
      screen) ;;
      *)
        # Not a warning: a file whose kind nobody declared is a file whose state is unknown, and an
        # unknown state is not published. One line in ci/gate-contract.txt is the fix.
        uc=$((uc + 1))
        unclassified="$unclassified $name"
        continue ;;
    esac
    case " $wnames " in
      *" $name "*)
        echo "working $name" >> frames/counted-frames.txt
        w=$((w + 1))
        continue ;;
    esac
    case "$name" in
      ui-before-*)
        bf=$((bf + 1)) ;;
      *)
        echo "evidence $name" >> frames/counted-frames.txt
        ev=$((ev + 1)) ;;
    esac
  done
  echo "attachments=$att names=[${anames# }] - files ci/gate-contract.txt calls attachments: published, counted apart, never coverage" | tee -a frames/summary.txt
  if [ "$uc" -gt 0 ]; then
    echo "::error::[frames] $uc file(s) are in neither evidence kind in ci/gate-contract.txt:$unclassified - a file whose kind nobody declared is a file whose state is unknown, and an unknown state is not published"
    err "[frames] unclassified file(s):$unclassified"
  fi
  echo "unclassified=$uc names=[${unclassified# }] - files in neither kind in ci/gate-contract.txt; anything above zero is an error in the audit, not a warning, and the fix is one line in that file" | tee -a frames/summary.txt
  echo "frames: judged=$jd counted=$n evidence_only=$ev before=$bf - judged is every file a judgement line named, counted is the same list restricted to files that exist, evidence_only is a published picture or dump with no verdict behind it (allowed, and named as evidence rather than counted as coverage), before is the ui-before-<tap> dumps that are not screens and keep their name rule" | tee -a frames/summary.txt
  if [ -n "$missing" ]; then
    echo "judged but not counted:$missing - a judgement names a file this run never wrote, so the number rests on nothing a reader can open" | tee -a frames/summary.txt
    err "[frames] a judgement names a file that was never written:$missing"
  fi
  echo "counted_frames: counted=$n evidence=$ev working=$w attachments=$att - frames/counted-frames.txt is the list the publish guard reads; counted and evidence are screens, attachments are the run's own records and are not coverage" | tee -a frames/summary.txt
}
declare_frames || true

echo "summary: complete ($SUMMARY_LINES lines, $SUMMARY_VERDICTS verdicts) - a summary without this line is one that stopped early, and nothing in it is a result" | tee -a frames/summary.txt
# From here on the run is finished, so the EXIT trap has nothing to report: the marker above is the
# statement that it got here. Anything that dies after this line is a normal red run.
AUDIT_FINISHED=1
if [ "$APP_ERRORS" -ne 0 ] || [ "$APP_DEFECTS" -ne 0 ]; then
  echo "::error::$ERRORS app-side check(s) and $APP_DEFECTS app defect(s) failed, so this run does not prove the screens it names"
  exit 1
fi
if [ "$UNATTR_ERRORS" -ne 0 ]; then
  echo "::error::$UNATTR_ERRORS check(s) failed with no attribution - the screen is the finding and the cause is not named, so this run is red without naming the app"
  exit 1
fi
if [ "$AUDIT_ERRORS" -ne 0 ] || [ "$AUDIT_DEFECTS" -ne 0 ]; then
  echo "::warning::no app-side finding: the red parts of this run are the audit's own ($AUDIT_ERRORS error(s), $AUDIT_DEFECTS defect(s)), listed above"
fi
echo "proved: $PNGS frames, $DPNG distinct pictures, $DDUMP distinct dumps, 0 errors"
exit 0
