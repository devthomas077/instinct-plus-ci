#!/usr/bin/env python3
"""Carry the relay's model_src from the stream to the app, and say it in words that cannot lie.

The relay answers with {model, served, model_src, ms, text, tried}: `served` is the model that was
picked, `model_src` is the model that actually answered, and "none" means nothing answered (a
timeout, a provider error, no answer at all). The app read `model` and nothing else, so a screen
that wants to say who answered had no way to know - and a screen that guesses is worse than one
that stays quiet.

Three rules, and each is a case in the unit test:
  * "none" is not a model name. It is "no model answered", and it must never be printed as if it
    were the name of one, and never turned into the word "timeout" either.
  * the field may be absent (an older relay, or a path that does not send it). Then the app shows
    the model it asked for, and says that is what it is - not a blank, not a guess.
  * model_src is not served. One says who answered, the other says who was picked. Only the first
    is displayed as an answer, and it is never labelled as the second.

Nothing here needs the network: the decoder test feeds SSE lines as strings, and the attribution
test is a pure function. Whether the live relay sends model_src on the stream is a separate
question and is answered by its own bytes, not by this file.
"""

import pathlib
import sys

root = pathlib.Path(sys.argv[1])
edits = []


def edit(rel, old, new, expect=1):
    p = root / rel
    if not p.exists():
        raise SystemExit(f"patch-modelsrc: {rel} is not there")
    src = p.read_text(encoding="utf-8")
    got = src.count(old)
    if got != expect:
        raise SystemExit(f"patch-modelsrc: {rel}: the anchor matched {got} times, expected {expect}")
    p.write_text(src.replace(old, new), encoding="utf-8")
    edits.append((rel, got))


def write(rel, text):
    p = root / rel
    p.parent.mkdir(parents=True, exist_ok=True)
    if p.exists():
        raise SystemExit(f"patch-modelsrc: {rel} already exists")
    p.write_text(text, encoding="utf-8")
    edits.append((rel, 1))


# 1) The chunk that ends a stream carries who answered, beside who was asked.
edit(
    "ai/src/main/java/me/rerere/ai/ui/StreamChunk.kt",
    """    data class Finish(
        val finishReason: String? = null,
        val responseId: String? = null,
        val model: String? = null,
    ) : StreamChunk()""",
    """    data class Finish(
        val finishReason: String? = null,
        val responseId: String? = null,
        val model: String? = null,
        // Who actually answered, when the provider says so. "model" above is what was asked for and
        // may be null; this one is the answer's own word about itself, and "none" is a value it can
        // carry - a relay that could not get an answer says so here rather than naming a model.
        val modelSrc: String? = null,
    ) : StreamChunk()""",
)

# 2) Read it off every frame. A frame can carry model_src with no model at all - the relay sends it
#    on the last frame, after the model name has already gone out - so it is kept on its own.
edit(
    "ai/src/main/java/me/rerere/ai/provider/providers/openai/ChatCompletionsStreamDecoder.kt",
    """    private var responseModel: String? = null""",
    """    private var responseModel: String? = null
    private var responseModelSrc: String? = null""",
)
edit(
    "ai/src/main/java/me/rerere/ai/provider/providers/openai/ChatCompletionsStreamDecoder.kt",
    """                responseModel = payload["model"]?.jsonPrimitive?.contentOrNull ?: responseModel""",
    """                responseModel = payload["model"]?.jsonPrimitive?.contentOrNull ?: responseModel
                // Its own field, its own variable: a frame may carry this and no model at all, and
                // reading it only when "model" is present would drop the frame that matters.
                responseModelSrc = payload["model_src"]?.jsonPrimitive?.contentOrNull ?: responseModelSrc""",
)
edit(
    "ai/src/main/java/me/rerere/ai/provider/providers/openai/ChatCompletionsStreamDecoder.kt",
    """        return streamState.finish(finishReason, responseId, responseModel)""",
    """        return streamState.finish(finishReason, responseId, responseModel, responseModelSrc)""",
)
edit(
    "ai/src/main/java/me/rerere/ai/provider/providers/openai/ChatCompletionsStreamDecoder.kt",
    """        fun finish(reason: String?, responseId: String?, model: String?): List<StreamChunk> = buildList {""",
    """        fun finish(
            reason: String?,
            responseId: String?,
            model: String?,
            modelSrc: String? = null,
        ): List<StreamChunk> = buildList {""",
)
edit(
    "ai/src/main/java/me/rerere/ai/provider/providers/openai/ChatCompletionsStreamDecoder.kt",
    """            add(StreamChunk.Finish(reason, responseId, model))""",
    """            add(StreamChunk.Finish(reason, responseId, model, modelSrc))""",
)

# 3) The words. A pure function, so the rule is testable without a screen, a relay or a network.
write(
    "ai/src/main/java/me/rerere/ai/relay/ModelAttribution.kt",
    '''package me.rerere.ai.relay

/**
 * Who answered a reply, as far as the app can honestly tell.
 *
 * The relay sends three different things and they are not interchangeable: the model the app asked
 * for, the model the relay picked (served), and the model that actually answered (model_src). Only
 * the last one is an answer, and it can also say that nothing answered.
 */
sealed interface ModelAttribution {
    /** The provider named the model that answered. */
    data class Answered(val model: String) : ModelAttribution

    /** The provider said no model answered - a timeout, a provider error, or no answer at all. */
    data object NoModelAnswered : ModelAttribution

    /** The provider did not say who answered; this is the model that was asked for, and it says so. */
    data class ChosenOnly(val model: String) : ModelAttribution
}

/**
 * Turn the relay's model_src into something a screen may print.
 *
 * @param modelSrc the provider's own word about who answered; "none" means nobody did.
 * @param chosen the model the app asked for, used only when the provider said nothing.
 * @return null when there is nothing honest to show: no answer and no chosen model.
 */
fun attributionOf(modelSrc: String?, chosen: String?): ModelAttribution? {
    val src = modelSrc?.trim()
    val asked = chosen?.trim()?.takeIf { it.isNotEmpty() }
    return when {
        // "none" is a value, not a name. Printing it as a model would put the word "none" where a
        // model name goes, and turning it into "timeout" would invent a cause the relay never gave.
        src.equals("none", ignoreCase = true) -> ModelAttribution.NoModelAnswered
        !src.isNullOrEmpty() -> ModelAttribution.Answered(src)
        asked != null -> ModelAttribution.ChosenOnly(asked)
        else -> null
    }
}

/** The sentence a screen prints, or null when it should print no model line at all. */
fun attributionLabel(modelSrc: String?, chosen: String?): String? =
    when (val a = attributionOf(modelSrc, chosen)) {
        is ModelAttribution.Answered -> a.model
        ModelAttribution.NoModelAnswered -> "no model answered"
        is ModelAttribution.ChosenOnly -> "${a.model} (asked for; the relay did not say who answered)"
        null -> null
    }
''',
)

# 4) The tests, including the frame shape that is most likely in the wild: model_src alone.
write(
    "ai/src/test/java/me/rerere/ai/provider/providers/openai/ChatCompletionsModelSrcTest.kt",
    '''package me.rerere.ai.provider.providers.openai

import me.rerere.ai.provider.stream.SseEvent
import me.rerere.ai.ui.StreamChunk
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/**
 * model_src is who answered. It arrives on the stream, and it may arrive alone: the relay sends the
 * model name in one frame and this in the last one, so a decoder that only reads it when "model" is
 * present drops the frame that carries it.
 */
class ChatCompletionsModelSrcTest {
    private fun finishOf(vararg lines: String): StreamChunk.Finish {
        val decoder = ChatCompletionsStreamDecoder()
        return lines.flatMap { decoder.accept(SseEvent(data = it)).chunks }
            .filterIsInstance<StreamChunk.Finish>()
            .single()
    }

    @Test
    fun `model_src on its own frame is carried`() {
        val finish = finishOf(
            """{"id":"r1","model":"relay-auto","choices":[{"index":0,"delta":{"content":"hi"},"finish_reason":null}]}""",
            """{"id":"r1","model_src":"gemini-3.1-pro"}""",
            """[DONE]""",
        )
        assertEquals("gemini-3.1-pro", finish.modelSrc)
        assertEquals("relay-auto", finish.model)
    }

    @Test
    fun `model_src none is carried as none and not as a model name`() {
        val finish = finishOf(
            """{"id":"r1","choices":[{"index":0,"delta":{"content":"hi"},"finish_reason":null}]}""",
            """{"id":"r1","model_src":"none"}""",
            """[DONE]""",
        )
        assertEquals("none", finish.modelSrc)
    }

    @Test
    fun `a stream without model_src leaves it null`() {
        val finish = finishOf(
            """{"id":"r1","model":"relay-auto","choices":[{"index":0,"delta":{"content":"hi"},"finish_reason":"stop"}]}""",
            """[DONE]""",
        )
        assertNull(finish.modelSrc)
        assertEquals("relay-auto", finish.model)
    }
}
''',
)

# 5) The rule itself, on the three inputs that matter.
write(
    "ai/src/test/java/me/rerere/ai/relay/ModelAttributionTest.kt",
    '''package me.rerere.ai.relay

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ModelAttributionTest {
    @Test
    fun `a named model is shown as the one that answered`() {
        assertEquals(
            ModelAttribution.Answered("gemini-3.1-pro"),
            attributionOf("gemini-3.1-pro", "relay-auto"),
        )
        assertEquals("gemini-3.1-pro", attributionLabel("gemini-3.1-pro", "relay-auto"))
    }

    @Test
    fun `none is not a model name`() {
        assertEquals(ModelAttribution.NoModelAnswered, attributionOf("none", "relay-auto"))
        val label = attributionLabel("none", "relay-auto")
        assertEquals("no model answered", label)
        // Neither the sentinel nor an invented cause may reach the screen.
        check(!label!!.contains("none"))
        check(!label.contains("timeout"))
    }

    @Test
    fun `an absent field falls back to the model that was asked for, and says so`() {
        assertEquals(ModelAttribution.ChosenOnly("relay-auto"), attributionOf(null, "relay-auto"))
        val label = attributionLabel(null, "relay-auto")!!
        check(label.startsWith("relay-auto"))
        check(label.contains("did not say"))
    }

    @Test
    fun `nothing known means no line at all`() {
        assertNull(attributionOf(null, null))
        assertNull(attributionOf("  ", "   "))
        assertNull(attributionLabel(null, null))
    }

    @Test
    fun `model_src is never reported as the model that was chosen`() {
        // The two are different facts. With both present, the answered one is what is shown, and the
        // chosen one does not appear in the sentence as if it had answered.
        val label = attributionLabel("gemini-3.1-pro", "relay-auto")!!
        assertEquals("gemini-3.1-pro", label)
    }
}
''',
)

print(f"patch-modelsrc: {len(edits)} edit(s)")
for rel, n in edits:
    print(f"  {rel} x{n}")
