import math, os, re, sys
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

# Proof that the three ways of naming a node all resolve, and that a name nobody carries still fails:
# a matcher that answers everything is a signature, not a matcher. Synthetic dumps, no device.
if len(sys.argv) >= 2 and sys.argv[1] == "--self-test":
    import tempfile, subprocess
    xml = """<?xml version='1.0' encoding='UTF-8'?>
<hierarchy rotation="0"><node class="android.view.View" clickable="true" bounds="[10,10][90,90]" text="" content-desc="" resource-id="only_an_id"><node class="android.view.View" clickable="false" bounds="[20,20][40,40]" text="" content-desc="" resource-id=""/></node>
<node class="android.widget.TextView" clickable="false" bounds="[10,200][90,240]" text="نص مكتوب" content-desc="" resource-id=""/></hierarchy>"""
    d = tempfile.mkdtemp()
    f = os.path.join(d, "t.xml")
    open(f, "w", encoding="utf-8").write(xml)
    rc = 0
    def run(pat, want_ok, label):
        global rc
        r = subprocess.run([sys.executable, os.path.abspath(__file__), f, pat],
                           capture_output=True, text=True)
        ok = (r.returncode == 0)
        if ok == want_ok:
            print("self-test: ok - %s (%s)" % (label, "found" if ok else "not found"))
        else:
            print("self-test: WRONG - %s (expected %s, got rc=%d)"
                  % (label, "found" if want_ok else "not found", r.returncode))
            rc = 1
    run("only_an_id", True, "a node named only by resource-id is found")
    run("نص مكتوب", True, "a node named by its text is still found")
    run("لا_يوجد_كده", False, "a name no node carries is not found")
    sys.exit(rc)

nodes = []
CLASS_BY_BOUNDS = {}
ID_BY_BOUNDS = {}
try:
    tree = ET.parse(path)
except Exception:
    sys.exit(1)
try:
    W = int(os.environ.get("TAP_W", "0") or 0)
    H = int(os.environ.get("TAP_H", "0") or 0)
except ValueError:
    W = H = 0

# The point the caller aimed at, from the picture it was looking at. Absent on an old call site,
# which then keeps the old first-in-the-tree behaviour.
try:
    REQ_X = int(os.environ.get("TAP_X", "0") or 0)
    REQ_Y = int(os.environ.get("TAP_Y", "0") or 0)
except ValueError:
    REQ_X = REQ_Y = 0
HAVE_REQ = ("TAP_X" in os.environ and "TAP_Y" in os.environ)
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
    ID_BY_BOUNDS[str(r)] = n.get("resource-id") or ""
    nodes.append((t, d, r, (n.get("clickable") or "") == "true", c))

def holds(r, c):
    return r[0] <= c[0] <= r[2] and r[1] <= c[1] <= r[3]

# A node can be named by its text, its content-desc, or its resource-id - and a Compose testTag
# arrives as the resource-id when the app sets testTagsAsResourceId, which this app does (the dump
# carries resource-id="chat_input" and "chat_send_button"). Matching only text and content-desc made
# an icon that is identified by nothing else unfindable by name: it could be seen in the dump and
# never pressed, and the step reported "not found" rather than "I did not look there".
def names_of(q):
    t, d, r, clk, c = q
    return (t.lower(), d.lower(), (ID_BY_BOUNDS.get(str(r)) or "").lower())

def matches_exact(q, low):
    return low in names_of(q)

def matches_loose(q, low):
    return any(low in nm for nm in names_of(q) if nm)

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
    # The control that answers the finger is the innermost clickable node holding the point - the same
    # node the guard judges the tap against. `slide` took the FIRST clickable node in tree order that
    # held the point, and in the drawer that is the whole search row: run 52102119336 aimed
    # chat-search at (170,130), the row's centre, while the guard measured the same tap against the
    # 48x48 icon at (28,106,76,154) and refused it as 94 px away. One rule for both: smallest area.
    return target_of(("", "", r, clk, c))[1]

# Which node answered, and on what rule. A point on its own cannot be argued with: run #118
# reported "requested=(190,56) resolved=(280,608)" and the only honest reading of that line was a
# guess, because nothing said what had been matched or how. The identity goes to a side file so a
# caller that parses stdout for "x y" is not disturbed, and the audit prints it beside the refusal.
def identify(pat, how, t, d, r, clk, c, hits, x, y, res=None):
    try:
        line = ("rule=%s pattern=%r text=%r desc=%r id=%r bounds=%s class=%s clickable=%s "
                "candidates=%d point=%d,%d"
                % (how, pat, t, d, ID_BY_BOUNDS.get(str(r), ""), r, CLASS_BY_BOUNDS.get(str(r), ""),
                   clk, hits, x, y))
        if res and res[2]:
            tr = res[0]
            line += " target_bounds=%s target_class=%s target_id=%r" % (
                tr, CLASS_BY_BOUNDS.get(str(tr), ""), ID_BY_BOUNDS.get(str(tr), ""))
        with open("/tmp/xy-info", "w", encoding="utf-8") as f:
            f.write(line + "\n")
    except Exception:
        pass
    # A control that owns the word is not the word. When the two differ the substitution is written
    # down, because a tap that lands on the wrong thing must read as a wrong tap, not as a clean pass.
    if res and res[2]:
        tr = res[0]
        sys.stderr.write("resolved: text %r (%dx%d) -> clickable ancestor class=%s id=%r bounds=%s\n"
                         % (t, r[2] - r[0], r[3] - r[1], CLASS_BY_BOUNDS.get(str(tr), ""),
                            ID_BY_BOUNDS.get(str(tr), ""), tr))

# The point in the picture is the truth. Run #118 aimed at (190,56), matched the first node in
# document order that contained the word, and landed 559 px away; the order of the tree has nothing
# to do with what the reader was looking at. So a candidate is judged by where it is, not by where
# it sits in the dump:
#   1. a candidate whose bounds contain the requested point is the target, and the deepest one
#      (smallest area) wins, because that is the element drawn on top of the others;
#   2. failing that, the nearest candidate within 40 px, and the log says the tap is approximate;
#   3. anything further is a different element: the tap is refused and the identity is written.
AREA = lambda r: (r[2] - r[0]) * (r[3] - r[1])

def target_of(q):
    """The rectangle and centre of the control that owns this node, and whether it moved."""
    t, d, r, clk, c = q
    if clk:
        return r, c, False
    best = None
    for t2, d2, r2, clk2, c2 in nodes:
        if not clk2 or not holds(r2, c):
            continue
        a = AREA(r2)
        if best is None or a < best[0]:
            best = (a, r2, c2)
    if best:
        return best[1], best[2], True
    return r, c, False

def reach(r, x, y):
    """How far the point is from the rectangle itself, not from its centre."""
    dx = max(r[0] - x, 0, x - r[2])
    dy = max(r[1] - y, 0, y - r[3])
    return math.hypot(dx, dy)

# A word in the tree is not the control on the screen. 'التفضيلات' matched a 60x24 TextView whose
# centre is 46.5 px from the point the audit aimed at; the row that answers the finger is that
# text's clickable ancestor [16,130][304,218], which contains the point. Run #127 refused the tap
# anyway, called a box 14 px away "a different element", and six checks downstream failed on a tap
# that was never taken. So a candidate is judged by the control that owns it:
#   1. the control's rectangle holds the requested point - that is the target, smallest area wins;
#   2. otherwise the nearest control within 40 px, measured to the nearest point INSIDE its
#      rectangle rather than to its centre, and the log says the tap is approximate;
#   3. anything further is a different element: the tap is refused and the identity is written.
def choose(cands, how, pat):
    if not HAVE_REQ:
        t, d, r, clk, c = cands[0]
        tr, tc, moved = target_of(cands[0])
        x, y = answer(r, clk, c)
        identify(pat, how, t, d, r, clk, c, len(cands), x, y, (tr, tc, moved))
        print("%d %d" % (x, y)); sys.exit(0)
    prepared = [q + target_of(q) for q in cands]
    inside = [p for p in prepared if holds(p[5], (REQ_X, REQ_Y))]
    if inside:
        inside.sort(key=lambda p: AREA(p[5]))
        t, d, r, clk, c, tr, tc, moved = inside[0]
        identify(pat, how + "+holds_point", t, d, r, clk, c, len(cands), tc[0], tc[1],
                 (tr, tc, moved))
        print("%d %d" % (tc[0], tc[1])); sys.exit(0)
    scored = sorted(((reach(p[5], REQ_X, REQ_Y), p) for p in prepared), key=lambda s: s[0])
    dist, p = scored[0]
    t, d, r, clk, c, tr, tc, moved = p
    if dist <= 40:
        # A tap that only comes near is a measurement, not a clean hit: it is named on every run and
        # counted, because approx=0 is the healthy reading and a number that keeps appearing on the
        # same destination is the tree telling us the destination's point is wrong.
        sys.stderr.write("approx: %r resolved to row center (%d,%d) at %.0fpx\n"
                         % (pat, tc[0], tc[1], dist))
        identify(pat, how + "+nearest40", t, d, r, clk, c, len(cands), tc[0], tc[1],
                 (tr, tc, moved))
        print("%d %d" % (tc[0], tc[1])); sys.exit(0)
    identify(pat, how + "+too_far", t, d, r, clk, c, len(cands), tc[0], tc[1], (tr, tc, moved))
    sys.stderr.write("refused: the nearest %r is %.0fpx from the requested point (the limit is 40), "
                     "so it is a different element\n" % (pat, dist))
    sys.exit(1)

for pat in pats:
    low = pat.lower()
    exact = [q for q in nodes if matches_exact(q, low)]
    if exact:
        choose(exact, "exact", pat)
    loose = [q for q in nodes if matches_loose(q, low)]
    if loose:
        choose(loose, "contains", pat)
sys.exit(1)
