import pathlib
import sys

# Two kinds of change, both in the app's own source, both applied to the vendored tree at build
# time. Nothing here touches a screen's layout: only names, and promo content that belongs to
# the upstream project rather than to this app.

root = pathlib.Path(sys.argv[1])
J = root / "app/src/main/java/me/rerere/rikkahub"

def edit(path, pairs, label, optional=False):
    """optional=True: if the Chinese text is already gone, someone else translated it and there
    is nothing to do. Only a count above one is an error then."""
    f = pathlib.Path(path)
    if not f.exists():
        raise SystemExit("patch-f: missing file for %s: %s" % (label, f))
    s = f.read_text(encoding="utf-8")
    for old, new in pairs:
        n = s.count(old)
        if n == 0 and optional:
            print("patch-f: %s: already English in %s, skipping" % (label, f.name))
            continue
        if n != 1:
            raise SystemExit("patch-f: %s is not a single anchor in %s: found %d" % (label, f.name, n))
        s = s.replace(old, new)
        print("patch-f: %s -> %s" % (label, f.name))
    f.write_text(s, encoding="utf-8")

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
     "the statistics row speaks English", optional=True)

edit(J / "ui/pages/chat/ChatPage.kt",
     [('toaster.show("请先选择模型", type = ToastType.Error)',
       'toaster.show("Select a model first", type = ToastType.Error)')],
     "the no-model toast speaks English", optional=True)

edit(J / "ui/pages/setting/SettingProviderPage.kt",
     [('contentDescription = "已添加"', 'contentDescription = "Added"')],
     "the added tick speaks English", optional=True)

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
     "the advertised chat groups are gone", optional=True)

edit(J / "ui/pages/setting/SettingProviderPage.kt",
     [('''                    if (provider.name == "AiHubMix") {
                        Tag(type = TagType.INFO) {
                            Text("10% 优惠")
                        }
                    }''',
       '''                    // The upstream project puts a "10% off" tag on one provider here. That is an
                    // advert for a third party, not a fact about this app, so it is not drawn.''')],
     "the discount tag is gone", optional=True)

# 3b. A banner drawn over every screen while the build is debuggable. It is the first thing a
#     person sees at the top of the app, and it is in Chinese.
edit(J / "RouteActivity.kt",
     [('text = "[开发模式]"', 'text = "[Dev mode]"')],
     "the dev banner speaks English")

# 3c. Firebase. This build carries no google-services.json, so FirebaseApp may never exist. The
#     upstream app hands out analytics and crashlytics as Koin singletons and injects analytics
#     into ChatVM as a required parameter, so a missing FirebaseApp makes Koin fail to build
#     ChatVM and the app dies on its first screen. Measured: FATAL EXCEPTION / InstanceCreation
#     Exception: Could not create instance for '[Factory: ChatVM]'. Analytics is optional here.
def edit1(rel, old, new, expect=1):
    f = J / rel
    t = f.read_text(encoding="utf-8")
    n = t.count(old)
    if n != expect:
        raise SystemExit("patch-f: %s: expected %d of the firebase pattern, found %d" % (rel, expect, n))
    f.write_text(t.replace(old, new), encoding="utf-8")
    print("patch-f: firebase -> %s" % rel)

app_module = (J / "di/AppModule.kt").read_text(encoding="utf-8")
if "no FirebaseApp: analytics is off" in app_module:
    # patch-firebase already made this exact set of edits earlier in the same build. Running
    # them again would add a duplicate import and then fail on a pattern it had rewritten.
    print("patch-f: firebase is already guarded earlier in this build, skipping the seven edits")
else:
    edit1("di/AppModule.kt",
          "import com.google.firebase.Firebase\n",
          "import com.google.firebase.Firebase\nimport com.google.firebase.FirebaseApp\n")
    edit1("di/AppModule.kt",
          "    single {\n        Firebase.analytics\n    }\n",
          "    single {\n"
          "        check(FirebaseApp.getApps(get()).isNotEmpty()) { \"no FirebaseApp: analytics is off\" }\n"
          "        Firebase.analytics\n    }\n")
    edit1("di/AppModule.kt",
          "    single {\n        Firebase.crashlytics\n    }\n",
          "    single {\n"
          "        check(FirebaseApp.getApps(get()).isNotEmpty()) { \"no FirebaseApp: crashlytics is off\" }\n"
          "        Firebase.crashlytics\n    }\n")
    edit1("di/ViewModelModule.kt",
          "            analytics = get(),\n",
          "            analytics = runCatching {\n"
          "                get<com.google.firebase.analytics.FirebaseAnalytics>()\n"
          "            }.getOrNull(),\n")
    edit1("ui/pages/chat/ChatVM.kt",
          "    private val analytics: FirebaseAnalytics,\n",
          "    private val analytics: FirebaseAnalytics?,\n")
    edit1("ui/pages/chat/ChatVM.kt", "analytics.logEvent(", "analytics?.logEvent(", expect=5)
    edit1("RikkaHubApp.kt",
          "        super.onCreate()\n",
          "        super.onCreate()\n"
          "        try {\n"
          "            if (com.google.firebase.FirebaseApp.getApps(this).isEmpty()) {\n"
          "                com.google.firebase.FirebaseApp.initializeApp(this)\n"
          "            }\n"
          "        } catch (t: Throwable) {\n"
          "            android.util.Log.w(\"RikkaHubApp\", \"FirebaseApp not initialized: \" + t.message)\n"
          "        }\n")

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
