import re, sys
import xml.etree.ElementTree as ET

# bounds.py - where an element is, so a tap can be judged against it.
#
# A tap that missed the element and a tap that landed on an element that does nothing look the same
# in a folder of pictures. This prints the rectangle the element occupies (and whether it holds the
# caret), so the run can say which of the two happened instead of guessing at the app.
#
# usage: bounds.py DUMP PATTERN... [--focused]
#   a pattern "class:android.widget.EditText" matches the class attribute; anything else matches
#   text or content-desc, exactly first and then as a substring.
path = sys.argv[1]
args = [a for a in sys.argv[2:] if a]
focused = "--focused" in args
pats = [a for a in args if a != "--focused"]


def rect(b):
    m = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", b or "")
    if not m:
        return None
    x1, y1, x2, y2 = map(int, m.groups())
    if x2 <= x1 or y2 <= y1:
        return None
    return (x1, y1, x2, y2)


try:
    tree = ET.parse(path)
except Exception:
    sys.exit(2)

nodes = list(tree.iter("node"))
parent = {child: par for par in tree.iter() for child in par}

if "--at" in sys.argv:
    # What is under this point? A tap has to land on something, and what it lands on has to be a
    # control rather than a paragraph that describes one. "clickable" alone is not the test: run
    # #104's drawer icons are clickable=false, 20x20, and every one of them works when pressed.
    #   a clickable node, or a node with a clickable ancestor, or an icon with a spoken name -> button
    #   static text with no control above it                                                -> text
    #   the full-screen container that is under everything                                   -> empty
    idx = sys.argv.index("--at")
    px, py = int(sys.argv[idx + 1]), int(sys.argv[idx + 2])
    best = None
    screen = None
    for n in nodes:
        r = rect(n.get("bounds"))
        if not r:
            continue
        if screen is None or (r[2] - r[0]) * (r[3] - r[1]) > screen:
            screen = (r[2] - r[0]) * (r[3] - r[1])
        if r[0] <= px <= r[2] and r[1] <= py <= r[3]:
            area = (r[2] - r[0]) * (r[3] - r[1])
            if best is None or area < best[0]:
                best = (area, n, r)
    if best is None:
        print("empty 0 0 0 0")
        sys.exit(1)
    area, n, r = best
    t = (n.get("text") or "").strip()
    d = (n.get("content-desc") or "").strip()
    control = None
    if (n.get("clickable") or "") == "true":
        control = n
    else:
        cur = n
        while cur in parent:
            cur = parent[cur]
            if (cur.get("clickable") or "") == "true":
                control = cur
                break
    if control is not None or d:
        kind = "button"
    elif t or (n.get("class") or "").endswith("TextView"):
        kind = "text"
    elif screen and area > screen * 0.5:
        kind = "empty"
    else:
        kind = "container"
    print("%s %d %d %d %d class=%s text=%r desc=%r" % (
        kind, r[0], r[1], r[2], r[3], (n.get("class") or "").split(".")[-1], t[:24], d[:24]))
    sys.exit(0 if kind in ("button", "container") else 1)


def label(n):
    return ((n.get("text") or "").strip(), (n.get("content-desc") or "").strip())


def match(n, pat):
    t, d = label(n)
    if pat.startswith("class:"):
        return (n.get("class") or "") == pat[6:]
    return pat.lower() == t.lower() or pat.lower() == d.lower()


def match_loose(n, pat):
    t, d = label(n)
    if pat.startswith("class:"):
        return (n.get("class") or "") == pat[6:]
    return pat.lower() in t.lower() or pat.lower() in d.lower()


hit = None
for pat in pats:
    for n in nodes:
        if match(n, pat) and rect(n.get("bounds")):
            hit = n
            break
    if hit is not None:
        break
if hit is None:
    for pat in pats:
        for n in nodes:
            if match_loose(n, pat) and rect(n.get("bounds")):
                hit = n
                break
        if hit is not None:
            break
if hit is None:
    sys.exit(1)

if focused:
    print("yes" if (hit.get("focused") or "") == "true" else "no")
else:
    print("%d %d %d %d" % rect(hit.get("bounds")))

