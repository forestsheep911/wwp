package local.wwp.cinema

import kotlin.math.abs
import kotlin.math.roundToLong

internal object SwipeSeek {
    const val defaultMinutes = 36
    val choices = listOf(10, 20, defaultMinutes)
    fun minutes(value: Int) = if (value in choices) value else defaultMinutes

    // Match PlaybackSwipe on iOS. Use dp for finger travel and milliseconds for Media3.
    fun offsetMs(dx: Double, width: Double, duration: Long, limitMinutes: Int = defaultMinutes): Long {
        if (width <= 0 || duration <= 0 || abs(dx) <= 20) return 0
        val fraction = abs(dx) / width * minOf(1.0, (abs(dx) - 20) / 12)
        val ramp = minOf(1.0, fraction * 2)
        val blend = ramp * ramp * (3 - 2 * ramp)
        val seconds = duration / 1000.0
        val full = minOf(seconds, 180.0)
        val fine = minOf(full, 45.0)
        val base = fraction * (fine + (full - fine) * blend)
        val span = minOf(seconds * 0.6, minutes(limitMinutes) * 60.0)
        val acceleration = maxOf(0.0, (fraction - 0.1) / 0.75)
        val extra = maxOf(0.0, span - 0.85 * full)
        val offset = (minOf(span, base + extra * acceleration * acceleration) * 1000).roundToLong()
        return if (dx < 0) -offset else offset
    }

    fun distance(ms: Long): String {
        if (ms < 1000) return "不到 1 秒"
        val total = (ms / 1000.0).roundToLong()
        if (total < 60) return "$total 秒"
        val minutes = "${total / 60} 分钟"
        return if (total % 60 == 0L) minutes else "$minutes ${total % 60} 秒"
    }
}
