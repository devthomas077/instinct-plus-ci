#!/usr/bin/env python3
"""Print the centre of the first node carrying a given content description.

usage: python3 ci/find_node.py ui.xml Send
Nothing is printed when the tree has no such node, so the caller can fall back.
"""
import re
import sys

path, wanted = sys.argv[1], sys.argv[2]
try:
    xml = open(path, encoding="utf-8", errors="replace").read()
except Exception:
    sys.exit(0)

pattern = re.compile(
    r'<node[^>]*content-desc="' + re.escape(wanted) + r'"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"'
)
for m in pattern.finditer(xml):
    x1, y1, x2, y2 = (int(g) for g in m.groups())
    print((x1 + x2) // 2, (y1 + y2) // 2)
    break
