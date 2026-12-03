// SCANCORE: QuickJS's Java API (what Mihon gives extensions) on the real
// QuickJS engine, through quickjs-kt (Apache-2.0), whose jar carries the
// engine for Windows, Linux and macOS. Rhino stood in before; it could not
// parse what extensions now ship (for...of with const, classes, async).
// Values come back as Mihon's QuickJS returns them: Integer, Long or Double,
// Boolean, String, arrays of those, or null.
package app.cash.quickjs

import com.dokar.quickjs.binding.JsFunction
import com.dokar.quickjs.binding.JsProperty
import com.dokar.quickjs.binding.ObjectBinding
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import java.io.Closeable
import java.lang.reflect.Modifier
import com.dokar.quickjs.QuickJs as Engine
import com.dokar.quickjs.QuickJsException as EngineException

class QuickJs : Closeable {
    private var engine: Engine? = Engine.create(Dispatchers.Default).apply {
        // Deobfuscators recurse deeply; QuickJS's own default is 1 MB.
        maxStackSize = 8L * 1024 * 1024
    }

    fun evaluate(script: String, fileName: String): Any? {
        val js = engine ?: throw IllegalStateException("QuickJs is closed")
        return run { js.evaluate<Any?>(script, fileName, false) }
    }

    fun evaluate(script: String): Any? = evaluate(script, "?")

    fun compile(sourceCode: String, fileName: String): ByteArray {
        val js = engine ?: throw IllegalStateException("QuickJs is closed")
        return try {
            js.compile(sourceCode, fileName, false)
        } catch (e: EngineException) {
            throw QuickJsException(e.message ?: "compile failed", e)
        }
    }

    fun execute(bytecode: ByteArray): Any? {
        val js = engine ?: throw IllegalStateException("QuickJs is closed")
        return run { js.evaluate<Any?>(bytecode) }
    }

    // An object JavaScript calls the interface methods of, as name.method(...).
    fun <T> set(name: String, type: Class<T>, obj: T) {
        val js = engine ?: throw IllegalStateException("QuickJs is closed")
        val methods = type.methods.filter { !Modifier.isStatic(it.modifiers) }.associateBy { it.name }
        js.defineBinding(
            name,
            object : ObjectBinding {
                override val properties: List<JsProperty> = emptyList()
                override val functions: List<JsFunction> = methods.keys.map { JsFunction(it, false) }
                override fun getter(name: String): Any? = null
                override fun setter(name: String, value: Any?) {}
                override fun invoke(name: String, args: Array<Any?>): Any? {
                    val method = methods[name] ?: return null
                    val params = method.parameterTypes
                    val passed = Array(params.size) { i -> fit(args.getOrNull(i), params[i]) }
                    return method.invoke(obj, *passed)
                }
            },
        )
    }

    @Suppress("UNCHECKED_CAST")
    fun <T> get(name: String, type: Class<T>): T? = evaluate("globalThis[${quote(name)}]", "?") as T?

    override fun close() {
        engine?.close()
        engine = null
    }

    private fun run(block: suspend () -> Any?): Any? = try {
        translate(runBlocking { block() })
    } catch (e: EngineException) {
        throw QuickJsException(e.message ?: "evaluation failed", e)
    }

    companion object {
        @JvmStatic
        fun create(): QuickJs = QuickJs()

        private fun quote(text: String) =
            "\"" + text.replace("\\", "\\\\").replace("\"", "\\\"") + "\""

        // JavaScript numbers reach Kotlin as Long or Double.
        private fun fit(value: Any?, type: Class<*>): Any? = when {
            value !is Number -> value
            type == Int::class.javaPrimitiveType || type == Int::class.javaObjectType -> value.toInt()
            type == Long::class.javaPrimitiveType || type == Long::class.javaObjectType -> value.toLong()
            type == Double::class.javaPrimitiveType || type == Double::class.javaObjectType -> value.toDouble()
            type == Float::class.javaPrimitiveType || type == Float::class.javaObjectType -> value.toFloat()
            else -> value
        }

        private fun number(d: Double): Any = when {
            d != Math.rint(d) || d.isInfinite() -> d
            Math.abs(d) <= Int.MAX_VALUE -> d.toInt()
            Math.abs(d) <= Long.MAX_VALUE.toDouble() -> d.toLong()
            else -> d
        }

        private fun translate(value: Any?): Any? = when (value) {
            null, Unit -> null
            is Boolean, is String -> value
            is Number -> number(value.toDouble())
            is CharSequence -> value.toString()
            is Array<*> -> array(value.toList())
            is List<*> -> array(value)
            is Set<*> -> array(value.toList())
            is Map<*, *> -> value.mapValues { translate(it.value) }
            else -> value
        }

        private fun array(items: List<*>): Any {
            if (items.isEmpty()) return IntArray(0)
            val values = items.map { translate(it) }
            return when (values[0]) {
                is Boolean -> BooleanArray(values.size) { values[it] == true }
                is Number -> {
                    val doubles = DoubleArray(values.size) { (values[it] as? Number)?.toDouble() ?: Double.NaN }
                    if (doubles.all { it == Math.rint(it) && Math.abs(it) <= Int.MAX_VALUE }) {
                        IntArray(doubles.size) { doubles[it].toInt() }
                    } else {
                        doubles
                    }
                }
                is String -> Array(values.size) { values[it]?.toString() }
                else -> values.toTypedArray()
            }
        }
    }
}
