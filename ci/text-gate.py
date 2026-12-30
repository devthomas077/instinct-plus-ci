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


def texts(path):
    with open(path, encoding="utf-8", errors="replace") as f:
        body = f.read()
    return {t for t in re.findall(r'text="([^"]*)"', body) if t.strip()}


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
            base.setdefault(name, set()).add(text)
    return base


def main():
    folder, root, run_id = sys.argv[1], sys.argv[2], sys.argv[3]
    root_dir = os.path.join(root, folder)
    base_dir = os.path.join(root, "text-baseline")
    base_file = os.path.join(base_dir, "texts.txt")
    allow_file = os.path.join(base_dir, "allowlist.txt")

    current = {}
    for path in sorted(glob.glob(os.path.join(root_dir, "*.xml"))):
        current[os.path.basename(path)] = texts(path)
    total = sum(len(v) for v in current.values())
    print(f"text-gate: files={len(current)} texts={total} allowlist={len(read_allowlist(allow_file))}")
    # A run that published no dumps measured nothing, and a baseline written from nothing would
    # delete the reference every later run is compared against. The gate reads nothing, says so,
    # and leaves the baseline alone - the failure mode of a guard is never "delete everything".
    if not current:
        print("::error::no dumps in the published folder, so this run cannot be compared and the baseline is not touched")
        return 1

    allow = read_allowlist(allow_file)
    base = read_baseline(base_file)

    if base is None:
        os.makedirs(base_dir, exist_ok=True)
        with open(base_file, "w", encoding="utf-8") as f:
            f.write(f"# baseline: run {run_id}, folder {folder}, {len(current)} files, {total} texts\n")
            f.write("# written by the step that judges the run, and only when the diff was clean\n")
            for name in sorted(current):
                for text in sorted(current[name]):
                    f.write(f"{name}\t{text}\n")
        print(f"text_baseline: written from run {run_id} - files={len(current)} texts={total}")
        print("text_regression: none - this run is the reference")
        return 0

    base_total = sum(len(v) for v in base.values())
    print(f"text-gate: baseline files={len(base)} texts={base_total}")

    regressions = []
    for name in sorted(current):
        old = base.get(name, set())
        added = sorted(t for t in current[name] - old - allow if t.strip())
        if added:
            removed = sorted(old - current[name])
            regressions.append((name, removed, added))

    for name, removed, added in regressions:
        print(f"text_regression={name}: {','.join(removed) if removed else '(none)'} -> {','.join(added)}")

    if regressions:
        # "The baseline is not written" was true and unreadable: it said what did not happen, not what
        # was decided. The line names the decision and its number, so a reader can tell an advancing
        # baseline from a frozen one without inferring it from silence - the failure that let the
        # " [error]" marker live for one run and then vanish.
        print(f"text_regression: {len(regressions)} file(s) changed")
        print(f"text_baseline: not advanced (regressions={len(regressions)}) - the reference stays at the last clean run")
        return 1

    os.makedirs(base_dir, exist_ok=True)
    with open(base_file, "w", encoding="utf-8") as f:
        f.write(f"# baseline: run {run_id}, folder {folder}, {len(current)} files, {total} texts\n")
        f.write("# written by the step that judges the run, and only when the diff was clean\n")
        for name in sorted(current):
            for text in sorted(current[name]):
                f.write(f"{name}\t{text}\n")
    print(f"text_baseline: rewritten from run {run_id} - files={len(current)} texts={total} regressions=0")
    print("text_baseline: advanced (regressions=0) - this run is the new reference")
    # A gate that is silent when it passes cannot be told from a gate that did not run: the screen
    # audit waited three runs for a line that only appears on a regression. The clean case says so.
    print(f"text_regression: none - {len(current)} files and {total} texts compared against the baseline, no new text")
    return 0


if __name__ == "__main__":
    sys.exit(main())
