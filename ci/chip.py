# chip.py - the model button in the chat bar.
#
# Before patch-m the button was a letter: text "A", no content-desc, 22x36 px. Nothing in the dump
# said what it was, so a screen reader said nothing and a person who had not been told saw a letter.
# After patch-m the button carries a spoken name in the reader's language. This finds that name,
# says where it is and how big the target is, and fails with the full inventory when it is missing -
# because "the button is not there" and "I did not find it" are two different facts.
import re, sys
import xml.etree.ElementTree as ET

AR = re.compile(r"[\u0600-\u06FF]")

def centre(b):
    m = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", b or "")
    if not m:
        return None
    x1, y1, x2, y2 = map(int, m.groups())
    if x2 <= x1 or y2 <= y1:
        return None
    return (x1 + x2) // 2, (y1 + y2) // 2, x2 - x1, y2 - y1

path = sys.argv[1]
density = int(sys.argv[2]) if len(sys.argv) > 2 and sys.argv[2].isdigit() else 160

try:
    tree = ET.parse(path)
except Exception as exc:
    print("cannot parse %s: %s" % (path, exc))
    sys.exit(2)

root = tree.getroot()
parent = {child: par for par in root.iter() for child in par}
inventory, found = [], []
for n in tree.iter("node"):
    t = (n.get("text") or "").strip()
    d = (n.get("content-desc") or "").strip()
    c = centre(n.get("bounds"))
    if (t or d) and c:
        inventory.append("%s | text=%r desc=%r bounds=%s clickable=%s" % (n.get("class", "").split(".")[-1], t, d, n.get("bounds"), n.get("clickable")))
    name, attr = "", ""
    if d.startswith("موديل الدردشة:") or d.startswith("Chat model:"):
        name, attr = d, "content-desc"
    elif t.startswith("موديل الدردشة:") or t.startswith("Chat model:"):
        name, attr = t, "text"
    if c and name:
        # The target is the node that takes the touch, not the text inside it: the same mistake
        # tap.py made - a 20x20 word on the edge of the screen - is the one this measurement must
        # not repeat. So walk up to the nearest clickable ancestor and measure that.
        target, where = n, "node"
        cur = n
        while cur in parent:
            cur = parent[cur]
            if cur.get("clickable") == "true":
                target, where = cur, "ancestor"
                break
        tc = centre(target.get("bounds"))
        if tc:
            found.append((name, tc, where, attr))

if not found:
    print("no node in the chat bar carries a spoken model name, in text or in content-desc")
    print("inventory of %d labelled nodes:" % len(inventory))
    for line in inventory:
        print("  " + line)
    sys.exit(1)

desc, (x, y, w, h), where, attr = found[-1]
dp = w * 160.0 / density
dp_h = h * 160.0 / density
print("spoken=%r" % desc)
print("spoken_attr=%s" % attr)
print("tap %d %d" % (x, y))
print("measured=%s" % where)
print("target %dx%d px at density %d = %.1f x %.1f dp" % (w, h, density, dp, dp_h))
print("arabic=%s" % ("yes" if AR.search(desc) else "no"))
print("placeholder=%s" % ("yes" if "%1$s" in desc else "no"))
ok = dp >= 48 and dp_h >= 48 and AR.search(desc) and "%1$s" not in desc
print("verdict=%s" % ("pass" if ok else "fail"))
sys.exit(0 if ok else 1)
