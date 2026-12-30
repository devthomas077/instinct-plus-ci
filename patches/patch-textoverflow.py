import pathlib, re, sys

# The app is the only thing that knows whether a label fitted. The audit's dumps carry the full text
# either way - a clipped tile and a fitted one look identical in the tree, because the node holds the
# string and its width says nothing about whether the string was drawn whole. Run #164's composer
# sheet shows "التقاط ص..." while the dump says "التقاط صورة", and the audit's attempt to infer it from
# 590 dumps by width-per-character produced fourteen candidates and not the one real case.
#
# So this asks the app instead. Text takes onTextLayout, and TextLayoutResult.hasVisualOverflow is
# true exactly when the text did not fit - width OR height, which is why the sites below are not
# filtered by maxLines: a Text inside a fixed-height row clips vertically with no maxLines at all, and
# grep cannot see the parent that constrains it. Sixteen sites, named one by one, and the run reports
# how many it covered. One line per clipped label, behind Log.isLoggable so a release build never
# prints it, and nothing changes on screen: the app reporting a fact only it knows.

root = pathlib.Path(sys.argv[1])

# Every site that draws a label the audit asserts, plus the composer sheet's tiles. The audit's own
# word list is the scope: 30 states have an expected word, 17 of those words are string resources, and
# they are drawn by the 15 Text blocks below (two of them share a file and a screen). AttachmentTile
# draws the tiles' labels from a resource chosen at runtime, so it is patched by its own shape.
SITES = [
    ("app/src/main/java/me/rerere/rikkahub/ui/components/ai/ModelList.kt",
     "model_list_search_placeholder", "ModelListSearch"),
    ("app/src/main/java/me/rerere/rikkahub/ui/pages/assistant/AssistantPage.kt",
     "assistant_page_search_placeholder", "AssistantSearch"),
    ("app/src/main/java/me/rerere/rikkahub/ui/pages/assistant/detail/AssistantExtensionsPage.kt",
     "assistant_extensions_page_title", "ExtensionsTitle"),
    ("app/src/main/java/me/rerere/rikkahub/ui/pages/chat/ChatDrawer.kt",
     "chat_page_sort_by_update_time", "DrawerSort"),
    ("app/src/main/java/me/rerere/rikkahub/ui/floating/ChatFloatingContent.kt",
     "chat_page_new_chat", "NewChatFab"),
    ("app/src/main/java/me/rerere/rikkahub/ui/pages/chat/ChatPage.kt",
     "chat_page_new_chat", "NewChatTop"),
    ("app/src/main/java/me/rerere/rikkahub/ui/pages/favorite/FavoritePage.kt",
     "favorite_page_no_favorites", "FavoriteEmpty"),
    ("app/src/main/java/me/rerere/rikkahub/ui/pages/stats/StatsPage.kt",
     "stats_page_heatmap_title", "StatsHeatmap"),
    ("app/src/main/java/me/rerere/rikkahub/ui/pages/setting/SettingPage.kt",
     "setting_page_color_mode", "ColorMode"),
    ("app/src/main/java/me/rerere/rikkahub/ui/pages/setting/SettingPreferencesPage.kt",
     "setting_page_preferences_theme", "PrefsTheme"),
    ("app/src/main/java/me/rerere/rikkahub/ui/pages/setting/SettingPreferencesThemePage.kt",
     "setting_page_preferences_theme", "ThemePrefsTheme"),
    ("app/src/main/java/me/rerere/rikkahub/ui/pages/setting/SettingPreferencesThemePage.kt",
     "setting_page_dynamic_color", "ThemeDynamicColor"),
    ("app/src/main/java/me/rerere/rikkahub/ui/pages/setting/SettingProviderPage.kt",
     "setting_provider_page_search_providers", "ProviderSearch"),
    ("app/src/main/java/me/rerere/rikkahub/ui/pages/setting/SettingProviderDetailPage.kt",
     "setting_provider_page_add_model", "ProviderAddModel"),
    ("app/src/main/java/me/rerere/rikkahub/ui/components/ui/permission/PermissionTypes.kt",
     "permission_notification", "PermissionNotification"),
]

TILE = "app/src/main/java/me/rerere/rikkahub/ui/components/ai/FilesPicker.kt"
EXPECTED = len(SITES) + 1   # the fifteen above and AttachmentTile


def probe(site, indent):
    """The Kotlin argument this patch adds. The audit reads this exact shape: it greps
    'TextOverflow: "<label>" clipped in <Site>' and the site is [A-Za-z]* only, so a site name with a
    digit or a space in it would be dropped from the report without saying so.

    Inserted after the last argument and before the whitespace that precedes the closing paren, so the
    original closing indent still lands where it was."""
    pad = " " * indent
    return (
        "onTextLayout = {{ result ->\n"
        "{pad}    if (Log.isLoggable(\"TextOverflow\", Log.DEBUG)) {{\n"
        # Armed: said on every layout, with no condition on the result. The line that reports a clipped
        # label only exists when something clipped, so a site that fitted and a site that never drew
        # left the same trace - nothing. Silence was being read as "fine" when it also meant "absent".
        # This line makes absence mean absent: the audit counts the sites that armed and names the ones
        # that did not, so "clipped=0" can no longer stand in for "the sixteen sites held".
        "{pad}        Log.i(\"TextOverflow\", \"TextOverflowArmed: {site}\")\n"
        "{pad}        if (result.hasVisualOverflow) {{\n"
        "{pad}            Log.i(\"TextOverflow\", \"TextOverflow: \\\"${{result.layoutInput.text.text}}\\\" clipped in {site}\")\n"
        "{pad}        }}\n"
        "{pad}    }}\n"
        "{pad}}}"
    ).format(pad=pad, site=site)


def arg_indent(body):
    """The indent of the last argument line: the block's own args are indented deeper than Text(, and
    a new argument lined up with the others is what a reader expects to see."""
    lines = [l for l in body.splitlines() if l.strip()]
    if len(lines) <= 1:
        return None
    last = lines[-1] if not lines[-1].strip().startswith(")") else (lines[-2] if len(lines) > 1 else lines[0])
    return len(last) - len(last.lstrip())


def text_block(src, resource):
    """The (start, end, indent) of the Text(...) block that draws this resource, or None.

    Balanced from the opening paren, so a nested call inside the block cannot end it early - the
    alternative, cutting at the first ')', silently produced a half block in an earlier patch."""
    pat = re.compile(r"R\.string\.%s\b" % re.escape(resource))
    for m in re.finditer(r"\bText\(", src):
        i = m.end() - 1
        depth = 0
        for j in range(i, min(len(src), i + 4000)):
            if src[j] == "(":
                depth += 1
            elif src[j] == ")":
                depth -= 1
                if depth == 0:
                    body = src[i:j + 1]
                    if pat.search(body):
                        line_start = src.rfind("\n", 0, m.start()) + 1
                        indent = len(src[line_start:m.start()]) - len(src[line_start:m.start()].lstrip())
                        return (m.start(), j, indent, body)
                    break
    return None


def add_import(src):
    if "import android.util.Log" in src:
        return src
    anchor = "import androidx.compose.runtime.Composable\n"
    if anchor not in src:
        raise SystemExit("patch-textoverflow: no Composable import to anchor the new import on")
    return src.replace(anchor, "import android.util.Log\n" + anchor, 1)


patched = 0
missing = []

# ── AttachmentTile: the composer sheet's tiles, patched by its own shape ─────────────────────────
f = root / TILE
if f.exists():
    src = f.read_text(encoding="utf-8")
    if "TextOverflowProbe" in src:
        print("patch-textoverflow: AttachmentTile already carries the probe")
        patched += 1
    else:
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
                    if (Log.isLoggable("TextOverflow", Log.DEBUG)) {
                        // Armed first and with no condition: see the note in probe(). A tile that fitted
                        // and a tile that was never drawn both used to leave no line at all.
                        Log.i("TextOverflow", "TextOverflowArmed: AttachmentTile")
                        if (result.hasVisualOverflow) {
                            Log.i(
                                "TextOverflow",
                                "TextOverflow: \\"$labelText\\" clipped in AttachmentTile " +
                                    "(drawn=${result.size.width}px, " +
                                    "room=${result.layoutInput.constraints.maxWidth}px)"
                            )
                        }
                    }
                },
            )'''
        if old_tile not in src:
            print("patch-textoverflow: the AttachmentTile Text is not the shape this patch expects")
            missing.append("AttachmentTile")
        else:
            src = add_import(src.replace(old_tile, new_tile, 1))
            f.write_text(src, encoding="utf-8")
            print("patch-textoverflow: AttachmentTile carries the probe")
            patched += 1
else:
    print("patch-textoverflow: %s is not in this tree" % TILE)
    missing.append("AttachmentTile")

# ── the fifteen label sites ─────────────────────────────────────────────────────────────────────
for rel, resource, site in SITES:
    f = root / rel
    if not f.exists():
        print("patch-textoverflow: %s is not in this tree" % rel)
        missing.append(site)
        continue
    src = f.read_text(encoding="utf-8")
    if "clipped in %s" % site in src:
        print("patch-textoverflow: %s already carries the probe" % site)
        patched += 1
        continue
    got = text_block(src, resource)
    if got is None:
        print("patch-textoverflow: %s: no Text block draws R.string.%s, so this site is NOT covered" % (rel, resource))
        missing.append(site)
        continue
    start, end, indent, body = got
    if "onTextLayout" in body:
        print("patch-textoverflow: %s: the block already sets onTextLayout, left alone" % site)
        missing.append(site)
        continue
    # A trailing comma before the closing paren is what decides whether this is one more argument or
    # the first one after a comma: both are legal Kotlin, and getting it wrong does not compile.
    cut = end
    while cut > start and src[cut - 1] in " \t\r\n":
        cut -= 1
    before = src[:cut]
    sep = "" if before.endswith("(") or before.endswith(",") else ","
    pad = arg_indent(body) or (indent + 4)
    src = src[:cut] + sep + "\n" + " " * pad + probe(site, pad) + src[cut:]
    src = add_import(src)
    f.write_text(src, encoding="utf-8")
    line = src[:start].count("\n") + 1
    print("patch-textoverflow: %s patched at %s:%d" % (site, rel.split("/")[-1], line))
    patched += 1

print("patch-textoverflow: %d of %d sites carry the probe" % (patched, EXPECTED))
if missing:
    # Loud, and not a partial success: a patch that says sixteen and covered twelve is the number a
    # reader trusts and the coverage nobody has.
    print("patch-textoverflow: NOT covered: %s" % ", ".join(missing))
    sys.exit(1)
if patched != EXPECTED:
    print("patch-textoverflow: expected %d sites and patched %d" % (EXPECTED, patched))
    sys.exit(1)
