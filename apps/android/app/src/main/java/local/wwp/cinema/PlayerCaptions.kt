package local.wwp.cinema

import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.widget.*
import androidx.media3.common.C
import androidx.media3.common.Player
import androidx.media3.common.Tracks
import android.content.SharedPreferences
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.text.CueGroup
import androidx.media3.exoplayer.ExoPlayer
import java.util.Locale
import java.io.InputStream
import java.util.concurrent.Executors

/** Owned by a single playback window, including any decoder fallback. */
internal class PlayerCaptions(private val activity: Activity, private val sample: String?,
                              private val prefs: SharedPreferences, id: String?) {
    companion object { const val REQUEST = 21 }

    private val key = id?.let { "subtitle:$it" }
    private var pending = key?.let { prefs.getString(it, null) }
    private fun remember(value: String?) {
        pending = null
        key?.let { prefs.edit().putString(it, value).apply() }
    }

    private data class Option(val group: Tracks.Group, val index: Int, val signature: String)

    private fun options(tracks: Tracks): List<Option> = buildList {
        for (group in tracks.groups) {
            if (group.type != C.TRACK_TYPE_TEXT) continue
            for (index in 0 until group.length) {
                if (!group.isTrackSupported(index)) continue
                val format = group.getTrackFormat(index)
                if (format.sampleMimeType in listOf("application/pgs", "application/dvbsubs", "application/vobsub")) continue
                val forced = format.selectionFlags and C.SELECTION_FLAG_FORCED
                val signature = org.json.JSONArray(listOf(format.language, forced, format.roleFlags, format.label)).toString()
                add(Option(group, index, signature))
            }
        }
    }

    private fun List<Option>.identity(option: Option): String {
        val matches = filter { it.signature == option.signature }
        return "${matches.size}:${matches.indexOf(option)}:${option.signature}"
    }

    private fun activate(player: ExoPlayer, option: Option) {
        enabled = false
        embedded = true
        display("")
        refresh()
        player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
            .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, false)
            .setOverrideForType(TrackSelectionOverride(option.group.mediaTrackGroup, option.index)).build()
    }

    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private var request: CancellationSignal? = null
    private var track: SubtitleTrack? = null
    private var enabled = false
    private var embedded = false
    private var offset = 0L
    private var resume = false
    private var engine: ExoPlayer? = null
    private lateinit var label: TextView
    private lateinit var button: Button
    private var menu: PopupMenu? = null
    var choosing = false
        private set

    private fun dp(n: Int) = (n * activity.resources.displayMetrics.density).toInt()

    fun attach(player: ExoPlayer, frame: FrameLayout, controls: View, trigger: Button) {
        if (embedded) pending = key?.let { prefs.getString(it, null) }
        engine = player
        button = trigger
        embedded = false
        player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
            .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true).build()
        player.addListener(object : Player.Listener {
            override fun onTracksChanged(tracks: Tracks) {
                val saved = pending ?: return
                if (engine !== player || enabled) return
                val available = options(tracks)
                val match = available.firstOrNull { available.identity(it) == saved } ?: return
                pending = null
                activate(player, match)
            }
            override fun onCues(cueGroup: CueGroup) {
                if (engine === player && embedded) {
                    display(cueGroup.cues.mapNotNull { it.text }.joinToString("\n"))
                }
            }
        })
        label = TextView(activity).apply {
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
            textSize = if (resources.configuration.smallestScreenWidthDp >= 600) 22f else 17f
            setPadding(dp(10), dp(4), dp(10), dp(4))
            background = GradientDrawable().apply {
                cornerRadius = dp(7).toFloat()
                setColor(0xBC000000.toInt())
            }
            visibility = View.GONE
        }
        frame.addView(label, FrameLayout.LayoutParams(-2, -2, Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL).apply {
            setMargins(dp(16), 0, dp(16), 0)
        })
        frame.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
            if (engine === player) position(frame, controls)
        }
        refresh()
    }

    fun position(frame: FrameLayout, controls: View) {
        val height = frame.height - frame.paddingTop - frame.paddingBottom
        val video = frame.getChildAt(0)
        val letterbox = (height - video.height) / 2
        val bottom = maxOf(if (controls.visibility == View.VISIBLE) controls.height else 0,
            letterbox - label.measuredHeight) + dp(12)
        val params = label.layoutParams as FrameLayout.LayoutParams
        if (params.bottomMargin != bottom) {
            params.bottomMargin = bottom
            label.layoutParams = params
        }
    }

    private fun display(value: String) {
        if (label.text != value) label.text = value
        label.visibility = if (value.isEmpty()) View.GONE else View.VISIBLE
    }

    private fun disableEmbedded(player: ExoPlayer) {
        embedded = false
        player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
            .clearOverridesOfType(C.TRACK_TYPE_TEXT).setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true).build()
    }

    private val tick = object : Runnable {
        override fun run() {
            val player = engine ?: return
            val value = if (enabled) track?.textAt(player.currentPosition - offset).orEmpty() else ""
            display(value)
            if (enabled) main.postDelayed(this, 100)
        }
    }

    private fun refresh() {
        button.text = if (enabled || embedded) "字幕 ✓" else "字幕"
        button.isEnabled = request == null
        main.removeCallbacks(tick)
        if (!embedded) tick.run()
    }

    fun show() {
        val player = engine ?: return
        if (request != null || choosing) return
        val popup = PopupMenu(activity, button)
        menu = popup
        fun item(title: String, action: () -> Unit) {
            popup.menu.add(title).setOnMenuItemClickListener { action(); true }
        }
        val available = options(player.currentTracks)
        for ((number, option) in available.withIndex()) {
            val (group, index) = option
            val format = group.getTrackFormat(index)
            val language = format.language?.takeUnless { it == "und" }?.let {
                Locale.forLanguageTag(it).getDisplayLanguage(Locale.SIMPLIFIED_CHINESE)
            }
            val title = listOfNotNull(language, format.label).filter(String::isNotBlank).distinct().joinToString(" · ")
            val prefix = if (format.selectionFlags and C.SELECTION_FLAG_FORCED != 0) "仅强制字幕" else "字幕轨"
            val name = "$prefix ${number + 1}" + if (title.isBlank()) "" else " · $title"
            item(name + if (embedded && group.isTrackSelected(index)) " ✓" else "") {
                if (player !== engine || group !in player.currentTracks.groups) return@item
                if (embedded && group.isTrackSelected(index)) return@item
                remember(available.identity(option))
                activate(player, option)
            }
        }
        if (embedded) item("关闭片内字幕") {
            if (engine !== player) return@item
            remember(null)
            disableEmbedded(player)
            refresh()
        }
        item("从文件载入字幕…") { choose() }
        if (sample != null) item("样片双语字幕") { load { activity.assets.open(sample) } }
        if (track != null) {
            item(if (enabled) "关闭字幕" else "显示字幕") {
                if (!enabled) { remember(null); disableEmbedded(player) }
                enabled = !enabled
                refresh()
            }
            if (enabled) {
                popup.menu.add("字幕偏移 %+.1f 秒".format(offset / 1000.0)).isEnabled = false
                item("提前 0.5 秒") { offset -= 500; refresh() }
                item("延后 0.5 秒") { offset += 500; refresh() }
                item("恢复原时间") { offset = 0; refresh() }
            }
        }
        popup.setOnDismissListener { if (menu === it) menu = null }
        popup.show()
    }

    private fun choose() {
        val player = engine ?: return
        resume = player.playWhenReady
        player.pause()
        choosing = true
        try {
            // Some providers classify SRT or WebVTT as binary data.
            activity.startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                type = "*/*"
                addCategory(Intent.CATEGORY_OPENABLE)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }, REQUEST)
        } catch (_: android.content.ActivityNotFoundException) {
            choosing = false
            Toast.makeText(activity, "未找到系统文件选择器", Toast.LENGTH_LONG).show()
            restore()
        }
    }

    fun selected(uri: Uri?) {
        if (!choosing) return
        choosing = false
        if (uri?.scheme != "content") { restore(); return }
        val resolver = activity.contentResolver
        load { signal ->
            requireNotNull(resolver.openAssetFileDescriptor(uri, "r", signal)).createInputStream()
        }
    }

    private fun load(open: (CancellationSignal) -> InputStream) {
        val signal = CancellationSignal()
        request = signal
        button.isEnabled = false
        worker.execute {
            val result = try { open(signal).use { SubtitleTrack.read(it) } } catch (_: Exception) { null }
            main.post {
                if (request !== signal || engine == null) return@post
                request = null
                if (result != null) {
                    remember(null)
                    engine?.let { disableEmbedded(it) }
                    track = result
                    offset = 0
                    enabled = true
                } else Toast.makeText(activity, "无法读取字幕，请选择 8 MB 内的 SRT 或 WebVTT 文件", Toast.LENGTH_LONG).show()
                refresh()
                restore()
            }
        }
    }

    private fun restore() {
        if (resume) engine?.play()
        resume = false
    }

    fun cancelResume() { resume = false }
    fun background() { if (!choosing) cancelResume() }

    fun close() {
        request?.cancel()
        request = null
        menu?.dismiss()
        worker.shutdownNow()
        main.removeCallbacksAndMessages(null)
        engine = null
        track = null
        choosing = false
        resume = false
    }
}
