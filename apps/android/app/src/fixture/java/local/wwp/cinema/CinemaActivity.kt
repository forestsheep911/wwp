package local.wwp.cinema

import android.app.Activity
import android.content.Intent
import android.content.res.Configuration
import android.graphics.*
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.*
import android.provider.OpenableColumns
import android.view.*
import android.widget.*
import android.window.OnBackInvokedDispatcher
import androidx.media3.common.MediaItem
import org.json.JSONObject

class CinemaActivity : Activity() {
    data class Film(val title: String, val uri: String, val art: String? = null)
    private val samples = listOf("日落之前", "极夜之湖", "双环星").mapIndexed { i, title ->
        Film(title, "asset:///scene$i.mp4", "scene$i.jpg")
    }
    private val prefs by lazy { getSharedPreferences("cinema", MODE_PRIVATE) }
    private val covers = mutableMapOf<String, Bitmap>()
    private var playing: MoviePlayer? = null
    private var featured = samples[0]
    private enum class Section(val label: String) { ALL("全部"), RECENT("继续观看"), STARS("收藏"), BOOKMARKS("时间书签") }
    private var section = Section.ALL
    private var searchTerm = ""
    private val mint = Color.rgb(74, 232, 193)
    private val ink = Color.rgb(11, 16, 22)
    private fun dp(n: Int) = (n * resources.displayMetrics.density).toInt()
    private fun clock(ms: Long): String {
        val s = ms.coerceAtLeast(0) / 1000
        return if (s >= 3600) "%d:%02d:%02d".format(s / 3600, s / 60 % 60, s % 60)
        else "%02d:%02d".format(s / 60, s % 60)
    }
    private fun position(f: Film) = prefs.getLong("progress:" + f.uri, 0)
    private fun favorite(f: Film) = prefs.getBoolean("star:" + f.uri, false)
    private fun films(): List<Film> {
        val files = JSONObject(prefs.getString("files", "{}")!!)
        return (files.keys().asSequence().map { Film(files.getString(it), it) }.toList() + samples)
            .sortedByDescending { prefs.getLong("last:" + it.uri, 0) }
    }
    private fun text(value: String, size: Float) = TextView(this).apply {
        text = value; textSize = size; setTextColor(Color.WHITE)
        setTypeface(null, Typeface.BOLD)
        setPadding(dp(8), dp(10), dp(8), dp(10))
    }
    private fun action(value: String, primary: Boolean = false, run: () -> Unit) =
        Button(this).apply {
            text = value; isAllCaps = false; minWidth = dp(44)
            setTextColor(if (primary) ink else Color.WHITE)
            setPadding(dp(14), dp(6), dp(14), dp(6))
            background = GradientDrawable().apply {
                cornerRadius = dp(26).toFloat()
                setColor(if (primary) mint else Color.rgb(37, 46, 57))
            }
            setOnClickListener { run() }
        }
    private fun row() = LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL }
    private fun column() = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
    private fun flexible() = LinearLayout.LayoutParams(0, -2, 1f)
    private fun art(f: Film) = ImageView(this).apply {
        scaleType = ImageView.ScaleType.CENTER_CROP
        if (f.art != null) setImageBitmap(covers.getOrPut(f.art) {
            assets.open(f.art).use { BitmapFactory.decodeStream(it)!! }
        }) else {
            setBackgroundColor(Color.rgb(35, 65, 78))
            setImageResource(android.R.drawable.ic_media_play)
            scaleType = ImageView.ScaleType.CENTER
        }
        clipToOutline = true
        background = GradientDrawable().apply { cornerRadius = dp(18).toFloat(); setColor(0xff263747.toInt()) }
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (event.action == KeyEvent.ACTION_DOWN && playing?.handleKey(event.keyCode, event) == true) return true
        return super.dispatchKeyEvent(event)
    }

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        window.setBackgroundDrawable(android.graphics.drawable.ColorDrawable(ink))
        if (Build.VERSION.SDK_INT >= 33) {
            onBackInvokedDispatcher.registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_DEFAULT) { back() }
        }
        section = Section.entries.firstOrNull { it.name == state?.getString("section") } ?: Section.ALL
        searchTerm = state?.getString("searchTerm").orEmpty()
        featured = films().firstOrNull { it.uri == state?.getString("selected") } ?: films().first()
        showHome()
    }
    override fun onSaveInstanceState(out: Bundle) {
        out.putString("selected", featured.uri)
        out.putString("section", section.name)
        out.putString("searchTerm", searchTerm)
        super.onSaveInstanceState(out)
    }
    private fun display(view: View) {
        view.setBackgroundColor(ink)
        if (Build.VERSION.SDK_INT >= 30) {
            view.setOnApplyWindowInsetsListener { v, insets ->
                val p = insets.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout())
                v.setPadding(p.left, p.top, p.right, p.bottom)
                insets
            }
        }
        setContentView(view)
    }
    private fun showHome() {
        val list = films().filter {
            when (section) {
                Section.ALL -> true
                Section.RECENT -> position(it) > 0
                Section.STARS -> favorite(it)
                Section.BOOKMARKS -> LocalBookmarks(prefs, it.uri).times().isNotEmpty()
            }
        }
        if (list.isNotEmpty() && featured !in list) featured = list.first()
        val body = column().apply { setPadding(dp(16), dp(12), dp(16), dp(24)) }
        body.addView(row().apply {
            addView(text("WWP", 27f), flexible())
            addView(action("添加影片", true) {
                val pick = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    type = "video/*"; addCategory(Intent.CATEGORY_OPENABLE)
                }
                startActivityForResult(pick, 10)
            })
        })
        body.addView(Space(this), 1, dp(10))
        body.addView(action("在线影视库    ›") {
            startActivity(Intent(this, CatalogActivity::class.java))
        }, -1, -2)
        body.addView(Space(this), 1, dp(12))
        body.addView(row().apply {
            Section.entries.forEach { item ->
                if (childCount > 0) addView(Space(context), dp(5), 1)
                addView(action(item.label, section == item) {
                    if (section != item) {
                        section = item
                        showHome()
                    }
                }.apply {
                    isSelected = item == section
                    setPadding(dp(4), dp(6), dp(4), dp(6))
                }, flexible())
            }
        })
        body.addView(Space(this), 1, dp(12))
        if (list.isEmpty()) body.addView(text(
            when (section) {
                Section.STARS -> "点影片旁的星标，加入收藏。"
                Section.BOOKMARKS -> "还没有时间书签。播放本地影片时点「书签」添加当前位置。"
                else -> "没有未看完的影片"
            }, 16f))
        else {
            val film = featured
            val start = position(film)
            val hero = FrameLayout(this)
            hero.addView(art(film), -1, -1)
            hero.addView(column().apply {
                setPadding(dp(14), dp(12), dp(14), dp(18))
                background = GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM, intArrayOf(0, 0xf0080e15.toInt()))
                addView(text(film.title, 28f).apply { maxLines = 2 })
                addView(row().apply {
                    addView(action(if (start > 0) "▶  继续观看 · " + clock(start) else "▶  立即播放", true) { play(film, list) }.apply {
                        // Reserve space for the two 48dp targets, gaps, and the page and artwork insets.
                        val controlsWidth = if (start > 0) 112 else 56
                        maxWidth = dp((resources.configuration.screenWidthDp - 60 - controlsWidth).coerceAtLeast(96))
                        if (resources.configuration.screenWidthDp < 360) setPadding(dp(6), dp(6), dp(6), dp(6))
                    })
                    if (start > 0) {
                        addView(Space(context), dp(8), 1)
                        addView(action("↺") { play(film, list, fromBeginning = true) }.apply {
                            contentDescription = "从头播放"
                            textSize = 20f
                            setPadding(0, 0, 0, 0)
                        }, dp(48), dp(48))
                    }
                    addView(Space(context), dp(8), 1)
                    addView(action(if (favorite(film)) "★" else "☆") {
                        prefs.edit().putBoolean("star:" + film.uri, !favorite(film)).apply()
                        showHome()
                    }.apply {
                        contentDescription = if (favorite(film)) "取消收藏" else "加入收藏"
                        textSize = 20f
                        setPadding(0, 0, 0, 0)
                    }, dp(48), dp(48))
                })
            }, FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM))
            body.addView(hero, -1, dp(if (resources.configuration.screenWidthDp > 650) 330 else 280))
            val marks = LocalBookmarks(prefs, film.uri).times()
            if (marks.isNotEmpty()) body.addView(row().apply {
                setPadding(0, dp(8), 0, 0)
                addView(text("从书签播放", 15f))
                addView(HorizontalScrollView(this@CinemaActivity).apply {
                    addView(row().apply {
                        for (second in marks) {
                            val stamp = clock(second * 1000)
                            addView(action("▶  " + stamp) { play(film, list, second * 1000) }.apply {
                                contentDescription = "从 " + stamp + " 播放"
                                setTextColor(mint)
                            }, LinearLayout.LayoutParams(-2, -2).apply { marginEnd = dp(8) })
                        }
                    })
                }, flexible())
            })
            if (film.art == null) body.addView(action("从片库移除") {
                android.app.AlertDialog.Builder(this)
                    .setTitle("移除「${film.title}」？")
                    .setMessage("将清除收藏、书签、字幕偏好和观看进度，保留原文件。")
                    .setNegativeButton("取消", null)
                    .setPositiveButton("移除") { _, _ ->
                        val files = JSONObject(prefs.getString("files", "{}")!!)
                        files.remove(film.uri)
                        prefs.edit().putString("files", files.toString())
                            .remove("subtitle:" + film.uri).remove("star:" + film.uri).remove("progress:" + film.uri)
                            .remove("last:" + film.uri).remove("bookmarks:" + film.uri).apply()
                        try {
                            contentResolver.releasePersistableUriPermission(
                                Uri.parse(film.uri), Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        } catch (_: SecurityException) {
                            // The document provider may have already revoked access.
                        }
                        showHome()
                    }.show()
            })
            body.addView(row().apply {
                addView(text(when (section) {
                    Section.STARS -> "我的收藏"
                    Section.BOOKMARKS -> "有书签的影片"
                    else -> "我的影片"
                }, 20f), flexible())
                if (start > 0) addView(action("清除观看进度") {
                    android.app.AlertDialog.Builder(this@CinemaActivity)
                        .setTitle("清除「${film.title}」的本地进度（${clock(start)}）？")
                        .setMessage("影片、收藏和时间书签会保留。")
                        .setNegativeButton("取消", null)
                        .setPositiveButton("确认清除") { _, _ ->
                            prefs.edit().remove("progress:" + film.uri).remove("last:" + film.uri).apply()
                            showHome()
                        }.show()
                })
            })
            val results = column()
            val search = EditText(this).apply {
                hint = "搜索片名"
                setSingleLine()
                setTextColor(Color.WHITE)
                setHintTextColor(Color.LTGRAY)
                setOnEditorActionListener { _, _, _ ->
                    getSystemService(android.view.inputmethod.InputMethodManager::class.java)
                        .hideSoftInputFromWindow(windowToken, 0)
                    clearFocus()
                    true
                }
            }
            body.addView(search)
            body.addView(results)
            val empty = text("没有匹配的影片", 16f).apply { visibility = View.GONE }
            results.addView(empty)
            list.forEach { item ->
                results.addView(row().apply {
                    tag = item.title
                    setPadding(0, dp(7), 0, dp(7))
                    addView(art(item), dp(106), dp(64))
                    addView(column().apply {
                        addView(text(item.title, 16f).apply { maxLines = 1 })
                        val pos = position(item)
                        addView(text(if (pos > 0) "上次看到 " + clock(pos) else if (item.art == null) "本机影片" else "样片 · 24 秒", 12f).apply {
                            setPadding(dp(8), 0, 0, dp(6)); setTextColor(if (item == featured) mint else Color.LTGRAY)
                        })
                    }, flexible())
                    addView(action("▶") { play(item, list) }.apply { contentDescription = "播放" + item.title })
                    setOnClickListener { featured = item; showHome() }
                })
            }
            search.addTextChangedListener(object : android.text.TextWatcher {
                override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
                override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {}
                override fun afterTextChanged(s: android.text.Editable?) {
                    searchTerm = s.toString()
                    val query = searchTerm.trim()
                    var found = false
                    for (i in 1 until results.childCount) {
                        val item = results.getChildAt(i)
                        val matches = item.tag.toString().contains(query, ignoreCase = true)
                        item.visibility = if (matches) View.VISIBLE else View.GONE
                        found = found || matches
                    }
                    empty.visibility = if (found) View.GONE else View.VISIBLE
                }
            })
            if (searchTerm.isNotEmpty()) search.setText(searchTerm)
        }
        display(ScrollView(this).apply { addView(body) })
    }

    @Deprecated("Activity result from the system document picker")
    override fun onActivityResult(code: Int, result: Int, data: Intent?) {
        super.onActivityResult(code, result, data)
        if (code == PlayerCaptions.REQUEST) {
            playing?.captions?.selected(data?.data.takeIf { result == RESULT_OK })
            return
        }
        val uri = data?.data ?: return
        if (code != 10 || result != RESULT_OK || uri.scheme != "content") return
        try {
            val title = contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { if (it.moveToFirst()) it.getString(0) else null } ?: "本机影片"
            contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            val files = JSONObject(prefs.getString("files", "{}")!!).put(uri.toString(), title)
            prefs.edit().putString("files", files.toString()).apply()
            featured = Film(title, uri.toString()); section = Section.ALL; searchTerm = ""; showHome()
        } catch (_: Exception) { Toast.makeText(this, "无法读取所选影片", Toast.LENGTH_LONG).show() }
    }

    private fun play(f: Film, list: List<Film>, bookmarkMs: Long? = null, fromBeginning: Boolean = false) {
        val query = searchTerm.trim()
        val items = list.filter {
            (it.art == null) == (f.art == null) && it.title.contains(query, ignoreCase = true)
        }
        val index = items.indexOfFirst { it.uri == f.uri }
        if (items.size < 2 || index < 0) return startFilm(f, null, bookmarkMs, fromBeginning)
        val queue = LocalQueue(items.map { it.title }, index) { target, session ->
            closeVideo()
            startFilm(items[target], session)
        }
        startFilm(f, queue, bookmarkMs, fromBeginning)
    }

    private fun startFilm(f: Film, queue: LocalQueue?, bookmarkMs: Long? = null, fromBeginning: Boolean = false) {
        featured = f
        val screen = MoviePlayer(this, f.title,
            captionPrefs = prefs, captionId = f.uri,
            prepare = { engine, start -> engine.setMediaItem(MediaItem.fromUri(Uri.parse(f.uri)), start) },
            remember = { pos, _ ->
                prefs.edit().putLong("progress:" + f.uri, pos)
                    .putLong("last:" + f.uri, System.currentTimeMillis()).apply()
            },
            queue = queue,
            bookmarks = LocalBookmarks(prefs, f.uri),
            onEnded = {
                if (queue?.auto == true && !isFinishing && !isDestroyed && !isStopped) {
                    if (!queue.select(queue.index + 1)) back()
                }
            },
            onReturn = { back() }, sample = f.art?.replace(".jpg", ".srt"))
        playing = screen
        screen.start(if (fromBeginning) 0L else position(f), bookmarkMs = bookmarkMs)
    }
    private fun closeVideo() { playing?.close(); playing = null }
    private fun back() {
        if (playing?.unlockIfNeeded() == true) return
        if (playing != null) { closeVideo(); showHome() } else finish()
    }
    @Deprecated("Fallback for Android 12 and earlier")
    override fun onBackPressed() { back() }
    private var isStopped = false
    override fun onStart() { super.onStart(); isStopped = false }
    override fun onStop() { isStopped = true; playing?.pause(); super.onStop() }
    override fun onDestroy() { closeVideo(); super.onDestroy() }
    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        if (playing == null) showHome()
    }
}
