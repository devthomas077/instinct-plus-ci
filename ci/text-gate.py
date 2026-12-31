#!/usr/bin/env python3
"""Compare the words in a run's dumps against a published baseline.

The baseline is a file, not a computation: if every run derived its reference from the last green
run, the first run with a regression would become the reference and the comparison would silently
move. So the reference lives in text-baseline/texts.txt on the frames branch, and only a run whose
diff is clean writes it.

Usage: text-gate.py <folder> <frames-repo-root> <run-id>
Prints one `text_regression=<file>: <old> -> <new>` line per changed file, and the counts.
Writes the baseline only when there is no regression.
"""
import glob
import os
import re
import sys

# The finish note is judged by the audit's own checks - note_after, note_order and
# note_value_scan - and never by this reference. A reference that treats the note as correct
# reports a text regression on the day the note is fixed, which is the opposite of its job; and
# the reference carried it in both the old and the new file, so this is a design that was wrong
# before it became visible. The token is removed on BOTH sides, at comparison time, so an
# old-format reference normalises without being rewritten.
NOTE_PREFIX = "\u0627\u0644\u0631\u062f \u0627\u062a\u0642\u0637\u0639"   # "الرد اتقطع"
NOTE_STRIPPED = {"files": 0, "tokens": 0}


def without_note(tokens):
    kept = set()
    for t in tokens:
        if t.strip().startswith(NOTE_PREFIX):
            NOTE_STRIPPED["tokens"] += 1
            continue
        kept.add(t)
    return kept


def texts(path):
    with open(path, encoding="utf-8", errors="replace") as f:
        body = f.read()
    return without_note({t for t in re.findall(r'text="([^"]*)"', body) if t.strip()})


def read_allowlist(path):
    allow = set()
    if not os.path.exists(path):
        return allow
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.rstrip("\n")
            if not line.strip() or line.lstrip().startswith("#"):
                continue
            allow.add(line)
    return allow


def read_baseline(path):
    base = {}
    if not os.path.exists(path):
        return None
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.rstrip("\n")
            if not line.strip() or line.startswith("#"):
                continue
            name, sep, text = line.partition("\t")
            if not sep:
                continue
            if text.strip().startswith(NOTE_PREFIX):
                NOTE_STRIPPED["tokens"] += 1
                continue
            base.setdefault(name, set()).add(text)
    return base


def write_baseline(path, run_id, folder, current, total, cut):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(f"# baseline: run {run_id}, folder {folder}, {len(current)} files, {total} texts\n")
        if cut:
            f.write("# cut on explicit order (cut_baseline=true), not because a diff was clean: nothing was compared\n")
        else:
            f.write("# written by the step that judges the run, and only when the diff was clean\n")
        f.write(f"# the finish note ({NOTE_PREFIX}) is not in this file on purpose - note_after, note_order and note_value_scan judge it\n")
        for name in sorted(current):
            for text in sorted(current[name]):
                f.write(f"{name}\t{text}\n")


# A frame the audit itself calls "a moment, not a screen" cannot be compared as text. ui-reply-wait
# is photographed while the reply is still in flight, so it carries whatever the app happens to be
# saying at that instant - run 52971368248 caught "بيحاول يرد…" on it and the gate failed a publish
# over a state that is correct. A gate that flips on a transient is read once, then ignored, and an
# ignored gate is worse than none. The frame stays published and readable; only its text is out of
# the comparison, and this line says so every time the gate runs.
TEXT_EXCLUDED = {
    "ui-reply-wait.xml": "a moment, not a screen - photographed while the reply is in flight",
}


def main():
    folder, root, run_id = sys.argv[1], sys.argv[2], sys.argv[3]
    cut = len(sys.argv) > 4 and sys.argv[4] == "cut"
    root_dir = os.path.join(root, folder)
    base_dir = os.path.join(root, "text-baseline")
    base_file = os.path.join(base_dir, "texts.txt")
    allow_file = os.path.join(base_dir, "allowlist.txt")

    current = {}
    for path in sorted(glob.glob(os.path.join(root_dir, "*.xml"))):
        current[os.path.basename(path)] = texts(path)
    total = sum(len(v) for v in current.values())
    print(f"text-gate: files={len(current)} texts={total} allowlist={len(read_allowlist(allow_file))}")
    print(f"text-gate: stripped {NOTE_STRIPPED['tokens']} finish-note token(s) from the comparison - the note is judged by note_after, note_order and note_value_scan, not by this reference")
    # A run that published no dumps measured nothing, and a baseline written from nothing would
    # delete the reference every later run is compared against. The gate reads nothing, says so,
    # and leaves the baseline alone - the failure mode of a guard is never "delete everything".
    if not current:
        print("::error::no dumps in the published folder, so this run cannot be compared and the baseline is not touched")
        return 1

    allow = read_allowlist(allow_file)
    base = read_baseline(base_file)

    if base is None:
        # A write with nothing to compare against can never fail on its first run, and the header
        # it used to leave behind claimed "only when the diff was clean" - a sentence about a
        # comparison that had not happened. The cut is now an explicit act: without it a missing
        # reference is an error, with it the file says it was cut on purpose.
        if not cut:
            print("::error::there is no text-baseline/texts.txt, so this run cannot be compared - refusing to write a reference that nothing was checked against. Pass cut_baseline=true to cut one deliberately.")
            return 1
        write_baseline(base_file, run_id, folder, current, total, cut=True)
        print(f"text_baseline: cut from run {run_id} - files={len(current)} texts={total}")
        print("text_regression: none - this run is the reference, cut on explicit order, not because a diff was clean")
        return 0

    base_total = sum(len(v) for v in base.values())
    print(f"text-gate: baseline files={len(base)} texts={base_total}")

    regressions = []
    removals = []
    # A file that disappeared from the run is compared too, not skipped: the loop used to walk the
    # current run's files only, so a screen that stopped producing a dump, or a line that stopped being
    # drawn, left the reference without a word. It was a shrink the gate reported as "regressions=0" -
    # 933 texts became 932 on 31 Dec and nothing said which line had gone.
    excluded = sorted(n for n in (set(base) | set(current)) if n in TEXT_EXCLUDED)
    for n in excluded:
        print(f"text_excluded={n}: {TEXT_EXCLUDED[n]}")
    if excluded:
        print(f"text_excluded: {len(excluded)} file(s) kept out of the comparison, named above with the reason")

    for name in sorted(set(base) | set(current)):
        if name in TEXT_EXCLUDED:
            continue
        old = base.get(name, set())
        now = current.get(name, set())
        added = sorted(t for t in now - old - allow if t.strip())
        if added:
            removed = sorted(old - now)
            regressions.append((name, removed, added))
        gone = sorted(t for t in old - now if t.strip())
        if gone:
            removals.append((name, gone))

    for name, removed, added in regressions:
        print(f"text_regression={name}: {','.join(removed) if removed else '(none)'} -> {','.join(added)}")
    # Named, counted, and NOT a failure: a screen element can legitimately go away, and a gate that
    # fails on every removal would be turned off within a week. What it may not do is happen quietly.
    for name, gone in removals:
        print(f"text_removed={name}: {','.join(gone)}")
    print(f"text_removed: {sum(len(g) for _, g in removals)} text(s) gone from {len(removals)} file(s) - "
          "a removal is not a failure, but it is never silent")

    if regressions:
        # "The baseline is not written" was true and unreadable: it said what did not happen, not what
        # was decided. The line names the decision and its number, so a reader can tell an advancing
        # baseline from a frozen one without inferring it from silence - the failure that let the
        # " [error]" marker live for one run and then vanish.
        print(f"text_regression: {len(regressions)} file(s) changed")
        print(f"text_baseline: not advanced (regressions={len(regressions)}) - the reference stays at the last clean run")
        return 1

    write_baseline(base_file, run_id, folder, current, total, cut=False)
    print(f"text_baseline: rewritten from run {run_id} - files={len(current)} texts={total} regressions=0")
    print("text_baseline: advanced (regressions=0) - this run is the new reference")
    # A gate that is silent when it passes cannot be told from a gate that did not run: the screen
    # audit waited three runs for a line that only appears on a regression. The clean case says so.
    print(f"text_regression: none - {len(current)} files and {total} texts compared against the baseline, no new text")
    return 0


if __name__ == "__main__":
    sys.exit(main())
