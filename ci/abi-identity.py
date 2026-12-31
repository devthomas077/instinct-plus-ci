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

# The other half of "is this the same app": the native libraries. The code ids above are identical
# across the splits, so lib/ is what actually differs between the apk the audit installs (x86_64) and
# the one that ships (arm64-v8a). Google ships no Android emulator for linux-arm64 - a run asked for
# one and the runner answered "Failed to find package 'emulator'" - so the arm64 runtime cannot be
# photographed on CI at all. What can be checked, and is, is that every release apk carries the same
# set of libraries and that each one is ELF for its own ABI. That is proof at the artifact level and
# it says nothing about runtime; the runtime proof is the app opening on the phone.
ABI_MACHINE = {"arm64-v8a": 183, "x86_64": 62, "armeabi-v7a": 40, "x86": 3}
MACHINE_NAME = {183: "aarch64", 62: "x86-64", 40: "arm", 3: "i386"}


def native_libs(path):
    """{abi: {library name: (machine number, machine name or 'not ELF')}} for one apk."""
    out = {}
    with zipfile.ZipFile(path) as z:
        for name in z.namelist():
            if not (name.startswith("lib/") and name.endswith(".so")):
                continue
            parts = name.split("/")
            if len(parts) < 3:
                continue
            abi, lib = parts[1], parts[-1]
            head = z.read(name)[:20]
            if head[:4] != b"\x7fELF" or len(head) < 20:
                out.setdefault(abi, {})[lib] = (None, "not ELF")
                continue
            machine = int.from_bytes(head[18:20], "little")
            out.setdefault(abi, {})[lib] = (machine, MACHINE_NAME.get(machine, "machine %d" % machine))
    return out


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
    # ── the native libraries ────────────────────────────────────────────────────────────────────
    libs_per_apk = {}
    for path in apks:
        try:
            libs_per_apk[path] = native_libs(path)
        except zipfile.BadZipFile:
            libs_per_apk[path] = {}
    abis = sorted({abi for libs in libs_per_apk.values() for abi in libs})
    if abis:
        for abi in abis:
            counts = {p.rsplit('/', 1)[-1]: len(libs.get(abi, {})) for p, libs in libs_per_apk.items()}
            print("abi-libs: %s -> %s" % (abi, counts))
        # Each file is right for its own ABI, and a split that is meant to carry an ABI carries it.
        # A split apk holds one abi directory by construction - comparing a split's empty arm64
        # directory with a universal apk's full one says "different" about a difference that is the
        # point of splitting. So presence is asked per file, by the abi its own name declares.
        for path, libs in libs_per_apk.items():
            short = path.rsplit('/', 1)[-1]
            for abi in abis:
                for lib, (machine, mname) in sorted(libs.get(abi, {}).items()):
                    if machine is None:
                        problems.append(f"{short}: lib/{abi}/{lib} is {mname}, so it cannot run on {abi}")
                    elif ABI_MACHINE.get(abi) and machine != ABI_MACHINE[abi]:
                        problems.append(f"{short}: lib/{abi}/{lib} is {mname}, but a {abi} library must be "
                                        f"{MACHINE_NAME[ABI_MACHINE[abi]]}")
        declared = {p: [a for a in ABI_MACHINE if "-%s-" % a in p.rsplit('/', 1)[-1]] for p in apks}
        for path in apks:
            short = path.rsplit('/', 1)[-1]
            want = declared[path] if declared[path] else (abis if "-universal-" in short else [])
            for abi in want:
                if not libs_per_apk[path].get(abi):
                    problems.append(f"{short} is the {abi} file and carries no lib/{abi}/ libraries, "
                                    f"while other splits of this build carry {sorted({n for a in abis for n in libs_per_apk[apks[0]].get(a, {})})}")
        # and the same library names in every abi: a library built for one architecture and not the
        # other is the difference that matters, and comparing only apks that carry an abi cannot see it
        abi_names = {}
        for abi in abis:
            for libs in libs_per_apk.values():
                if libs.get(abi):
                    abi_names[abi] = frozenset(libs[abi])
                    break
        if len(set(abi_names.values())) > 1:
            ref_abi, ref_names = next(iter(abi_names.items()))
            for abi, names in abi_names.items():
                if names != ref_names:
                    problems.append(f"lib/{abi} carries {sorted(names)} and lib/{ref_abi} carries "
                                    f"{sorted(ref_names)}")
        # the same library names in an abi wherever that abi appears
        for abi in abis:
            have = {p.rsplit('/', 1)[-1]: frozenset(libs.get(abi, {})) for p, libs in libs_per_apk.items()
                    if libs.get(abi)}
            if len(set(have.values())) > 1:
                ref_short, ref = next(iter(have.items()))
                for short, names in have.items():
                    if names != ref:
                        problems.append(f"lib/{abi}: {short} carries {sorted(names)} and {ref_short} carries "
                                        f"{sorted(ref)}")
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

    if abis:
        counts = {}
        for abi in abis:
            for libs in libs_per_apk.values():
                if libs.get(abi):
                    counts[abi] = len(libs[abi])
                    break
            counts.setdefault(abi, 0)
        print("abi-libs: abis=%s %s - every native library is present in every split that declares the "
              "abi, and each is ELF for its own ABI; this is artifact-level proof, and the arm64 runtime "
              "is proven only by the app opening on the phone"
              % (",".join(abis), " ".join("%s=%d" % (abi, counts[abi]) for abi in abis)))
    else:
        print("abi-libs: 0 native libraries in every release apk - there is nothing ABI-specific beyond "
              "the code ids compared above, so the splits differ only in packaging")
    print(f"abi-identity: apks={len(apks)} distinct-code-sets={len(sets)} code-files-per-apk={len(base)} "
          f"code-ids={total} differing=0 - every release apk carries the same classes*.dex, resources.arsc "
          "and AndroidManifest.xml, so the audit's screens are evidence about the same code whatever ABI "
          "it installs. apks counts files compared (the gradle output and the renamed copy are both "
          "matched), distinct-code-sets counts how many different code sets those files hold (1 means "
          "all of them are the same build), code-ids counts code-id lines printed")
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
