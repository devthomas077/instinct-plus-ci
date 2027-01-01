#!/usr/bin/env python3
"""check_seed_names.py <dump.xml> <token>... -> named=N of M, named_missing=<names>

The question is whether the model chooser's sheet draws the models it lists, one readable row each.
The dump is the only witness the audit has, so the check reads the dump and nothing else: no
coordinates, no geometry, no inference from the picture. A token that is drawn but is not a node in
the tree is exactly the fault this exists for - ui-chat-chip.xml on run 53153873074 carried seed-2 and
seed-3 and not seed-1, while the picture drew all three, the first one under the provider's name.

Exit 0 when every token is a text node in the dump, 1 when one is missing, 2 when the dump cannot be
read at all (which is not a pass and not a finding about the app).
"""
import sys
import xml.etree.ElementTree as ET

def main() -> int:
    if len(sys.argv) < 3:
        print("usage: check_seed_names.py <dump.xml> <token>...")
        return 2
    dump, want = sys.argv[1], sys.argv[2:]
    try:
        root = ET.parse(dump).getroot()
    except Exception as exc:
        print(f"named=unknown of {len(want)} named_missing={','.join(want)} - {dump} could not be read ({type(exc).__name__})")
        return 2
    texts = {(n.get("text") or "").strip() for n in root.iter("node")}
    texts.discard("")
    missing = [w for w in want if w not in texts]
    named = len(want) - len(missing)
    print(f"named={named} of {len(want)} named_missing={','.join(missing) if missing else 'none'}")
    return 0 if not missing else 1

if __name__ == "__main__":
    sys.exit(main())
