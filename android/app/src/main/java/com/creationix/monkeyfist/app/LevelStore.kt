// Generates levels of any set (Journey or Custom) off the main thread and keeps
// the ones already woven, so replays and "next level" are instant. The generator
// keeps scratch state in globals (like the JS), so one background thread runs it.
package com.creationix.monkeyfist.app

import android.os.Handler
import android.os.Looper
import android.os.Process
import com.creationix.monkeyfist.core.Level
import com.creationix.monkeyfist.core.generateCode
import com.creationix.monkeyfist.core.parseCode
import java.util.concurrent.Executors
import java.util.concurrent.Future

class LevelStore {
    private val worker = Executors.newSingleThreadExecutor { r ->
        Thread({
            Process.setThreadPriority(Process.THREAD_PRIORITY_BACKGROUND)
            r.run()
        }, "level-weaver")
    }
    private val main = Handler(Looper.getMainLooper())
    private val cache = HashMap<String, Future<Level?>>()

    /** Milliseconds the last level took to weave (shown nowhere; for the report). */
    @Volatile var lastMillis = 0L

    private fun future(code: String, index: Int): Future<Level?> = synchronized(cache) {
        cache.getOrPut("$code/$index") {
            worker.submit<Level?> {
                val t0 = System.nanoTime()
                val l = try {
                    generateCode(code, index)
                } catch (_: Exception) {
                    null
                }
                lastMillis = (System.nanoTime() - t0) / 1_000_000
                l
            }
        }
    }

    /** Weave (or reuse) a level and hand it to [done] on the main thread. */
    fun get(code: String, index: Int, done: (Level?) -> Unit) {
        val f = future(code, index)
        if (f.isDone) {
            done(f.get())
            return
        }
        Thread {
            val l = try {
                f.get()
            } catch (_: Exception) {
                null
            }
            if (l == null) synchronized(cache) { cache.remove("$code/$index") }
            main.post { done(l) }
        }.start()
    }

    /** Start weaving a level in the background without waiting for it. */
    fun prefetch(code: String, index: Int) {
        val o = parseCode(code) ?: return
        if (index >= 0 && index < o.count) future(code, index)
    }
}
