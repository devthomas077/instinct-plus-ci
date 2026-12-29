import pathlib, sys

# The composer sheet's camera tile drew "التقاط صورة" and clipped it to "التقاط ص..." in a 320dp sheet
# with four tiles. The app reported it itself: run #167 printed
#   textoverflow[after-composer-menu]: clipped=1 names="التقاط صورة" clipped in AttachmentTile| probe=DEBUG
#
# The label becomes "كاميرا" / "Camera". Not "صورة": that is already the gallery tile's label
# (R.string.photo), and two tiles reading the same word are indistinguishable to a reader and to the
# audit, which reads labels out of the tree. "كاميرا" also describes the act, where "صورة" describes
# the result - one opens the camera, the other picks something already taken.

root = pathlib.Path(sys.argv[1])
files = {
    "app/src/main/res/values-ar/strings.xml": ("التقاط صورة", "كاميرا"),
    "app/src/main/res/values/strings.xml": ("Take Picture", "Camera"),
}
changed = 0
for rel, (old, new) in files.items():
    p = root / rel
    if not p.exists():
        print("patch-camera-label: %s is not in this tree, nothing to do" % rel)
        sys.exit(0)
    s = p.read_text(encoding="utf-8")
    needle = '<string name="take_picture">%s</string>' % old
    if needle not in s:
        if '<string name="take_picture">%s</string>' % new in s:
            print("patch-camera-label: %s already says %s" % (rel, new))
            continue
        print("patch-camera-label: %s does not carry the expected take_picture line" % rel)
        sys.exit(1)
    s = s.replace(needle, '<string name="take_picture">%s</string>' % new, 1)
    p.write_text(s, encoding="utf-8")
    changed += 1
print("patch-camera-label: take_picture is now the camera's own word in %d file(s)" % changed)
