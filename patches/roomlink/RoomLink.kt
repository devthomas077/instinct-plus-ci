package me.rerere.rikkahub.data

import java.net.HttpURLConnection
import java.net.URL

/**
 * The room link is the only thing this app needs from its owner: one paste, checked once, then kept
 * encrypted on the device. Nothing about it goes into a log, a build or a screenshot.
 */
object RoomLink {
    const val OK = "Connected"

    private const val HOST = "relay.thomas0maged.workers.dev"
    private const val ORIGIN = "https://" + HOST

    /**
     * What is wrong with a pasted link, or null when nothing is. The page says this on the screen:
     * a wrong server, a port that is not the default, or a scheme that is not https.
     */
    fun problem(raw: String): String? {
        val t = raw.trim()
        if (!t.startsWith("http://") && !t.startsWith("https://")) return null
        val url = runCatching { URL(if (t.endsWith("/")) t else "$t/") }.getOrNull() ?: return "host"
        if (!url.protocol.equals("https", ignoreCase = true)) return "scheme"
        if (url.port != -1) return "port"
        if (!url.host.orEmpty().lowercase().equals(HOST, ignoreCase = true)) return "host"
        return null
    }

    /** A full link is taken as it comes; a bare token becomes the /r/ route it belongs to. */
    fun normalise(raw: String): String {
        val t = raw.trim()
        if (t.isEmpty()) return ""
        if (t.startsWith("http://") || t.startsWith("https://")) {
            if (problem(t) != null) return ""
            // A base that already ends in /v1 is the same origin. The provider appends /v1 itself, so
            // keeping it here builds /v1/v1/chat/completions - measured on 31 Dec: POST
            // https://relay.thomas0maged.workers.dev/v1/v1/chat/completions answers 404
            // {"error":{"message":"Unknown request URL: /v1/v1/chat/completions"}}, and the app shows
            // that as "Cannot reach it: HTTP 404". One origin, one path, whichever form is pasted.
            var b = t.trimEnd('/')
            if (b.endsWith("/v1")) b = b.removeSuffix("/v1")
            return "$b/"
        }
        if (t.matches(Regex("[A-Za-z0-9_-]{8,64}"))) return "$ORIGIN/r/$t/"
        return ""
    }

    /** Everything that could reach a screen goes through here first. */
    fun redact(text: String?): String {
        if (text.isNullOrEmpty()) return ""
        return text.replace(Regex("(/r/|/b/)[A-Za-z0-9_-]{8,64}"), "$1...")
    }

    private fun get(url: String, timeoutMs: Int = 15000): Pair<Int, String> {
        val c = URL(url).openConnection() as HttpURLConnection
        c.requestMethod = "GET"
        c.connectTimeout = timeoutMs
        c.readTimeout = timeoutMs
        val code = c.responseCode
        val body = (if (code in 200..299) c.inputStream else c.errorStream)
            ?.bufferedReader()?.use { it.readText() }.orEmpty()
        c.disconnect()
        return code to body
    }

    /** One real call, so a wrong link costs one message on the screen instead of an afternoon. */
    fun check(base: String): String {
        if (base.isBlank()) return "no link"
        // The relay's own address is not a room link. Measured 31 Dec: GET /api/messages on the origin
        // answers 404 Not found, while GET /r/<token>/api/messages answers 401 bad_token - so the room
        // route exists and the origin has none. Typing the origin used to produce "HTTP 404", which
        // reads as "the app cannot reach anything" and sent everyone looking in the app for four days.
        // A wrong link says it is the wrong link.
        if (!Regex("/r/[A-Za-z0-9_-]{8,64}/").containsMatchIn(base)) {
            return "this is the relay address, not a room link - get the room link from the chat"
        }
        return try {
            val (code, _) = get(base + "api/messages")
            if (code in 200..299) OK else "HTTP $code"
        } catch (e: Exception) {
            redact(e.message ?: e.javaClass.simpleName)
        }
    }

    /** 401 or 403 is the token itself, not the network: the link must be replaced, not retried. */
    fun expired(result: String): Boolean = result == "HTTP 401" || result == "HTTP 403"

    /** The first model the room offers, so the app has something to talk to. */
    fun firstModel(base: String): String? = try {
        val (code, body) = get(base + "api/models")
        if (code !in 200..299) {
            null
        } else {
            Regex("\"(?:id|model|modelId)\"\\s*:\\s*\"([^\"]{1,80})\"")
                .find(body)?.groupValues?.get(1)
        }
    } catch (e: Exception) {
        null
    }
}
