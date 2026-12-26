import os, re, sys
import xml.etree.ElementTree as ET

path, pats = sys.argv[1], [p for p in sys.argv[2:] if p]

def rect(b):
    m = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", b or "")
    if not m:
        return None
    x1, y1, x2, y2 = map(int, m.groups())
    if x2 <= x1 or y2 <= y1:
        return None
    return (x1, y1, x2, y2)

def centre(r):
    return ((r[0] + r[2]) // 2, (r[1] + r[3]) // 2)

nodes = []
CLASS_BY_BOUNDS = {}
try:
    tree = ET.parse(path)
except Exception:
    sys.exit(1)
try:
    W = int(os.environ.get("TAP_W", "0") or 0)
    H = int(os.environ.get("TAP_H", "0") or 0)
except ValueError:
    W = H = 0
for n in tree.iter("node"):
    t = (n.get("text") or "").strip()
    d = (n.get("content-desc") or "").strip()
    r = rect(n.get("bounds") or "")
    if not r:
        continue
    c = centre(r)
    # A node in the tree is not a node on the screen. A closed drawer keeps its content composed,
    # so its words sit in the dump with bounds outside the display, and a tap at that centre lands
    # nowhere while the audit reads "nothing happened" as "the app is stuck". The screen size comes
    # from the caller; without it nothing is filtered, so an old call site keeps its old behaviour.
    if W and H and not (0 <= c[0] < W and 0 <= c[1] < H):
        # The line names the next step, not only the state: a strict gate whose line says "failed"
        # is a wall, and the same gate whose line says "needs scroll" is a diagnosis.
        sys.stderr.write("off_screen: %r %r bounds=%s centre=%d,%d outside %dx%d - needs scroll\n"
                         % (t, d, n.get("bounds") or "", c[0], c[1], W, H))
        continue
    CLASS_BY_BOUNDS[str(r)] = n.get("class") or ""
    nodes.append((t, d, r, (n.get("clickable") or "") == "true", c))

def holds(r, c):
    return r[0] <= c[0] <= r[2] and r[1] <= c[1] <= r[3]

# A word that names a button is not the button. Run #107 aimed at "إضافة نموذج جديد", matched the
# paragraph above it ("انقر على الزر أدناه لإضافة نماذج"), and the point 160 462 landed on that
# paragraph - so the tap was refused as static text and the whole models path was skipped in silence.
# The control that owns the word is what gets pressed: the clickable node the word sits inside, or the
# nearest clickable one within a thumb's reach of it. Nothing is invented when there is none: the
# matched point is returned unchanged and the caller's own refusal is what reports it.
def slide(r, c):
    for t, d, rr, clk, cc in nodes:
        if clk and holds(rr, c):
            return cc
    best = None
    for t, d, rr, clk, cc in nodes:
        if not clk:
            continue
        dy = abs(cc[1] - c[1])
        dx = abs(cc[0] - c[0])
        if dy <= 160 and dx <= 260:
            key = (dy, dx)
            if best is None or key < best[0]:
                best = (key, cc)
    return best[1] if best else None

def answer(r, clk, c):
    if clk:
        return c
    return slide(r, c) or c

# Which node answered, and on what rule. A point on its own cannot be argued with: run #118
# reported "requested=(190,56) resolved=(280,608)" and the only honest reading of that line was a
# guess, because nothing said what had been matched or how. The identity goes to a side file so a
# caller that parses stdout for "x y" is not disturbed, and the audit prints it beside the refusal.
def identify(pat, how, t, d, r, clk, c, hits, x, y):
    try:
        with open("/tmp/xy-info", "w", encoding="utf-8") as f:
            f.write("rule=%s pattern=%r text=%r desc=%r bounds=%s class=%s clickable=%s "
                    "candidates=%d point=%d,%d\n"
                    % (how, pat, t, d, r, CLASS_BY_BOUNDS.get(str(r), ""), clk, hits, x, y))
    except Exception:
        pass

for pat in pats:
    low = pat.lower()
    exact = [(t, d, r, clk, c) for t, d, r, clk, c in nodes
             if low == t.lower() or low == d.lower()]
    if exact:
        t, d, r, clk, c = exact[0]
        x, y = answer(r, clk, c)
        identify(pat, "exact", t, d, r, clk, c, len(exact), x, y)
        print("%d %d" % (x, y)); sys.exit(0)
    loose = [(t, d, r, clk, c) for t, d, r, clk, c in nodes
             if low in t.lower() or low in d.lower()]
    if loose:
        t, d, r, clk, c = loose[0]
        x, y = answer(r, clk, c)
        identify(pat, "contains", t, d, r, clk, c, len(loose), x, y)
        print("%d %d" % (x, y)); sys.exit(0)
sys.exit(1)
