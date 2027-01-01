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

# A FAMILY, not one name. Every tap photographs the screen it landed on and dumps the tree beside it.
# That dump used to be named for the tap's POSITION (ui-after-38.xml), and v35 added the tap's own slug
# (ui-after-38-sort-sheet.xml), because a name that moves when a tap is added anywhere before it is not
# an identity - the same fault ui-before-<n>-<slug> was renamed for. The gate then read the whole family
# as seventy-two screens that had stopped speaking (text_lost=72, run 53211981353) and refused the push
# while every one of those screens was published under its own name.
# These files are not screens. They are the tree at the moment of one press; the screen they show is
# judged under its own name (ui-<slug>.xml, v1-<slug>.png). The count prints on every run, so an
# exclusion that grows until it swallows a real screen has to be seen rather than assumed.
TEXT_EXCLUDED_FAMILIES = {
    "ui-after-": "a per-tap working dump - the tree at the moment of one press, not a screen; the screen itself is judged under its own name",
}


def excluded_family(name):
    for prefix in TEXT_EXCLUDED_FAMILIES:
        if name.startswith(prefix):
            return prefix
    return None

# The audit renamed the before-dumps on purpose: v19 made dump_before run for every tap, so the name
# became "before-<n>-<slug>" instead of a bare number, and the screens the tour photographs got the
# suffix that says which state they are. The old names therefore left the run while their content
# stayed on the screen under a new name.
#
# A rename map is the easiest place for a real loss to hide, so no entry here is trusted as a claim:
# the gate checks that the new file exists in THIS run and that every text the old file carried is
# in it. A mapping whose new file is missing, or whose content does not carry the old text, is not a
# rename - it stays a loss and it fails.
RENAME_MAP = {
    "ui-before-1-favorite.xml": "ui-before-1-favorite-empty.xml",
    "ui-before-1-stats.xml": "ui-before-1-stats-empty.xml",
    "ui-before-2-drawer.xml": "ui-before-2-drawer-empty.xml",
    "ui-before-3-drawer.xml": "ui-before-3-drawer-empty.xml",
    "ui-before-4-drawer.xml": "ui-before-4-drawer-empty.xml",
    "ui-before-5-drawer.xml": "ui-before-5-drawer-empty.xml",
    "ui-before-6-drawer.xml": "ui-before-6-drawer-empty.xml",
    "ui-before-7-drawer.xml": "ui-before-7-drawer-empty.xml",
    "ui-before-8-drawer.xml": "ui-before-8-drawer-empty.xml",
    "ui-drawer.xml": "ui-drawer__empty.xml",
    "ui-favorite.xml": "ui-favorite__empty.xml",
    "ui-models-bottom.xml": "ui-models-bottom__empty.xml",
    "ui-models-tab.xml": "ui-models-tab__empty.xml",
    "ui-stats.xml": "ui-stats__empty.xml",
}

# A loss that is known, named, dated and tracked - never a blanket "these are fine". Each entry says
# which frame is not captured and which item will capture it, and the line prints on every run: an
# excusal that stops printing is an excusal nobody remembers to remove. When the tracked frame comes
# back, the entry must go - an excusal that outlives its reason is the fault it was written for.
# Empty on purpose, and it stays empty until a named reason puts something in it. The two entries
# that were here (ui-before-7-drawer.xml, ui-before-8-drawer.xml, excused 1 Jan 2027 because
# drawer__after_reply had never been captured) were removed on 1 Jan 2027 when run 53148356779
# published ui-chat-drawer__after_reply.xml: the gate then read text_lost=0 files, 0 texts with 0
# excused and 0 unexplained, so the excusal had outlived its reason. An excusal that outlives its
# reason hides the next loss under an old sentence.
EXCUSED_LOST = {}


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

    # Three questions, three fields. Two fields made an addition and a loss the same line:
    # run 53125019140 printed "32 file(s) changed" for 32 files the baseline had never seen, and a
    # file whose text had all gone would have been swallowed by the same number. A file the baseline
    # never had is coverage that grew; text that changed inside a file both runs have is a reason to
    # look; text that was there and is not any more is a screen that stopped speaking, and that is
    # the one nobody could see.
    added_files = []
    changed_files = []
    lost_files = []
    excluded = sorted(n for n in (set(base) | set(current)) if n in TEXT_EXCLUDED)
    for n in excluded:
        print(f"text_excluded={n}: {TEXT_EXCLUDED[n]}")
    if excluded:
        print(f"text_excluded: {len(excluded)} file(s) kept out of the comparison, named above with the reason")
    # The families are counted per side, because "excluded 0" and "excluded 400" are the same silence
    # otherwise: a prefix that stops matching would quietly put every one of those files back into the
    # comparison, and a prefix that matches everything would quietly empty the gate.
    for prefix, reason in sorted(TEXT_EXCLUDED_FAMILIES.items()):
        in_run = sorted(n for n in current if n.startswith(prefix))
        in_base = sorted(n for n in base if n.startswith(prefix))
        print(f"text_excluded_family: {prefix}*.xml - {len(in_run)} in this run, {len(in_base)} in the baseline - {reason}")

    for name in sorted(set(base) | set(current)):
        if name in TEXT_EXCLUDED or excluded_family(name):
            continue
        old = base.get(name, set())
        now = current.get(name, set())
        added = sorted(t for t in now - old - allow if t.strip())
        gone = sorted(t for t in old - now if t.strip())
        if not old and added:
            added_files.append((name, added))
        elif old and not now:
            lost_files.append((name, sorted(old)))
        elif added:
            changed_files.append((name, gone, added))
        elif gone:
            lost_files.append((name, gone))

    for name, added in added_files:
        print(f"text_added={name}: (none) -> {','.join(added)}")
    print(f"text_added: {len(added_files)} file(s), {sum(len(a) for _, a in added_files)} text(s) - "
          "files the baseline never had, so coverage grew and nothing was lost")
    for name, gone, added in changed_files:
        print(f"text_changed={name}: {','.join(gone) if gone else '(none)'} -> {','.join(added)}")
    print(f"text_changed: {len(changed_files)} file(s) - text changed inside a file both runs have")
    renamed = []
    unexplained = []
    for name, gone in lost_files:
        new_name = RENAME_MAP.get(name)
        if new_name and new_name in current and set(gone) <= current[new_name]:
            renamed.append((name, new_name, gone))
        else:
            unexplained.append((name, gone, new_name))
    excused = []
    still = []
    for name, gone, new_name in unexplained:
        if name in EXCUSED_LOST:
            excused.append((name, gone))
        else:
            still.append((name, gone, new_name))
    unexplained = still
    for name, new_name, gone in renamed:
        print(f"text_renamed={name} -> {new_name}: {len(gone)} text(s), every one of them present in the new file")
    for name, gone, new_name in unexplained:
        why = "not in the rename map" if not new_name else (
            f"mapped to {new_name} but that file is not in this run" if new_name not in current
            else f"mapped to {new_name} but the old text is not all in it")
        print(f"text_lost={name}: {','.join(gone)} -> (none) - {why}")
    print(f"text_lost: {len(lost_files)} file(s), {sum(len(g) for _, g in lost_files)} text(s) - "
          f"{len(renamed)} accounted by rename map, {len(excused)} excused, {len(unexplained)} unexplained")
    if excused:
        by_reason = {}
        for name, gone in excused:
            by_reason.setdefault(EXCUSED_LOST[name], []).append(name)
        for reason, names in sorted(by_reason.items()):
            print(f"excused_lost: {len(names)} ({', '.join(sorted(names))}) - {reason}")

    # A loss is a screen that stopped speaking, so it fails the gate. A change is a reason to look,
    # and it fails too - that is what this gate is for. An addition fails nothing: the baseline did
    # not have the file, so there is nothing to compare it against.
    if unexplained:
        print(f"text_baseline: not advanced (unexplained_lost={len(unexplained)} changed={len(changed_files)}) - "
              "the reference stays at the last clean run")
        return 1
    if changed_files:
        print(f"text_baseline: not advanced (changed={len(changed_files)}) - "
              "the reference stays at the last clean run")
        return 1

    write_baseline(base_file, run_id, folder, current, total, cut=False)
    print(f"text_baseline: rewritten from run {run_id} - files={len(current)} texts={total} added={len(added_files)} changed=0 lost=0")
    print("text_baseline: advanced (changed=0 lost=0) - this run is the new reference")
    # A gate that is silent when it passes cannot be told from a gate that did not run: the screen
    # audit waited three runs for a line that only appears on a regression. The clean case says so.
    print(f"text_regression: none - {len(current)} files and {total} texts compared against the baseline, no new text")
    return 0


if __name__ == "__main__":
    sys.exit(main())
