import sys, re, xml.etree.ElementTree as ET

ARABIC = re.compile(r"[\u0600-\u06FF]")

def norm(s):
    return re.sub(r"\s+", " ", (s or "").strip())

def centre(bounds):
    m = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", bounds or "")
    if not m:
        return None
    x1, y1, x2, y2 = map(int, m.groups())
    if x2 <= x1 or y2 <= y1:
        return None
    return ((x1 + x2) // 2, (y1 + y2) // 2)

mode = sys.argv[1]
if mode == "ar":
    path, labels = sys.argv[2], []
else:
    path, labels = mode, [norm(a) for a in sys.argv[2:] if norm(a)]

try:
    tree = ET.parse(path)
except Exception as exc:
    print(f"::error::cannot parse {path}: {exc}")
    sys.exit(2)

nodes = []
for node in tree.iter("node"):
    t, d = norm(node.get("text")), norm(node.get("content-desc"))
    c = centre(node.get("bounds"))
    if c is None:
        continue
    nodes.append((t, d, c))

if mode == "ar":
    arabic = [t or d for t, d, c in nodes if ARABIC.search(t) or ARABIC.search(d)]
    print(f"arabic_nodes={len(arabic)}")
    for a in arabic[:10]:
        print("  " + a)
    sys.exit(0 if arabic else 1)

def show(why):
    seen = []
    for t, d, c in nodes:
        lab = t or d
        if lab and lab not in seen:
            seen.append(lab)
    print(f"::warning::{why}; visible labels: " + " | ".join(seen[:80]))

for label in labels:
    for t, d, c in nodes:
        if t == label or d == label:
            print(f"{c[0]} {c[1]}")
            sys.exit(0)
for label in labels:
    for t, d, c in nodes:
        if label.lower() in t.lower() or label.lower() in d.lower():
            print(f"{c[0]} {c[1]}")
            sys.exit(0)
show("no node matched " + ", ".join(labels))
sys.exit(1)
