#!/usr/bin/env python3
"""Every release APK of one build must carry the same code.

A build produces one APK per ABI, the audit photographs one of them (x86_64, because the emulator is
x86_64), and the file that is delivered is another (arm64-v8a). The APKs cannot be compared as files:
`lib/` is per ABI, the signing block and the zip timestamps move on every build, and a byte comparison
says "different" whatever the code did. The code can be compared: `classes*.dex`, `resources.arsc` and
`AndroidManifest.xml` are the app. If those differ between the splits, the audit's screens are evidence
about a different app than the one that ships - so this fails loudly instead of being noticed by hand.

Usage: abi-identity.py <apk>...
Prints one `code-id:` line per apk per file, then the verdict. Exit 1 on any difference, on a file that
is missing from one apk but present in another, or on fewer than two apks (one apk cannot be compared
with anything, and a check that passes on nothing is not a check).
"""
import hashlib
import re
import sys
import zipfile

WANTED = re.compile(r'^(classes\d*\.dex|resources\.arsc|AndroidManifest\.xml)$')


def code_ids(path):
    ids = {}
    with zipfile.ZipFile(path) as z:
        for name in z.namelist():
            if WANTED.match(name):
                ids[name] = hashlib.sha256(z.read(name)).hexdigest()
    return ids


def main(argv):
    apks = argv[1:]
    if len(apks) < 2:
        print(f"::error::only {len(apks)} release apk(s) were given, so there is nothing to compare - "
              "this check cannot pass on one apk, and a comparison against nothing is not a pass")
        return 1

    per_apk = {}
    for path in apks:
        try:
            per_apk[path] = code_ids(path)
        except zipfile.BadZipFile:
            print(f"::error::{path} is not a readable zip, so its code cannot be compared")
            return 1

    for path, ids in per_apk.items():
        for name in sorted(ids):
            print(f"code-id: {path.rsplit('/', 1)[-1]} {name} sha256={ids[name]}")

    first = apks[0]
    base = per_apk[first]
    problems = []
    for path in apks[1:]:
        ids = per_apk[path]
        missing = sorted(set(base) - set(ids))
        extra = sorted(set(ids) - set(base))
        for name in missing:
            problems.append(f"{path.rsplit('/', 1)[-1]} is missing {name}, which {first.rsplit('/', 1)[-1]} carries")
        for name in extra:
            problems.append(f"{path.rsplit('/', 1)[-1]} carries {name}, which {first.rsplit('/', 1)[-1]} does not")
        for name in sorted(set(base) & set(ids)):
            if base[name] != ids[name]:
                problems.append(f"{name} differs: {first.rsplit('/', 1)[-1]}={base[name][:16]} "
                                f"{path.rsplit('/', 1)[-1]}={ids[name][:16]}")

    # The verdict line used to read `apks=6 code-ids=5`, and those two numbers count different things:
    # apks is how many files were compared, code-ids was len() of ONE apk's file map - five files, not
    # five identities. Six files yielding "five" reads like five distinct code sets, which is not what
    # was measured. The line now says what each number is: how many files, how many DISTINCT code sets
    # among them, and how many code files one apk carries.
    sets = {tuple(sorted(ids.items())) for ids in per_apk.values()}
    total = sum(len(v) for v in per_apk.values())
    if problems:
        for p in problems:
            print(f"::error::abi-identity: {p}")
        print(f"abi-identity: apks={len(apks)} distinct-code-sets={len(sets)} "
              f"code-files-per-apk={len(base)} code-ids={total} differing={len(problems)} - the release "
              "apks do not carry the same code, so a screen photographed from one of them says nothing "
              "about the app in another")
        return 1

    print(f"abi-identity: apks={len(apks)} distinct-code-sets={len(sets)} code-files-per-apk={len(base)} "
          f"code-ids={total} differing=0 - every release apk carries the same classes*.dex, resources.arsc "
          "and AndroidManifest.xml, so the audit's screens are evidence about the same code whatever ABI "
          "it installs. apks counts files compared (the gradle output and the renamed copy are both "
          "matched), distinct-code-sets counts how many different code sets those files hold (1 means "
          "all of them are the same build), code-ids counts code-id lines printed")
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
