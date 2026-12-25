set -uo pipefail
# Photographs the screens behind the gate. One dump and one png per state, every tap found by its
# text in the dump rather than by a saved coordinate, and a run that did not reach the screens it
# claims FAILS instead of printing a red line and exiting zero.
mkdir -p frames
ERRORS=0
# The words the app writes, read from the workflow that defines them. A copy in this script is how
# a check quietly stops checking.
NOTE=$(cat /tmp/g/note.txt 2>/dev/null || true)
WAITING=$(cat /tmp/g/waiting.txt 2>/dev/null || true)
if [ -z "$NOTE" ]; then echo "::error::the expected note text was not passed to the script"; exit 1; fi
err() { echo "::error::$*"; ERRORS=$((ERRORS + 1)); }

adb wait-for-device
echo "abi=$(adb shell getprop ro.product.cpu.abi | tr -d '\r') sdk=$(adb shell getprop ro.build.version.sdk | tr -d '\r') model=$(adb shell getprop ro.product.model | tr -d '\r')" | tee frames/device.txt
adb install -r "$APK" 2>&1 | tee frames/install.txt

AAPT2=$(find /usr/local/lib/android/sdk -name aapt2 -type f 2>/dev/null | tail -1)
PKG=$("$AAPT2" dump badging "$APK" | sed -n "s/^package: name='\([^']*\)'.*/\1/p")
if [ -z "$PKG" ]; then echo "::error::the apk declares no package name"; exit 1; fi
echo "package=$PKG" | tee frames/package.txt
adb shell pm list packages | grep -q "$PKG" || { echo "::error::the package is not installed"; exit 1; }
ACT=$(adb shell cmd package resolve-activity --brief "$PKG" 2>/dev/null | tail -1 | tr -d '\r'); ACT=${ACT#*/}
echo "activity=$ACT" | tee frames/activity.txt

adb shell settings put system system_locales ar-EG || true
adb shell cmd locale set-app-locales "$PKG" --locales ar-EG || true
adb shell am force-stop "$PKG" || true
sleep 2
adb logcat -c || true
adb shell am start -W -n "$PKG/$ACT" 2>&1 | tee frames/start.txt
sleep 8

LAST_PNG=""
LAST_CONTENT=""
shot() {
  local name="$1" stable="${2:-0}"
  adb exec-out screencap -p > "frames/v1-$name.png"
  adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1 || true
  adb shell cat /sdcard/u.xml > "frames/ui-$name.xml" || true
  local h d p
  h=$(md5sum "frames/ui-$name.xml" | cut -d' ' -f1)
  p=$(md5sum "frames/v1-$name.png" | cut -d' ' -f1)
  d=$(wc -c < "frames/v1-$name.png")
  echo "$name: png=$d png_md5=$p dump=$(wc -c < "frames/ui-$name.xml") dump_md5=$h"
  # What the screen actually says, in the log, so the screen can be identified without publishing
  # a single frame: the texts only, never the whole dump.
  python3 - "frames/ui-$name.xml" <<'PYSHOT' || true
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
      err "[$name] the screen did not change from the one before it"
    fi
  fi
  LAST_PNG="$p"
  LAST_CONTENT="$c"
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
  adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1 || true
  adb shell cat /sdcard/u.xml > "frames/ui-$1.xml" || true
}

tap_text() {
  local dump="$1" ar="$2" en="$3" label="${4:-$3}"
  if [ ! -f "$dump" ]; then err "[$label] no dump to look in"; return 1; fi
  if ! python3 /tmp/g/tap.py "$dump" "$ar" "$en" > /tmp/xy 2>/dev/null; then
    err "[$label] neither '$ar' nor '$en' is on the screen"
    return 1
  fi
  echo "tap $label at $(cat /tmp/xy)"
  adb shell input tap $(cat /tmp/xy)
  sleep 4
}

# A row can sit below the fold, so a miss is not a verdict: scroll once and look again.
find_or_scroll() {
  local dump="$1" ar="$2" en="$3" label="${4:-$3}"
  local i
  for i in 1 2 3 4; do
    adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1 || true
    adb shell cat /sdcard/u.xml > "$dump" || true
    if python3 /tmp/g/tap.py "$dump" "$ar" "$en" > /tmp/xy 2>/dev/null; then
      echo "tap $label at $(cat /tmp/xy) after $((i - 1)) scrolls"
      adb shell input tap $(cat /tmp/xy)
      sleep 4
      return 0
    fi
    adb shell input swipe 540 1500 540 800 900 || true
    sleep 2
  done
  err "[$label] neither '$ar' nor '$en' is on the screen after three scrolls"
  return 1
}

tap_class() {                 # tap_class dump class label
  local dump="$1" cls="$2" label="${3:-$2}"
  if [ ! -f "$dump" ]; then err "[$label] no dump to look in"; return 1; fi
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
  adb shell input tap $xy
  sleep 2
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
  if grep -q "$text" "$dump"; then echo "ok: [$label] shows '$text'"; return 0; fi
  err "[$label] expected '$text', the screen says: $(screen_text "$dump")"
  return 1
}

# 1) the screen the app opens on now that the gate is bypassed
shot open

# 2) the conversation drawer. Its control is labelled "قائمة المحادثات" in the app, not "القائمة".
tap_text frames/ui-open.xml "قائمة المحادثات" "conversation list" drawer || err "[drawer] the conversation-list control is not on the screen"
shot drawer

# 3) settings, from the drawer
tap_text frames/ui-drawer.xml "الإعدادات" "settings" settings || err "[settings] settings is not in the drawer"
shot settings

# 3b) the rest of the settings page. A row below the fold is still a screen: scroll and photograph
#     it, and say so in the log when the row that should be there is not.
adb shell input swipe 160 500 160 200 900 || true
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
adb shell input keyevent 4; sleep 2
adb shell input keyevent 4; sleep 2
dump_now settings2
expect frames/ui-settings2.xml "وضع الألوان" "settings again"

# 4) the dark theme. The colour mode is a row with three buttons on the settings page itself, so the
#    theme is proved by choosing "داكن" and photographing the result further down this script.
tap_text frames/ui-settings2.xml "داكن" "dark" darkmode || err "[theme] the dark choice is not in the colour-mode row"
dump_now settings-dark
expect frames/ui-settings-dark.xml "وضع الألوان" "the dark choice is on the settings page"

# 5) the models/providers screen. Providers are behind the "تكوين" button on the unconfigured card.
tap_text frames/ui-settings-dark.xml "تكوين" "configure" models || err "[models] the configure button is not on settings"
shot models
expect frames/ui-models.xml "المزوّدون" "models is the providers screen"
adb shell input swipe 160 500 160 200 900 || true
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
fresh_dump() {
  adb shell rm -f /sdcard/u.xml >/dev/null 2>&1 || true
  out=""
  for t in 1 2 3; do
    out=$(adb shell uiautomator dump /sdcard/u.xml 2>&1 || true)
    case "$out" in
      *"dumped to"*)
        adb shell cat /sdcard/u.xml > "frames/ui-$1.xml"
        return 0 ;;
    esac
    sleep 2
  done
  # A dump that failed is not a screen with nothing on it: say what was actually there, so the
  # failure is readable instead of being a silent empty file that later checks read as "not found".
  : > "frames/ui-$1.xml"
  echo "::error::[$1] uiautomator dump failed three times: $out"
  echo "::error::[$1] the window in focus at that moment: $(adb shell dumpsys window 2>/dev/null | grep -m1 mCurrentFocus || echo unknown)"
  adb exec-out screencap -p > "frames/screen-$1.png" 2>/dev/null || true
  echo "::error::[$1] the screen was photographed as frames/screen-$1.png"
  return 1
}
models_top() {
  i=0
  while [ "$i" -lt "$MODELS_TOP_TRIES" ]; do
    if fresh_dump models-top && grep -qF "OpenAI" frames/ui-models-top.xml; then
      echo "models-top: the row is in the dump after $i scroll(s)"
      return 0
    fi
    if [ $((i % 2)) -eq 0 ]; then adb shell input swipe 160 200 160 500 900 || true
    else adb shell input swipe 160 500 160 200 900 || true; fi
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
  if ! python3 /tmp/g/tap.py "$from" "$want" "$want" > /tmp/xy 2>/dev/null; then
    err "[probe] the tab '$want' is not in $from"
    return 1
  fi
  echo "probe: tapping '$want' at $(cat /tmp/xy)"
  adb shell input tap $(cat /tmp/xy)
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
      t1=$(adb shell date +%s%3N | tr -d '\r')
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
if python3 /tmp/g/tap.py frames/ui-models-tab2.xml "إضافة نموذج جديد" "add a new model" > /tmp/xy 2>/dev/null; then
  echo "probe: tapping 'إضافة نموذج جديد' at $(cat /tmp/xy)"
  T0=$(adb shell date +%s%3N | tr -d '\r')
  adb shell input tap $(cat /tmp/xy)
  probe_settle models-add "$T0"
  if python3 /tmp/g/tap.py frames/ui-models-add.xml "تحديث" "refresh" > /tmp/xy 2>/dev/null; then
    echo "probe: tapping 'تحديث' at $(cat /tmp/xy)"
    T0=$(adb shell date +%s%3N | tr -d '\r')
    adb shell input tap $(cat /tmp/xy)
    probe_settle models-add-refresh "$T0"
  else
    echo "probe[models-add-refresh]: no refresh control on this screen - nothing to tap"
  fi
else
  err "[probe] the button 'إضافة نموذج جديد' is not on the models tab"
fi
adb shell input keyevent 4
sleep 3

# 6) the chat screen in dark, which is a different picture from the light one it opened in. A
#    restart lands on the chat screen every time, where pressing back a guessed number of times does
#    not: the colour mode is stored, so the app comes back up dark.
adb shell am force-stop "$PKG" || true
sleep 2
adb shell am start -W -n "$PKG/$ACT" >/dev/null 2>&1 || true
sleep 8
shot dark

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
  if python3 /tmp/g/tap.py "$from" "$want" "$want" > /tmp/xy 2>/dev/null; then
    echo "probe: tapping '$want' at $(cat /tmp/xy)"
    T0=$(adb shell date +%s%3N | tr -d '\r')
    adb shell input tap $(cat /tmp/xy)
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
wait_for() {                  # wait_for marker dump-name [seconds]
  local marker="$1" name="$2" limit="${3:-45}" i=0
  while [ "$i" -lt "$limit" ]; do
    fresh_dump "wait-$name" >/dev/null 2>&1 || true
    if grep -qF "$marker" "frames/ui-wait-$name.xml" 2>/dev/null; then
      cp "frames/ui-wait-$name.xml" "frames/ui-$name.xml"
      echo "reach[$name]: '$marker' appeared after ${i}s"
      return 0
    fi
    i=$((i + 1))
    sleep 1
  done
  echo "::error::[reach] '$marker' did not appear within ${limit}s for $name"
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
  if ! python3 /tmp/g/tap.py "$from" "$want" "$want" > /tmp/xy 2>/dev/null; then
    err "[reach] '$want' is not in $from - nothing to tap for $name"
    return 1
  fi
  echo "reach: tapping '$want' at $(cat /tmp/xy) for $name"
  adb shell input tap $(cat /tmp/xy)
  wait_for "$marker" "$name" 45 || return 1
  shot "$name"
  echo "reach[$name]: frame frames/v1-$name.png, dump frames/ui-$name.xml"
}

# The drawer itself first: its marker is a word only the drawer carries.
reach chat-drawer "قائمة المحادثات" "سجل المحادثات" frames/ui-dark.xml || true
# The six destinations the drawer offers, each with the marker the independent audit specified.
reach assistant-settings "إعدادات المساعد" "البحث عن المساعدين" frames/ui-chat-drawer.xml || true
adb shell input keyevent 4; sleep 2
reach favorite "المفضلة" "المفضلة" frames/ui-chat-drawer.xml || true
adb shell input keyevent 4; sleep 2
reach stats "الإحصائيات" "الإحصائيات" frames/ui-chat-drawer.xml || true
adb shell input keyevent 4; sleep 2
reach chat-search "البحث في الدردشات" "البحث في الدردشات" frames/ui-chat-drawer.xml || true
adb shell input keyevent 4; sleep 2
reach sort-order "ترتيب المحادثات" "حسب آخر تحديث" frames/ui-chat-drawer.xml || true
adb shell input keyevent 4; sleep 2
adb shell input keyevent 4; sleep 2

# 6c) PROOF: the model button in the chat bar (patch-m). Before patch-m the button was the letter
#     "A": text "A", no content-desc, 22x36 px, measured in run #76. After patch-m it carries a
#     spoken name in the reader's language, an edge, and a target of at least 48 dp. Five proofs
#     come out of this one step, and each one says which proof failed instead of saying "missing".
fresh_dump chat >/dev/null 2>&1 || true
DENSITY=$(adb shell wm density | grep -o '[0-9]\+' | head -1)
echo "probe[chat-chip]: density ${DENSITY:-unknown} dpi"
python3 /tmp/g/chip.py frames/ui-chat.xml "${DENSITY:-160}" > /tmp/chip.txt 2>&1
CHIP_RC=$?
sed 's|^|probe[chat-chip]: |' /tmp/chip.txt
if [ "$CHIP_RC" = "2" ]; then
  err "[chat-chip] the chat screen could not be read"
elif [ "$CHIP_RC" != "0" ]; then
  err "[chat-chip] the model button does not pass its proofs (exit $CHIP_RC) - the lines above say which"
fi
if grep -q '^tap ' /tmp/chip.txt; then
  CHIP_XY=$(grep '^tap ' /tmp/chip.txt | awk '{print $2, $3}')
  BEFORE=$(md5sum frames/ui-chat.xml | cut -d' ' -f1)
  T0=$(adb shell date +%s%3N | tr -d '\r')
  echo "probe[chat-chip]: tapping the model button at $CHIP_XY"
  adb shell input tap $CHIP_XY
  probe_settle chat-chip "$T0"
  AFTER=$(md5sum frames/ui-chat-chip.xml 2>/dev/null | cut -d' ' -f1)
  if [ "$BEFORE" = "$AFTER" ]; then
    err "[chat-chip] the screen after the tap is byte-identical to the chat screen before it"
  else
    echo "probe[chat-chip]: the screen changed: md5 $BEFORE -> $AFTER"
  fi
  GROUPS=$(grep -oF -e 'سريع' -e 'متوازن' -e 'تفكير عميق' -e 'رؤية' -e 'كود' -e 'مجاني' -e 'أخرى' frames/ui-chat-chip.xml 2>/dev/null | sort -u | wc -l)
  echo "probe[chat-chip]: group names on the screen after the tap: $GROUPS of 7"
  if [ "$GROUPS" -ge 2 ]; then
    echo "probe[chat-chip]: the model sheet opened"
  else
    err "[chat-chip] the model sheet did not open: $GROUPS of 7 group names on the screen"
  fi
fi
adb shell input keyevent 4; sleep 2

# 7-9) the reply path.# 7-9) the reply path. The audit build carries a provider that answers from inside the app, so a
#      real message is typed and a real bubble is drawn: three endings, three pictures.
# The question is "what happens between the tap and the first character", so the tap and the first
# character are both timed on the device clock, not guessed from a fixed sleep.
time_send() {                 # time_send typed-dump name
  local dump="$1" name="$2" t0 t1 i
  adb logcat -c || true
  if ! python3 /tmp/g/tap.py "$dump" "إرسال" "send" > /tmp/xy 2>/dev/null; then
    err "[$name] the send control is not on the screen"
    return 1
  fi
  t0=$(adb shell date +%s%3N | tr -d '\r')
  adb shell input tap $(cat /tmp/xy)
  t1=""
  for i in $(seq 1 80); do
    adb shell uiautomator dump /sdcard/p.xml >/dev/null 2>&1 || true
    adb shell cat /sdcard/p.xml > frames/ui-probe.xml || true
    if grep -q 'أهلًا' frames/ui-probe.xml; then
      t1=$(adb shell date +%s%3N | tr -d '\r')
      break
    fi
    sleep 0.2
  done
  if [ -z "$t1" ]; then err "[$name] no reply text appeared on the screen"; return 1; fi
  echo "timing[$name]: first character $((t1 - t0)) ms after the send tap"
  echo "timing[$name]: $((t1 - t0)) ms" >> frames/timing.txt
  adb logcat -d -v time | grep -E 'prepareStep|ChatService|StreamChunk' | head -5 || true
  return 0
}

say() {                       # say MODE1 name previous-state
  local mode="$1" name="$2" prev="$3"
  tap_class "frames/ui-$prev.xml" "android.widget.EditText" "$name input" || return 1
  adb shell input text "$mode"
  sleep 1
  dump_now "$name-typed"
  # If the box is empty the picture is an empty chat with a name that says "reply".
  expect "frames/ui-$name-typed.xml" "$mode" "$name typed" || return 1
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
  echo "finish_note[$2]: count=$n last=${v:-none}" | tee -a frames/summary.txt
}
note_line frames/ui-reply.xml reply
note_line frames/ui-reply-error.xml reply-error
note_line frames/ui-reply-tool.xml reply-tool
if grep -q 'الرد اتقطع' frames/ui-reply-tool.xml; then
  echo "::warning::[reply-tool] a tool call still shows the line, and the reason it shows is in finish_note[reply-tool]"
fi
expect frames/ui-reply-tool.xml "أهلًا" "reply-tool bubble is on the screen"

# 10) the case Thomas actually hit: a provider that accepts the request and then sends no byte.
#     The audit provider answers 200 and says nothing for the chat client's own 90 seconds, then
#     raises exactly what a silent socket raises, so the retry and the error screen are the app's.
#     The number below is the whole wait, from the tap to the first thing on the screen.
slow_test() {                 # slow_test previous-state
  local prev="$1" name="reply-slow" t0 t1 base cur i
  tap_class "frames/ui-$prev.xml" "android.widget.EditText" "$name input" || return 1
  adb shell input text "MODE5"
  sleep 1
  dump_now "$name-typed"
  expect "frames/ui-$name-typed.xml" "MODE5" "$name typed" || return 1
  if ! python3 /tmp/g/tap.py "frames/ui-$name-typed.xml" "إرسال" "send" > /tmp/xy 2>/dev/null; then
    err "[$name] the send control is not on the screen"; return 1
  fi
  t0=$(adb shell date +%s%3N | tr -d '\r')
  adb shell input tap $(cat /tmp/xy)
  # The question is what the screen shows while the provider has not said anything yet, so that
  # frame is taken inside the wait, not after it.
  sleep 3
  shot reply-wait
  # Any new text on the screen is the answer arriving. No phrase is assumed.
  texts frames/ui-reply-wait.xml > /tmp/before-slow.txt
  t1=""
  for i in $(seq 1 60); do
    sleep 1
    adb shell uiautomator dump /sdcard/p.xml >/dev/null 2>&1 || true
    adb shell cat /sdcard/p.xml > frames/ui-probe-slow.xml || true
    texts frames/ui-probe-slow.xml > /tmp/now-slow.txt
    if comm -13 /tmp/before-slow.txt /tmp/now-slow.txt | grep -q .; then t1=$(adb shell date +%s%3N | tr -d '\r'); break; fi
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
  adb shell input text "MODE4"
  sleep 1
  dump_now "$name-typed"
  expect "frames/ui-$name-typed.xml" "MODE4" "$name typed" || return 1
  # What is already on the screen is not an answer to this question.
  adb shell uiautomator dump /sdcard/p.xml >/dev/null 2>&1 || true
  adb shell cat /sdcard/p.xml > frames/ui-hang-before.xml || true
  texts frames/ui-hang-before.xml > /tmp/before.txt
  echo "expected note: $NOTE" | tee -a frames/summary.txt
  if ! python3 /tmp/g/tap.py "frames/ui-$name-typed.xml" "إرسال" "send" > /tmp/xy 2>/dev/null; then
    err "[$name] the send control is not on the screen"; return 1
  fi
  t0=$(adb shell date +%s%3N | tr -d '\r')
  adb shell input tap $(cat /tmp/xy)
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
    adb shell uiautomator dump /sdcard/p.xml >/dev/null 2>&1 || true
    adb shell cat /sdcard/p.xml > frames/ui-probe-hang.xml || true
    if grep -qF "$NOTE" frames/ui-probe-hang.xml; then
      t1=$(adb shell date +%s%3N | tr -d '\r')
      if [ -n "$WAITING" ] && grep -qF "$WAITING" frames/ui-probe-hang.xml; then
        err "[$name] the note and the waiting line are on the screen together"
      fi
      echo "hang note seen: $NOTE" | tee -a frames/summary.txt
      break
    fi
    now=$(adb shell date +%s%3N | tr -d '\r')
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
adb shell run-as "$PKG" strings files/datastore/*.preferences_pb 2>/dev/null | grep -o '"streamOutput":[a-z]*' | sort | uniq -c || echo "could not read the preferences file"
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

FATAL=$(adb logcat -d | grep -c 'FATAL EXCEPTION' || true)
PNGS=$(ls frames/v1-*.png 2>/dev/null | wc -l)
DPNG=$(md5sum frames/v1-*.png 2>/dev/null | cut -d' ' -f1 | sort -u | wc -l)
DDUMP=$(md5sum frames/ui-*.xml 2>/dev/null | cut -d' ' -f1 | sort -u | wc -l)
echo "FATAL EXCEPTION=$FATAL" | tee -a frames/summary.txt
echo "frames=$PNGS distinct_png=$DPNG distinct_dumps=$DDUMP errors=$ERRORS (unverified - counting rule under repair)" | tee -a frames/summary.txt
ls -l frames
if [ "$FATAL" -ne 0 ]; then err "$FATAL FATAL EXCEPTION lines in the log"; fi
if [ "$PNGS" -lt 17 ]; then err "only $PNGS frames were captured, not 17"; fi
if [ "$DPNG" -lt 10 ]; then err "distinct_png=$DPNG: the states are not distinct screens"; fi
if [ "$ERRORS" -ne 0 ]; then
  echo "::error::$ERRORS checks failed, so this run does not prove the screens it names"
  exit 1
fi
echo "proved: $PNGS frames, $DPNG distinct pictures, $DDUMP distinct dumps, 0 errors"
exit 0
