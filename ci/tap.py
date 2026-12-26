import os, re, sys
import xml.etree.ElementTree as ET

path, pats = sys.argv[1], [p for p in sys.argv[2:] if p]

def centre(b):
    m = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", b or "")
    if not m:
        return None
    x1, y1, x2, y2 = map(int, m.groups())
    if x2 <= x1 or y2 <= y1:
        return None
    return ((x1 + x2) // 2, (y1 + y2) // 2)

nodes = []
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
    b = n.get("bounds") or ""
    c = centre(b)
    if not c:
        continue
    # A node in the tree is not a node on the screen. A closed drawer keeps its content composed,
    # so its words sit in the dump with bounds outside the display, and a tap at that centre lands
    # nowhere while the audit reads "nothing happened" as "the app is stuck". The screen size comes
    # from the caller; without it nothing is filtered, so an old call site keeps its old behaviour.
    if W and H and not (0 <= c[0] < W and 0 <= c[1] < H):
        # The line names the next step, not only the state: a strict gate whose line says "failed"
        # is a wall, and the same gate whose line says "needs scroll" is a diagnosis.
        sys.stderr.write("off_screen: %r %r bounds=%s centre=%d,%d outside %dx%d - needs scroll\n"
                         % (t, d, b, c[0], c[1], W, H))
        continue
    nodes.append((t, d, c))

for pat in pats:
    low = pat.lower()
    for t, d, c in nodes:
        if low == t.lower() or low == d.lower():
            print("%d %d" % c); sys.exit(0)
    for t, d, c in nodes:
        if low in t.lower() or low in d.lower():
            print("%d %d" % c); sys.exit(0)
sys.exit(1)
