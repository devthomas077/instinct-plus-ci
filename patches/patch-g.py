import pathlib
import re
import sys

# Six strings for the room-link fixes: the new settings row, the "change link" action, the
# expired-link message, the unreachable banner, and the line on the gate that says where a link
# comes from. The two sentences that used to point at "whoever runs the server" now name Instinct:
# the app is personal and has one user, so that person is the user himself and he cannot ask himself. They are added as resources, not written into the code, in both languages.

root = pathlib.Path(sys.argv[1])
EN = ['  <string name="room_link_where">The link comes from Instinct. If you do not have one, ask for it in the chat and it will make one in a minute.</string>', '  <string name="room_link_expired">This link has expired or is not valid. Ask Instinct for a new one in the chat.</string>', '  <string name="room_link_change">Change link</string>', '  <string name="room_link_banner">Cannot reach the server</string>', '  <string name="setting_page_room_link">Room link</string>', '  <string name="setting_page_room_link_desc">Change the room link this app connects to</string>']
AR = ['  <string name="room_link_where">اللينك بيجي من إنستنكت. لو مش معاك، اطلبه منه في الشات وهيتعملك واحد في دقيقة.</string>', '  <string name="room_link_expired">اللينك انتهى أو مش صالح. اطلبه من إنستنكت في الشات وهيتعملك واحد جديد.</string>', '  <string name="room_link_change">غيّر اللينك</string>', '  <string name="room_link_banner">مش قادر أوصل للسيرفر</string>', '  <string name="setting_page_room_link">لينك الغرفة</string>', '  <string name="setting_page_room_link_desc">غيّر لينك الغرفة اللي التطبيق بيتصل بيه</string>']

def add(rel, lines):
    f = root / rel
    t = f.read_text(encoding="utf-8")
    if 'name="room_link_where"' in t:
        print("patch-g: %s already has the room-link strings, skipping" % rel)
        return
    if "</resources>" not in t:
        raise SystemExit("patch-g: no </resources> in " + rel)
    block = "\n".join(lines) + "\n"
    t = t.replace("</resources>", block + "</resources>", 1)
    f.write_text(t, encoding="utf-8")
    print("patch-g: %s: %d strings added" % (rel, len(lines)))

add("app/src/main/res/values/strings.xml", EN)
add("app/src/main/res/values-ar/strings.xml", AR)

# The check: the six names must exist exactly once in each file.
names = ["room_link_where", "room_link_expired", "room_link_change", "room_link_banner",
         "setting_page_room_link", "setting_page_room_link_desc"]
bad = []
for rel in ["app/src/main/res/values/strings.xml", "app/src/main/res/values-ar/strings.xml"]:
    t = (root / rel).read_text(encoding="utf-8")
    for n in names:
        c = t.count('name="%s"' % n)
        if c != 1:
            bad.append("%s: %s appears %d times" % (rel, n, c))
print("patch-g: checked %d names in 2 files" % len(names))
if bad:
    for b in bad:
        print("::error::" + b)
    raise SystemExit("patch-g: the strings did not land")
print("patch-g: all six are there, once each")

# Two of the six sentences must name a party the user can actually reach, in both languages.
reach = {"room_link_where": ("إنستنكت", "Instinct"), "room_link_expired": ("إنستنكت", "Instinct")}
reach_bad = []
for rel, idx in [("app/src/main/res/values-ar/strings.xml", 0), ("app/src/main/res/values/strings.xml", 1)]:
    t = (root / rel).read_text(encoding="utf-8")
    for name, words in reach.items():
        m = re.search(r'<string name="%s">([^<]*)</string>' % name, t)
        if not m:
            reach_bad.append("%s: %s is missing" % (rel, name))
        elif words[idx] not in m.group(1):
            reach_bad.append("%s: %s does not name %s" % (rel, name, words[idx]))
print("patch-g: %d occurrences of a reachable party, across both files" % (len(reach) * 2))
if reach_bad:
    for b in reach_bad:
        print("::error::" + b)
    raise SystemExit("patch-g: a sentence still points at someone the user cannot ask")
print("patch-g: %d checks passed: %d names once each in both files, %d sentences naming Instinct" % (len(names) + len(reach), len(names), len(reach)))
