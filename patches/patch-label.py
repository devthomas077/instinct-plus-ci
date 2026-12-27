import pathlib, sys

# The drawer entry said "البحث في الدردشات" and the screen it opens says "البحث في الرسائل".
# The screen is right: it searches the messages, not the conversations. So the label is what changes -
# not the screen, and not the audit's pattern (which follows the label).
#
# Written as a rewrite of the literal in every strings.xml rather than by key, because the key is the
# upstream app's and renaming it here would be a second change with its own failure mode. A value is
# what a reader sees; the key is what the code uses, and only the value is wrong.
OLD = "البحث في الدردشات"
NEW = "البحث في الرسائل"

root = pathlib.Path(sys.argv[1])
files = sorted(root.glob("app/src/main/res/values*/strings.xml"))
changed = []
seen = []
for f in files:
    try:
        text = f.read_text(encoding="utf-8")
    except Exception:
        continue
    if OLD not in text:
        continue
    seen.append(f.relative_to(root).as_posix())
    f.write_text(text.replace(OLD, NEW), encoding="utf-8")
    changed.append(f.relative_to(root).as_posix())

for rel in changed:
    print("patch-label: %s now says %s" % (rel, NEW))
# A literal that is not in the resources is a fact worth printing: it means the label comes from
# somewhere else (Kotlin, or a translation this build does not carry), and the next person should not
# have to guess whether the patch ran.
if not changed:
    already = [f.relative_to(root).as_posix() for f in files
               if NEW in f.read_text(encoding="utf-8", errors="ignore")]
    if already:
        print("patch-label: already says %s in %s - nothing to change" % (NEW, ", ".join(already)))
    else:
        print("patch-label: the literal %r is in none of the %d strings.xml files - the label comes "
              "from somewhere else, and the audit's drawer-dump has= line will say which word is there"
              % (OLD, len(files)))
else:
    print("patch-label: %d file(s) changed, %d resource file(s) read" % (len(changed), len(files)))
