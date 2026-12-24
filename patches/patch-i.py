import pathlib, re, sys

# The router our app talks to answers words; it does not run tools. Sending it a tool made the
# model apologise for a tool it could not use before it said anything else. So a provider can say
# it does not support tools: the app then sends none, and the time the tool used to answer with is
# written into the system prompt as words instead.

root = pathlib.Path(sys.argv[1])
J = root / "app/src/main/java/me/rerere/rikkahub"
A = root / "ai/src/main/java/me/rerere/ai"

def edit(path, old, new, label):
    p = pathlib.Path(path)
    t = p.read_text(encoding="utf-8")
    n = t.count(old)
    if n != 1:
        raise SystemExit("patch-i: %s: expected 1 of the anchor, found %d" % (label, n))
    p.write_text(t.replace(old, new), encoding="utf-8")
    print("patch-i: %s" % label)

def ensure_import(path, line, label):
    p = pathlib.Path(path)
    t = p.read_text(encoding="utf-8")
    if line + "\n" in t:
        print("patch-i: %s: import already there" % label)
        return
    anchor = "import me.rerere.ai.provider.Model\n"
    if anchor not in t:
        raise SystemExit("patch-i: %s: no import anchor" % label)
    p.write_text(t.replace(anchor, anchor + line + "\n", 1), encoding="utf-8")
    print("patch-i: %s: import added" % label)

# 1. The provider setting learns whether it can run tools. Default true: every other provider.
edit(A / "provider/ProviderSetting.kt",
     '        override var baseUrl: String = "https://api.openai.com/v1",\n',
     '        override var baseUrl: String = "https://api.openai.com/v1",\n'
     '        // False for a router that answers words and cannot run tools: the app then sends no\n'
     '        // tools at all, instead of sending one the far side will not run.\n'
     '        var supportsTools: Boolean = true,\n',
     "ProviderSetting.OpenAI.supportsTools")

# 2. The provider the room link creates is that kind of provider.
#    The anchor is matched by its WORDS, not by its indentation: this file gets redesigned, and a
#    design change must not break a patch that has nothing to do with the design. If the words move
#    or disappear the patch says so and stops, instead of failing with "found 0".
roomlink = J / "ui/pages/roomlink/RoomLinkPage.kt"
txt = roomlink.read_text(encoding="utf-8")
if "supportsTools = false" in txt:
    print("patch-i: RoomLinkPage already marks the relay provider")
else:
    m = re.search(r"^(\s*)builtIn = true,[ \t]*\r?\n(\s*)models = listOf\(model\),[ \t]*$",
                  txt, re.M)
    if not m:
        raise SystemExit("patch-i: RoomLinkPage: the provider block is not where it was "
                         "(builtIn = true, followed by models = listOf(model),). "
                         "The anchor changed, so this patch refuses to guess.")
    indent = m.group(1)
    line = m.group(0)
    roomlink.write_text(txt.replace(line, line + "\n" + indent + "supportsTools = false,", 1),
                        encoding="utf-8")
    print("patch-i: RoomLinkPage marks the relay provider")

# 3. No tools are built for it, whatever the assistant has switched on.
ensure_import(J / "data/ai/tools/ChatToolFactory.kt",
              "import me.rerere.ai.provider.ProviderSetting",
              "ChatToolFactory imports ProviderSetting")
ensure_import(J / "data/ai/tools/ChatToolFactory.kt",
              "import me.rerere.rikkahub.data.datastore.findProvider",
              "ChatToolFactory imports findProvider")
edit(J / "data/ai/tools/ChatToolFactory.kt",
     "    ): List<Tool> {\n        val workspaceTools =\n",
     "    ): List<Tool> {\n"
     "        // A provider that cannot run tools gets none. This is checked before anything is built,\n"
     "        // so a tool switched on later cannot reach a router that would only apologise for it.\n"
     "        val provider = model.findProvider(settings.providers)\n"
     "        if (provider is ProviderSetting.OpenAI && !provider.supportsTools) return emptyList()\n"
     "        val workspaceTools =\n",
     "ChatToolFactory returns no tools for such a provider")

# 4. The system prompt says the date and time in words, since no tool will. ChatRequestFactory
#    already imports ProviderSetting and findProvider, so only the body changes here.
edit(J / "data/ai/ChatRequestFactory.kt",
     "                // \u5de5\u5177prompt\n"
     "                turn.tools.forEach { tool ->\n"
     "                    appendLine()\n"
     "                    append(tool.systemPrompt(turn.model, messages))\n"
     "                }\n",
     "                // \u5de5\u5177prompt\n"
     "                turn.tools.forEach { tool ->\n"
     "                    appendLine()\n"
     "                    append(tool.systemPrompt(turn.model, messages))\n"
     "                }\n"
     "                // No tools on this provider: the time the time tool used to answer with is said\n"
     "                // here instead, as words. PlaceholderTransformer fills the three placeholders in.\n"
     "                val provider = turn.model.findProvider(turn.settings.providers)\n"
     "                if (provider is ProviderSetting.OpenAI && !provider.supportsTools) {\n"
     "                    appendLine()\n"
     "                    append(\"Current date and time: {{cur_date}} {{cur_time}} ({{timezone}}).\")\n"
     "                }\n",
     "ChatRequestFactory says the time in words")

# 5. A cur_time placeholder: the date one exists, the clock did not.
edit(J / "data/ai/transformers/PlaceholderTransformer.kt",
     "import java.time.LocalDate\n",
     "import java.time.LocalDate\nimport java.time.LocalTime\n",
     "PlaceholderTransformer imports LocalTime")
edit(J / "data/ai/transformers/PlaceholderTransformer.kt",
     '        placeholder("model_id", { Text(stringResource(R.string.placeholder_model_id)) }) {\n',
     '        placeholder("cur_time", { Text("cur_time") }) {\n'
     '            LocalTime.now().format(DateTimeFormatter.ofPattern("HH:mm"))\n'
     '        }\n\n'
     '        placeholder("model_id", { Text(stringResource(R.string.placeholder_model_id)) }) {\n',
     "cur_time placeholder")

print("patch-i: done")
