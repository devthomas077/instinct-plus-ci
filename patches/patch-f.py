import pathlib
import sys

# The settings entry in the drawer draws an icon with no description and its label as text.
# When the drawer renders compact, the label is not drawn and the entry has no name at all:
# it reads as nothing, next to a row that does read as settings. Give the icon the same name
# the label carries, so the entry is named whether or not the label is drawn.

root = pathlib.Path(sys.argv[1])
f = root / "app/src/main/java/me/rerere/rikkahub/ui/pages/chat/ChatDrawer.kt"
if not f.exists():
    raise SystemExit("patch-f: ChatDrawer.kt is not there: " + str(f))
s = f.read_text(encoding="utf-8")

old = "Icon(HugeIcons.Settings03, null)"
new = "Icon(HugeIcons.Settings03, stringResource(R.string.settings))"
n = s.count(old)
if n != 1:
    raise SystemExit("patch-f: the settings icon is not a single anchor: found " + str(n))
s = s.replace(old, new)
f.write_text(s, encoding="utf-8")
print("patch-f: the settings icon now carries its name")

# The two entries must not read the same. The main settings row and the assistant settings row
# are different screens; their names come from different resources and both must resolve.
res = root / "app/src/main/res/values/strings.xml"
txt = res.read_text(encoding="utf-8")
for key in ["settings", "setting_page_title", "assistant_page_title"]:
    hit = ('name="%s"' % key) in txt
    print("patch-f: strings.xml has %s: %s" % (key, hit))
