import re, sys
import xml.etree.ElementTree as ET

# Says what a tap is aimed at, before it happens: size, clickable, class, the words on the node.
# Run #85 opened a bottom sheet and the log could not say which tap did it, because nothing recorded
# the target. This is that record. It never decides anything; tap.py still picks the coordinates.
args = sys.argv[1:]
if args and args[0] == "--texts":
    # The first three words on a screen, for the tap log. A plain call instead of a shell function
    # with a heredoc inside $( ): that nesting is the only new construct on the path that crashed
    # with SIGSEGV in run #86, and it is not worth keeping while we do not know.
    try:
        root = ET.parse(args[1]).getroot()
    except Exception:
        print("no dump")
        sys.exit(0)
    out = []
    for n in root.iter("node"):
        t = (n.get("text") or "").strip() or (n.get("content-desc") or "").strip()
        if t:
            out.append(t)
        if len(out) >= 3:
            break
    print("|".join(out) if out else "empty")
    sys.exit(0)

dump, pats = sys.argv[1], [p for p in sys.argv[2:] if p]
if not pats:
    print("no pattern")
    sys.exit(0)
try:
    root = ET.parse(dump).getroot()
except Exception:
    print("no dump")
    sys.exit(0)
lows = [p.lower() for p in pats]
for exact in (True, False):
    for n in root.iter("node"):
        t = (n.get("text") or "").strip()
        d = (n.get("content-desc") or "").strip()
        for p in lows:
            hit = (p == t.lower() or p == d.lower()) if exact else (p in t.lower() or p in d.lower())
            if not hit:
                continue
            m = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", n.get("bounds") or "")
            if not m:
                continue
            x1, y1, x2, y2 = map(int, m.groups())
            print("target=%dx%dpx clickable=%s class=%s text=%r desc=%r" % (
                x2 - x1, y2 - y1, n.get("clickable"), (n.get("class") or "").split(".")[-1], t, d))
            sys.exit(0)
print("no node matched")
