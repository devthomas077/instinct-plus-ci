#!/usr/bin/env python3
"""The three things that cost tonight three runs, checked before a push instead of after.

Each of these made a whole run fail with no test executed:

  1. A duplicate YAML key. `screens` ended up with two `if:` lines and GitHub refused the file:
     the run failed instantly with zero jobs (run 49005929680).
  2. A multi-line `script:` in an emulator step. The emulator action runs the script one line at a
     time, so `if [ -n "" ]; then` arrived at sh alone and died with "expecting fi" (run
     49006805820, all three jobs).
  3. A shell block that does not parse. `run:` bodies and ci/*.sh are handed to `bash -n`.

Exit code is 1 when anything is found, so a pre-push hook can refuse the push.
"""
import glob
import subprocess
import sys

try:
    import yaml
except ImportError:
    print("::error::check-workflows: PyYAML is not installed, so nothing was checked")
    sys.exit(1)


class Strict(yaml.SafeLoader):
    pass


def _no_duplicates(loader, node, deep=False):
    mapping = {}
    for key_node, value_node in node.value:
        key = loader.construct_object(key_node, deep=deep)
        if key in mapping:
            raise yaml.YAMLError(
                "duplicate key %r at line %d" % (key, key_node.start_mark.line + 1)
            )
        mapping[key] = loader.construct_object(value_node, deep=deep)
    return mapping


Strict.add_constructor(yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG, _no_duplicates)

problems = []
# A check that reads nothing and says "clean" is the fault this file exists to catch, so the count
# is printed and zero is a failure (main, 26 Dec: every check prints how many it read, and fails
# on zero).
checked = [0]


def walk(node, path, file):
    if isinstance(node, dict):
        for k, v in node.items():
            walk(v, path + [str(k)], file)
    elif isinstance(node, list):
        for i, v in enumerate(node):
            walk(v, path + [str(i)], file)
    elif isinstance(node, str):
        # (2) an emulator step's script may be a list of commands, but not control flow: a
        # multi-line `if ... fi` arrived at sh as its first line and died with "expecting fi"
        # (run 49006805820). Plain sequences of commands have always worked, so only control flow
        # is refused here.
        if path and path[-1] == "script" and "\n" in node.strip():
            # comments talk about the code; only the lines sh would run are inspected
            code = "\n".join(l for l in node.splitlines() if not l.strip().startswith("#"))
            words = code.split()
            if any(w in words for w in ("if", "then", "fi", "for", "while", "do", "done")):
                problems.append("%s: %s is a multi-line script with control flow; the emulator "
                                "action does not keep it in one piece (put it in ci/*.sh and call "
                                "that instead)" % (file, ".".join(path)))
        # (3) shell bodies have to parse
        if path and path[-1] in ("run", "script") and not node.strip().startswith("bash "):
            if path[-1] == "run":
                checked[0] += 1
                r = subprocess.run(["bash", "-n"], input=node, text=True, capture_output=True)
                if r.returncode != 0:
                    problems.append("%s: %s does not parse: %s" % (
                        file, ".".join(path), r.stderr.strip().splitlines()[0] if r.stderr else ""))


# A directory named like a workflow file is not a workflow: `.github/workflows/newchat-frames.yml`
# is one, and the glob crashed the whole check on it with IsADirectoryError instead of reporting.
# Named files narrow the check to the workflows that ship: the repo carries 106 scratch workflows
# from earlier experiments, and a gate that fails on all of them is a gate that gets switched off.
WORKFLOWS = sys.argv[1:] or [f for f in sorted(glob.glob(".github/workflows/*.yml")) + sorted(glob.glob(".github/workflows/*.yaml"))
                             if __import__("os").path.isfile(f)]

for f in WORKFLOWS:
    try:
        doc = yaml.load(open(f, encoding="utf-8"), Loader=Strict)
    except yaml.YAMLError as e:
        problems.append("%s: %s" % (f, str(e).replace("\n", " ")))
        continue
    walk(doc, [], f)

KNOWN = {
    "PATH", "HOME", "PWD", "IFS", "RANDOM", "HOSTNAME", "SHELL", "USER", "TMPDIR", "BASH_SOURCE",
    "LINENO", "SECONDS", "PPID", "UID", "EUID", "OSTYPE", "HOSTTYPE", "MACHTYPE",
    # PIPESTATUS is a bash builtin array like $?: ci/walks.sh reads ${PIPESTATUS[0]} to name the
    # command a pipeline actually ran, and the checker called that an unset variable.
    "PIPESTATUS",
    # APK is written to $GITHUB_ENV by the step that picks the apk and read by ci/emu-audit5.sh.
    "APK",
}

USE = __import__("re").compile(r"\$\{?([A-Za-z_][A-Za-z0-9_]*)")
ASSIGN = __import__("re").compile(r"(?:^|[\s;|&(])([A-Za-z_][A-Za-z0-9_]*)=", __import__("re").M)
# `local a b c` / `declare a` assigns an empty value: `set -u` is satisfied by it. Reading only
# `NAME=` at the start of a line called every declared local unset, and 70 of those buried the
# one line that mattered.
DECL = __import__("re").compile(r"^\s*(?:local|declare|readonly|export)\s+([A-Za-z_][A-Za-z0-9_]*(?:\s+[A-Za-z_][A-Za-z0-9_]*)*)", __import__("re").M)
GUARDED = __import__("re").compile(r"\$\{([A-Za-z_][A-Za-z0-9_]*):[-=?]")


def unset_vars(f, text):
    """`set -u` turns an unset variable into a dead script, and `bash -n` cannot see it.

    Run 49008665268 died on `PAUSE_BETWEEN: unbound variable` at line 98 of ci/walks.sh with three
    jobs already booted and the app installed. A variable a script reads must be assigned in the
    same file, or carry its own default (`${X:-}`), or be a shell builtin.
    """
    import re as _re
    assigned = set(ASSIGN.findall(text))
    for decl in DECL.findall(text):
        assigned |= set(decl.split())
    # loop and read targets are assigned by the construct, not by an `=`
    assigned |= set(_re.findall(r"\bfor\s+([A-Za-z_][A-Za-z0-9_]*)\s+in\b", text))
    assigned |= set(_re.findall(r"\bread\s+(?:-\w+\s+)*([A-Za-z_][A-Za-z0-9_]*)", text))
    # variables the runner itself exports
    KNOWN_CI = ("RUNNER_", "GITHUB_", "ANDROID_", "JAVA_HOME", "GRADLE_USER_HOME")
    guarded = set(GUARDED.findall(text))
    out = []
    for i, line in enumerate(text.splitlines(), 1):
        code = line.split("#", 1)[0]
        for name in USE.findall(code):
            if name in assigned or name in guarded or name in KNOWN:
                continue
            if any(name.startswith(p) for p in KNOWN_CI):
                continue
            # a positional or a special like $1, $?, $@ is not a name and never matched above
            out.append("%s:%d reads $%s with no value assigned in this file and no default"
                       % (f, i, name))
    return out


for f in sorted(glob.glob("ci/*.sh")):
    r = subprocess.run(["bash", "-n", f], capture_output=True, text=True)
    if r.returncode != 0:
        problems.append("%s: %s" % (f, r.stderr.strip().splitlines()[0] if r.stderr else ""))
    problems.extend(unset_vars(f, open(f, encoding="utf-8").read()))

if checked[0] == 0:
    problems.append("no run: block was read at all, so nothing was checked")

if problems:
    print("check-workflows: %d problem(s)" % len(problems))
    for p in problems:
        print("  " + p)
    sys.exit(1)

print("check-workflows: clean (%d workflows, %d shell files, %d run blocks parsed)" % (
    len(WORKFLOWS), len(glob.glob("ci/*.sh")), checked[0]))
