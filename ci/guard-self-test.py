#!/usr/bin/env python3
"""Prove the publish guard's marking, contract and crash branches every time a publish runs.

The guard in .github/workflows/publish-frames.yml has branches that only fire on a fault: a verdict
whose evidence dump the allow-list refuses, a dump named in the summary that is not in the artifact
at all, and the guard itself breaking. Run #173 published with all nine named dumps allowed, so none
of them fired and the new code had been proven only in a harness. A branch that waits for its first
real fault stays unverified until the day it is needed, which is the worst day to find out.

So this reads the guard's source out of the workflow file - the shipped copy, not a duplicate that can
drift - and runs it against seven fixtures that are built to be wrong in one specific way each. It
never fails the publish: it prints the count and writes it into the publish report, and a guard that
misbehaves is a warning beside the numbers, because a broken guard may not be the reason a folder of
evidence goes unpublished.
"""

import argparse
import pathlib
import re
import shutil
import subprocess
import sys

REPORT = "/tmp/guard-report.txt"


def guard_source(workflow):
    """The guard's python, lifted from the workflow exactly as the job will run it."""
    lines = workflow.read_text(encoding="utf-8").split("\n")
    for i, line in enumerate(lines):
        if "python3 - <<" in line:
            indent = len(line) - len(line.lstrip())
            end = None
            for j in range(i + 1, len(lines)):
                if lines[j].strip() == "PY" and (len(lines[j]) - len(lines[j].lstrip())) == indent:
                    end = j
                    break
            if end is None:
                continue
            body = lines[i + 1:end]
            text = "\n".join(b[indent:] if len(b) >= indent else b for b in body)
            if 'root = pathlib.Path("artifact")' in text:
                return text
    raise SystemExit("guard-self-test: no guard block found in the workflow")


# The lines ci/gate-contract.txt makes the summary carry, so a fixture is a summary the gate can
# judge. A case that wants one of them gone says so with drop=(), and that is the only way a fixture
# is incomplete: the contract check is tested by removing exactly one line, not by writing no lines.
CONTRACT_LINES = [
    "unchecked_frames=0 names=[] - nothing unchecked here. Not counted here: 0 working file(s) ()",
    "counted_frames: counted=0 evidence=0 working=0",
    "colour: check_errors=0 app_defects=0 audit_errors=0 audit_defects=0 unattributed=0 "
    "blocked_external=0 total=0",
    "frames_on_disk=0 frames_expected=0",
    "attachments=0 names=[]",
    "unclassified=0 names=[]",
    "summary: complete (2 lines, 0 verdicts)",
]


def fixture(base, name, files, summary, gate=True, drop=()):
    """One artifact that is allowed except for the one fault the case is about."""
    root = base / name
    if root.exists():
        shutil.rmtree(root)
    (root / "artifact").mkdir(parents=True)
    (root / "gate-src" / "ci").mkdir(parents=True)
    if gate:
        shutil.copy(GATE, root / "gate-src" / "ci" / "publish-gate.sh")
        contract = GATE.parent / "gate-contract.txt"
        if contract.exists():
            shutil.copy(contract, root / "gate-src" / "ci" / "gate-contract.txt")
    for f in files:
        (root / "artifact" / f).write_text("", encoding="utf-8")
    header = [l for l in CONTRACT_LINES if not any(l.startswith(d) for d in drop)]
    (root / "artifact" / "summary.txt").write_text(
        "\n".join(header) + "\n" + summary + "\n", encoding="utf-8")
    return root


def run_case(guard, root):
    if pathlib.Path(REPORT).exists():
        pathlib.Path(REPORT).unlink()
    proc = subprocess.run([sys.executable, str(guard)], cwd=str(root),
                          capture_output=True, text=True)
    report = pathlib.Path(REPORT).read_text(encoding="utf-8") if pathlib.Path(REPORT).exists() else ""
    return proc.returncode, proc.stdout + proc.stderr, report


def main():
    global GATE
    ap = argparse.ArgumentParser()
    ap.add_argument("--workflow", default=".github/workflows/publish-frames.yml")
    ap.add_argument("--gate", default="ci/publish-gate.sh")
    ap.add_argument("--keep", default="/tmp/guard-self-test")
    args = ap.parse_args()

    workflow = pathlib.Path(args.workflow)
    GATE = pathlib.Path(args.gate)
    if not workflow.exists() or not GATE.exists():
        print(f"::warning::guard self-test did not run: {workflow} or {GATE} is not there")
        return 0

    base = pathlib.Path(args.keep)
    base.mkdir(parents=True, exist_ok=True)
    guard = base / "guard-under-test.py"
    guard.write_text(guard_source(workflow), encoding="utf-8")

    cases = []

    # 0. A summary missing one line the gate reads. This is the fault that refused run 53270638332
    #    ("declared_working=unknown - was not found", no line named), so the case is not "does it
    #    refuse" but "does the refusal name the line": a refusal that names nothing sends the reader
    #    to the summary to guess. The clean case below is the same fixture with that line back.
    root = fixture(base, "contract-missing", ["ui-open.png", "ui-open.xml"],
                   "point[1]: ok evidence_dump=ui-open.xml", drop=("colour:",))
    cases.append(("contract-missing", root, 1, None, None, "missing 'colour:'"))

    # 0b. The files the guard used to refuse by name because it had no word for them: package.txt,
    #     device.txt, activity.txt, ui-instrument.xml. Run 53275094761 counted them and the guard
    #     blocked all four. They are attachments now - published, counted apart, never coverage.
    root = fixture(base, "attachments", ["ui-open.png", "ui-open.xml", "package.txt", "device.txt",
                                         "activity.txt", "ui-instrument.xml"],
                   "point[1]: ok evidence_dump=ui-open.xml")
    #     Five, not four: summary.txt is one of the run's own records and the contract says so, which is
    #     the line that has to hold - the guard deleted the summary itself before it was classified.
    cases.append(("attachments", root, 0, "attachments=5", None, "attachments=5"))

    # 0c. A file in neither kind. Not a warning: an unknown state is not published, and the refusal
    #     names the file so the fix is one line in ci/gate-contract.txt rather than a guess here.
    root = fixture(base, "unclassified", ["ui-open.png", "ui-open.xml", "mystery.zip"],
                   "point[1]: ok evidence_dump=ui-open.xml")
    cases.append(("unclassified", root, 1, None, None, "mystery.zip is not classified"))

    # 0d. A summary the audit wrote on a barrier path: every line it reads is a fallback, not a number.
    #     The fallbacks keep the refusal precise; they do not make a stopped run publishable, so this
    #     case must stop the publish and say the audit stopped early.
    root = fixture(base, "early-exit", ["ui-open.png", "ui-open.xml"], "")
    (root / "artifact" / "summary.txt").write_text(
        "unchecked_frames=unknown names=[none] - stopped at a barrier. Not counted here: unknown working "
        "file(s) (none declared on this path) fallback=early_exit\n"
        "counted_frames: counted=unknown evidence=unknown working=unknown attachments=unknown "
        "fallback=early_exit\n"
        "colour: unknown - the tour stopped at a barrier fallback=early_exit\n"
        "frames_on_disk=unknown frames_expected=unknown fallback=early_exit\n"
        "summary: complete=partial(early_exit) fallback=early_exit\n"
        "attachments=unknown names=[none] fallback=early_exit\n"
        "unclassified=unknown names=[none] fallback=early_exit\n", encoding="utf-8")
    cases.append(("early-exit", root, 1, None, None, "the audit stopped early"))

    # 0e. A screen no one has looked at yet: it is published under new/, named for review, and not
    #     counted as coverage. The run publishes what it does know instead of dying on the unknown -
    #     five runs died on exactly this (ui-settings-scroll-1/2, ui-settings-fold-start, ui-settings-after).
    root = fixture(base, "quarantine", ["ui-open.png", "ui-open.xml", "v1-ui-settings-scroll-1.png",
                                        "ui-settings-scroll-1.xml"],
                   "point[1]: ok evidence_dump=ui-open.xml")
    cases.append(("quarantine", root, 0, "pending_review=2", None, "PENDING_REVIEW names=[ui-settings-scroll-1.xml v1-ui-settings-scroll-1.png]"))

    # 0f. The same stopped summary with the marker at the START of each line. The guard counted these as
    #     present when it only looked for the marker at the end (run 53301615659: present=8, eight
    #     fallbacks). A marker position is not a meaning: either position is a fallback.
    root = fixture(base, "early-exit-prefix", ["ui-open.png", "ui-open.xml"], "")
    (root / "artifact" / "summary.txt").write_text(
        "fallback=early_exit unchecked_frames=unknown names=[none] - stopped. Not counted here: 0 working "
        "file(s) (none)\n"
        "fallback=early_exit counted_frames: counted=unknown evidence=unknown working=unknown "
        "attachments=unknown\n"
        "fallback=early_exit colour: unknown - stopped\n"
        "fallback=early_exit frames_on_disk=unknown frames_expected=unknown\n"
        "fallback=early_exit summary: complete=partial(early_exit)\n"
        "fallback=early_exit attachments=unknown names=[none]\n"
        "fallback=early_exit unclassified=unknown names=[none]\n", encoding="utf-8")
    cases.append(("early-exit-prefix", root, 1, None, None, "the audit stopped early"))

    # 0g. The stopped summary plus the audit's own contract line, which names every needle inside its
    #     fallbacks=[...] list. The guard counted that line as coverage and answered present=8 on run
    #     53306029114. The line that reports the contract is not part of the contract.
    root = fixture(base, "early-exit-with-contract-line", ["ui-open.png", "ui-open.xml"], "")
    (root / "artifact" / "summary.txt").write_text(
        "fallback=early_exit unchecked_frames=unknown names=[none] - stopped. Not counted here: 0 working "
        "file(s) (none)\n"
        "fallback=early_exit counted_frames: counted=unknown evidence=unknown working=unknown "
        "attachments=unknown\n"
        "fallback=early_exit colour: unknown - stopped\n"
        "fallback=early_exit frames_on_disk=unknown frames_expected=unknown\n"
        "fallback=early_exit summary: complete=partial(early_exit)\n"
        "fallback=early_exit attachments=unknown names=[none]\n"
        "fallback=early_exit unclassified=unknown names=[none]\n"
        "gate_contract: required=8 present=0 fallbacks=[Not counted here: counted_frames: colour: "
        "frames_on_disk= unchecked_frames= summary: complete attachments= unclassified=] missing=[]\n",
        encoding="utf-8")
    cases.append(("early-exit-with-contract-line", root, 1, None, None, "the audit stopped early"))

    # 1. Nothing wrong. If this case ever marks or fails, the guard is crying wolf.
    root = fixture(base, "clean", ["ui-open.png", "ui-open.xml"],
                   "point[1]: ok evidence_dump=ui-open.xml")
    cases.append(("clean", root, 0, None, None, "guard_failed=False"))

    # 2. A verdict whose evidence is in the artifact and refused by the allow-list. This is the
    #    marking branch: publish continues, the name is counted and printed, the verdict is kept out.
    # ui-after-9.xml, not ui-before-9.xml: the before-dumps are now admitted by rule (a tap's claim
    # names them), so a fixture built on one of those would have stopped testing the marking branch -
    # which is exactly what this case did on publish #198, and it reported 4/5 instead of passing
    # quietly. The fixture has to be a name the rule still refuses.
    root = fixture(base, "named-but-blocked", ["ui-open.png", "ui-open.xml", "ui-after-9.xml"],
                   "point[2]: ok evidence_dump=ui-after-9.xml")
    cases.append(("named-but-blocked", root, 0, "verdict_evidence_blocked=1", "ui-after-9.xml", None))

    # 3. A dump named in the summary that is not in the artifact at all. This one stops the publish
    #    on its own, because the audit is claiming evidence that was never written.
    root = fixture(base, "named-but-absent", ["ui-open.png", "ui-open.xml"],
                   "point[3]: ok evidence_dump=ui-ghost-9.xml")
    cases.append(("named-but-absent", root, 1, None, None, "is not in the artifact at all"))

    # 5. A probe dump that a verdict cites. answer[reply-slow] rests on ui-probe-slow.xml, and run #180
    #    refused it while publishing the verdict - verdict_evidence_blocked=1 on a green run. The rule
    #    admits it only because the run names it as evidence, so this case must come out unblocked.
    root = fixture(base, "probe-cited", ["ui-open.png", "ui-open.xml", "ui-probe-slow.xml"],
                   "answer[reply-slow]: verdict=answered evidence_dump=ui-probe-slow.xml")
    cases.append(("probe-cited", root, 0, None, None,
                  "publishing -> summary.txt, ui-open.png, ui-open.xml, ui-probe-slow.xml",
                  "blocked ui-probe-slow.xml"))

    # 6. The same file, cited by nobody. The rule is not "any ui-probe-*": a probe dump the run never
    #    stands behind is still a frame nobody asked to publish, and it must be refused. Same file, same
    #    name, opposite verdict - that is the only way to know the rule reads the summary and not the name.
    root = fixture(base, "probe-uncited", ["ui-open.png", "ui-open.xml", "ui-probe-slow.xml"],
                   "point[6]: ok evidence_dump=ui-open.xml")
    #     A probe dump the run never cites is not refused any more, and it is not admitted either: it
    #     waits in new/. Same file, same name, opposite outcome - the rule still reads the summary.
    cases.append(("probe-uncited", root, 0, "pending_review=1", None, "PENDING_REVIEW names=[ui-probe-slow.xml]"))

    # 6. A file that carries a long hex run. Run #185 published 128 files and no summary.txt because
    #    one line in it held a 64-hex sha256, so the case is not "does the scan fire" but "what does it
    #    cost": the file must still be published, the line must be gone, and the file must say so at
    #    the top. A guard that answers a secret by deleting the evidence is worse than the leak.
    root = fixture(base, "secret-redacted", ["ui-open.png", "ui-open.xml"], "point[1]: ok")
    (root / "artifact" / "ui-open.xml").write_text(
        '<node text="ok" />\n'
        '<node text="sha256=d9c28cc3966936b4fac2b70c16aac27e35e3689bb9f7813e30f1f55922c796ab" />\n',
        encoding="utf-8")
    cases.append(("secret-redacted", root, 0, None, None, "redacted 1 line(s)"))

    # 4. The guard's own accounting crashes. It must say so and let the frames out anyway.
    crash = base / "guard-crash.py"
    src = guard.read_text(encoding="utf-8")
    anchor = "try:\n    for m in re.finditer("
    if anchor in src:
        crash.write_text(src.replace(anchor, "try:\n    raise RuntimeError('planted crash')\n    for m in re.finditer(", 1),
                         encoding="utf-8")
        root = fixture(base, "guard-crashes", ["ui-open.png", "ui-open.xml"], "")
        cases.append(("guard-crashes", root, 0, "verdict_evidence_blocked=guard_failed", None,
                      "the verdict-evidence guard itself failed"))

    # 5. The gate is not there at all: it did not judge, it broke. 127 is not a refusal.
    nogate = base / "guard-nogate.py"
    nogate.write_text(src.replace('["bash", "gate-src/ci/publish-gate.sh"',
                                  '["bash", "gate-src/ci/no-such-gate.sh"', 1), encoding="utf-8")
    root = fixture(base, "gate-missing", ["ui-open.png", "ui-open.xml"], "")
    cases.append(("gate-missing", root, 0, "verdict_evidence_blocked=guard_failed", None, None))

    behaved = 0
    for case in cases:
        # Seven fields, six of them in most cases: the last one is a line the report must NOT carry, and
        # a rule that admits a file can only be tested by also showing what it still refuses.
        fields = list(case) + [None] * 7
        name, root, want_rc, in_report, in_report2, in_out = fields[:6]
        not_in_report = fields[6]
        which = nogate if name == "gate-missing" else (crash if name == "guard-crashes" else guard)
        rc, out, report = run_case(which, root)
        problems = []
        if rc != want_rc:
            problems.append(f"exit {rc}, expected {want_rc}")
        if in_report and in_report not in report:
            problems.append(f"report lacks {in_report!r}")
        if in_report2 and in_report2 not in report:
            problems.append(f"report lacks {in_report2!r}")
        if in_out and in_out not in out:
            problems.append(f"output lacks {in_out!r}")
        if not_in_report and not_in_report in report:
            problems.append(f"report carries {not_in_report!r} and should not")
        if name == "secret-redacted":
            kept = root / "artifact" / "ui-open.xml"
            body = kept.read_text(encoding="utf-8") if kept.exists() else ""
            if not kept.exists():
                problems.append("the file was deleted instead of the line")
            elif "d9c28cc3966936b4fac2b70c16aac27e35e3689bb9f7813e30f1f55922c796ab" in body:
                problems.append("the long hex run is still in the published file")
            elif not body.startswith("# redacted: 1 line(s)"):
                problems.append("the file does not say at the top that a line was taken out")
        if problems:
            print(f"::warning::guard self-test: {name} misbehaved - " + "; ".join(problems))
        else:
            behaved += 1
    print(f"guard-self-test: {behaved}/{len(cases)} cases behaved")
    # Its own file, not the guard's report: the guard step writes that one with "w" after this, so a
    # line appended here would be erased. The publish step concatenates the two.
    try:
        with open("/tmp/guard-selftest.txt", "w", encoding="utf-8") as gh:
            gh.write(f"publish: guard_self_test={behaved}/{len(cases)} "
                     f"- the guard's own branches run against fixtures every publish: "
                     f"{' '.join(c[0] for c in cases)}\n")
    except OSError:
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
