import io, sys

# One hop to another provider, once.
#
# The relay answers in 0.07-0.09 s, so what is left of "two minutes" is the app waiting on a provider
# that accepted the request and then said nothing. The retry policy already refuses to ask a silent
# provider again (Retry.kt), and the first token is already bounded at 12 s - but refusing is not
# answering: the screen still ends in a failure while a second provider the person enabled sits idle.
# This gives that second provider one turn.
root = sys.argv[1]

MISSES = []


def patch(path, old, new, label):
    s = io.open(path, encoding="utf-8").read()
    n = s.count(old)
    print("anchors[%s]: %d" % (label, n))
    if n != 1:
        # Keep going: one run should show every anchor that moved, not just the first one.
        MISSES.append("%s matched %d times in %s" % (label, n, path))
        return
    io.open(path, "w", encoding="utf-8").write(s.replace(old, new, 1))

A = root + "/ai/src/main/java/me/rerere/ai/agent/Agent.kt"
patch(A,
    """    val retry: RetryPolicy = RetryPolicy.NONE,
)""",
    """    val retry: RetryPolicy = RetryPolicy.NONE,
    /**
     * One other provider to take the turn when the first one accepts the request and then says
     * nothing. Null means there is nobody to hand it to. It is one hop, not a walk down the list.
     */
    val fallback: AgentFallback? = null,
)

/**
 * The one other provider that takes a turn when the first one accepts the request and says nothing.
 * It carries a model that provider actually serves, because the model of the first provider is not
 * necessarily one the second one can answer with.
 */
data class AgentFallback(
    val provider: me.rerere.ai.provider.Provider<me.rerere.ai.provider.ProviderSetting>,
    val providerSetting: me.rerere.ai.provider.ProviderSetting,
    val model: me.rerere.ai.provider.Model,
)""",
    "the request carries one fallback")

L = root + "/ai/src/main/java/me/rerere/ai/agent/AgentLoop.kt"

patch(L,
    """        val stepStart = base.copy(usage = null, generationTimeMs = null)
        return try {
            withRetry(request.retry, onRetry = { events.emit(AgentEvent.Retrying(it)) }) {""",
    """        val stepStart = base.copy(usage = null, generationTimeMs = null)
        // A provider that accepts the request and then says nothing is not a transient failure, and
        // asking it again repeats the same silence - Retry.kt already refuses that. But refusing is not
        // answering: the screen ends in a failure while a second provider the person enabled sits idle.
        // One hop, once, and if that one says nothing too, the failure is the failure.
        val runOnce: suspend (me.rerere.ai.provider.Provider<me.rerere.ai.provider.ProviderSetting>, me.rerere.ai.provider.ProviderSetting, TextGenerationParams) -> UIMessage =
            { prov, setting, params ->
            withRetry(request.retry, onRetry = { events.emit(AgentEvent.Retrying(it)) }) {""",
    "the run takes the provider it is given")

patch(L,
    """                request.provider.streamText(request.providerSetting, messages, params)
                    .firstWithin(FIRST_TOKEN_TIMEOUT_MS)""",
    """                prov.streamText(setting, messages, params)
                    .firstWithin(FIRST_TOKEN_TIMEOUT_MS)""",
    "the call uses that provider")

patch(L,
    """                attempt.withStepStats(base, firstChunk?.elapsedNow() ?: Duration.ZERO)
            }
        } catch (e: StreamChunkHandlingException) {
            throw e.cause
        }
    }""",
    """                attempt.withStepStats(base, firstChunk?.elapsedNow() ?: Duration.ZERO)
            }
        }
        return try {
            runOnce(request.provider, request.providerSetting, params)
        } catch (e: StreamChunkHandlingException) {
            throw e.cause
        } catch (e: me.rerere.ai.util.FirstTokenTimeoutException) {
            val other = request.fallback
            if (other == null || other.providerSetting.id == request.providerSetting.id) throw e
            events.emit(AgentEvent.Retrying(0))
            runOnce(other.provider, other.providerSetting, params.copy(model = other.model))
        }
    }""",
    "the silent provider hands the turn over")

C = root + "/app/src/main/java/me/rerere/rikkahub/data/ai/ChatRequestFactory.kt"

patch(C,
    """import me.rerere.ai.agent.AgentHooks""",
    """import me.rerere.ai.agent.AgentFallback
import me.rerere.ai.agent.AgentHooks""",
    "the factory knows the fallback type")

patch(C,
    """        val request = AgentRequest(
            provider = usageRecorder.wrap(""",
    """        // The one other provider that takes this turn when this one accepts the request and then
        // says nothing. Never a provider the person turned off, and a model that provider actually
        // serves - the first provider's model is not necessarily one the second one can answer with.
        fun fallbackFor(): AgentFallback? {
            val other = turn.settings.providers.firstOrNull { p ->
                p.enabled && p.id != turn.providerSetting.id && p.models.any { it.modelId.isNotBlank() }
            } ?: return null
            val model = other.models.firstOrNull { it.modelId == turn.model.modelId }
                ?: other.models.firstOrNull { it.modelId.isNotBlank() }
                ?: return null
            return AgentFallback(
                provider = providerManager.getProviderByType(other),
                providerSetting = other,
                model = model,
            )
        }

        val request = AgentRequest(
            provider = usageRecorder.wrap(""",
    "the factory picks the other provider")

patch(C,
    """            tools = turn.tools,
            stream = turn.assistant.streamOutput,
""",
    """            tools = turn.tools,
            stream = turn.assistant.streamOutput,
            fallback = fallbackFor(),
""",
    "the request carries it")

if MISSES:
    print("patch-fallback: %d anchor(s) did not land:" % len(MISSES))
    for m in MISSES:
        print("  " + m)
    sys.exit(1)

print("patch-fallback: one hop is wired")
