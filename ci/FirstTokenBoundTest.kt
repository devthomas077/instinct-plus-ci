package me.rerere.ai.util

import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
import okhttp3.Request
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.InterruptedIOException
import java.net.ServerSocket
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

/**
 * The two bounds, measured instead of described.
 *
 * A provider that accepts the request and then says nothing left the screen empty for 185.6
 * seconds, measured on the phone. Two numbers answer that: a bound on the wait for the first
 * element, and a total cap on the call. Neither can be checked by reading the source, so both are
 * checked here against a socket that behaves exactly like the provider did - it accepts, and then
 * it is silent, or it dribbles.
 *
 * The test uses short bounds (2s and 5s) so a run does not sit for minutes. The real values are
 * 12_000ms for the first token and 300s for the total cap; the point measured here is that the
 * mechanism cuts, not the size of the number.
 */
class FirstTokenBoundTest {

    @Test(timeout = 30_000)
    fun aSilentStreamIsCutAtTheBound() {
        val started = System.currentTimeMillis()
        val thrown = runCatching {
            runBlocking {
                flow<Int> { awaitCancellation() }
                    .firstWithin(2_000)
                    .toList()
            }
        }.exceptionOrNull()
        val took = System.currentTimeMillis() - started
        assertTrue(
            "expected a FirstTokenTimeoutException, got $thrown",
            thrown is FirstTokenTimeoutException,
        )
        assertTrue("the cut came after ${took}ms; a 2000ms bound should cut near 2000ms", took in 1_500..10_000)
    }

    @Test(timeout = 30_000)
    fun aFirstTokenInsideTheBoundPasses() {
        val started = System.currentTimeMillis()
        val got = runBlocking {
            flow {
                delay(700)
                emit(1)
                emit(2)
            }.firstWithin(5_000).toList()
        }
        val took = System.currentTimeMillis() - started
        assertEquals(listOf(1, 2), got)
        assertTrue("a stream that answered inside the bound was cut anyway after ${took}ms", took < 5_000)
    }

    @Test(timeout = 60_000)
    fun aDribblingStreamIsEndedByTheTotalCapAndNotByTheReadTimeout() {
        val server = ServerSocket(0)
        val port = server.localPort
        thread(start = true, isDaemon = true) {
            runCatching {
                server.accept().use { socket ->
                    socket.getInputStream().read(ByteArray(4096))
                    val out = socket.getOutputStream()
                    out.write(
                        (
                            "HTTP/1.1 200 OK\r\n" +
                                "Content-Type: text/event-stream\r\n" +
                                "Connection: close\r\n\r\n"
                            ).toByteArray(),
                    )
                    out.flush()
                    // One byte every two seconds: far under the 90s read timeout, so only a cap on
                    // the whole call can end this. Thirty bytes is a minute of dribble.
                    repeat(30) {
                        out.write('x'.code)
                        out.flush()
                        Thread.sleep(2_000)
                    }
                }
            }
        }
        val client = OkHttpClient.Builder()
            .readTimeout(90, TimeUnit.SECONDS)
            .callTimeout(5, TimeUnit.SECONDS)
            .build()
        val started = System.currentTimeMillis()
        var read = 0
        // Read until something stops us, and count what came through. The server writes its first
        // byte before its first sleep, so a single readByte() returns at once and measures nothing
        // but that byte - which is what this test did in run 52037319737: it asserted that the cap
        // had fired while the stream was still happily dribbling.
        val thrown = runCatching {
            client.newCall(Request.Builder().url("http://127.0.0.1:$port/").build())
                .execute()
                .use { resp ->
                    val src = resp.body!!.source()
                    while (true) {
                        src.readByte()
                        read++
                    }
                }
        }.exceptionOrNull()
        val took = System.currentTimeMillis() - started
        runCatching { server.close() }
        assertTrue(
            "expected the 5000ms total cap to end a stream that dribbles one byte every 2000ms; " +
                "after ${took}ms and $read byte(s) the call ended with $thrown",
            thrown is InterruptedIOException,
        )
        assertTrue(
            "the cap fired after ${took}ms having read $read byte(s); a 5000ms cap should fire near 5000ms",
            took in 4_000..40_000,
        )
    }
}
