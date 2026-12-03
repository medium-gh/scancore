package com.mediumdev.scancore.host.desktop

import app.cash.quickjs.QuickJs
import app.cash.quickjs.QuickJsException
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

// What extensions hand Mihon's QuickJS (app.cash.quickjs) on a phone runs on
// the desktop too, and comes back in the same Java types.
class QuickJsTest {
    interface Log {
        fun add(text: String, times: Int): String
    }

    @Test
    fun modernScripts() {
        QuickJs.create().use { js ->
            // Comix's helper: for...of with const, which Rhino could not parse.
            val script = """
                class Box { #v; constructor(v) { this.#v = v } get v() { return this.#v } }
                const out = [];
                for (const k of [1, 2, 3]) out.push(new Box(k * 2).v);
                const { a, ...rest } = { a: 1, b: 2, c: 3 };
                out.join(',') + '|' + Object.keys(rest).join('') + '|' + (a ?? 0) + '|' + 'x'.padStart(3, '-')
            """
            assertEquals("2,4,6|bc|1|--x", js.evaluate(script))
        }
    }

    @Test
    fun types() {
        QuickJs.create().use { js ->
            assertEquals(42, js.evaluate("40 + 2"))
            assertEquals(5_000_000_000L, js.evaluate("5e9"))
            assertEquals(1.5, js.evaluate("3 / 2"))
            assertEquals(true, js.evaluate("1 < 2"))
            assertNull(js.evaluate("undefined"))
            assertNull(js.evaluate("null"))
            assertArrayEquals(intArrayOf(1, 2, 3), js.evaluate("[1, 2, 3]") as IntArray)
            assertArrayEquals(arrayOf("a", "b"), js.evaluate("['a', 'b']") as Array<*>)
            assertArrayEquals(IntArray(0), js.evaluate("[]") as IntArray)
            val bytes = js.compile("6 * 7", "six.js")
            assertEquals(42, js.execute(bytes))
        }
    }

    @Test
    fun objectsAndErrors() {
        QuickJs.create().use { js ->
            js.set(
                "log",
                Log::class.java,
                object : Log {
                    override fun add(text: String, times: Int) = text.repeat(times)
                },
            )
            assertEquals("abab", js.evaluate("log.add('ab', 2)"))
            js.evaluate("var answer = 'yes'")
            assertEquals("yes", js.get("answer", String::class.java))
            val error = runCatching { js.evaluate("for (const of of") }.exceptionOrNull()
            assertTrue(error is QuickJsException)
        }
    }
}
