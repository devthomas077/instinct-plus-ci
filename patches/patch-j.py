import pathlib, sys

# patch-i put a flag on the provider and made the tool factory read it. A flag is only worth what
# it survives on the way to that read: findProvider looks the provider up, and for a model that
# carries its own provider it returns a COPY of it. If that copy dropped the flag, the guard would
# quietly stop working and the router would get a tool again. This adds one JVM test that runs the
# app's own code - no emulator, no room link - and checks the flag where the factory reads it.

root = pathlib.Path(sys.argv[1])
test = root / "app/src/test/java/me/rerere/rikkahub/data/datastore/SupportsToolsTest.kt"
if test.exists():
    print("patch-j: %s already exists, skipping" % test.relative_to(root))
    sys.exit(0)

test.parent.mkdir(parents=True, exist_ok=True)
test.write_text('''package me.rerere.rikkahub.data.datastore

import me.rerere.ai.provider.Model
import me.rerere.ai.provider.ProviderSetting
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * ChatToolFactory sends no tool at all when the model's provider says it cannot run them. The
 * room-link provider is created with that flag false. These checks walk the flag from the
 * provider to the exact call the factory makes, so a copy that drops it fails here instead of on
 * the phone.
 */
class SupportsToolsTest {
    private fun relayModel() = Model(modelId = "qwen3-8b", displayName = "relay")

    @Test
    fun `a provider supports tools unless it says otherwise`() {
        assertTrue(ProviderSetting.OpenAI().supportsTools)
    }

    @Test
    fun `the relay provider still says no through findProvider`() {
        val model = relayModel()
        val relay = ProviderSetting.OpenAI(
            name = "Relay",
            models = listOf(model),
            supportsTools = false,
        )

        val resolved = model.findProvider(listOf(relay)) as ProviderSetting.OpenAI

        assertFalse(resolved.supportsTools)
    }

    @Test
    fun `a model with its own provider keeps the flag too`() {
        val own = ProviderSetting.OpenAI(name = "Relay", supportsTools = false)
        val model = relayModel().copy(providerOverwrite = own)
        val host = ProviderSetting.OpenAI(
            name = "Relay",
            models = listOf(model),
            supportsTools = false,
        )

        val resolved = model.findProvider(listOf(host)) as ProviderSetting.OpenAI

        assertFalse(resolved.supportsTools)
    }
}
''', encoding="utf-8")
print("patch-j: wrote %s (%d bytes)" % (test.relative_to(root), test.stat().st_size))
