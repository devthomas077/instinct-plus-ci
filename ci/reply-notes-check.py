#!/usr/bin/env python3
"""Checks the finish-note rule on the reply frames: the line shows when the stream was cut,
and does not show when it ended normally or on a tool call.

v2 - the note is ATTRIBUTED, not counted.
The old version joined every text on the screen and asked "is the note anywhere?". That is
wrong the moment two replies share one chat: the error frame's note stays on the screen
above the next reply, so the tool frame reports a note it does not have. Run 51729239781
showed exactly that: finish_note[reply-tool]: count=1 while the tool reply itself was clean.

The rule here: a note belongs to the reply it follows. So a note counts for a frame only if
it appears AFTER the frame's own reply - the last reply on the screen - in document order.
A note that sits above a later reply belongs to the earlier message and proves nothing
about this frame.

Usage:
  reply-notes-check.py normal:ui-reply.xml error:ui-reply-error.xml tool:ui-reply-tool.xml
  reply-notes-check.py --reply-text 'نص الرد' tool:ui-reply-tool.xml

Exit: 0 the rule holds on every frame given, 1 otherwise, 2 bad input.
"""
import argparse
import os
import sys
import xml.etree.ElementTree as ET

CUT = "الرد اتقطع"
LIMIT = "الرد وقف عند الحد"
NOTES = (CUT, LIMIT)
MUST_SHOW = {"error"}
MUST_NOT_SHOW = {"normal", "tool"}
DEFAULT_REPLY = "أهلًا بك — ده رد من جوه التطبيق."


def texts_in_order(path):
    """Every non-empty text on the screen, in document order."""
    out = []
    for el in ET.parse(path).iter():
        for attr in ("text", "content-desc"):
            v = el.get(attr)
            if v and v.strip():
                out.append(v)
    return out


def analyse(seq, reply_text):
    """Returns (notes_on_screen, notes_attributed_to_the_last_reply)."""
    last_reply = None
    for i, t in enumerate(seq):
        if reply_text and reply_text in t:
            last_reply = i
    notes = [i for i, t in enumerate(seq) if any(t.startswith(n) for n in NOTES)]
    if last_reply is None:
        return notes, None
    attributed = [i for i in notes if i > last_reply]
    return notes, attributed


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("frames", nargs="+", help="name:path")
    ap.add_argument("--reply-text", default=DEFAULT_REPLY)
    args = ap.parse_args()

    frames = {}
    paths = {}
    for arg in args.frames:
        if ":" not in arg:
            print(f"::error::bad argument {arg!r}; expected name:path")
            return 2
        name, path = arg.split(":", 1)
        paths[name] = path
        try:
            frames[name] = texts_in_order(path)
        except (OSError, ET.ParseError) as exc:
            print(f"::error::{name}: cannot read {path}: {exc}")
            return 2
    if not frames:
        print("::error::no frames given")
        return 2

    failed = 0
    for name, seq in frames.items():
        notes, attributed = analyse(seq, args.reply_text)
        if attributed is None:
            print(f"::error::{name}: the reply text was not found; this frame cannot prove the rule")
            failed = 1
            continue
        has = bool(attributed)
        print(
            # The state's name, in brackets, because "error: finish note=yes" reads as a failure
            # when it is the opposite: the error reply is the one that must carry the note.
            f"state[{name}]: finish note={'yes' if has else 'no'}"
            f" (on screen={len(notes)}, on this reply={len(attributed)})"
            # The frame this verdict was read from, named on the verdict itself. Without it the
            # summary says a state was checked and nobody can tell which picture it was checked on,
            # and the publish guard treats the dump as unreferenced and drops it. A verdict that
            # names its evidence is a measurement; one that does not is an inference with a number.
            f" evidence_dump={os.path.basename(paths[name])}"
        )
        if name in MUST_SHOW and not has:
            print(f"::error::{name}: the reply was cut but the note is not on it")
            failed = 1
        if name in MUST_NOT_SHOW and has:
            print(f"::error::{name}: a note is shown on a reply that ended normally")
            failed = 1
        if notes and not attributed:
            print(f"note::{name}: {len(notes)} note(s) on screen belong to an earlier message, not this frame")

    for name in sorted((MUST_SHOW | MUST_NOT_SHOW) - set(frames)):
        print(f"::error::the {name} frame is missing; this run cannot prove the rule")
        failed = 1
    return failed


if __name__ == "__main__":
    sys.exit(main())
