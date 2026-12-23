package local.wwp.cinema

import android.app.Activity
import android.media.AudioManager
import android.provider.Settings
import android.view.MotionEvent
import android.view.View
import androidx.media3.common.Player
import kotlin.math.abs
import kotlin.math.roundToInt

internal class PlaybackVolume(activity: Activity) {
    private val audio = activity.getSystemService(AudioManager::class.java)
    private val stream = AudioManager.STREAM_MUSIC
    private val maximum get() = audio.getStreamMaxVolume(stream).coerceAtLeast(1)
    private val minimum get() = audio.getStreamMinVolume(stream)
    val current get() = audio.getStreamVolume(stream) / maximum.toFloat()
    val fixed get() = audio.isVolumeFixed

    companion object {
        // Retain only the user's pre-mute level across episode changes.
        private var beforeMute = 0f
    }

    fun muted(): Boolean {
        if (fixed) return false
        if (current == 0f) return true
        beforeMute = 0f
        return false
    }

    fun adjust(initial: Float, value: Float): Float {
        if (fixed) return current
        val target = (value * maximum).roundToInt().coerceIn(minimum, maximum)
        if (target != audio.getStreamVolume(stream)) {
            try {
                audio.setStreamVolume(stream, target, 0)
            } catch (_: SecurityException) {
                // System policy can prevent volume changes.
                return current
            }
        }
        val actual = current
        if (actual > 0f) beforeMute = 0f else if (initial > 0f) beforeMute = initial
        return actual
    }

    fun step(up: Boolean): Boolean {
        if (fixed) return false
        val direction = if (up) AudioManager.ADJUST_RAISE else AudioManager.ADJUST_LOWER
        return try {
            audio.adjustStreamVolume(stream, direction, AudioManager.FLAG_SHOW_UI)
            beforeMute = 0f
            true
        } catch (_: SecurityException) {
            false
        }
    }

    fun unmute() {
        if (current == 0f) adjust(0f, maxOf(beforeMute, 1f / maximum))
    }
}

internal class PlaybackSwipes(
    private val activity: Activity,
    private val player: Player,
    private val clock: (Long) -> String,
    private val volume: PlaybackVolume,
    private val limitMinutes: () -> Int,
    private val feedback: (String) -> Unit
) {
    private enum class Mode { LIGHT, VOLUME, SEEK }
    private var mode: Mode? = null
    private val density = activity.resources.displayMetrics.density
    private var origin = 0L
    private var duration = 0L
    private var level = 0f
    private var originalBrightness: Float? = null
    private var tracking = false
    private var x = 0f
    private var y = 0f
    private var width = 0
    private var height = 0

    fun cancel() {
        tracking = false
        mode = null
    }

    fun restore() {
        cancel()
        originalBrightness?.let { setLight(it) }
        originalBrightness = null
    }

    private fun setLight(value: Float) {
        val window = activity.window
        window.attributes = window.attributes.apply { screenBrightness = value }
    }

    fun touch(view: View, event: MotionEvent, enabled: Boolean): Boolean {
        val action = event.actionMasked
        if (action == MotionEvent.ACTION_DOWN) {
            cancel()
            width = view.width - view.paddingLeft - view.paddingRight
            height = view.height - view.paddingTop - view.paddingBottom
            x = event.x
            y = event.y
            val edge = 12 * density
            tracking = enabled && x - view.paddingLeft in edge..(width - edge) &&
                y - view.paddingTop in edge..(height - edge)
            return false
        }
        if (!tracking) return false
        if (!enabled || event.pointerCount != 1 || action == MotionEvent.ACTION_CANCEL ||
            view.width - view.paddingLeft - view.paddingRight != width ||
            view.height - view.paddingTop - view.paddingBottom != height) {
            cancel()
            return false
        }
        val dx = event.x - x
        val dy = event.y - y
        val released = action == MotionEvent.ACTION_UP
        if (mode == null) {
            if (released) { cancel(); return false }
            if (maxOf(abs(dx), abs(dy)) < 14 * density) return false
            if (abs(dx) > abs(dy) * 1.2f) {
                duration = player.duration
                if (duration <= 0 || !player.isCurrentMediaItemSeekable) return false
                origin = player.currentPosition
                mode = Mode.SEEK
            } else if (abs(dy) > abs(dx) * 1.2f) {
                if (x - view.paddingLeft < width / 2f) {
                    val current = activity.window.attributes.screenBrightness
                    if (originalBrightness == null) originalBrightness = current
                    level = if (current >= 0) current else Settings.System.getInt(
                        activity.contentResolver, Settings.System.SCREEN_BRIGHTNESS, 128
                    ) / 255f
                    mode = Mode.LIGHT
                } else {
                    level = volume.current
                    mode = Mode.VOLUME
                }
            } else return false
        }
        when (mode) {
            Mode.LIGHT, Mode.VOLUME -> {
                val light = mode == Mode.LIGHT
                val adjusted = (level - dy / (height * 0.65f)).coerceIn(if (light) 0.03f else 0f, 1f)
                val value = if (adjusted < 0.005f) 0f else adjusted
                if (light) {
                    setLight(value)
                    feedback("亮度 " + (value * 100).roundToInt() + "%")
                } else if (volume.fixed) {
                    feedback("系统音量固定")
                } else {
                    val actual = volume.adjust(level, value)
                    feedback("音量 " + (actual * 100).roundToInt() + "%")
                }
            }
            Mode.SEEK -> {
                if (abs(dx) <= 20 * density) {
                    feedback(if (released) "已取消跳转" else "松手取消")
                } else {
                    val delta = SwipeSeek.offsetMs(dx.toDouble() / density, view.width.toDouble() / density, duration, limitMinutes())
                    val target = if (dx > 0) maxOf(origin, minOf(duration - 100, origin + delta))
                        else maxOf(0L, origin + delta)
                    val distance = SwipeSeek.distance(abs(target - origin))
                    feedback((if (dx > 0) "快进 " else "后退 ") + distance +
                        "\n" + clock(target) + " / " + clock(duration))
                    if (released && target != origin && player.isCurrentMediaItemSeekable && player.duration == duration)
                        player.seekTo(target)
                }
            }
            null -> return false
        }
        if (released) cancel()
        return true
    }
}
