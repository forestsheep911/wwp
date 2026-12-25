package local.wwp.cinema

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioManager
import android.app.AlertDialog
import android.graphics.*
import android.graphics.drawable.GradientDrawable
import android.os.*
import android.view.*
import android.widget.*
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.Tracks
import java.util.Locale
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.VideoSize
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.mediacodec.MediaCodecSelector

internal class LocalQueue(
    val titles: List<String>,
    initial: Int,
    private val play: (Int, LocalQueue) -> Unit
) {
    var index = initial
        private set
    var auto = false
    var speed = 1f

    fun select(target: Int): Boolean {
        if (target !in titles.indices || target == index) return false
        index = target
        play(target, this)
        return true
    }
}

internal enum class PlayerFailure(val message: String) {
    EXPIRED("影片地址已过期，请重试"),
    LOAD_TIMEOUT("影片载入超时，请检查网络后重试"),
    SEEK_TIMEOUT("定位播放进度超时，请检查网络后重试"),
    BUFFER_TIMEOUT("影片缓冲超时，请检查网络后重试"),
    INTERRUPTED("播放中断，请检查网络或影片格式")
}

internal class MoviePlayer(
    private val activity: Activity,
    private val title: String,
    private val prepare: (ExoPlayer, Long) -> Unit,
    private val remember: (Long, Long) -> Unit,
    private val onReturn: () -> Unit,
    private val onFailure: ((PlayerFailure, Long?) -> Unit)? = null,
    private val onEnded: (() -> Unit)? = null,
    private val onNext: ((Long) -> (() -> Unit)?)? = null,
    private val onPick: ((() -> Unit) -> Unit)? = null,
    private val autoplay: kotlin.reflect.KMutableProperty0<Boolean>? = null,
    captionPrefs: android.content.SharedPreferences,
    captionId: String?,
    sample: String? = null,
    private val minimumProgressMs: Long = 0,
    private val chapters: List<Chapter> = emptyList(),
    private val episodeTitle: ((Long) -> String?)? = null,
    private val queue: LocalQueue? = null,
    private val bookmarks: LocalBookmarks? = null,
    private val receivedBytes: () -> Long = { 0L }
) {
    private val mediaVolume = PlaybackVolume(activity)
    private var previousVolumeStream: Int? = null
    private var swipes: PlaybackSwipes? = null
    private var unlockControls: (() -> Unit)? = null

    fun unlockIfNeeded(): Boolean {
        val unlock = unlockControls ?: return false
        unlock()
        return true
    }

    private val gesturesPrefs = activity.getSharedPreferences("playbackGestures", android.content.Context.MODE_PRIVATE)
    private var swipeMinutes = SwipeSeek.minutes(gesturesPrefs.getInt("swipeLimitMinutes", SwipeSeek.defaultMinutes))

    private fun showSwipeLimit(engine: ExoPlayer) {
        val choices = SwipeSeek.choices
        showPanel(engine, AlertDialog.Builder(activity)
            .setTitle("单次横滑上限")
            .setSingleChoiceItems(choices.map { "$it 分钟" }.toTypedArray(), choices.indexOf(swipeMinutes)) { dialog, index ->
                if (player === engine) {
                    swipeMinutes = choices[index]
                    gesturesPrefs.edit().putInt("swipeLimitMinutes", swipeMinutes).apply()
                }
                dialog.dismiss()
            })
    }

    private var speedDialog: AlertDialog? = null
    private val speeds = listOf(0.5f, 0.75f, 1f, 1.25f, 1.5f, 1.75f, 2f)
    private var speed = queue?.speed ?: 1f
    private fun speedTitle(value: Float) = value.toString().removeSuffix(".0") + "×"

    private fun changeSpeed(engine: ExoPlayer, value: Float) {
        if (engine !== player || value !in speeds) return
        queue?.speed = value
        speed = value
        engine.setPlaybackSpeed(value)
    }

    private fun showSpeed(engine: ExoPlayer) {
        val labels = speeds.map { if (it == 1f) "正常速度" else speedTitle(it) }
        speedDialog = AlertDialog.Builder(activity)
            .setTitle("播放速度")
            .setNeutralButton("横滑上限 · ${swipeMinutes} 分钟") { _, _ -> showSwipeLimit(engine) }
            .setSingleChoiceItems(labels.toTypedArray(), speeds.indexOf(speed)) { dialog, index ->
                changeSpeed(engine, speeds[index])
                dialog.dismiss()
            }
            .setNegativeButton("取消", null)
            .setOnDismissListener { if (speedDialog === it) speedDialog = null }
            .show()
    }

    private var panelDialog: AlertDialog? = null
    // Media3 pauses active playback. Also revoke any resume queued by a dialog
    // or an external caption picker while the player is already paused.
    private var audioReceiver: BroadcastReceiver? = null

    private fun watchOutput(engine: ExoPlayer) {
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                if (player !== engine) return
                resumeAfterPanel = false
                captions.cancelResume()
                engine.pause()
                Toast.makeText(activity, "音频设备已断开，点播放继续", Toast.LENGTH_SHORT).show()
            }
        }
        val filter = IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY)
        if (BuildConfig.CATALOG_TEST) {
            filter.addAction("local.wwp.cinema.fixture.DISCONNECT")
            activity.registerReceiver(receiver, filter, android.Manifest.permission.DUMP, null, Context.RECEIVER_EXPORTED)
        } else if (Build.VERSION.SDK_INT >= 33) {
            activity.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            activity.registerReceiver(receiver, filter)
        }
        audioReceiver = receiver
    }

    private var resumeAfterPanel = false

    private fun showQueue(engine: ExoPlayer, session: LocalQueue) {
        val auto = CheckBox(activity).apply {
            text = "播完自动播放下一部"
            isChecked = session.auto
            setOnCheckedChangeListener { _, checked -> session.auto = checked }
        }
        val header = column().apply {
            setPadding(dp(20), dp(10), dp(16), 0)
            addView(text("播放列表", 18f))
            addView(auto)
        }
        showPanel(engine, AlertDialog.Builder(activity)
            .setCustomTitle(header)
            .setSingleChoiceItems(session.titles.toTypedArray(), session.index) { dialog, index ->
                dialog.dismiss()
                if (player === engine) session.select(index)
            }
        )
    }

    private fun showPanel(engine: ExoPlayer, builder: AlertDialog.Builder) {
        if (player !== engine || panelDialog != null || unlockControls != null) return
        resumeAfterPanel = engine.playWhenReady && engine.playbackState != Player.STATE_ENDED
        engine.pause()
        panelDialog = builder.setNegativeButton("关闭", null)
            .setOnDismissListener {
                if (panelDialog === it) {
                    panelDialog = null
                    if (resumeAfterPanel && player === engine) engine.play()
                }
            }
            .show()
    }

    private fun timeTarget(value: String, duration: Long): Long? {
        val fields = value.trim().replace('：', ':').split(':')
        if (duration <= 0 || fields.size > 3) return null
        var seconds = 0L
        for ((index, field) in fields.withIndex()) {
            if (field.any { it !in '0'..'9' }) return null
            val part = field.toLongOrNull() ?: return null
            if (index > 0 && (field.length > 2 || part >= 60)) return null
            seconds = seconds * 60 + part
            if (seconds > duration / 1000) return null
        }
        return (seconds * 1000).takeIf { it < duration }
    }

    private fun showTime(engine: ExoPlayer) {
        if (engine !== player || panelDialog != null || unlockControls != null ||
            engine.duration <= 0 || engine.playerError != null) return
        val input = EditText(activity).apply {
            hint = "秒数、分:秒或时:分:秒"
            contentDescription = "目标时间"
            setSingleLine()
            imeOptions = android.view.inputmethod.EditorInfo.IME_ACTION_GO
            setRawInputType(android.text.InputType.TYPE_CLASS_DATETIME or android.text.InputType.TYPE_DATETIME_VARIATION_TIME)
        }
        val warning = TextView(activity).apply {
            text = "请检查格式，时间须早于片尾"
            accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
            visibility = View.GONE
        }
        val form = column().apply {
            setPadding(dp(20), dp(4), dp(20), 0)
            addView(input, LinearLayout.LayoutParams(-1, -2))
            addView(warning)
        }
        showPanel(engine, AlertDialog.Builder(activity)
            .setTitle("跳到指定时间 · " + clock(engine.duration))
            .setView(form).setPositiveButton("跳转", null))
        val dialog = panelDialog ?: return
        fun submit() {
            if (player !== engine || panelDialog !== dialog) return
            val target = timeTarget(input.text.toString(), engine.duration)
            if (target == null) {
                warning.visibility = View.VISIBLE
                return
            }
            engine.seekTo(target)
            dialog.dismiss()
        }
        input.addTextChangedListener(object : android.text.TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {}
            override fun afterTextChanged(s: android.text.Editable?) { warning.visibility = View.GONE }
        })
        dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener { submit() }
        input.setOnEditorActionListener { _, action, event ->
            if (action == android.view.inputmethod.EditorInfo.IME_ACTION_GO ||
                (event?.keyCode == KeyEvent.KEYCODE_ENTER && event.action == KeyEvent.ACTION_DOWN)) {
                submit()
                true
            } else false
        }
        input.requestFocus()
        dialog.window?.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_VISIBLE)
    }

    private fun addBookmark(engine: ExoPlayer, marks: LocalBookmarks): String {
        val time = engine.currentPosition
        if (engine !== player || time !in 0 until engine.duration || engine.playerError != null)
            return "当前位置不可用"
        val added = marks.add(time / 1000)
        return (if (added) "已添加 · " else "已有书签 · ") + clock(time)
    }

    private fun showBookmarks(engine: ExoPlayer, marks: LocalBookmarks) {
        val status = text(title, 14f).apply {
            maxLines = 1
            ellipsize = android.text.TextUtils.TruncateAt.MIDDLE
            accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        }
        val rows = column().apply { setPadding(dp(16), 0, dp(16), dp(4)) }
        fun refresh() {
            rows.removeAllViews()
            val times = marks.times()
            if (times.isEmpty()) rows.addView(text("这部影片还没有书签", 15f))
            for (second in times) {
                val stamp = clock(second * 1000)
                rows.addView(row().apply {
                    setPadding(0, dp(3), 0, dp(3))
                    addView(action(stamp) {
                        if (player === engine && second * 1000 < engine.duration) {
                            engine.seekTo(second * 1000)
                            panelDialog?.dismiss()
                        } else status.text = "书签已超出影片时长"
                    }.apply {
                        contentDescription = "跳到 " + stamp
                        setTextColor(mint)
                    }, LinearLayout.LayoutParams(0, -2, 1f).apply { marginEnd = dp(8) })
                    addView(action("删除") {
                        marks.remove(second)
                        status.text = "已删除 · " + stamp
                        refresh()
                    }.apply { contentDescription = "删除书签 " + stamp })
                })
            }
        }
        refresh()
        val header = column().apply {
            setPadding(dp(16), dp(14), dp(16), 0)
            addView(row().apply {
                addView(text("时间书签", 18f), LinearLayout.LayoutParams(0, -2, 1f))
                addView(action("添加当前位置", true) {
                    status.text = addBookmark(engine, marks)
                    refresh()
                })
            })
            addView(status)
        }
        showPanel(engine, AlertDialog.Builder(activity).setCustomTitle(header)
            .setView(ScrollView(activity).apply { addView(rows) }))
    }

    private var audioDialog: AlertDialog? = null
    private var chapterDialog: AlertDialog? = null
    val captions = PlayerCaptions(activity, sample, captionPrefs, captionId)
    private val main = Handler(Looper.getMainLooper())
    private var player: ExoPlayer? = null
    private var video: SurfaceView? = null
    private var ratio = 16f / 9
    private var lastSave = -1L
    private var rewoundToStart = false
    private var playbackStarted = false
    private val mint = Color.rgb(74, 232, 193)
    private val ink = Color.rgb(11, 16, 22)
    private fun dp(n: Int) = (n * activity.resources.displayMetrics.density).toInt()
    private fun clock(ms: Long): String {
        val s = ms.coerceAtLeast(0) / 1000
        return if (s >= 3600) "%d:%02d:%02d".format(s / 3600, s / 60 % 60, s % 60)
        else "%02d:%02d".format(s / 60, s % 60)
    }
    private fun text(value: String, size: Float) = TextView(activity).apply {
        text = value; textSize = size; setTextColor(Color.WHITE)
        setTypeface(null, Typeface.BOLD)
        setPadding(dp(8), dp(10), dp(8), dp(10))
    }
    private fun action(value: String, primary: Boolean = false, run: () -> Unit) =
        Button(activity).apply {
            text = value; isAllCaps = false; minWidth = dp(44)
            setTextColor(if (primary) ink else Color.WHITE)
            setPadding(dp(14), dp(6), dp(14), dp(6))
            background = GradientDrawable().apply {
                cornerRadius = dp(26).toFloat()
                setColor(if (primary) mint else Color.rgb(37, 46, 57))
            }
            setOnClickListener { run() }
        }
    private fun row() = LinearLayout(activity).apply { gravity = Gravity.CENTER_VERTICAL }
    private fun column() = LinearLayout(activity).apply { orientation = LinearLayout.VERTICAL }
    private fun display(view: View) {
        view.setBackgroundColor(ink)
        if (Build.VERSION.SDK_INT >= 30) {
            view.setOnApplyWindowInsetsListener { v, insets ->
                val p = insets.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout())
                v.setPadding(p.left, p.top, p.right, p.bottom)
                insets
            }
        }
        activity.currentFocus?.clearFocus()
        activity.getSystemService(android.view.inputmethod.InputMethodManager::class.java)
            .hideSoftInputFromWindow(activity.window.decorView.windowToken, 0)
        view.isFocusableInTouchMode = true
        activity.setContentView(view)
        view.requestFocus()
    }

    private data class AudioChoice(val group: Tracks.Group, val index: Int) {
        val title: String get() {
            val format = group.getTrackFormat(index)
            val language = format.language?.takeUnless { it == "und" }?.let {
                Locale.forLanguageTag(it).getDisplayLanguage(Locale.SIMPLIFIED_CHINESE)
            }
            return listOfNotNull(language, format.label).filter { it.isNotBlank() }.distinct().joinToString(" · ")
        }
    }

    private fun audioChoices(tracks: Tracks): List<AudioChoice> = tracks.groups
        .filter { it.type == C.TRACK_TYPE_AUDIO }
        .flatMap { group ->
            (0 until group.length).filter { group.isTrackSupported(it) }.map { AudioChoice(group, it) }
        }

    private fun showAudio(engine: ExoPlayer) {
        val choices = audioChoices(engine.currentTracks)
        if (choices.size < 2) return
        val names = choices.mapIndexed { i, track ->
            "音轨 ${i + 1}" + track.title.let { if (it.isBlank()) "" else " · $it" }
        }
        val current = choices.indexOfFirst { it.group.isTrackSelected(it.index) }
        audioDialog = AlertDialog.Builder(activity)
            .setTitle("音轨")
            .setSingleChoiceItems(names.toTypedArray(), current) { dialog, index ->
                val choice = choices[index]
                if (player === engine && engine.currentTracks.groups.contains(choice.group)) {
                    val override = TrackSelectionOverride(choice.group.mediaTrackGroup, choice.index)
                    engine.trackSelectionParameters = engine.trackSelectionParameters.buildUpon()
                        .setOverrideForType(override).build()
                }
                dialog.dismiss()
            }
            .setNeutralButton("恢复自动选择") { _, _ ->
                if (player === engine) engine.trackSelectionParameters = engine.trackSelectionParameters
                    .buildUpon().clearOverridesOfType(C.TRACK_TYPE_AUDIO).build()
            }
            .setNegativeButton("取消", null)
            .setOnDismissListener { if (audioDialog === it) audioDialog = null }
            .show()
    }

    fun start(start: Long, software: Boolean = false, bookmarkMs: Long? = null, playWhenReady: Boolean = true): Unit = with(activity) {
        val renderers = DefaultRenderersFactory(this).setEnableDecoderFallback(true)
        if (software) {
            renderers.setMediaCodecSelector { mime, secure, tunnel ->
                val codecs = MediaCodecSelector.DEFAULT.getDecoderInfos(mime, secure, tunnel)
                if (mime.startsWith("video/")) codecs.filter { it.softwareOnly } else codecs
            }
        }
        val engine = ExoPlayer.Builder(this, renderers).build()
        player = engine
        previousVolumeStream = volumeControlStream
        volumeControlStream = android.media.AudioManager.STREAM_MUSIC
        engine.setAudioAttributes(AudioAttributes.DEFAULT, true)
        engine.setHandleAudioBecomingNoisy(true)
        watchOutput(engine)
        val frame = FrameLayout(this)
        video = SurfaceView(this).also { surface ->
            frame.addView(surface, FrameLayout.LayoutParams(-1, -1, Gravity.CENTER))
            engine.setVideoSurfaceView(surface)
        }
        frame.addOnLayoutChangeListener { view, _, _, _, _, _, _, _, _ ->
            fitVideo()
            if (Build.VERSION.SDK_INT >= 29) {
                // Reserve only the middle of the seek surface. The outer 12 dp still go to Back.
                val left = view.paddingLeft + dp(13)
                val right = view.width - view.paddingRight - dp(13)
                val top = maxOf(view.paddingTop, view.height / 2 - dp(96))
                val bottom = minOf(view.height - view.paddingBottom, view.height / 2 + dp(96))
                view.systemGestureExclusionRects = if (left < right && top < bottom)
                    listOf(Rect(left, top, right, bottom)) else emptyList()
            }
        }
        val returnButton = action("‹  返回") { onReturn() }
        frame.addView(returnButton, FrameLayout.LayoutParams(-2, -2, Gravity.TOP or Gravity.START))
        val status = text(clock(start) + " / --:--", 14f)
        val timeButton = action("跳转") { showTime(engine) }.apply { isEnabled = false }
        val controls = column().apply {
            setPadding(dp(12), 0, dp(12), dp(10))
            setBackgroundColor(0x99000000.toInt())
        }
        val speedButton = action(speedTitle(speed)) { showSpeed(engine) }
        val lockButton = action("锁定") {}.apply { contentDescription = "锁定播放控制" }
        controls.addView(row().apply {
            addView(status, LinearLayout.LayoutParams(0, -2, 1f))
            addView(timeButton)
            addView(lockButton, LinearLayout.LayoutParams(-2, -2).apply { marginEnd = dp(6) })
            addView(speedButton)
        })
        val bar = SeekBar(this).apply {
            max = 1000
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(b: SeekBar, value: Int, user: Boolean) {
                    if (user && engine.duration > 0) engine.seekTo(seekTarget(engine, engine.duration * value / 1000))
                }
                override fun onStartTrackingTouch(b: SeekBar) {}
                override fun onStopTrackingTouch(b: SeekBar) {}
            })
        }
        var nextButton: View? = null
        if (onNext != null || onPick != null) controls.addView(row().apply {
            addView(bar, LinearLayout.LayoutParams(0, -2, 1f))
            if (onPick != null) addView(action("选集") {
                if (player === engine && engine.playerError == null) {
                    resumeAfterPanel = engine.playWhenReady
                    engine.pause()
                    save()
                    onPick.invoke {
                        if (player === engine && resumeAfterPanel) engine.play()
                    }
                }
            })
            if (onNext != null) addView(action("下一集") {
                if (player === engine && engine.playerError == null) onNext.invoke(engine.currentPosition)?.invoke()
            }.apply {
                nextButton = this
                visibility = View.GONE
                contentDescription = "播放下一集，保留本集进度"
            })
        })
        else if (bookmarks == null) controls.addView(bar)
        else controls.addView(row().apply {
            addView(bar, LinearLayout.LayoutParams(0, -2, 1f))
            addView(action("书签") { showBookmarks(engine, bookmarks) }
                .apply { contentDescription = "时间书签" })
        })
        val toggle = action("暂停", true) { togglePlay(engine) }
        controls.addView(row().apply {
            gravity = Gravity.CENTER
            addView(action("−10 秒") { engine.seekTo((engine.currentPosition - 10000).coerceAtLeast(0)) })
            addView(toggle)
            addView(action("+10 秒") { if (engine.duration > 0) engine.seekTo(seekTarget(engine, engine.currentPosition + 10000)) })
            autoplay?.let { setting ->
                addView(CheckBox(activity).apply {
                    text = "连播"
                    contentDescription = "自动播放下一集"
                    isChecked = setting.get()
                    setTextColor(Color.WHITE)
                    buttonTintList = android.content.res.ColorStateList.valueOf(mint)
                    setOnCheckedChangeListener { _, enabled ->
                        if (player === engine) setting.set(enabled)
                    }
                })
            }
        })
        frame.addView(controls, FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM))
        val chapterButton = action("章节") {
            val entries = chapters.takeWhile { it.startMs < engine.duration }
            val labels = entries.map { it.display }.toTypedArray()
            val current = entries.indexOfLast { it.startMs <= engine.currentPosition + 350 }
            chapterDialog = AlertDialog.Builder(activity)
                .setTitle("章节")
                .setSingleChoiceItems(labels, current) { dialog, index ->
                    val target = entries[index].startMs
                    if (player === engine && target < engine.duration) engine.seekTo(target)
                    dialog.dismiss()
                }
                .setNegativeButton("取消", null)
                .setOnDismissListener { if (chapterDialog === it) chapterDialog = null }
                .show()
        }
        chapterButton.visibility = View.GONE
        val audioButton = action("音轨") { showAudio(engine) }.apply { visibility = View.GONE }
        val options = row().apply {
            queue?.let { session ->
                addView(action("列表 ${session.index + 1}/${session.titles.size}") {
                    showQueue(engine, session)
                }.apply {
                    setPadding(dp(8), 0, dp(8), 0)
                    isSingleLine = true
                })
            }
            addView(chapterButton)
            addView(audioButton, LinearLayout.LayoutParams(-2, -2).apply { marginStart = dp(6) })
        }
        frame.addView(options, FrameLayout.LayoutParams(-2, -2, Gravity.TOP or Gravity.CENTER_HORIZONTAL))
        val captionButton = action("字幕") { captions.show() }
        frame.addView(captionButton, FrameLayout.LayoutParams(-2, -2, Gravity.TOP or Gravity.END))
        captions.attach(engine, frame, controls, captionButton)
        val unmute = action("恢复声音", true) {
            if (player === engine && unlockControls == null) mediaVolume.unmute()
        }
        frame.addView(unmute, FrameLayout.LayoutParams(-2, -2, Gravity.TOP or Gravity.CENTER_HORIZONTAL)
            .apply { topMargin = dp(56) })
        fun showMuteState() {
            unmute.visibility = if (mediaVolume.muted() && unlockControls == null) View.VISIBLE else View.GONE
        }
        showMuteState()
        fun showControls(visible: Boolean) {
            val visibility = if (visible) View.VISIBLE else View.INVISIBLE
            controls.visibility = visibility
            returnButton.visibility = visibility
            captionButton.visibility = visibility
            options.visibility = visibility
            if (audioButton.visibility != View.GONE) audioButton.visibility = visibility
            if (chapterButton.visibility != View.GONE) chapterButton.visibility = visibility
            captions.position(frame, controls)
        }
        val unlock = action("解锁", true) { unlockIfNeeded() }.apply {
            contentDescription = "解锁播放控制"
            visibility = View.GONE
        }
        frame.addView(unlock, FrameLayout.LayoutParams(-2, -2, Gravity.CENTER_VERTICAL or Gravity.START)
            .apply { marginStart = dp(12) })
        val dim = Runnable { unlock.alpha = 0.5f }
        lockButton.setOnClickListener {
            if (player !== engine || engine.playerError != null) return@setOnClickListener
            swipes?.cancel()
            unmute.visibility = View.GONE
            showControls(false)
            unlock.visibility = View.VISIBLE
            unlock.alpha = 1f
            main.postDelayed(dim, 3000)
            unlockControls = {
                main.removeCallbacks(dim)
                unlockControls = null
                unlock.visibility = View.GONE
                showMuteState()
                showControls(true)
            }
        }
        frame.setOnClickListener {
            if (unlockControls == null) showControls(controls.visibility != View.VISIBLE)
            else {
                main.removeCallbacks(dim)
                unlock.alpha = 1f
                main.postDelayed(dim, 3000)
            }
        }
        fun notice() = text("", 17f).apply {
            setBackgroundColor(0xCF101820.toInt())
            setPadding(dp(12), dp(8), dp(12), dp(8))
            visibility = View.GONE
        }
        val rate = text("— KB/s", 14f).apply {
            typeface = Typeface.MONOSPACE
            maxLines = 1
            minWidth = paint.measureText("影片 ↓ 0000.0 MB/s").toInt() + paddingLeft + paddingRight
            gravity = Gravity.CENTER
            setShadowLayer(4f, 0f, 1f, Color.BLACK)
        }
        val waiting = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            visibility = View.GONE
            addView(FilmReel(activity), dp(60), dp(60))
            addView(rate, ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT)
        }
        var sampledAt = SystemClock.elapsedRealtime()
        var sampleBytes = receivedBytes()
        frame.addView(waiting, FrameLayout.LayoutParams(-2, -2, Gravity.CENTER))
        var pendingSeek: Long? = null
        fun timeoutFailure() = when {
            pendingSeek != null -> PlayerFailure.SEEK_TIMEOUT
            playbackStarted -> PlayerFailure.BUFFER_TIMEOUT
            start > 0 -> PlayerFailure.SEEK_TIMEOUT
            else -> PlayerFailure.LOAD_TIMEOUT
        }
        var bufferingSince = SystemClock.elapsedRealtime()
        val feedback = notice()
        frame.addView(feedback, FrameLayout.LayoutParams(-2, -2, Gravity.CENTER))
        val dismissFeedback = Runnable { feedback.visibility = View.GONE }
        val gestures = GestureDetector(this, object : GestureDetector.SimpleOnGestureListener() {
            override fun onDown(e: MotionEvent) = true

            override fun onSingleTapConfirmed(e: MotionEvent): Boolean {
                if (player === engine && frame.isAttachedToWindow) frame.performClick()
                return true
            }

            override fun onDoubleTap(e: MotionEvent): Boolean {
                if (player !== engine || !frame.isAttachedToWindow) return true
                if (unlockControls != null) return frame.performClick()
                if (engine.playerError != null) return true
                togglePlay(engine)
                waiting.visibility = View.GONE
                feedback.text = if (engine.playWhenReady) "继续播放" else "已暂停"
                feedback.visibility = View.VISIBLE
                main.removeCallbacks(dismissFeedback)
                main.postDelayed(dismissFeedback, 850)
                return true
            }
        })
        val drag = PlaybackSwipes(this, engine, ::clock, mediaVolume, { swipeMinutes }) { message ->
            feedback.text = message
            feedback.visibility = View.VISIBLE
            main.removeCallbacks(dismissFeedback)
            main.postDelayed(dismissFeedback, 1500)
        }
        swipes = drag
        frame.setOnTouchListener { view, event ->
            gestures.onTouchEvent(event)
            drag.touch(view, event, player === engine && unlockControls == null && engine.playerError == null)
            true
        }
        display(frame)
        engine.addListener(object : Player.Listener {
            override fun onPlaybackParametersChanged(parameters: androidx.media3.common.PlaybackParameters) {
                if (engine === player) speedButton.text = speedTitle(parameters.speed)
            }
            override fun onTracksChanged(tracks: Tracks) {
                if (player !== engine) return
                audioDialog?.dismiss()
                audioButton.visibility = if (audioChoices(tracks).size > 1) controls.visibility else View.GONE
            }
            private var checkingStart = bookmarkMs != null || (start > 0 && chapters.isNotEmpty())
            override fun onTimelineChanged(timeline: androidx.media3.common.Timeline, reason: Int) {
                timeButton.isEnabled = engine.duration > 0 && engine.playerError == null
                if (player === engine && checkingStart && engine.duration > 0 && !engine.isCurrentMediaItemDynamic) {
                    checkingStart = false
                    if (bookmarkMs != null && bookmarkMs >= engine.duration) {
                        val resume = start.takeIf { it in 0 until engine.duration } ?: 0L
                        engine.seekTo(resume)
                        Toast.makeText(activity, "书签已超出影片时长，已按原进度播放", Toast.LENGTH_LONG).show()
                    } else if (bookmarkMs == null && start >= engine.duration) engine.seekTo(0)
                }
            }
            private fun updateToggle() {
                // While buffering the button cancels pending playback, even though isPlaying is false.
                toggle.text = if (engine.playWhenReady && engine.playbackState != Player.STATE_ENDED) "暂停" else "播放"
            }
            override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
                if (player !== engine) return
                updateToggle()
                bufferingSince = SystemClock.elapsedRealtime()
                if (!playWhenReady) waiting.visibility = View.GONE
            }
            override fun onPlaybackStateChanged(state: Int) {
                if (player !== engine) return
                updateToggle()
                if (state == Player.STATE_BUFFERING) bufferingSince = SystemClock.elapsedRealtime()
                else waiting.visibility = View.GONE
                if (state == Player.STATE_ENDED) unlockIfNeeded()
                if (state == Player.STATE_ENDED && onEnded != null) {
                    main.post {
                        if (player === engine && engine.playbackState == Player.STATE_ENDED) {
                            save()
                            onEnded.invoke()
                        }
                    }
                }
            }
            override fun onVideoSizeChanged(size: VideoSize) {
                if (size.height > 0) ratio = size.width * size.pixelWidthHeightRatio / size.height
                fitVideo()
            }
            override fun onPositionDiscontinuity(oldPosition: Player.PositionInfo, newPosition: Player.PositionInfo, reason: Int) {
                if (engine !== player || reason != Player.DISCONTINUITY_REASON_SEEK) return
                bufferingSince = SystemClock.elapsedRealtime()
                pendingSeek = newPosition.positionMs.takeUnless { engine.isPlaying }
                // A startup position of zero must not discard a previous resume point.
                rewoundToStart = playbackStarted && newPosition.positionMs in 0 until minimumProgressMs
            }
            override fun onIsPlayingChanged(isPlaying: Boolean) {
                if (player !== engine) return
                video?.keepScreenOn = isPlaying
                if (isPlaying) {
                    pendingSeek = null
                    playbackStarted = true
                }
            }
            override fun onPlayerError(error: PlaybackException) {
                if (player !== engine) return
                unlockIfNeeded()
                if (!software && error.errorCode in 4001..4005 && !isFinishing) {
                    val resume = engine.currentPosition
                    main.post {
                        if (player === engine && !isDestroyed) {
                            val shouldPlay = engine.playWhenReady
                            releaseEngine()
                            start(resume, software = true, playWhenReady = shouldPlay)
                        }
                    }
                } else {
                    onFailure?.let { callback ->
                        val causes = generateSequence<Throwable>(error) { it.cause }
                        val failure = when {
                            causes.any { it is ExpiredMediaAddress } -> PlayerFailure.EXPIRED
                            error.errorCode == PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT ||
                                causes.any { it is java.net.SocketTimeoutException } -> timeoutFailure()
                            else -> PlayerFailure.INTERRUPTED
                        }
                        main.post { if (player === engine) callback(failure, pendingSeek) }
                        return
                    }
                    status.text = "无法播放，请检查文件或编码格式"
                    toggle.isEnabled = false
                }
            }
        })
        prepare(engine, bookmarkMs ?: start)
        engine.setPlaybackSpeed(speed)
        engine.prepare()
        if (playWhenReady) engine.play()
        main.post(object : Runnable {
            override fun run() {
                if (engine !== player) return
                showMuteState()
                val now = SystemClock.elapsedRealtime()
                // Average over several polls so small network bursts don't flicker.
                val interval = now - sampledAt
                val sample = interval >= 1250 || waiting.visibility != View.VISIBLE
                val bytes = if (sample) receivedBytes() else sampleBytes
                val delta = bytes - sampleBytes
                if (sample) {
                    sampledAt = now
                    sampleBytes = bytes
                }
                if (onFailure != null && engine.playWhenReady && engine.playbackState == Player.STATE_BUFFERING) {
                    val delay = SystemClock.elapsedRealtime() - bufferingSince
                    if (delay > 30000) {
                        onFailure.invoke(timeoutFailure(), pendingSeek)
                        return
                    }
                    if (delay >= 800 && feedback.visibility != View.VISIBLE) {
                        val speed = if (interval in 1L..3999L && delta >= 0) delta * 1000.0 / interval else null
                        val message = when {
                            speed == null -> "— KB/s"
                            speed >= 1_000_000 -> String.format(Locale.ROOT, "影片 ↓ %.1f MB/s", speed / 1_000_000)
                            else -> String.format(Locale.ROOT, "影片 ↓ %.1f KB/s", speed / 1000)
                        }
                        if (sample && rate.text != message) rate.text = message
                        waiting.visibility = View.VISIBLE
                    } else waiting.visibility = View.GONE
                }
                nextButton?.visibility = if (onNext?.invoke(engine.currentPosition) != null) View.VISIBLE else View.GONE
                chapterButton.visibility = if (engine.playerError == null && chapters.firstOrNull()?.let {
                    it.startMs < engine.duration
                } == true) controls.visibility else View.GONE
                if (engine.duration > 0 && engine.playerError == null) {
                    bar.progress = (engine.currentPosition * 1000 / engine.duration).toInt()
                    val name = episodeTitle?.invoke(engine.currentPosition) ?: this@MoviePlayer.title
                    status.text = name + "    " + clock(engine.currentPosition) + " / " + clock(engine.duration)
                    if (engine.playbackState == Player.STATE_ENDED || kotlin.math.abs(lastSave - engine.currentPosition) >= 3000) save()
                }
                main.postDelayed(this, 500)
            }
        })
        Unit
    }

    private fun togglePlay(engine: ExoPlayer) {
        if (engine.playWhenReady && engine.playbackState != Player.STATE_ENDED) engine.pause()
        else {
            if (engine.playbackState == Player.STATE_ENDED) engine.seekTo(0)
            engine.play()
        }
    }

    fun handleKey(code: Int, event: KeyEvent): Boolean {
        val engine = player ?: return false
        if (event.hasModifiers(KeyEvent.META_CTRL_ON) && code == KeyEvent.KEYCODE_J) {
            if (event.repeatCount == 0) showTime(engine)
            return true
        }
        if (!event.hasNoModifiers() || engine.playerError != null) return false
        when (code) {
            KeyEvent.KEYCODE_VOLUME_UP, KeyEvent.KEYCODE_VOLUME_DOWN ->
                return mediaVolume.step(code == KeyEvent.KEYCODE_VOLUME_UP)
            KeyEvent.KEYCODE_B, KeyEvent.KEYCODE_COMMA, KeyEvent.KEYCODE_PERIOD -> {
                val marks = bookmarks ?: return false
                if (event.repeatCount != 0 || unlockControls != null) return true
                val message = if (code == KeyEvent.KEYCODE_B) addBookmark(engine, marks) else {
                    val forward = code == KeyEvent.KEYCODE_PERIOD
                    val now = engine.currentPosition / 1000
                    val times = marks.times().filter { it * 1000 < engine.duration }
                    val target = if (forward) times.firstOrNull { it > now } else times.lastOrNull { it < now }
                    if (target == null) {
                        if (forward) "没有下一个书签" else "没有上一个书签"
                    } else {
                        engine.seekTo(target * 1000)
                        "书签 · " + clock(target * 1000)
                    }
                }
                Toast.makeText(activity, message, Toast.LENGTH_SHORT).show()
            }
            KeyEvent.KEYCODE_N, KeyEvent.KEYCODE_P, KeyEvent.KEYCODE_L -> {
                val session = queue ?: return false
                if (event.repeatCount == 0 && unlockControls == null) {
                    if (code == KeyEvent.KEYCODE_L) showQueue(engine, session)
                    else session.select(session.index + if (code == KeyEvent.KEYCODE_N) 1 else -1)
                }
            }
            KeyEvent.KEYCODE_SPACE, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE ->
                if (event.repeatCount == 0) togglePlay(engine)
            KeyEvent.KEYCODE_LEFT_BRACKET -> changeSpeed(engine, speeds.lastOrNull { it < speed } ?: speeds.first())
            KeyEvent.KEYCODE_RIGHT_BRACKET -> changeSpeed(engine, speeds.firstOrNull { it > speed } ?: speeds.last())
            KeyEvent.KEYCODE_0 -> changeSpeed(engine, 1f)
            KeyEvent.KEYCODE_DPAD_LEFT -> engine.seekTo((engine.currentPosition - 10000).coerceAtLeast(0))
            KeyEvent.KEYCODE_DPAD_RIGHT -> if (engine.duration > 0)
                engine.seekTo(seekTarget(engine, engine.currentPosition + 10000))
            else -> return false
        }
        return true
    }

    private fun fitVideo() {
        val surface = video ?: return
        val parent = surface.parent as? View ?: return
        val w = parent.width - parent.paddingLeft - parent.paddingRight
        val h = parent.height - parent.paddingTop - parent.paddingBottom
        if (w <= 0 || h <= 0 || ratio <= 0) return
        val width = minOf(w, (h * ratio).toInt())
        val height = minOf(h, (w / ratio).toInt())
        if (surface.width != width || surface.height != height)
            surface.layoutParams = FrameLayout.LayoutParams(width, height, Gravity.CENTER)
    }

    private fun seekTarget(engine: Player, target: Long): Long {
        // Seeking to the exact duration can emit STATE_ENDED even when paused.
        val limit = if (!engine.playWhenReady) (engine.duration - 100).coerceAtLeast(0L) else engine.duration
        return minOf(limit, target)
    }

    private fun save() {
        val engine = player ?: return
        // Local playback can report duration while still buffering a file that fails to open.
        if (bookmarks != null && !playbackStarted) return
        if (engine.duration <= 0 || engine.playerError != null) return
        val ended = engine.playbackState == Player.STATE_ENDED
        if (!ended && engine.currentPosition >= engine.duration - 500) return
        val current = engine.currentPosition
        if (!ended && current < minimumProgressMs && !rewoundToStart) return
        val pos = if (ended || current < minimumProgressMs) 0L else current
        rewoundToStart = false
        if (lastSave != pos) {
            lastSave = pos
            remember(pos, engine.duration)
        }
    }
    fun jumpToEpisode(startMs: Long) {
        val engine = player ?: return
        if (engine.playerError == null && startMs in 0 until engine.duration) {
            engine.seekTo(seekTarget(engine, startMs))
        }
    }

    fun pause() { swipes?.restore(); resumeAfterPanel = false; captions.background(); player?.pause(); save() }
    private fun releaseEngine() {
        audioReceiver?.let { activity.unregisterReceiver(it) }
        audioReceiver = null
        resumeAfterPanel = false
        previousVolumeStream?.let { activity.volumeControlStream = it }
        previousVolumeStream = null
        swipes?.restore()
        swipes = null
        playbackStarted = false
        rewoundToStart = false
        unlockControls = null
        main.removeCallbacksAndMessages(null)
        panelDialog?.dismiss()
        panelDialog = null
        speedDialog?.dismiss()
        speedDialog = null
        audioDialog?.dismiss()
        audioDialog = null
        chapterDialog?.dismiss()
        chapterDialog = null
        video?.keepScreenOn = false
        player?.release()
        player = null
        video = null
    }
    fun close() { captions.close(); save(); releaseEngine() }
}
