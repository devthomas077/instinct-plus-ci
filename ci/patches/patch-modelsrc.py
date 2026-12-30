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
"""Carry the relay's word about who answered from the stream to the app, and never guess it.

The relay sends two frames that say what happened. The first goes out before the call is made:

    {"model":"groq:gptoss120","model_state":"requested",
     "model_why":"...not known before the answer...",
     "choices":[{"delta":{"role":"assistant"},"finish_reason":null}]}

The last one carries the answer's own account of itself:

    {"model":"groq:gptoss120","model_state":"served",
     "choices":[{"delta":{},"finish_reason":"stop"}],
     "relay":{"requested":"...","served":"groq:gptoss120","model_src":"served",
              "model_src_why":"reply.meta.model_src, written by answerTurn from res.served._src"}}

`model` says which model a frame is about. `model_state` says what that model is in this frame -
requested, served, unknown, no_reply. They are not interchangeable: printing `model` without
`model_state` turns the string "unknown" into a model name. `relay.model_src` says who answered and
`relay.served` is that model's name; `model_src: null` is not "no answer", it is "the relay did not
say", and the relay sends a reason with it.

So the app keeps the frame's own account and prints it, with four cases and no invention:
  1. relay.model_src present      -> the name is relay.served, and it is the model that answered.
  2. relay.model_src null         -> print model_src_why, because null alone reads as missing,
                                     unreadable and mismatched at the same time.
  3. model_state "requested"      -> that is what was asked for, never what answered.
  4. model_state "no_reply"       -> no model answered, and no model name is printed at all.

Nothing here needs the network: the tests feed the two frames above as literals, taken from the
published contract, and the attribution rules are a pure function.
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


# 1) The relay's own account, as its own type. It is not a string and not a boolean: four states
#    that a screen has to tell apart.
write(
    "ai/src/main/java/me/rerere/ai/relay/RelayAttribution.kt",
    '''package me.rerere.ai.relay

/**
 * What the relay said about the model behind one reply.
 *
 * Every field is nullable on purpose. A frame that does not carry the relay object says nothing, and
 * "nothing" must not be filled in with a guess: the difference between "this relay is too old to
 * say", "it tried and could not read it" and "it read it and the model that answered is not the one
 * that was asked for" is the whole point of these fields.
 */
data class RelayAttribution(
    /** The model the request asked for, as the relay recorded it. */
    val requested: String? = null,
    /** The model the relay's answer actually came from. This is the name to show, when known. */
    val served: String? = null,
    /** The relay's own word for where [served] came from - "served" when it knows. Null when not. */
    val modelSrc: String? = null,
    /** Why [modelSrc] is null. A null without this reads as three different things at once. */
    val modelSrcWhy: String? = null,
    /** What this frame's `model` field represents: requested, served, unknown, no_reply. */
    val modelState: String? = null,
    /** Why the state is what it is, when the relay says. */
    val modelWhy: String? = null,
)

/** Who answered a reply, as far as the app can honestly say. */
sealed interface ModelAttribution {
    /** The relay named the model that answered. [modelSrc] is its word for where the name came from. */
    data class Answered(val model: String, val modelSrc: String?) : ModelAttribution

    /** The relay has the field and could not fill it; [why] is its own reason, not ours. */
    data class SourceUnknown(val why: String) : ModelAttribution

    /** The frame names the model that was asked for, and says that is what it is. */
    data class RequestedOnly(val model: String) : ModelAttribution

    /** The relay says no model answered. There is no model name to print. */
    data object NoModelAnswered : ModelAttribution

    /** No relay object at all: the app shows the model it asked for, and says that is what it is. */
    data class ChosenOnly(val model: String) : ModelAttribution
}

private fun String?.clean(): String? = this?.trim()?.takeIf { it.isNotEmpty() }

/**
 * Decide what may be printed.
 *
 * @param relay the frame's relay object, or null when the frame did not carry one.
 * @param modelState the frame's model_state, which says what its `model` field means.
 * @param chosen the model the app asked for; used only when the relay said nothing.
 */
fun attributionOf(
    relay: RelayAttribution?,
    modelState: String?,
    chosen: String?,
): ModelAttribution? {
    val asked = chosen.clean()
    val served = relay?.served.clean()
    val src = relay?.modelSrc.clean()

    // 1. The relay named the model that answered. relay.served is that model's name; the frame's own
    //    `model` may be the requested one, so it is not used here.
    if (src != null && src.lowercase() != "none") {
        val name = served ?: return ModelAttribution.Answered(src, src)
        return ModelAttribution.Answered(name, src)
    }

    // 2. The relay carried the object and left model_src empty. That is not "nobody answered" - the
    //    relay sends a reason, and the reason is the only honest thing to print.
    if (relay != null && src == null) {
        val why = relay.modelSrcWhy.clean()
        if (why != null) return ModelAttribution.SourceUnknown(why)
    }

    // 3 and 4. What the frame's model field means, when the relay says.
    when (modelState.clean()?.lowercase()) {
        "no_reply" -> return ModelAttribution.NoModelAnswered
        "requested", "unknown" -> asked?.let { return ModelAttribution.RequestedOnly(it) }
    }

    // 5. Nothing from the relay at all: the app says which model it asked for, and says that is all
    //    it knows.
    return asked?.let { ModelAttribution.ChosenOnly(it) }
}

/** The sentence a screen prints, or null when it should print no model line at all. */
fun attributionLabel(
    relay: RelayAttribution?,
    modelState: String?,
    chosen: String?,
): String? = when (val a = attributionOf(relay, modelState, chosen)) {
    is ModelAttribution.Answered -> a.model
    is ModelAttribution.SourceUnknown -> "the relay did not say which model answered: ${a.why}"
    is ModelAttribution.RequestedOnly -> "${a.model} (asked for; no answer has named a model yet)"
    ModelAttribution.NoModelAnswered -> "no model answered"
    is ModelAttribution.ChosenOnly -> "${a.model} (asked for; the relay said nothing about who answered)"
    null -> null
}
''',
)

# 2) The chunk that ends a stream carries the frame's account beside the model name.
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
        // What the stream said about who answered, and what its own `model` field meant. Kept as a
        // whole object because the fields answer different questions and dropping one turns the
        // string "unknown" into a model name.
        val relay: me.rerere.ai.relay.RelayAttribution? = null,
    ) : StreamChunk()""",
)

# 3) Read both frames. model_state travels with model; the relay object is read whole.
edit(
    "ai/src/main/java/me/rerere/ai/provider/providers/openai/ChatCompletionsStreamDecoder.kt",
    """    private var responseModel: String? = null""",
    """    private var responseModel: String? = null
    private var relayAttribution: me.rerere.ai.relay.RelayAttribution? = null""",
)
edit(
    "ai/src/main/java/me/rerere/ai/provider/providers/openai/ChatCompletionsStreamDecoder.kt",
    """                responseModel = payload["model"]?.jsonPrimitive?.contentOrNull ?: responseModel""",
    """                responseModel = payload["model"]?.jsonPrimitive?.contentOrNull ?: responseModel
                // The first frame says "requested" and carries no relay object; the last one says
                // "served" and carries the account of who answered. Both are kept, field by field,
                // so a frame that only carries one of them does not erase the other.
                val state = payload["model_state"]?.jsonPrimitive?.contentOrNull
                val stateWhy = payload["model_why"]?.jsonPrimitive?.contentOrNull
                val relay = payload["relay"]?.jsonObjectOrNull
                if (state != null || stateWhy != null || relay != null) {
                    val prev = relayAttribution
                    relayAttribution = me.rerere.ai.relay.RelayAttribution(
                        requested = relay?.get("requested")?.jsonPrimitive?.contentOrNull ?: prev?.requested,
                        served = relay?.get("served")?.jsonPrimitive?.contentOrNull ?: prev?.served,
                        modelSrc = relay?.get("model_src")?.jsonPrimitive?.contentOrNull ?: prev?.modelSrc,
                        modelSrcWhy = relay?.get("model_src_why")?.jsonPrimitive?.contentOrNull ?: prev?.modelSrcWhy,
                        modelState = state ?: prev?.modelState,
                        modelWhy = stateWhy ?: prev?.modelWhy,
                    )
                }""",
)
edit(
    "ai/src/main/java/me/rerere/ai/provider/providers/openai/ChatCompletionsStreamDecoder.kt",
    """        return streamState.finish(finishReason, responseId, responseModel)""",
    """        return streamState.finish(finishReason, responseId, responseModel, relayAttribution)""",
)
edit(
    "ai/src/main/java/me/rerere/ai/provider/providers/openai/ChatCompletionsStreamDecoder.kt",
    """        fun finish(reason: String?, responseId: String?, model: String?): List<StreamChunk> = buildList {""",
    """        fun finish(
            reason: String?,
            responseId: String?,
            model: String?,
            relay: me.rerere.ai.relay.RelayAttribution? = null,
        ): List<StreamChunk> = buildList {""",
)
edit(
    "ai/src/main/java/me/rerere/ai/provider/providers/openai/ChatCompletionsStreamDecoder.kt",
    """            add(StreamChunk.Finish(reason, responseId, model))""",
    """            add(StreamChunk.Finish(reason, responseId, model, relay))""",
)

# 4) The tests, on the two frames the relay actually publishes.
write(
    "ai/src/test/java/me/rerere/ai/provider/providers/openai/ChatCompletionsModelSrcTest.kt",
    '''package me.rerere.ai.provider.providers.openai

import me.rerere.ai.provider.stream.SseEvent
import me.rerere.ai.relay.ModelAttribution
import me.rerere.ai.relay.attributionLabel
import me.rerere.ai.relay.attributionOf
import me.rerere.ai.ui.StreamChunk
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * The two frames below are the relay's published contract, copied as literals: the first goes out
 * before the call is made and says "requested", the last one carries the relay object that says who
 * answered. The point of the test is that neither frame is allowed to be read as the other.
 */
class ChatCompletionsModelSrcTest {
    private val firstFrame =
        """{"model":"groq:gptoss120","model_state":"requested",""" +
            """"model_why":"not known before the answer",""" +
            """"choices":[{"delta":{"role":"assistant"},"finish_reason":null}]}"""

    private val lastFrameServed =
        """{"model":"groq:gptoss120","model_state":"served",""" +
            """"choices":[{"delta":{},"finish_reason":"stop"}],""" +
            """"relay":{"requested":"groq:gptoss120","served":"groq:gptoss120","model_src":"served",""" +
            """"model_src_why":"reply.meta.model_src, written by answerTurn from res.served._src"}}"""

    private fun finishOf(vararg lines: String): StreamChunk.Finish {
        val decoder = ChatCompletionsStreamDecoder()
        return lines.flatMap { decoder.accept(SseEvent(data = it)).chunks }
            .filterIsInstance<StreamChunk.Finish>()
            .single()
    }

    @Test
    fun `the requested frame does not claim a model answered`() {
        val finish = finishOf(firstFrame, """[DONE]""")
        assertEquals("requested", finish.relay?.modelState)
        assertNull(finish.relay?.modelSrc)
        assertEquals(
            ModelAttribution.RequestedOnly("groq:gptoss120"),
            attributionOf(finish.relay, finish.relay?.modelState, "groq:gptoss120"),
        )
    }

    @Test
    fun `the served frame names the model that answered`() {
        val finish = finishOf(firstFrame, lastFrameServed, """[DONE]""")
        assertEquals("served", finish.relay?.modelSrc)
        assertEquals("groq:gptoss120", finish.relay?.served)
        assertEquals(
            ModelAttribution.Answered("groq:gptoss120", "served"),
            attributionOf(finish.relay, finish.relay?.modelState, "groq:gptoss120"),
        )
        assertEquals("groq:gptoss120", attributionLabel(finish.relay, finish.relay?.modelState, null))
    }

    @Test
    fun `model_src null shows the relay's reason, not a model name`() {
        val frame =
            """{"model":"groq:gptoss120","model_state":"served","choices":[{"delta":{},"finish_reason":"stop"}],""" +
                """"relay":{"requested":"groq:gptoss120","served":"groq:gptoss120","model_src":null,""" +
                """"model_src_why":"the reply carried no meta.model_src"}}"""
        val finish = finishOf(frame, """[DONE]""")
        val label = attributionLabel(finish.relay, finish.relay?.modelState, "groq:gptoss120")!!
        assertTrue(label.contains("did not say"))
        assertTrue(label.contains("the reply carried no meta.model_src"))
    }

    @Test
    fun `no_reply prints no model name at all`() {
        val frame =
            """{"model":"groq:gptoss120","model_state":"no_reply","model_why":"every provider timed out",""" +
                """"choices":[{"delta":{},"finish_reason":"stop"}]}"""
        val finish = finishOf(frame, """[DONE]""")
        assertEquals(ModelAttribution.NoModelAnswered, attributionOf(finish.relay, finish.relay?.modelState, "groq:gptoss120"))
        assertEquals("no model answered", attributionLabel(finish.relay, finish.relay?.modelState, "groq:gptoss120"))
    }

    @Test
    fun `a stream with no relay fields falls back to the model that was asked for`() {
        val finish = finishOf(
            """{"id":"r1","model":"relay-auto","choices":[{"index":0,"delta":{"content":"hi"},"finish_reason":"stop"}]}""",
            """[DONE]""",
        )
        assertNull(finish.relay)
        assertEquals(
            ModelAttribution.ChosenOnly("relay-auto"),
            attributionOf(finish.relay, finish.relay?.modelState, "relay-auto"),
        )
    }
}
''',
)

print(f"patch-modelsrc: {len(edits)} edit(s)")
for rel, n in edits:
    print(f"  {rel} x{n}")
