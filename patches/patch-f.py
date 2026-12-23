import pathlib
import sys

# Two kinds of change, both in the app's own source, both applied to the vendored tree at build
# time. Nothing here touches a screen's layout: only names, and promo content that belongs to
# the upstream project rather than to this app.

root = pathlib.Path(sys.argv[1])
J = root / "app/src/main/java/me/rerere/rikkahub"

def edit(path, pairs, label):
    f = pathlib.Path(path)
    if not f.exists():
        raise SystemExit("patch-f: missing file for %s: %s" % (label, f))
    s = f.read_text(encoding="utf-8")
    for old, new in pairs:
        n = s.count(old)
        if n != 1:
            raise SystemExit("patch-f: %s is not a single anchor in %s: found %d" % (label, f.name, n))
        s = s.replace(old, new)
    f.write_text(s, encoding="utf-8")
    print("patch-f: %s -> %s" % (label, f.name))

# 1. The settings entry in the drawer draws an icon with no description. When the drawer renders
#    compact the label is not drawn and the entry has no name at all, next to a row that does
#    read as settings. Give the icon the same name the label carries.
edit(J / "ui/pages/chat/ChatDrawer.kt",
     [("Icon(HugeIcons.Settings03, null)",
       "Icon(HugeIcons.Settings03, stringResource(R.string.settings))")],
     "the settings icon carries its name")

# 2. Functional text still in Chinese, on screens he will actually open.
edit(J / "ui/pages/chat/ChatDrawer.kt",
     [('Icon(HugeIcons.ChartColumn, "统计数据")', 'Icon(HugeIcons.ChartColumn, "Statistics")'),
      ('Text("统计数据")', 'Text("Statistics")')],
     "the statistics row speaks English")

edit(J / "ui/pages/chat/ChatPage.kt",
     [('toaster.show("请先选择模型", type = ToastType.Error)',
       'toaster.show("Select a model first", type = ToastType.Error)')],
     "the no-model toast speaks English")

edit(J / "ui/pages/setting/SettingProviderPage.kt",
     [('contentDescription = "已添加"', 'contentDescription = "Added"')],
     "the added tick speaks English")

# 3. Promo content from the upstream project: not his, not this app's, and it should not be
#    translated into another language as if it were part of the product.
edit(J / "ui/pages/setting/SettingPage.kt",
     [('''private val QQ_GROUPS = listOf(
    QQGroup("RikkaHub 一群", "4POE46u9e_zoy1TkNfWdCvueR9CKFJdk"),
    QQGroup("RikkaHub 二群", "Qsm0whzbPsm1UyNpR683ulLyMZ2Pqrw0"),
    QQGroup("RikkaHub 三群", "Qc9oP-9tXioZeQEvEvI2_owWtBAIx3lS"),
    QQGroup("抖音一群", number = "569655479852", icon = HugeIcons.Tiktok),
)''',
       '''// The upstream project advertises its own chat groups here. This app is not that project
// and carries none of them, so the list is empty and the sheet it feeds shows nothing.
private val QQ_GROUPS = emptyList<QQGroup>()'''),
      ('Toast.makeText(context, "群号已复制", Toast.LENGTH_SHORT).show()',
       'Toast.makeText(context, "Group number copied", Toast.LENGTH_SHORT).show()')],
     "the advertised chat groups are gone")

edit(J / "ui/pages/setting/SettingProviderPage.kt",
     [('''                    if (provider.name == "AiHubMix") {
                        Tag(type = TagType.INFO) {
                            Text("10% 优惠")
                        }
                    }''',
       '''                    // The upstream project puts a "10% off" tag on one provider here. That is an
                    // advert for a third party, not a fact about this app, so it is not drawn.''')],
     "the discount tag is gone")

# 3b. A banner drawn over every screen while the build is debuggable. It is the first thing a
#     person sees at the top of the app, and it is in Chinese.
edit(J / "RouteActivity.kt",
     [('text = "[开发模式]"', 'text = "[Dev mode]"')],
     "the dev banner speaks English")

# 4. The check that matters: none of the strings above may still be in the tree, and the icon
#    may not still be nameless. A patch that silently missed is worse than one that fails.
bad = []
targets = {
    J / "ui/pages/chat/ChatDrawer.kt": ['"统计数据"', "HugeIcons.Settings03, null"],
    J / "ui/pages/chat/ChatPage.kt": ['"请先选择模型"'],
    J / "ui/pages/setting/SettingProviderPage.kt": ['"已添加"', '"10% 优惠"', "AiHubMix"],
    J / "ui/pages/setting/SettingPage.kt": ['"群号已复制"', "RikkaHub 一群", "抖音一群"],
    J / "RouteActivity.kt": ['"[开发模式]"'],
}
for f, needles in targets.items():
    t = f.read_text(encoding="utf-8")
    for needle in needles:
        if needle in t:
            bad.append("%s still has %s" % (f.name, needle))
print("patch-f: checked %d files for %d strings" % (len(targets), sum(len(v) for v in targets.values())))
if bad:
    for b in bad:
        print("::error::" + b)
    raise SystemExit("patch-f: the patch did not land")
print("patch-f: none of them are left")
