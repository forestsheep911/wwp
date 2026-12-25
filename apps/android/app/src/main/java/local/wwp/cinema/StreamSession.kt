package local.wwp.cinema

import android.os.Handler
import android.os.Looper
import java.util.concurrent.Executor

internal class StreamSession(
    private val client: CatalogClient,
    private val worker: Executor,
    private val key: String,
    private val allowRetry: Boolean,
    private val waiting: (Long) -> Unit,
    private val ready: (MediaGrant) -> Unit,
    private val failed: (Throwable) -> Unit
) {
    private val main = Handler(Looper.getMainLooper())
    @Volatile private var cancelled = false

    @Volatile private var connection: java.net.HttpURLConnection? = null

    fun begin() {
        val start = android.os.SystemClock.elapsedRealtime()
        val tick = object : Runnable {
            override fun run() {
                if (cancelled) return
                waiting((android.os.SystemClock.elapsedRealtime() - start) / 1000)
                main.postDelayed(this, 1000)
            }
        }
        main.postDelayed(tick, 5000)
        request(tick, allowRetry)
    }

    private fun request(tick: Runnable, retry: Boolean) {
        worker.execute {
            if (cancelled) return@execute
            val result = runCatching {
                client.direct(key) {
                    connection = it
                    if (cancelled) throw java.util.concurrent.CancellationException()
                }
            }
            connection = null
            main.post {
                if (cancelled) return@post
                if (retry && result.exceptionOrNull() is CatalogClient.InterruptedGrant) {
                    main.postDelayed({ if (!cancelled) request(tick, false) }, 1000)
                } else {
                    main.removeCallbacks(tick)
                    result.fold(ready, failed)
                }
            }
        }
    }

    fun stop() {
        cancelled = true
        main.removeCallbacksAndMessages(null)
        connection?.let { active ->
            kotlin.concurrent.thread(name = "WWP-cancel", isDaemon = true) {
                runCatching { active.disconnect() }
            }
        }
    }
}
