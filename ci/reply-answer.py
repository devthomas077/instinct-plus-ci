#!/usr/bin/env python3
"""Did the slow provider actually answer, or did the screen just change?

Run #173's own published frames say why "any new text" is not an answer:

    wait -> ui-reply-slow   new: رد متأخر — المزوّد كان بيفكر.
    wait -> ui-reply-error  new: MODE1, MODE2
    wait -> ui-reply        new: MODE1
    wait -> ui-reply-tool   new: MODE2

The cut-off state adds new text too - the typed fixture strings - so a check that only asks "did
anything change" passes on a reply that never arrived, and would also pass on a truncated one. And
"contains the expected word" does not separate them either: the demo reply sentence is on the screen
in all four frames, because it is already in the conversation.

What does separate them is what the new text IS. An answer is a new chat bubble with a sentence in it;
the other new strings are the typed fixture and interface labels. So:

    answered  the new text carries at least one string that is not the typed fixture, not a cut-off
              marker, and long enough to be a sentence
    cut       a cut-off marker appeared that was not on the baseline screen
    echo      the only new text is the typed fixture string
    silent    nothing new at all

Exit 0 only for answered.
"""

import sys
import xml.etree.ElementTree as ET

CUT_MARKERS = ("الرد اتقطع", "الرد وقف عند الحد")
MIN_SENTENCE = 8


def texts(path):
    out = []
    try:
        root = ET.parse(path).getroot()
    except Exception:
        return out
    for n in root.iter("node"):
        t = (n.get("text") or "").strip() or (n.get("content-desc") or "").strip()
        if t:
            out.append(t)
    return out


def count_cut(rows):
    return sum(1 for t in rows if any(m in t for m in CUT_MARKERS))


def main():
    if len(sys.argv) < 3:
        raise SystemExit("usage: reply-answer.py <baseline.xml> <now.xml> [typed-fixture]")
    baseline, now = sys.argv[1], sys.argv[2]
    typed = sys.argv[3] if len(sys.argv) > 3 else "MODE5"
    before, after = texts(baseline), texts(now)
    before_set = set(before)
    new = [t for t in after if t not in before_set]
    cut_before, cut_after = count_cut(before), count_cut(after)

    if cut_after > cut_before:
        verdict = "cut"
    else:
        answers = [t for t in new
                   if typed not in t
                   and not any(m in t for m in CUT_MARKERS)
                   and len(t) >= MIN_SENTENCE]
        if answers:
            verdict = "answered"
        elif new:
            verdict = "echo"
        else:
            verdict = "silent"

    shown = (answers[0] if verdict == "answered" else (new[0] if new else ""))
    print(f"answer: verdict={verdict} cut_before={cut_before} cut_after={cut_after} "
          f"new={len(new)} text={shown!r}")
    return 0 if verdict == "answered" else 1


if __name__ == "__main__":
    sys.exit(main())
