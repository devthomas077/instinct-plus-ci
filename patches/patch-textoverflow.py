import pathlib, sys

# The app is the only thing that knows whether a label fitted. The audit's dumps carry the full text
# either way - a clipped tile and a fitted one look identical in the tree, because the node holds the
# string and its width says nothing about whether the string was drawn whole. Run #164's composer
# sheet shows "التقاط ص..." while the dump says "التقاط صورة", and the audit's attempt to infer it from
# 590 dumps by width-per-character produced fourteen candidates and not the one real case.
#
# So this asks the app instead. Text takes onTextLayout, and TextLayoutResult.hasVisualOverflow is
# true exactly when the text did not fit. One line per clipped label, behind BuildConfig.DEBUG so it
# is stripped from release, and it changes nothing on screen: the app reporting a fact only it knows.

root = pathlib.Path(sys.argv[1])
f = root / "app/src/main/java/me/rerere/rikkahub/ui/components/ai/FilesPicker.kt"
if not f.exists():
    print("patch-textoverflow: %s is not in this tree, nothing to do" % f.relative_to(root))
    sys.exit(0)

src = f.read_text(encoding="utf-8")
if "TextOverflowProbe" in src:
    print("patch-textoverflow: already applied, skipping")
    sys.exit(0)

old_tile = '''            Text(
                text = stringResource(action.label),
                // 四个并排时较长的译文放不下，自动缩小字号
                autoSize = TextAutoSize.StepBased(minFontSize = 11.sp, maxFontSize = 14.sp),
                maxLines = 1,
                softWrap = false,
                overflow = TextOverflow.Ellipsis,
            )'''
new_tile = '''            // The label is read once so the layout callback can say which one was clipped. Asking for
            // the string twice would compile, but the probe would then be describing a different read.
            val labelText = stringResource(action.label)
            Text(
                text = labelText,
                // 四个并排时较长的译文放不下，自动缩小字号
                autoSize = TextAutoSize.StepBased(minFontSize = 11.sp, maxFontSize = 14.sp),
                maxLines = 1,
                softWrap = false,
                overflow = TextOverflow.Ellipsis,
                // TextOverflowProbe: the one fact the accessibility tree cannot carry. A clipped label
                // and a fitted one are the same node with the same text; only the layout knows.
                onTextLayout = { result ->
                    // isLoggable, not BuildConfig: the audit turns it on with one setprop before the
                    // run, and a release build never sets that property. It also keeps this patch
                    // from depending on buildConfig being enabled in this module.
                    if (result.hasVisualOverflow && Log.isLoggable("TextOverflow", Log.DEBUG)) {
                        Log.i(
                            "TextOverflow",
                            "TextOverflow: \\"$labelText\\" clipped in AttachmentTile " +
                                "(drawn=${result.size.width}px, " +
                                "room=${result.layoutInput.constraints.maxWidth}px)"
                        )
                    }
                },
            )'''
if old_tile not in src:
    print("patch-textoverflow: the AttachmentTile Text is not the shape this patch expects")
    sys.exit(1)
src = src.replace(old_tile, new_tile, 1)

# The three imports the probe needs, added only if they are missing, so a tree that already has them
# is not given a duplicate.
def need(imp):
    global src
    if ("import " + imp) in src:
        return
    anchor = "import androidx.compose.runtime.Composable\n"
    if anchor not in src:
        raise SystemExit("patch-textoverflow: no Composable import to anchor the new imports on")
    src = src.replace(anchor, "import " + imp + "\n" + anchor, 1)

need("android.util.Log")

f.write_text(src, encoding="utf-8")
print("patch-textoverflow: AttachmentTile now reports a clipped label when log.tag.TextOverflow is DEBUG")
