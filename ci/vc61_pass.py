#!/usr/bin/env python3
"""Photograph and screen-record an already-built APK, driven by adb alone.

Nothing is built here: the APK handed in is the exact file that is on the
phone, so the pictures show what the person holding the phone sees.

usage: python3 ci/vc61_pass.py path/to/app.apk
"""
import base64
import os
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

PKG = "com.thomas0maged.relay"
SHOTS = "screenshots"
VIDS = "videos"
LOG = open("ui-log.txt", "w", encoding="utf-8")


def log(*a):
    line = " ".join(str(x) for x in a)
    print(line, flush=True)
    LOG.write(line + "\n")
    LOG.flush()


def adb(*a, timeout=180):
    try:
        return subprocess.run(["adb", *a], capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        log("adb timeout:", a)
        return subprocess.CompletedProcess(["adb", *a], 1, "", "timeout")


def sh(*a):
    return adb("shell", *a)


def wait_boot():
    adb("wait-for-device")
    for _ in range(120):
        if sh("getprop", "sys.boot_completed").stdout.strip() == "1":
            break
        time.sleep(2)
    sh("input", "keyevent", "82")
    # A loaded runner makes System UI ANR, and its dialog would cover the app.
    sh("settings", "put", "global", "hide_error_dialogs", "1")
    sh("am", "broadcast", "-a", "android.intent.action.CLOSE_SYSTEM_DIALOGS")
    time.sleep(3)


def screen_size():
    out = sh("wm", "size").stdout
    m = re.search(r"(\d+)x(\d+)", out)
    return (int(m.group(1)), int(m.group(2))) if m else (1080, 2340)


W, H = 1080, 2340


def dump():
    for _ in range(8):
        sh("uiautomator", "dump", "/sdcard/ui.xml")
        x = adb("exec-out", "cat", "/sdcard/ui.xml").stdout
        if x.strip().startswith("<"):
            return x
        time.sleep(1)
    return ""


def nodes(x=None):
    x = dump() if x is None else x
    if not x:
        return []
    if "<hierarchy" in x:
        x = x[x.find("<hierarchy"):]
    try:
        root = ET.fromstring(x)
    except Exception as e:  # noqa: BLE001
        log("xml parse failed:", e)
        return []
    out = []
    for n in root.iter("node"):
        m = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", n.get("bounds") or "")
        if not m:
            continue
        x1, y1, x2, y2 = map(int, m.groups())
        out.append({
            "cls": n.get("class") or "",
            "text": (n.get("text") or "").strip(),
            "desc": (n.get("content-desc") or "").strip(),
            "cx": (x1 + x2) // 2, "cy": (y1 + y2) // 2,
            "y1": y1, "y2": y2, "clickable": n.get("clickable") == "true",
        })
    return out


def show(ns, tag):
    log("--", tag, "nodes:", [n["text"] or n["desc"] for n in ns if (n["text"] or n["desc"])][:60])


def find(ns, *labels, exact=False):
    for lab in labels:
        for n in ns:
            t, d = n["text"], n["desc"]
            if (t == lab or d == lab) if exact else (lab in t or lab in d):
                return n
    return None


def tap(n):
    sh("input", "tap", str(n["cx"]), str(n["cy"]))
    time.sleep(1.4)


def tap_text(*labels, exact=False):
    ns = nodes()
    n = find(ns, *labels, exact=exact)
    if not n:
        log("MISS tap", labels)
        show(ns, "seen")
        return False
    tap(n)
    return True


def shot(name):
    sh("screencap", "-p", "/sdcard/s.png")
    adb("pull", "/sdcard/s.png", os.path.join(SHOTS, name + ".png"))
    log("SHOT", name)


def swipe_up(times=1):
    for _ in range(times):
        sh("input", "swipe", str(W // 2), str(int(H * 0.78)), str(W // 2), str(int(H * 0.30)), "400")
        time.sleep(1.0)


AR_IME = False


def ensure_arabic_ime():
    """adb types ASCII only, so an Arabic topic never lands in a field. ADBKeyBoard takes
    the text as a broadcast instead, which is the only way to put Arabic into a field."""
    global AR_IME
    apk = "/tmp/ADBKeyboard.apk"
    if not os.path.exists(apk):
        subprocess.run(
            ["curl", "-sL", "-o", apk,
             "https://github.com/senzhk/ADBKeyBoard/raw/master/ADBKeyboard.apk"],
            capture_output=True, timeout=120)
    r = adb("install", "-r", apk)
    if r.returncode != 0 or "Success" not in (r.stdout or ""):
        log("adbkeyboard install failed:", (r.stdout or "")[-120:], (r.stderr or "")[-120:])
        return False
    want = "com.android.adbkeyboard/.AdbIME"
    # On this image "ime enable" alone does not stick; the secure setting has to list it,
    # and both commands need the explicit user.
    cur = adb("shell", "settings", "get", "secure", "enabled_input_methods").stdout.strip()
    if want not in cur:
        adb("shell", "settings", "put", "secure", "enabled_input_methods", (cur + ":" + want).lstrip(":"))
    sh("ime", "enable", "--user", "0", want)
    sh("ime", "set", "--user", "0", want)
    adb("shell", "settings", "put", "secure", "default_input_method", want)
    adb("shell", "settings", "put", "secure", "selected_input_method_subtype", "0")
    time.sleep(2.0)
    now = adb("shell", "ime", "list", "-s").stdout.split()
    log("imes now:", now)
    if want not in now:
        log("adbkeyboard is installed but not an enabled IME")
        return False
    AR_IME = True
    return True


def arabic(text):
    """ADBKeyBoard takes non-ASCII text as base64; the plain ADB_INPUT_TEXT broadcast with
    Arabic in it was silently dropped, which is why every court run fell back to English."""
    b64 = base64.b64encode(text.encode("utf-8")).decode()
    sh("am", "broadcast", "-a", "ADB_INPUT_B64", "--es", "msg", b64)
    time.sleep(1.5)


def restore_ime():
    r = adb("shell", "ime", "list", "-s")
    for name in (r.stdout or "").split():
        if "adbkeyboard" not in name.lower():
            sh("ime", "set", name)
            return


def swipe_down(times=1):
    for _ in range(times):
        sh("input", "swipe", str(W // 2), str(int(H * 0.30)), str(W // 2), str(int(H * 0.78)), "400")
        time.sleep(0.8)


def swipe_strip(forward=True):
    """The mode strip scrolls sideways; a chip at the far end has to be dragged into reach.
    Its height comes from a chip that is actually on screen, because the strip moved to the
    bottom of the chat and a fixed fraction of the screen dragged across the messages."""
    anchor = None
    for n in nodes():
        if n["text"] in ("محادثة", "Chat", "مهمة", "Task", "وكيل", "Agent", "المساعد", "Assistant"):
            anchor = n
            break
    y = int(anchor["cy"]) if anchor else int(H * 0.235)
    if forward:
        sh("input", "swipe", str(int(W * 0.85)), str(y), str(int(W * 0.15)), str(y), "400")
    else:
        sh("input", "swipe", str(int(W * 0.15)), str(y), str(int(W * 0.85)), str(y), "400")
    time.sleep(1.0)


def drawer_more():
    """The drawer starts with the topics now, so the More card sits below the fold.

    In the vc87/vc88 walks this missed every time: the drawer was never open (the screen
    behind was the sections list), so every step behind More was skipped and the run produced
    18 pictures instead of 29. If the card is not there after scrolling, open the drawer from
    the header and try once more."""
    for _ in range(3):
        ns = nodes()
        if tap_text("كل الأدوات في المزيد", "All tools in More"):
            return True
        # A swipe can close the drawer and leave the walk scrolling the sections screen, which
        # is why ten swipes in a row found nothing: open it again before scrolling.
        if not find(ns, "الأقسام", "Sections"):
            h = find(ns, "☰")
            if h:
                tap(h)
                time.sleep(1.4)
                continue
        swipe_up(2)
    return False


def back():
    """Leaves the current sheet/screen without ever backing out of the app itself."""
    ns = nodes()
    hit = find(ns, "رجوع", "Back", "إخفاء", "Dismiss")
    if hit:
        tap(hit)
    else:
        sh("input", "keyevent", "4")
        time.sleep(1.4)


def launch():
    sh("am", "force-stop", PKG)
    time.sleep(1)
    sh("monkey", "-p", PKG, "-c", "android.intent.category.LAUNCHER", "1")
    time.sleep(7)


DIALOG_BUTTONS = ("Not now", "Not Now", "مش دلوقتي", "Continue", "Allow", "OK", "حسناً")


def dismiss_dialogs():
    """The notification question and any system dialog sit on top of the app."""
    for _ in range(3):
        ns = nodes()
        hit = find(ns, *DIALOG_BUTTONS)
        if not hit:
            return
        log("dialog:", hit["text"] or hit["desc"])
        tap(hit)
        time.sleep(1.2)


def to_chat():
    """Back to the chat itself: the model chip and the composer live there, and several steps
    were skipped because the walk was still on the sections list."""
    for _ in range(3):
        ns = nodes()
        if edit_field(ns):
            return True
        hit = find(ns, "رجوع", "Back")
        if hit:
            tap(hit)
        else:
            sh("input", "keyevent", "4")
        time.sleep(1.2)
    ensure_app()
    return bool(edit_field(nodes()))


def ensure_app():
    """Brings the app back if a stray back press or the launcher took the screen."""
    for _ in range(3):
        ns = nodes()
        if find(ns, "☰") or find(ns, "الأقسام", "Sections"):
            return
        log("app is not in front, launching again")
        launch()
        dismiss_dialogs()
    return


def header_more():
    """The header carries three things now; the rest is behind this one."""
    for label in ("⋯", "…"):
        if tap_text(label):
            time.sleep(1.0)
            return True
    return False


def open_settings():
    """Settings live behind the header's ⋯ sheet. This used to call itself first, so every
    settings step died with RecursionError and the two settings pictures were never taken."""
    if header_more():
        time.sleep(1.0)
        return tap_text("الإعدادات", "Settings")
    return False


def switch_lang():
    """The header button only exists on the chat screen, so the app comes to the front first."""
    for attempt in range(3):
        ensure_app()
        ns = nodes()
        hit = find(ns, "English") or find(ns, "العربية")
        if hit:
            log("switching language with", hit["text"])
            tap(hit)
            time.sleep(2.0)
            return True
        if header_more():
            ns = nodes()
            hit = find(ns, "English") or find(ns, "العربية")
            if hit:
                log("switching language from the header sheet with", hit["text"])
                tap(hit)
                time.sleep(2.0)
                return True
        log("no language button in the header sheet, retry", attempt + 1)
        time.sleep(1.5)
    show(nodes(), "no language button")
    return False


def edit_field(ns):
    for n in ns:
        if "EditText" in n["cls"]:
            return n
    return None


def bubble(ns):
    """The widest bit of message text in the middle of the screen."""
    best = None
    for n in ns:
        if len(n["text"]) < 8:
            continue
        if not (0.18 * H < n["cy"] < 0.80 * H):
            continue
        # The model chip and the "which model replied" line are long strings in the same
        # band, and a long press on the chip opens the picker instead of the message menu.
        if "الموديل" in n["text"] or "▾" in n["text"] or "ردّ بـ" in n["text"]:
            continue
        if best is None or len(n["text"]) > len(best["text"]):
            best = n
    return best


def long_press(n):
    sh("input", "swipe", str(n["cx"]), str(n["cy"]), str(n["cx"]), str(n["cy"]), "900")
    time.sleep(1.6)


def record(name, seconds, action):
    sh("rm", "-f", "/sdcard/v.mp4")
    p = subprocess.Popen(
        ["adb", "shell", "screenrecord", "--size", "720x1280", "--bit-rate", "3000000",
         "--time-limit", str(seconds), "/sdcard/v.mp4"])
    time.sleep(2.0)
    try:
        action()
    except Exception as e:  # noqa: BLE001
        log("video action failed", name, e)
    try:
        p.wait(timeout=seconds + 90)
    except subprocess.TimeoutExpired:
        p.kill()
    path = os.path.join(VIDS, name + ".mp4")
    adb("pull", "/sdcard/v.mp4", path)
    size = os.path.getsize(path) if os.path.exists(path) else 0
    log("VIDEO", name, size, "bytes")


def step(fn, name):
    try:
        fn()
    except Exception as e:  # noqa: BLE001
        log("STEP FAILED", name, repr(e))


def main():
    global W, H
    apk = sys.argv[1]
    os.makedirs(SHOTS, exist_ok=True)
    os.makedirs(VIDS, exist_ok=True)
    wait_boot()
    W, H = screen_size()
    log("screen", W, H)
    log("installing", apk)
    log(adb("install", "-r", "-t", apk).stdout)
    # A walk that installs one APK and photographs another is worse than no walk. The APK's
    # own name says which build it is, so the installed versionCode has to match it or the run
    # stops here with a red failure instead of a folder of pictures of the wrong app.
    name = apk.replace("\\", "/").split("/")[-1]
    digits = ""
    for i in range(len(name) - 2):
        if name[i] == "v" and name[i + 1] == "c" and name[i + 2].isdigit():
            j = i + 2
            while j < len(name) and name[j].isdigit():
                j += 1
            digits = name[i + 2:j]
            break
    if digits:
        dump = adb("shell", "dumpsys", "package", "com.thomas0maged.relay")
        got = ""
        for line in (dump.stdout or "").splitlines():
            if "versionCode=" in line:
                got = line.split("versionCode=")[1].strip().split(" ")[0]
                break
        log("installed versionCode", got, "expected", digits, "from", name)
        if got != digits:
            raise SystemExit(
                "walk aborted: installed versionCode " + got + " but the APK handed in was vc" + digits
            )
    else:
        log("WARNING: no vcNN in the APK name, cannot assert the installed build:", name)

    launch()
    dismiss_dialogs()
    ensure_app()
    ns = nodes()
    show(ns, "first screen")

    # vc61 follows the phone's language, and the phone here speaks English.
    # The header button names the other language, so this lands on Arabic.
    if find(ns, "العربية"):
        tap_text("العربية")
        ns = nodes()
        show(ns, "after arabic")

    # The broken banner the person photographed, if this build still shows it.
    for n in ns:
        if "Branched" in n["text"] or "تأرشفت" in n["text"]:
            log("BANNER SEEN:", n["text"][:160])

    shot("ar-01-chat")

    def sidebar():
        ensure_app()
        if tap_text("☰"):
            shot("ar-02-sections")
            swipe_up(2)
            shot("ar-03-sections-scrolled")
            ns2 = nodes()
            # A task with nothing in it is the empty screen.
            t = find(ns2, "المهام", "Tasks")
            if t:
                below = [n for n in ns2 if n["y1"] > t["y1"] and n["text"] and n["cy"] < H * 0.9]
                if below:
                    tap(below[0])
                    shot("ar-04-empty")
            back()
    step(sidebar, "sidebar")

    def topic_from_drawer():
        ensure_app()
        if not tap_text("☰"):
            log("no drawer for the topic check")
            return
        time.sleep(1.2)
        if not tap_text("المحتوى والمناهج", "Content and curriculum"):
            log("no topic row in the drawer")
            back()
            return
        time.sleep(3.0)
        shot("ar-25-topic")
        if not tap_text("اقفل", "Close"):
            log("no close button on the archive bar")
        time.sleep(1.0)
    step(topic_from_drawer, "topic from drawer")

    def court():
        # adb cannot type Arabic and the keyboard app did not take the broadcast, so the
        # topic arrives with the launch: the app holds it until the court opens.
        # ensure_app() first, then hand the topic in: a force-stop right after the launch
        # could beat the preference write and the court opened with an empty field.
        ensure_app()
        adb("shell", "am", "start", "-n", "com.thomas0maged.relay/.MainActivity",
            "--es", "court_topic", "هل القهوة بالليل أحسن من الصبح")
        time.sleep(3.5)
        ensure_arabic_ime()
        if not tap_text("☰"):
            log("no drawer for the court")
            return
        time.sleep(1.2)
        if not drawer_more():
            log("no More card for the court")
            back()
            return
        time.sleep(1.5)
        opened = False
        for _ in range(6):
            if tap_text("المحكمة", "The court"):
                opened = True
                break
            swipe_up(1)
            time.sleep(0.8)
        if not opened:
            log("no court row in More")
            back()
            return
        time.sleep(1.5)
        shot("ar-26-court")
        e = edit_field(nodes())
        if not e:
            log("no topic field in the court")
            back()
            return
        tap(e)
        time.sleep(1.0)
        typed = False
        if AR_IME:
            for attempt in (1, 2):
                e2 = edit_field(nodes())
                if e2:
                    tap(e2)
                    time.sleep(1.2)
                arabic("هل القهوة بالليل أحسن من الصبح")
                time.sleep(1.0)
                f = edit_field(nodes())
                ftext = (f["text"] if f else "") or ""
                typed = bool(re.search(r"[\u0600-\u06FF]", ftext))
                log("court topic field now:", ftext[:40], "arabic:", typed)
                if typed:
                    break
                log("arabic attempt", attempt, "did not land")
            if not typed:
                log("the Arabic topic did not land; falling back to ASCII")
        if not typed:
            sh("input", "text", "Night%sstudy%sor%smorning%sstudy")
            time.sleep(0.8)
        # With ADBKeyBoard there is no keyboard on screen, so back would leave the screen.
        if not AR_IME:
            sh("input", "keyevent", "4")
            time.sleep(1.2)
        if find(nodes(), "اكتب الموضوع الأول", "Write the topic first"):
            log("court refused: the topic did not land in the field")
        if not tap_text("ابدأ المحاكمة", "Start the session"):
            log("no start button in the court")
        # The worker answers all three roles in one call; the wait is for that round trip.
        time.sleep(45)
        # A provider hiccup on the worker shows as "الجلسة وقفت"; one retry usually lands.
        if find(nodes(), "الجلسة وقفت", "The session stopped"):
            log("the court run failed on the worker; retrying once")
            if tap_text("أعد الجلسة من الأول", "Start the session over"):
                time.sleep(45)
        shot("ar-27-court-run")
        if not AR_IME:
            sh("input", "keyevent", "4")  # a keyboard still up would hide the judge
            time.sleep(1.0)
        # No ensure_app() here: restarting the app wiped the court and the "judge" picture
        # came out as the empty chat screen. Scroll the court itself instead.
        for _ in range(6):
            swipe_up(1)
            time.sleep(0.7)
        shot("ar-28-court-judge")
        for _ in range(4):
            swipe_up(1)
            time.sleep(0.7)
        shot("ar-28b-court-judge")
        # The model chip under a role: open the list the server sent, pick one.
        chip = False
        for _ in range(6):
            if find(nodes(), "زي الموديل الحالي", "Same as now"):
                chip = True
                break
            swipe_up(1)
            time.sleep(0.7)
        if chip and tap_text("زي الموديل الحالي", "Same as now"):
            time.sleep(1.4)
            shot("ar-29-court-model")
            if tap_text("GPT-OSS 120B (Groq)"):
                time.sleep(1.2)
                shot("ar-30-court-chip")
            else:
                tap_text("إلغاء", "Cancel")
        time.sleep(0.8)
        for _ in range(6):
            swipe_down(1)
        if tap_text("كل الأدوار بنفس الموديل", "All roles, one model"):
            time.sleep(1.4)
            shot("ar-31-court-all")
            tap_text("إلغاء", "Cancel")
            time.sleep(0.8)
        if AR_IME:
            restore_ime()
        back()
    step(court, "court")

    def choices():
        """A reply that offers two or three numbered answers has to come out as cards."""
        ensure_app()
        e = edit_field(nodes())
        if not e:
            log("no composer for the choices check")
            return
        tap(e)
        time.sleep(1.0)
        sh("input", "text", "Answer%sme%swith%sexactly%sthree%snumbered%soptions:%scoffee,%stea%sor%sjuice")
        time.sleep(1.0)
        sh("input", "keyevent", "4")
        time.sleep(1.0)
        if not tap_text("↑", "Send"):
            log("no send button for the choices check")
        time.sleep(16)
        shot("ar-32-choices")

    step(choices, "choices")

    def settings():
        ensure_app()
        opened = open_settings()
        if not opened:
            ensure_app()
            opened = tap_text("☰")
            if opened:
                opened = drawer_more() or tap_text("الإعدادات", "Settings")
        if opened:
            shot("ar-05-settings")
            swipe_up(2)
            shot("ar-06-settings-scrolled")
            back()
    step(settings, "settings")

    def menu():
        ensure_app()
        ns3 = nodes()
        b = bubble(ns3)
        if not b:
            log("no message to long press")
            return
        log("long press on:", b["text"][:60])
        long_press(b)
        shot("ar-07-message-menu")
        if not any("نسخ" in n["text"] or "Copy" in n["text"] for n in nodes()):
            log("menu did not open on the first press")
        back()
    step(menu, "menu")

    def branch():
        ensure_app()
        b = bubble(nodes())
        if not b:
            log("no message to branch")
            return
        long_press(b)
        if tap_text("فرع في محادثة جديدة", "Branch into a new chat", "فرع"):
            time.sleep(1.5)
            shot("ar-08-after-branch")
            tap_text("شيل الشريط", "Hide")
            ns5 = nodes()
            for n in ns5:
                if "Branched" in n["text"] or "تأرشفت" in n["text"]:
                    log("BANNER AFTER BRANCH:", n["text"][:160])
            back()
    step(branch, "branch")

    # The same screens in English.
    if switch_lang():
        shot("en-01-chat")

        def en_assistant():
            ensure_app()
            # English runs left to right, so the assistant chip sits at the far right: drag once
            # each way before calling it missing.
            hit = tap_text("Assistant")
            for direction in (True, False):
                if hit:
                    break
                swipe_strip(direction)
                hit = tap_text("Assistant")
            if hit:
                time.sleep(2.0)
                shot("en-23-assistant")
                if not tap_text("Back"):
                    back()
            else:
                log("assistant chip never came into reach in English")
        step(en_assistant, "en assistant")

        def en_sidebar():
            ensure_app()
            if tap_text("☰"):
                shot("en-02-sections")
                back()
        step(en_sidebar, "en sidebar")

        def en_settings():
            ensure_app()
            if open_settings():
                shot("en-03-settings")
                swipe_up(2)
                shot("en-04-settings-scrolled")
                back()
        step(en_settings, "en settings")

        def en_menu():
            b = bubble(nodes())
            if b:
                long_press(b)
                shot("en-05-message-menu")
                back()
        step(en_menu, "en menu")
        switch_lang()

    # The model picker, the change request, and the two screens that were still English.
    def picker():
        to_chat()
        ns6 = nodes()
        # The chip is short now: the model's own name and a ▾, no "الموديل:" prefix.
        chip = find(ns6, "الموديل:", "Model:")
        if not chip:
            chip = next((n for n in ns6 if n["text"].rstrip().endswith("▾")), None)
        if not chip:
            log("no model chip on the composer")
            return
        tap(chip)
        time.sleep(1.5)
        shot("ar-09-models")
        # The full catalogue: search for a provider that is not in the short tier list, so the
        # picture proves the picker reads the worker's catalogue and not a hardcoded list.
        time.sleep(1.5)
        ns7 = nodes()
        field = find(ns7, "دوّر على موديل", "Search a model")
        if not field:
            field = next((n for n in ns7 if n["text"].startswith("كل الموديلات")), None)
        if field:
            tap(field)
            time.sleep(0.8)
            sh("input", "text", "kilo")
            time.sleep(2.5)
            shot("ar-33-catalog-search")
            swipe_up(1)
            time.sleep(1.0)
            shot("ar-34-catalog-provider")
        else:
            log("no catalogue search field in the model sheet")
        sh("input", "keyevent", "4")
        time.sleep(1.2)
    step(picker, "picker")

    def request_screen():
        ensure_app()
        if not tap_text("☰"):
            return
        if tap_text("طلب تغيير", "Request a change"):
            time.sleep(1.2)
            shot("ar-10-request")
        back()
    step(request_screen, "request")

    def more_screens():
        ensure_app()
        if not tap_text("☰"):
            return
        if not drawer_more():
            back()
            return
        time.sleep(1.5)
        shot("ar-11-more")
        swipe_up(3)
        shot("ar-12-more-skills")
        swipe_up(4)
        shot("ar-13-more-deeper")
        back()
        ensure_app()
    step(more_screens, "more")

    # Videos: short, one motion each, cut to stay under WhatsApp's 15 MB.
    def v_open():
        sh("am", "force-stop", PKG)
        time.sleep(1.5)
        sh("monkey", "-p", PKG, "-c", "android.intent.category.LAUNCHER", "1")
        time.sleep(11)
    step(lambda: record("١-فتح-التطبيق-لحد-الشات", 16, v_open), "video open")

    def v_send():
        ensure_app()
        ns4 = nodes()
        e = edit_field(ns4)
        if not e:
            log("no input field for the send video")
            show(ns4, "send video")
            return
        tap(e)
        time.sleep(1.5)
        sh("input", "text", "vc61 pass 4471")
        time.sleep(1.5)
        # The words have to be in the field before the send button means anything: the last
        # run's video showed an empty box and a keyboard that arrived after the tap.
        cur = edit_field(nodes())
        if not cur or "vc61" not in (cur.get("text") or ""):
            log("text did not land in the field: " + repr((cur or {}).get("text")))
            tap(e)
            time.sleep(1.5)
            sh("input", "text", "vc61 pass 4471")
            time.sleep(2.0)
        if not tap_text("↑", exact=True):
            log("send button not found")
        # vc64 drops the keyboard itself, so no back press here: a back press closed the app
        # and the reply shot came out as the launcher.
        time.sleep(14)
    step(lambda: record("٢-ارسال-رسالة-ووصول-الرد", 20, v_send), "video send")
    step(lambda: shot("ar-14-reply"), "reply shot")

    def assistant_screen():
        ensure_app()
        hit = tap_text("المساعد", "Assistant")
        for direction in (True, False):
            if hit:
                break
            swipe_strip(direction)
            hit = tap_text("المساعد", "Assistant")
        if hit:
            time.sleep(2.0)
            shot("ar-23-assistant")
            if not tap_text("رجوع", "Back"):
                back()
    step(assistant_screen, "assistant screen")

    def agent_run():
        ensure_app()
        swipe_strip(False)
        if not tap_text("وكيل", "Agent"):
            log("no agent chip")
            return
        time.sleep(1.2)
        e = edit_field(nodes())
        if not e:
            log("no input for the agent run")
            return
        tap(e)
        time.sleep(1.5)
        sh("input", "text", "what is 6 times 7")
        time.sleep(1.5)
        if not tap_text("\u2191", exact=True):
            log("agent send not found")
        time.sleep(28)
        shot("ar-24-agent")
        tap_text("وكيل", "Agent")
    step(agent_run, "agent run")

    def v_lang():
        ensure_app()
        switch_lang()
        time.sleep(5)
        switch_lang()
        time.sleep(5)
    step(lambda: record("٣-قلب-اللغة", 14, v_lang), "video lang")

    def v_settings():
        ensure_app()
        if open_settings():
            time.sleep(1.5)
            swipe_up(1)
            time.sleep(1.2)
            swipe_up(1)
            time.sleep(1.5)
            back()
    step(lambda: record("٤-الإعدادات-والتمرير", 18, v_settings), "video settings")

    def v_sections():
        ensure_app()
        if tap_text("☰"):
            time.sleep(1.5)
            swipe_up(1)
            time.sleep(1.2)
            swipe_up(1)
            time.sleep(1.5)
            back()
    step(lambda: record("٥-الأقسام-والقائمة-الجانبية", 18, v_sections), "video sections")

    def v_menu():
        ensure_app()
        b = bubble(nodes())
        if b:
            long_press(b)
            time.sleep(5)
            if not tap_text("إخفاء", "Dismiss"):
                back()
    step(lambda: record("٦-قائمة-الرسالة", 14, v_menu), "video menu")

    # Extra states for the full app tour: the composer while typing, a send with no
    # network, the sidebar scrolled to its end, the developer panel, and the true
    # empty state (data cleared and no network, so nothing can fill it in first).
    def typing_state():
        ensure_app()
        e = edit_field(nodes())
        if not e:
            log("no field for the typing shot")
            return
        tap(e)
        time.sleep(1.5)
        sh("input", "text", "typing check 123")
        time.sleep(1.5)
        shot("ar-15-typing")
        for _ in range(16):
            sh("input", "keyevent", "67")
        time.sleep(1.0)
    step(typing_state, "typing")

    def failed_send():
        ensure_app()
        sh("svc", "wifi", "disable")
        sh("svc", "data", "disable")
        time.sleep(2)
        e = edit_field(nodes())
        if e:
            tap(e)
            time.sleep(1.2)
            sh("input", "text", "offline check 123")
            time.sleep(1.5)
            tap_text("↑", exact=True)
            time.sleep(9)
            shot("ar-16-offline")
        sh("svc", "wifi", "enable")
        sh("svc", "data", "enable")
        time.sleep(12)
    step(failed_send, "offline")

    def side_deep():
        ensure_app()
        if tap_text("☰"):
            time.sleep(1.5)
            shot("ar-17-sections-top")
            swipe_up(1)
            time.sleep(1.2)
            shot("ar-18-sections-mid")
            swipe_up(1)
            time.sleep(1.2)
            shot("ar-19-sections-end")
            back()
    step(side_deep, "sections deep")

    def dev_console():
        ensure_app()
        if tap_text("☰"):
            time.sleep(1.2)
            if drawer_more():
                time.sleep(1.5)
                for _ in range(6):
                    swipe_up(1)
                    time.sleep(0.9)
                shot("ar-20-more-bottom")
                swipe_up(2)
                time.sleep(1.2)
                shot("ar-21-more-bottom2")
                back()
    step(dev_console, "dev console")

    def empty_state():
        sh("pm", "clear", PKG)
        time.sleep(1.5)
        sh("svc", "wifi", "disable")
        sh("svc", "data", "disable")
        time.sleep(1.0)
        ensure_app()
        time.sleep(6)
        shot("ar-22-empty")
        sh("svc", "wifi", "enable")
        sh("svc", "data", "enable")
        time.sleep(6)
    step(empty_state, "empty state")

    log("screenshots:", sorted(os.listdir(SHOTS)))
    log("videos:", [(v, os.path.getsize(os.path.join(VIDS, v))) for v in sorted(os.listdir(VIDS))])
    log(adb("logcat", "-d").stdout[-4000:])


if __name__ == "__main__":
    try:
        main()
    except Exception as e:  # noqa: BLE001
        log("PASS FAILED", repr(e))
    finally:
        LOG.close()
