#!/usr/bin/env python3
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

The type is @Serializable because StreamChunk is: a new field on a serializable class needs a
serializer, and without it the whole ai module stops compiling at StreamChunk.kt with
"Serializer was not found for type 'RelayAttribution?'" - which is how run #190 found it.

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

import kotlinx.serialization.Serializable

/**
 * What the relay said about the model behind one reply.
 *
 * Every field is nullable on purpose. A frame that does not carry the relay object says nothing, and
 * "nothing" must not be filled in with a guess: the difference between "this relay is too old to
 * say", "it tried and could not read it" and "it read it and the model that answered is not the one
 * that was asked for" is the whole point of these fields.
 */
@Serializable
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
