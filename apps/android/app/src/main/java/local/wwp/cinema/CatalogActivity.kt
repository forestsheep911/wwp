package local.wwp.cinema

import android.app.Activity
import android.app.AlertDialog
import android.graphics.*
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.text.InputType
import android.view.*
import android.view.inputmethod.EditorInfo
import android.widget.*
import android.window.OnBackInvokedDispatcher
import java.util.concurrent.Executors

class CatalogActivity : Activity() {
    private var worker = Executors.newSingleThreadExecutor()
    private val origin = if (BuildConfig.CATALOG_TEST) "http://127.0.0.1:18567"
        else "https://gentle-rock-049daed00.7.azurestaticapps.net"
    private var session: CatalogClient? = null
    private val savedSession by lazy { SavedSession(applicationContext) }
    private var retained = false
    private var restoring = false
    private fun forgetSession() {
        retained = false
        savedSession.clear()
    }
    private var signingIn: CatalogClient? = null
    private var detail = false
    private var shelf: Shelf? = null
    private var inShelf = false
    private var shelfFilter: WatchMark? = null
    private var shelfQuery = ""
    private var shelfPosition = Anchor()
    private var busy = false
    private var stream: StreamSession? = null
    private var movie: MoviePlayer? = null
    private enum class StreamExit { BACK, ENDED, NEXT }
    private var returnToFilm: ((StreamExit) -> Unit)? = null
    private val installation by lazy {
        val prefs = getSharedPreferences("wwp-device", MODE_PRIVATE)
        prefs.getString("installation", null) ?: java.util.UUID.randomUUID().toString().also {
            prefs.edit().putString("installation", it).apply()
        }
    }
    private val progress by lazy { getSharedPreferences("online", MODE_PRIVATE) }
    private var syncNotice: String? = null
    private var episodeIndex = 0
    private var automaticNext = false
    private var line = "domestic"
    private val searches = mutableListOf<String>()
    private var term = ""
    private var channel = Channel.recommended
    private var sort = BrowseSort.newGood
    private var revision: String? = null
    private var next: Int? = null
    private var films = listOf<CatalogFilm>()
    private data class Anchor(val item: Int = -1, val top: Int = 0)
    private data class BrowseState(
        val films: List<CatalogFilm>, val revision: String?, val next: Int?, val position: Anchor
    )
    private var savedBrowse: BrowseState? = null
    private var position = Anchor()
    private var grid: ListView? = null
    private var columns = 2
    private fun anchor(): Anchor {
        val list = grid ?: return Anchor()
        val first = list.firstVisiblePosition
        return Anchor(if (first <= 0) -1 else (first - 1) * columns, list.getChildAt(0)?.let { it.top - list.paddingTop } ?: 0)
    }
    private lateinit var scroll: ScrollView
    private lateinit var body: LinearLayout
    private val mint = Color.rgb(74,232,193)
    private val ink = Color.rgb(11,16,22)
    private fun dp(n: Int) = (resources.displayMetrics.density * n).toInt()
    private fun row() = LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL }
    private fun flex() = LinearLayout.LayoutParams(0,-2,1f)
    private fun text(value: String, size: Int = 16) = TextView(this).apply {
        text = value; textSize = size.toFloat(); setTextColor(Color.WHITE)
        setPadding(dp(6),dp(9),dp(6),dp(9))
        if (size >= 18) setTypeface(null, Typeface.BOLD)
    }
    private fun button(title: String, primary: Boolean = false, action: () -> Unit) = Button(this).apply {
        text = title; isAllCaps = false; minWidth = dp(48)
        setTextColor(if (primary) ink else Color.WHITE)
        background = GradientDrawable().apply {
            cornerRadius = dp(24).toFloat(); setColor(if (primary) mint else Color.rgb(34,46,58))
        }
        setOnClickListener { if (!busy) action() }
    }
    private fun field(label: String, type: Int = InputType.TYPE_CLASS_TEXT) = EditText(this).apply {
        setSingleLine(); inputType = type; hint = label
        setTextColor(Color.WHITE); setHintTextColor(Color.LTGRAY)
        isSaveEnabled = false
    }
    private fun screen() {
        grid = null
        body = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(18),dp(14),dp(18),dp(30))
        }
        scroll = ScrollView(this).apply {
            setBackgroundColor(ink); addView(body)
            if (Build.VERSION.SDK_INT >= 30) setOnApplyWindowInsetsListener { v, insets ->
                val p = insets.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout() or WindowInsets.Type.ime())
                v.setPadding(p.left,p.top,p.right,p.bottom); insets
            }
        }
        setContentView(scroll)
        if (!gate && !privateArea) window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }
    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (event.action == KeyEvent.ACTION_DOWN && movie?.handleKey(event.keyCode, event) == true) return true
        return super.dispatchKeyEvent(event)
    }

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        if (Build.VERSION.SDK_INT >= 33)
            onBackInvokedDispatcher.registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_DEFAULT) { back() }
        if (savedSession.site == origin) restoreSession() else login()
    }

    private fun enter(client: CatalogClient) {
        session = client
        channel = Channel.recommended
        sort = BrowseSort.newGood
        catalog()
        load("")
    }

    private fun restoreSession() {
        screen()
        body.addView(text("正在恢复登录…", 18))
        val client = CatalogClient(origin, installation)
        signingIn = client
        restoring = true
        body.addView(button("取消") {}.apply {
            setOnClickListener { isEnabled = false; client.cancelLogin() }
        })
        fun retry(message: String) {
            restoring = false
            screen()
            body.addView(text(message))
            body.addView(button("重试恢复登录", true) { restoreSession() })
            body.addView(button("清除本机登录并换账号") { forgetSession(); login() })
        }
        var expiredReason = "登录已过期，请重新登录"
        request({
            try {
                savedSession.restore(client)
                runCatching { savedSession.seal(client) }
            } catch (error: CatalogError) {
                if (!error.expired) throw error
                expiredReason = error.reason
                null
            }
        }, onError = { retry(if (client.loginCancelled) "已取消恢复登录" else "暂时无法确认登录状态，请稍后重试") }) { result ->
            restoring = false
            when {
                client.loginCancelled -> retry("已取消恢复登录")
                result == null -> { forgetSession(); login(expiredReason) }
                else -> {
                    result.getOrNull()?.let { savedSession.save(client.origin, it) }
                    retained = true
                    enter(client)
                }
            }
        }
    }
    @Deprecated("Android 12 and earlier")
    override fun onBackPressed() = back()
    private fun back() {
        if (movie?.unlockIfNeeded() == true) return
        if (stream != null || returnToFilm != null) stopStream(true)
        else if (busy) return
        else if (detail) returnToList()
        else if (inShelf) catalog()
        else if (gate || privateArea) session?.let { switchArea(it, CatalogZone.LIBRARY) }
        else finish()
    }

    private val releaseWhilePicking = Runnable {
        if (movie?.captions?.choosing == true) {
            stopStream(true)
            body.addView(text("选择字幕超过 90 秒，已结束本次播放。请重新播放。", 14), 1)
        }
    }

    @Deprecated("Activity result from the system document picker")
    override fun onActivityResult(code: Int, result: Int, data: android.content.Intent?) {
        super.onActivityResult(code, result, data)
        if (code != PlayerCaptions.REQUEST) return
        window.decorView.removeCallbacks(releaseWhilePicking)
        movie?.captions?.selected(data?.data.takeIf { result == RESULT_OK })
    }

    private fun stopStream(restore: Boolean, reason: StreamExit = StreamExit.BACK) {
        window.decorView.removeCallbacks(releaseWhilePicking)
        movie?.close()
        movie = null
        stream?.stop()
        stream = null
        val restoreFilm = returnToFilm
        returnToFilm = null
        if (restore) restoreFilm?.invoke(reason)
    }
    private var isResumedForPlayback = false
    override fun onResume() {
        super.onResume()
        isResumedForPlayback = true
    }
    override fun onPause() {
        isResumedForPlayback = false
        super.onPause()
    }
    override fun onStop() {
        if ((gate || privateArea) && !isFinishing) session?.let { switchArea(it, CatalogZone.LIBRARY) }
        pickerDialog?.dismiss()
        if (!isFinishing && movie?.captions?.choosing == true) {
            movie?.pause()
            // Keep the current grant through a short picker visit, never renew indefinitely.
            window.decorView.postDelayed(releaseWhilePicking, 90_000)
        } else if (stream != null) stopStream(!isFinishing)
        super.onStop()
    }
    override fun onDestroy() {
        resumeDialog?.dismiss()
        pickerDialog?.dismiss()
        stopStream(false)
        signingIn?.cancelLogin()
        val old = if (retained || restoring) null else session ?: signingIn
        signingIn = null
        session = null
        worker.execute { runCatching { old?.logout() } }
        worker.shutdown()
        super.onDestroy()
    }
    private fun <T> request(task: () -> T, onError: ((String) -> Unit)? = null, done: (T) -> Unit) {
        if (busy) return
        val attempt = generation
        busy = true
        val spinner = ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal).apply {
            isIndeterminate = true
        }
        body.addView(spinner, 0, LinearLayout.LayoutParams(-1, dp(5)))
        worker.execute {
            val result = runCatching(task)
            runOnUiThread {
                if (isFinishing || isDestroyed || attempt != generation) return@runOnUiThread
                signingIn = null
                busy = false
                body.removeView(spinner)
                result.fold(done) { error ->
                    val reason = (error as? CatalogError)?.reason ?: "连接失败，请检查网络或站点"
                    if (error is CatalogError && error.expired && session != null) {
                        forgetSession(); clear(); login(reason)
                    } else if (onError != null) onError(reason)
                    else Toast.makeText(this, if (error is CatalogError && error.expired) "登录失败，请核对凭据" else reason, Toast.LENGTH_LONG).show()
                }
            }
        }
    }
    private fun clear() {
        gate = false
        automaticNext = false
        searches.clear()
        syncNotice = null
        episodeIndex = 0
        line = "domestic"
        channel = Channel.recommended
        sort = BrowseSort.newGood
        shelf = null; inShelf = false; shelfQuery = ""; shelfFilter = null; shelfPosition = Anchor()
        savedBrowse = null
        session = null; films = emptyList(); revision = null; next = null; term = ""; position = Anchor(); detail = false
    }
    private fun logout(client: CatalogClient) {
        if (client !== session) return
        // Let old poster work drain before revoking its session. The next login
        // must not queue behind a slow logout or share its cookie store.
        forgetSession()
        val previous = worker
        worker = Executors.newSingleThreadExecutor()
        clear()
        val notice = login("本机已退出，正在等待服务器确认…")
        previous.execute {
            val ok = runCatching { client.logout() }.isSuccess
            runOnUiThread {
                if (!isFinishing && !isDestroyed && notice.isAttachedToWindow && session == null) {
                    notice.text = if (ok) "本机和服务器均已退出。" else "本机已退出，服务器未确认"
                }
            }
        }
        previous.shutdown()
    }

    private fun login(message: String = ""): TextView {
        screen()
        body.addView(text("登录影库", 28))
        val email = field("邮箱地址", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS)
        val password = field("密码", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD)
        body.addView(email)
        body.addView(password)
        val keep = CheckBox(this).apply {
            text = "在此设备上保持登录"
            setTextColor(Color.WHITE)
            isSaveEnabled = false
        }
        body.addView(keep)
        val notice = text(message.ifEmpty { "仅在个人设备上勾选。不会保存密码。" }, 14)
        val cancel = button("取消登录") {}.apply {
            visibility = View.GONE
            setOnClickListener {
                isEnabled = false
                signingIn?.cancelLogin()
            }
        }
        fun submitLogin(replacement: String? = null) {
            val address = email.text.toString().trim()
            if (address.isEmpty()) {
                email.requestFocus()
                email.error = "请输入邮箱地址"
                return
            }
            val secret = password.text.toString()
            if (secret.isBlank()) { password.error = "请输入密码"; return }
            val client = CatalogClient(origin, installation)
            val remember = keep.isChecked
            keep.isEnabled = false
            signingIn = client
            cancel.isEnabled = true
            cancel.visibility = View.VISIBLE
            email.isEnabled = false
            password.isEnabled = false
            val started = android.os.SystemClock.elapsedRealtime()
            val update = object : Runnable {
                override fun run() {
                    if (signingIn !== client || isFinishing || isDestroyed) return
                    val elapsed = (android.os.SystemClock.elapsedRealtime() - started) / 1000
                    notice.text = if (elapsed < 5) "正在登录…" else "首次启动可能较慢，已等 $elapsed 秒"
                    notice.postDelayed(this, 1000)
                }
            }
            update.run()
            fun restoreForm(reason: String) {
                cancel.visibility = View.GONE
                notice.removeCallbacks(update)
                keep.isEnabled = true
                email.isEnabled = true
                password.isEnabled = true
                notice.text = if (client.loginCancelled) "已取消登录"
                    else if (reason == "登录已过期，请重新登录") "站点未能确认登录状态，请重新登录" else reason
            }
            request({
                client.login(address, secret, replacement)
                if (remember) runCatching { savedSession.seal(client) }.getOrNull() else null
            }, onError = { reason ->
                restoreForm(reason)
                if (client.deviceChoices.isNotEmpty() && !client.loginCancelled) {
                    val choices = client.deviceChoices
                    val title = if (client.remaining > 1) "还需选择 ${client.remaining} 台旧设备" else "请选择要退出的设备"
                    fun cancelChoice() { password.text.clear(); notice.text = "已取消登录" }
                    dialogBuilder().setTitle(title + "（最近活跃）")
                        .setItems(choices.map { it.label }.toTypedArray()) { _, index ->
                            val choice = choices[index]
                            dialogBuilder().setTitle(choice.label)
                                .setMessage(if (client.remaining > 1) "选齐后才会退出。" else "将退出所选设备上的全部登录。")
                                .setPositiveButton(if (client.remaining > 1) "继续选择" else "退出并登录") { _, _ ->
                                    if (email.isAttachedToWindow && !busy) submitLogin(choice.token)
                                }
                                .setNegativeButton("取消") { _, _ -> cancelChoice() }
                                .setOnCancelListener { cancelChoice() }.show()
                        }
                        .setNegativeButton("取消登录") { _, _ -> cancelChoice() }
                        .setOnCancelListener { cancelChoice() }.show()
                }
            }) { sealed ->
                if (client.loginCancelled) {
                    worker.execute { runCatching { client.logout() } }
                    restoreForm("")
                    return@request
                }
                notice.removeCallbacks(update)
                email.text.clear()
                password.text.clear()
                retained = sealed != null && savedSession.save(client.origin, sealed)
                if (remember && !retained) {
                    forgetSession()
                    Toast.makeText(this, "未能保存会话，下次请重新登录", Toast.LENGTH_LONG).show()
                }
                enter(client)
            }
        }
        val submit = button("登录", true) { submitLogin() }
        body.addView(submit)
        body.addView(cancel)
        fun EditText.onLoginAction(action: Int, perform: () -> Unit) {
            imeOptions = action
            setOnEditorActionListener { _, id, event ->
                when {
                    event == null && (id == action || id == EditorInfo.IME_ACTION_DONE) -> perform()
                    event == null || (event.keyCode != KeyEvent.KEYCODE_ENTER &&
                        event.keyCode != KeyEvent.KEYCODE_NUMPAD_ENTER) -> return@setOnEditorActionListener false
                    event.action == KeyEvent.ACTION_UP && !event.isCanceled -> perform()
                }
                true
            }
        }
        email.onLoginAction(EditorInfo.IME_ACTION_NEXT) { password.requestFocus() }
        password.onLoginAction(EditorInfo.IME_ACTION_GO) {
            if (!busy && submit.isAttachedToWindow) submit.performClick()
        }
        body.addView(notice)
        return notice
    }
    private val parentPin by lazy { ParentPin(this) }
    private var gate = false
    @Volatile private var generation = 0
    private val privateDialogs = mutableListOf<java.lang.ref.WeakReference<AlertDialog>>()
    private fun dialogBuilder() = object : AlertDialog.Builder(this@CatalogActivity) {
        override fun create(): AlertDialog = super.create().also {
            if (privateArea) {
                it.window?.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                privateDialogs.add(java.lang.ref.WeakReference(it))
            }
        }
    }
    private val privateArea get() = session?.let { it.activeZone != CatalogZone.LIBRARY } == true

    private fun switchArea(client: CatalogClient, zone: CatalogZone) {
        if (session !== client) return
        generation++
        busy = false
        stopStream(false)
        privateDialogs.forEach { it.get()?.dismiss() }
        privateDialogs.clear()
        clear()
        session = client
        client.selectZone(zone)
        if (privateArea) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        if (zone == CatalogZone.BL) {
            channel = Channel.extras
            sort = BrowseSort.recent
        }
        catalog()
        load("")
    }

    private fun pinScreen(client: CatalogClient, reset: Boolean = false) {
        gate = true
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        screen()
        val setting = reset || !parentPin.configured
        body.addView(button("‹  返回片库") { switchArea(client, CatalogZone.LIBRARY) })
        body.addView(text(if (reset) "重置家长 PIN" else if (setting) "设置家长 PIN" else "解锁专区", 22))
        val address = field("家长账号邮箱", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS)
        val password = field("账号密码", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD)
        if (setting) {
            body.addView(text("请验证当前账号。本机共用一个 PIN，只有设置时的账号可以重置。", 14))
            body.addView(address)
            body.addView(password)
        }
        fun digits(label: String) = field(label, InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_VARIATION_PASSWORD).apply {
            filters = arrayOf(android.text.InputFilter.LengthFilter(6))
            importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO
        }
        val pin = digits(if (setting) "新 PIN（6 位数字）" else "6 位家长 PIN")
        val repeat = digits("再次输入 PIN")
        body.addView(pin)
        if (setting) body.addView(repeat)
        val notice = text("", 14)
        body.addView(notice)
        body.addView(button(if (setting) "保存并解锁" else "解锁", true) {
            val value = pin.text.toString()
            val email = address.text.toString().trim()
            val secret = password.text.toString()
            notice.text = when {
                setting && (email.isEmpty() || secret.isEmpty()) -> "请输入账号凭据"
                !value.matches(Regex("[0-9]{6}")) -> "请输入 6 位数字"
                setting && value != repeat.text.toString() -> "两次输入的 PIN 不一致"
                else -> ""
            }
            if (notice.text.isNotEmpty()) return@button
            val attempt = generation
            request({
                if (setting) {
                    val owner = client.confirmParent(email, secret)
                    if (attempt == generation) parentPin.replace(owner, value, reset)
                } else parentPin.verify(value)
            }, onError = {
                notice.text = it
                if (!setting) pin.text.clear()
            }) {
                if (!isResumedForPlayback) return@request switchArea(client, CatalogZone.LIBRARY)
                screen()
                body.addView(button("‹  返回片库") { switchArea(client, CatalogZone.LIBRARY) })
                body.addView(text("选择专区", 22))
                for (area in client.areas) {
                    body.addView(button(if (area == CatalogZone.BL) "BL 短剧" else "成人专区") {
                        switchArea(client, area)
                    })
                }
            }
        })
        if (!setting) body.addView(button("忘记 PIN") { pinScreen(client, true) })
    }

    private fun load(query: String, offset: Int = 0, section: Channel = channel, order: BrowseSort = sort) {
        val client = session ?: return
        if (query.isEmpty() && term.isNotEmpty()) savedBrowse?.let { saved ->
            films = saved.films
            revision = saved.revision
            next = saved.next
            position = saved.position
            term = ""
            savedBrowse = null
            catalog()
            return
        }
        val snapshot = if (term.isEmpty() && query.isNotEmpty() && (films.isNotEmpty() || revision != null))
            BrowseState(films, revision, next, anchor()) else null
        val version = if (offset > 0) revision else null
        val oldPosition = if (offset > 0) anchor() else Anchor()
        request({ client.page(query, offset, version, section, order) }) { page ->
            if (snapshot != null) savedBrowse = snapshot
            if (offset == 0 && query.isNotBlank() && query.length <= 120 && page.films.isNotEmpty()) {
                searches.removeAll { it.equals(query, ignoreCase = true) }
                searches.add(0, query)
                if (searches.size > 8) searches.removeAt(searches.lastIndex)
            }
            channel = section
            sort = order
            films = (if (page.reset || offset == 0) page.films else films + page.films).distinctBy { it.key }
            revision = page.revision ?: version.takeUnless { page.reset }; next = page.next; term = query
            position = if (page.reset) Anchor() else oldPosition
            catalog()
        }
    }
    private fun openDevices(client: CatalogClient) {
        if (session !== client) return
        request({ client.devices() }) { devices ->
            if (session !== client) return@request
            val used = devices.count { it.active }
            val quota = when {
                client.administrator -> "管理员不限数量"
                used > 3 -> "请移除 ${used - 3} 台"
                else -> "最多 3 台"
            }
            dialogBuilder().setTitle("已登录 $used 台 · $quota").setItems(devices.map { it.title + " · " +
                it.summary.substringBefore("\n") }.toTypedArray()) { _, index ->
                val device = devices[index]
                val detail = dialogBuilder().setTitle(device.title)
                    .setMessage(device.summary + "\n\n登录记录\n" + device.history)
                    .setNegativeButton("返回") { _, _ -> openDevices(client) }
                if (device.removable) detail.setPositiveButton("退出此设备") { _, _ ->
                    dialogBuilder().setTitle("退出 " + device.title + "？")
                        .setMessage("将结束本账号在该设备上的全部登录。")
                        .setNegativeButton("取消") { _, _ -> openDevices(client) }
                        .setPositiveButton("确认退出") { _, _ ->
                            if (session === client) request({ client.revokeDevice(device) }) { openDevices(client) }
                        }.show()
                }
                detail.show()
            }.setNegativeButton("关闭", null).setPositiveButton("刷新") { _, _ -> openDevices(client) }.show()
        }
    }

    private fun catalog() {
        val client = session ?: return
        films = films.filter { client.visible(it.key) }
        detail = false
        inShelf = false
        screen()
        body.addView(row().apply {
            addView(text(client.name, 20).apply { maxLines = 1 }, flex())
            if (client.canUseShelf) addView(button("在线片单") {
                position = anchor()
                request({ client.shelf() }) { shelf = it; showShelf() }
            }, LinearLayout.LayoutParams(-2,-2).apply { marginEnd = dp(6) })
            addView(button("设备") { openDevices(client) }.apply { contentDescription = "登录设备" },
                LinearLayout.LayoutParams(-2, -2).apply { marginEnd = dp(6) })
            addView(button("退出登录") { logout(client) })
        })
        val search = field(if (channel == Channel.extras) "搜索短剧" else "搜索在线影视库").apply {
            imeOptions = android.view.inputmethod.EditorInfo.IME_ACTION_SEARCH
            setText(term)
            setOnEditorActionListener { _,_,_ ->
                getSystemService(android.view.inputmethod.InputMethodManager::class.java)
                    .hideSoftInputFromWindow(windowToken, 0)
                load(text.toString().trim())
                true
            }
        }
        body.addView(row().apply {
            addView(search, flex())
            if (term.isEmpty() && searches.isNotEmpty()) {
                lateinit var recent: Button
                recent = button("最近搜索") {
                    search.clearFocus()
                    getSystemService(android.view.inputmethod.InputMethodManager::class.java)
                        .hideSoftInputFromWindow(search.windowToken, 0)
                    val choices = searches.toTypedArray()
                    dialogBuilder()
                        .setTitle("本次登录的最近搜索")
                        .setItems(choices) { _, i -> load(choices[i]) }
                        .setNegativeButton("取消", null)
                        .setNeutralButton("清空最近搜索") { _, _ ->
                            searches.clear()
                            recent.visibility = View.GONE
                        }.show()
                }
                addView(recent, LinearLayout.LayoutParams(-2, -2).apply { marginEnd = dp(6) })
            }
            addView(button("搜索", true) { load(search.text.toString().trim()) })
        })
        if (term.isNotEmpty()) body.addView(button("返回" + channel.title) { load("") })
        else {
            val tabs = row()
            var selected: View? = null
            if (privateArea) {
                tabs.addView(button("退出专区") { switchArea(client, CatalogZone.LIBRARY) })
            } else if (client.areas.isNotEmpty()) {
                tabs.addView(button("专区") { pinScreen(client) })
            }
            for (section in Channel.entries) {
                if (section == Channel.extras && !client.canBrowseExtras) continue
                if (client.activeZone == CatalogZone.BL && section != Channel.extras) continue
                val tab = button(section.title, section == channel) {
                    if (section != channel) load("", section = section, order = when {
                        section == Channel.extras -> BrowseSort.recent
                        channel == Channel.extras -> BrowseSort.newGood
                        else -> sort
                    })
                }.apply { textSize = 14f; minimumWidth = 0; minWidth = dp(48); setPadding(dp(6), 0, dp(6), 0) }
                tabs.addView(tab, LinearLayout.LayoutParams(maxOf(dp(48), tab.paint.measureText(section.title).toInt() + dp(16)), dp(48)).apply { marginEnd = dp(4) })
                if (section == channel) selected = tab
            }
            val strip = HorizontalScrollView(this).apply {
                isHorizontalScrollBarEnabled = false
                addView(tabs)
                post { selected?.let { scrollTo(it.left - (width - it.width) / 2, 0) } }
            }
            val order = button(sort.title + " ▾") {
                dialogBuilder().setTitle("排序方式")
                    .setSingleChoiceItems(BrowseSort.entries.map { it.title }.toTypedArray(), sort.ordinal) { dialog, i ->
                        dialog.dismiss()
                        if (sort.ordinal != i) load("", order = BrowseSort.entries[i])
                    }.show()
            }.apply { textSize = 14f; setPadding(dp(6), 0, 0, 0); setTextColor(mint); setBackgroundColor(Color.TRANSPARENT) }
            body.addView(row().apply { addView(strip, flex()); addView(order) })
        }
        val count = text(if (films.isEmpty()) "暂无影片" else "已显示 ${films.size} 部", 14).apply { setTextColor(mint) }
        body.addView(row().apply {
            addView(count, flex())
            if (client.canPlay && client.member != null) addView(button("站点续播") {
                showSiteHistory(client)
            }.apply { setTextColor(mint); setBackgroundColor(Color.TRANSPARENT) })
            if (term.isEmpty() && sort == BrowseSort.random) addView(button("换一批", true) { load("") })
        })
        posterGrid(client, films, emptyMap(), position, next?.let { offset ->
            button("加载更多") { load(term, offset) }
        })
    }
    private var resumeDialog: AlertDialog? = null

    private fun showSiteHistory(client: CatalogClient) {
        request({ SiteResume.read(client) }) { entries ->
            if (entries.isEmpty()) {
                resumeDialog = dialogBuilder().setTitle("站点续播")
                    .setMessage("当前已加载的影片中没有可续播记录。").setNegativeButton("关闭", null).show()
                return@request
            }
            chooseRow("站点续播", "搜索片名、集名或 #序号", "没有匹配的续播记录",
                entries.map { it.label }, meters = entries.map { (it.position.time * 1000 / it.position.duration).toInt() }) { index ->
                val entry = entries[index]
                val key = progressKey(client, entry.id) ?: return@chooseRow
                val sync = ProgressSync(client, progress)
                val local = sync.local(key)
                val here = local?.let { progressClock(it.time) } ?: "暂无记录"
                resumeDialog = dialogBuilder().setTitle("采用站点进度？")
                    .setMessage(entry.label + "\n\n本机  " + here + "\n仅更新本机这一集。")
                    .setNegativeButton("取消", null)
                    .setPositiveButton("采用并查看详情") { _, _ ->
                        position = anchor()
                        request({
                            val (film, selected) = entry.resolve(client)
                            Triple(film, selected, client.poster(film.poster))
                        }, onError = { reason ->
                            resumeDialog = dialogBuilder().setTitle("未更改本机进度")
                                .setMessage(reason).setNegativeButton("关闭", null)
                                .setPositiveButton("刷新记录") { _, _ -> showSiteHistory(client) }.show()
                        }) { (film, selected, cover) ->
                            if (session === client) {
                                sync.save(key, entry.position, matched = true)
                                automaticNext = false
                                episodeIndex = selected
                                line = entry.position.line
                                syncNotice = null
                                showFilm(film, cover)
                            }
                        }
                    }.show()
            }
        }
    }

    private fun preferredEpisode(client: CatalogClient, item: CatalogFilm): Pair<Int, String> {
        val episodes = item.episodes.ifEmpty { listOf(Episode(item.key, item.title)) }
        var newest = -1L
        var choice = (item.shortEpisodes().firstOrNull()?.index ?: 0) to "domestic"
        for ((index, episode) in episodes.withIndex()) {
            val key = progressKey(client, episode.key) ?: break
            if (progress.getLong(key, 0L) < 1000) continue
            val updated = progress.getLong("$key.time", 0L)
            if (updated > newest) {
                newest = updated
                choice = index to if (progress.getString("$key.line", null) == "international") "international" else "domestic"
            }
        }
        return choice
    }

    private fun openFilm(client: CatalogClient, film: CatalogFilm) {
        if (busy) return
        if (inShelf) shelfPosition = anchor() else position = anchor()
        request({
            val item = client.detail(film)
            val notice = ProgressSync(client, progress).reconcile(item)
            Triple(item, client.poster(item.poster), preferredEpisode(client, item) to notice)
        }) { (item, cover, preferred) ->
            automaticNext = false
            episodeIndex = preferred.first.first
            line = preferred.first.second
            syncNotice = preferred.second
            showFilm(item, cover)
        }
    }

    private fun posterGrid(client: CatalogClient, items: List<CatalogFilm>, marks: Map<String, WatchMark>,
                           start: Anchor, footer: View? = null) {
        val list = ListView(this)
        list.setItemsCanFocus(true)
        grid = list
        scroll.removeView(body)
        body.layoutParams = AbsListView.LayoutParams(-1, -2)
        body.setPadding(dp(16), dp(12), dp(16), 0)
        list.addHeaderView(body, null, false)
        if (footer != null) list.addFooterView(footer, null, false)
        list.divider = null
        list.setBackgroundColor(ink)
        if (Build.VERSION.SDK_INT >= 30) list.setOnApplyWindowInsetsListener { v, insets ->
            val p = insets.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout() or WindowInsets.Type.ime())
            v.setPadding(p.left, p.top, p.right, p.bottom)
            insets
        }
        var width = 0
        fun layout(available: Int, restore: Anchor) {
            width = available
            columns = ((available - dp(16)) / dp(152)).coerceIn(1, 8)
            list.adapter = PosterRows(this, client, items, marks, columns, (available - dp(20)) / columns,
                worker, { grid === list && session === client && !isDestroyed }, { openFilm(client, it) })
            list.setSelectionFromTop(if (restore.item < 0) 0 else restore.item / columns + 1, restore.top)
        }
        list.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
            val available = list.width - list.paddingLeft - list.paddingRight
            if (available > dp(120) && width != available) {
                val restore = if (width == 0) start else anchor()
                list.post { if (grid === list && width != available) layout(available, restore) }
            }
        }
        setContentView(list)
    }

    private fun returnToList() {
        if (inShelf) showShelf() else catalog()
    }

    private fun showShelf() {
        val client = session ?: return
        val snapshot = shelf?.let { data -> data.copy(entries = data.entries.filter { client.visible(it.film.key) }) } ?: return
        inShelf = true
        detail = false
        screen()
        body.addView(row().apply {
            addView(button("‹  影视库") { catalog() })
            addView(text("在线片单", 20).apply { gravity = Gravity.CENTER }, flex())
            addView(button("刷新") {
                request({ client.shelf() }) { shelf = it; shelfPosition = Anchor(); showShelf() }
            })
        })
        val query = field("搜索片单").apply {
            setText(shelfQuery)
            imeOptions = android.view.inputmethod.EditorInfo.IME_ACTION_SEARCH
        }
        fun search() {
            getSystemService(android.view.inputmethod.InputMethodManager::class.java)
                .hideSoftInputFromWindow(query.windowToken, 0)
            shelfQuery = query.text.toString().trim()
            shelfPosition = Anchor()
            showShelf()
        }
        query.setOnEditorActionListener { _, _, _ -> search(); true }
        body.addView(row().apply {
            addView(query, flex())
            addView(button("搜索", true) { search() })
        })
        body.addView(row().apply {
            for (option in listOf(null) + WatchMark.entries) {
                addView(button(option?.title ?: "全部", option == shelfFilter) {
                    shelfFilter = option
                    search()
                }, flex().apply { marginEnd = dp(4) })
            }
        })
        val matches = snapshot.entries.filter {
            (shelfFilter == null || it.mark == shelfFilter) && it.film.title.contains(shelfQuery, ignoreCase = true)
        }
        body.addView(text(when {
            snapshot.entries.isEmpty() -> "片单为空，在影片详情中标记想看或看过"
            matches.isEmpty() -> "没有匹配的影片"
            else -> "共 ${matches.size} 部"
        }, 14).apply { setTextColor(Color.LTGRAY) })
        posterGrid(client, matches.map { it.film }, matches.associate { it.film.key to it.mark }, shelfPosition)
    }

    private fun shelfControls(client: CatalogClient, item: CatalogFilm) {
        val controls = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        body.addView(controls)
        fun render() {
            controls.removeAllViews()
            val snapshot = shelf
            if (snapshot == null) {
                controls.addView(button("标记观看状态") {
                    request({ client.shelf() }) { shelf = it; render() }
                })
                return
            }
            val current = snapshot.markFor(item.key)
            controls.addView(row().apply {
                for (mark in WatchMark.entries) {
                    if (mark == WatchMark.WATCHING && !item.episodic && current != mark) continue
                    val title = if (current == mark) "✓ " + mark.title else mark.title
                    addView(button(title, current == mark) {
                        request({ client.mark(snapshot, item, mark) }) { updated ->
                            shelf = updated
                            render()
                            if (updated.conflict) controls.addView(text("片单已在其他设备更新，请核对后重新选择。", 14)
                                .apply { setTextColor(Color.rgb(255,190,96)) })
                        }
                    }.apply { isSelected = current == mark }, flex().apply { marginEnd = dp(4) })
                }
            })
        }
        render()
    }

    private fun compareProgress(client: CatalogClient, item: CatalogFilm, episode: Episode, refresh: () -> Unit) {
        val key = progressKey(client, episode.key) ?: return
        val sync = ProgressSync(client, progress)
        request({ client.readProgress() }) { snapshot ->
            val entries = snapshot.getJSONArray("entries")
            val remote = (0 until entries.length()).map { entries.getJSONObject(it) }
                .firstOrNull { it.getString("id") == episode.key }?.let(Position::remote)
            val local = sync.local(key)
            fun describe(value: Position?) = if (value == null) "暂无记录" else
                progressClock(value.time)
            val message = "本机  " + describe(local) + "\n站点  " + describe(remote) +
                if (local?.valid == true) "\n\n上传包含片名、剧集、片源标识与进度。站点保留最近 50 条。"
                else if (local != null) "\n旧记录缺少时长，请播放后再上传。" else ""
            val dialog = dialogBuilder().setTitle(episode.label).setMessage(message)
                .setNegativeButton("取消", null)
            if (remote != null || local != null) dialog.setNeutralButton(if (remote == null) "清除本机进度" else "采用站点进度") { _, _ ->
                sync.save(key, remote, true)
                line = remote?.line ?: line
                syncNotice = null
                refresh()
            }
            if (local?.valid == true || (remote != null && local == null)) {
                dialog.setPositiveButton(if (local == null) "清除站点进度" else "上传本机进度") { _, _ ->
                    request({ client.writeProgress(snapshot, mapOf(episode.key to local?.let { client.progressEntry(item, episode, it) })) }) {
                        sync.save(key, local, true)
                        syncNotice = null
                        refresh()
                    }
                }
            }
            dialog.show()
        }
    }

    private var pickerDialog: AlertDialog? = null

    private fun chooseVersion(versions: List<Episode>, select: (Int) -> Unit, dismissed: (() -> Unit)? = null) {
        val rows = versions.map { listOf(it.heading, it.specs, it.label).filter(String::isNotBlank).distinct().joinToString("\n") }
        chooseRow("版本与剧集", "搜索版本、规格或序号（如 #2）", "没有匹配的版本或剧集",
            rows, episodeIndex, versions = versions, meters = versions.map { part ->
                val client = session ?: return@map 0
                val saved = progressKey(client, part.key)?.let(ProgressSync(client, progress)::local)
                if (saved == null || !saved.valid) 0 else (saved.time * 1000 / saved.duration).toInt()
            }, dismissed = dismissed, select = select)
    }

    private fun chooseRow(title: String, hint: String, empty: String, rows: List<String>,
                          current: Int = -1, versions: List<Episode>? = null, meters: List<Int>? = null, episodes: List<ShortEpisode>? = null, dismissed: (() -> Unit)? = null, select: (Int) -> Unit) {
        val query = field(hint)
        val results = ListView(this)
        val count = text("", 14).apply { setTextColor(Color.LTGRAY) }
        val panel = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16), dp(8), dp(16), 0)
            addView(query)
            addView(count)
            addView(results, LinearLayout.LayoutParams(-1, dp(285), 1f))
        }
        val dialog = dialogBuilder().setTitle(title)
            .setView(panel).setNegativeButton("关闭", null).create()
        var matches = rows.indices.toList()
        val adapter = object : BaseAdapter() {
            override fun getCount() = matches.size
            override fun getItem(position: Int) = matches[position]
            override fun getItemId(position: Int) = matches.getOrNull(position)?.toLong() ?: AdapterView.INVALID_ROW_ID
            override fun getView(position: Int, convertView: View?, parent: ViewGroup): View {
                val index = getItem(position)
                val row = convertView as? LinearLayout ?: LinearLayout(parent.context).apply {
                    orientation = LinearLayout.VERTICAL
                    addView(text("", 16).apply {
                        minimumHeight = dp(52)
                        gravity = Gravity.CENTER_VERTICAL
                        setLineSpacing(dp(3).toFloat(), 1f)
                    })
                    if (meters != null) {
                        setPadding(0, dp(4), 0, dp(10))
                        addView(ProgressBar(parent.context, null, android.R.attr.progressBarStyleHorizontal).apply {
                            max = 1000
                            progressTintList = android.content.res.ColorStateList.valueOf(mint)
                        }, -1, dp(6))
                    }
                }
                (row.getChildAt(0) as TextView).apply {
                    setTextColor(if (index == current) mint else Color.WHITE)
                    text = if (episodes == null) "#${index + 1}  " + rows[index] else rows[index]
                    isSelected = index == current
                }
                if (meters != null) (row.getChildAt(1) as ProgressBar).progress = meters[index]
                return row
            }
        }
        results.adapter = adapter
        results.setOnItemClickListener { _, _, position, _ ->
            val index = matches.getOrNull(position) ?: return@setOnItemClickListener
            dialog.dismiss()
            select(index)
        }
        fun filter(value: String) {
            val terms = value.splitToSequence(' ', '　', '\t').filter(String::isNotBlank).toList()
            val search = episodes?.let { ShortSearch(value) }
            val versionSearch = versions?.let { VersionSearch(value) }
            matches = rows.indices.filter { index ->
                if (episodes != null && search != null) return@filter search.matches(episodes[index])
                if (versions != null && versionSearch != null) return@filter versionSearch.matches(index, rows[index], versions[index].version)
                terms.all { if (it.startsWith("#")) it == "#${index + 1}" else rows[index].contains(it, ignoreCase = true) }
            }
            count.text = if (matches.isEmpty()) empty else "${matches.size} / ${rows.size} 项"
            adapter.notifyDataSetChanged()
            if (matches.isNotEmpty()) results.setSelection(if (terms.isEmpty()) current.coerceAtLeast(0) else 0)
        }
        query.addTextChangedListener(object : android.text.TextWatcher {
            override fun afterTextChanged(value: android.text.Editable?) = filter(value.toString())
            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {}
        })
        val dialogGeneration = generation
        dialog.setOnDismissListener {
            if (pickerDialog === dialog) pickerDialog = null
            if (generation == dialogGeneration) dismissed?.invoke()
        }
        pickerDialog = dialog
        dialog.window?.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_HIDDEN)
        if (current in rows.indices) {
            dialog.setButton(AlertDialog.BUTTON_NEUTRAL, "定位当前 #${current + 1}", null as android.content.DialogInterface.OnClickListener?)
        }
        dialog.show()
        if (current in rows.indices) {
            dialog.getButton(AlertDialog.BUTTON_NEUTRAL).setOnClickListener {
                getSystemService(android.view.inputmethod.InputMethodManager::class.java)
                    .hideSoftInputFromWindow(query.windowToken, 0)
                query.text.clear()
                results.setSelection(current)
            }
        }
        dialog.window?.setBackgroundDrawable(GradientDrawable().apply {
            cornerRadius = dp(20).toFloat()
            setColor(Color.rgb(22, 31, 42))
        })
        dialog.window?.setLayout(minOf(dp(540), resources.displayMetrics.widthPixels - dp(32)), ViewGroup.LayoutParams.WRAP_CONTENT)
        filter("")
    }

    private fun showFilm(item: CatalogFilm, cover: Bitmap?, completedKey: String? = null) {
        if (session?.visible(item.key) != true) return returnToList()
        detail = true
        screen()
        body.addView(button(if (inShelf) "‹  返回片单" else "‹  返回列表") { returnToList() }.apply {
            setBackgroundColor(Color.TRANSPARENT)
            setTextColor(mint)
            gravity = Gravity.START or Gravity.CENTER_VERTICAL
        })
        val header = row()
        cover?.let { bitmap ->
                header.addView(ImageView(this).apply {
                    setImageBitmap(bitmap)
                    scaleType = ImageView.ScaleType.CENTER_CROP
                    background = GradientDrawable().apply { cornerRadius = dp(12).toFloat(); setColor(ink) }
                    clipToOutline = true
                }, LinearLayout.LayoutParams(dp(106), dp(159)).apply { marginEnd = dp(12) })
        }
        header.addView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(text(item.title, 24))
            if (item.info.isNotBlank()) addView(text(item.info, 15).apply { setTextColor(mint) })
        }, flex())
        body.addView(header, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(16) })
        fun description() {
            for (line in item.credits) body.addView(text(line, 15).apply {
                setTextColor(if (line.startsWith("★")) Color.rgb(255, 210, 97) else Color.LTGRAY)
            })
            if (item.description.isNotBlank()) body.addView(text(item.description).apply {
                setTextColor(Color.rgb(180, 198, 213))
                setLineSpacing(dp(4).toFloat(), 1f)
            })
        }
        val client = session ?: return
        if (client.canUseShelf) shelfControls(client, item)
        if (!client.canPlay) {
            val status = text("当前账号仅可浏览", 14)
            body.addView(status)
            body.addView(button("刷新观看权限") {
                request({
                    if (!client.refreshAccess()) null
                    else ProgressSync(client, progress).reconcile(item) to preferredEpisode(client, item)
                }, onError = { status.text = "刷新失败，请稍后重试" }) { updated ->
                    if (updated == null) status.text = "尚未获得观看权限"
                    else {
                        syncNotice = updated.first
                        episodeIndex = updated.second.first
                        line = updated.second.second
                        showFilm(item, cover)
                    }
                }
            })
            description()
            return
        }
        val variants = item.episodes.ifEmpty { listOf(Episode(item.key, item.title)) }
        val seriesVersions = if (item.episodic && !item.extras) variants.map { it.version } else null
        fun stepIndex(forward: Boolean) = seriesVersions?.let { seriesStep(it, episodeIndex, forward) }
            ?: (episodeIndex + if (forward) 1 else -1)
        val offer = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        val sync = ProgressSync(client, progress)
        val watched = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        fun displayPosition() {
            watched.removeAllViews()
            val key = progressKey(client, variants[episodeIndex].key) ?: return
            val pos = sync.local(key) ?: return
            val total = if (pos.valid) " / " + progressClock(pos.duration) else ""
            watched.addView(text("已看 " + progressClock(pos.time) + total, 14).apply { setTextColor(mint) })
            if (pos.valid) watched.addView(ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal).apply {
                max = 1000
                progress = (pos.time * 1000 / pos.duration).toInt()
                progressTintList = android.content.res.ColorStateList.valueOf(mint)
            }, -1, dp(6))
        }
        displayPosition()
        val shorts = item.shortEpisodes()
        if (item.episodes.isNotEmpty()) {
            val heading = text("版本与剧集", 17)
            val specs = text("", 14).apply { setTextColor(Color.rgb(175, 200, 215)) }
            fun displaySpecs() {
                specs.text = variants[episodeIndex].specs
                specs.visibility = if (specs.text.isBlank()) View.GONE else View.VISIBLE
            }
            if (shorts.size > 1) {
                body.addView(text("短剧", 17))
            } else if (variants.size > 1) {
                val picker = button(variants[episodeIndex].heading) {}
                body.addView(row().apply {
                    addView(heading, flex())
                    addView(button(if (item.episodic) "搜索选集" else "搜索版本") { picker.performClick() }.apply {
                        setBackgroundColor(Color.TRANSPARENT)
                        setTextColor(mint)
                    })
                })
                val previous = button(if (item.episodic) "上一集" else "前一项") {}
                val next = button(if (item.episodic) "下一集" else "后一项") {}
                fun updateSteps() {
                    heading.text = "版本与剧集  ·  ${episodeIndex + 1} / ${variants.size}"
                    picker.text = variants[episodeIndex].heading
                    previous.isEnabled = stepIndex(false) in variants.indices
                    next.isEnabled = stepIndex(true) in variants.indices
                    for (step in listOf(previous, next)) step.alpha = if (step.isEnabled) 1f else .35f
                }
                fun select(index: Int) {
                    if (busy || index == episodeIndex || index !in variants.indices) return
                    episodeIndex = index
                    showFilm(item, cover)
                }
                previous.setOnClickListener { select(stepIndex(false)) }
                next.setOnClickListener { select(stepIndex(true)) }
                picker.setOnClickListener { if (!busy) chooseVersion(variants, ::select) }
                updateSteps()
                body.addView(row().apply {
                    addView(previous)
                    addView(picker, flex().apply { marginStart = dp(5); marginEnd = dp(5) })
                    addView(next)
                })
            } else {
                body.addView(heading)
                body.addView(text(variants.single().heading))
            }
            displaySpecs()
            body.addView(specs)
        }
        body.addView(watched)
        syncNotice?.let { body.addView(text(it, 14).apply { setTextColor(Color.rgb(255,190,96)) }) }
        if (client.member != null) body.addView(row().apply {
            addView(button(if (sync.enabled) "关闭自动同步" else "开启自动同步") {
                if (sync.enabled) {
                    syncNotice = null
                    sync.enabled = false
                    showFilm(item, cover)
                } else dialogBuilder().setTitle("开启自动同步？")
                    .setMessage("当前站点和账号下，打开影片或退出播放时同步该作品的片名、剧集、片源标识和进度。播完会同步清除，站点保留最近 50 条。")
                    .setNegativeButton("取消", null).setPositiveButton("开启并同步") { _, _ ->
                        request({ sync.reconcile(item, enable = true) to preferredEpisode(client, item) }) { (notice, preferred) ->
                            syncNotice = notice
                            episodeIndex = preferred.first
                            line = preferred.second
                            showFilm(item, cover)
                        }
                    }.show()
            }, flex().apply { marginEnd = dp(8) })
            addView(button("比较本集进度") {
                compareProgress(client, item, variants[episodeIndex]) { showFilm(item, cover) }
            }, flex())
        }, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(10) })
        fun followingShort(): ShortEpisode? {
            if (!item.extras) return null
            val currentKey = variants[episodeIndex].key
            val last = shorts.indexOfLast { variants[it.index].key == currentKey }
            if (last < 0) return null
            return shorts.asSequence().drop(last + 1)
                .firstOrNull { shorts[last].number == null || it.number != shorts[last].number }
        }
        val series = if (item.extras) shorts.any { it.index != episodeIndex } else item.episodic
        if (series && variants.size > 1) body.addView(CheckBox(this).apply {
            text = "自动播放下一集"
            setTextColor(Color.WHITE)
            isChecked = automaticNext
            setOnCheckedChangeListener { _, enabled -> automaticNext = enabled }
        })
        val episode = variants[episodeIndex]
        val route = line
        val storage = progressKey(client, episode.key)
        val start = storage?.let { progress.getLong(it,0L) } ?: 0L
        val action = if (start > 0) "继续观看 · " + progressClock(start) else "立即播放"
        fun currentShort(positionMs: Long): Int? {
            val indices = shorts.indices.asSequence().filter { shorts[it].index == episodeIndex }
            return indices.filter { shorts[it].startMs <= positionMs }.maxByOrNull { shorts[it].startMs }
                ?: indices.minByOrNull { shorts[it].startMs }
        }
        fun adjacentShort(positionMs: Long, forward: Boolean): ShortEpisode? {
            val current = currentShort(positionMs) ?: return null
            val step = if (forward) 1 else -1
            var index = current + step
            while (index in shorts.indices) {
                val row = shorts[index]
                if (row.number == null || row.number != shorts[current].number) {
                    if (row.index != episodeIndex || (if (forward) row.startMs > positionMs else row.startMs < shorts[current].startMs))
                        return row
                }
                index += step
            }
            return null
        }
        fun chooseShort(resume: (() -> Unit)? = null, select: (ShortEpisode) -> Unit) {
            chooseRow("全部剧集", "输入集号或标题", "没有匹配的剧集", shorts.map { it.label },
                episodes = shorts, dismissed = resume) { index -> select(shorts[index]) }
        }
        fun playFrom(position: Long, target: Episode = episode) {
            if (!client.visible(item.key) || stream != null || route != line || session !== client || target != variants[episodeIndex]) return
            val targetKey = progressKey(client, target.key)
            val before = targetKey?.let(sync::local)
            var requestedIndex: Int? = null
            var requestedStart: Long? = null
            fun selectShort(active: MoviePlayer, selected: ShortEpisode) {
                if (session !== client || active !== movie || stream == null) return
                if (variants[selected.index].key == target.key) {
                    active.jumpToEpisode(selected.startMs)
                } else {
                    requestedIndex = selected.index
                    requestedStart = selected.startMs
                    stopStream(true, StreamExit.NEXT)
                }
            }
            fun nextShort(positionMs: Long): (() -> Unit)? {
                val active = movie ?: return null
                val next = adjacentShort(positionMs, true) ?: return null
                return { selectShort(active, next) }
            }
            val picker: ((() -> Unit) -> Unit)? = if (shorts.size > 1) ({ resume ->
                val active = movie
                chooseShort(resume) { selected ->
                    if (active != null) selectShort(active, selected)
                }
            }) else if (item.episodic && variants.size > 1) ({ resume ->
                chooseVersion(variants, { index ->
                    if (index != episodeIndex && variants[index].key.isNotBlank() &&
                        variants[index].key != target.key && session === client && stream != null) {
                        requestedIndex = index
                        stopStream(true, StreamExit.NEXT)
                    }
                }, resume)
            }) else null
            val nextPart = followingShort()
            val nextIndex = if (item.extras) nextPart?.index ?: -1 else stepIndex(true)
            returnToFilm = { reason ->
                val finished = target.key.takeIf { reason == StreamExit.ENDED }
                val advance = reason == StreamExit.NEXT || (finished != null && automaticNext)
                fun resumeDetail() {
                    val destination = requestedIndex ?: nextIndex
                    val following = variants.getOrNull(destination)
                    if (advance && (series || requestedStart != null) && (hasWindowFocus() || requestedIndex != null && isResumedForPlayback) &&
                        session === client && stream == null && variants[episodeIndex] == target &&
                        following != null && following.key.isNotBlank() && following.key != target.key) {
                        episodeIndex = destination
                        val resume = progressKey(client, following.key)?.let(sync::local)?.time ?: 0L
                        playFrom(requestedStart ?: nextPart?.startMs ?: resume, following)
                    } else showFilm(item, cover, finished)
                }
                if (sync.enabled && session === client && targetKey?.let(sync::local) != before) {
                    showFilm(item, cover, finished)
                    request({ sync.reconcile(item) }) { notice ->
                        syncNotice = notice
                        resumeDetail()
                    }
                } else resumeDetail()
            }
            val following = variants.getOrNull(nextIndex)
            val canAdvance = series && following != null && following.key.isNotBlank() && following.key != target.key
            startStream(client, target, route, position, targetKey, canAdvance, picker,
                if (shorts.isNotEmpty()) ::nextShort else null)
        }
        if (shorts.size > 1) {
            fun playShort(selected: ShortEpisode) {
                if (busy || stream != null || session !== client) return
                episodeIndex = selected.index
                playFrom(selected.startMs, variants[episodeIndex])
            }
            fun stepButton(forward: Boolean): Button {
                val target = adjacentShort(start, forward)
                val title = if (forward) "下一集" else "上一集"
                return button(title) { target?.let(::playShort) }.apply {
                    isEnabled = target != null
                    alpha = if (isEnabled) 1f else .35f
                    contentDescription = target?.let { "播放$title · "+it.label } ?: title
                }
            }
            body.addView(row().apply {
                addView(stepButton(false))
                addView(button("全部剧集 · ${shorts.size} 集") { chooseShort(select = ::playShort) },
                    flex().apply { marginStart = dp(5); marginEnd = dp(5) })
                addView(stepButton(true))
            })
        }
        val chapters = episode.startOptions(storage?.let(sync::local)?.duration ?: 0)
        var selected = -1
        val confirm = button(action, true) {
            playFrom(chapters.getOrNull(selected)?.startMs ?: start)
        }
        if (chapters.isNotEmpty()) {
            val choices = listOf(if (start > 0) action else "从头播放") + chapters.map { it.display }
            val picker = button("从章节开始  ▾") {
                dialogBuilder()
                    .setTitle("选择起播位置")
                    .setSingleChoiceItems(choices.toTypedArray(), selected + 1) { dialog, index ->
                        selected = index - 1
                        confirm.text = if (index == 0) action else "播放 · " + choices[index]
                        dialog.dismiss()
                    }
                    .setNegativeButton("取消", null).show()
            }
            offer.addView(picker, LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(8) })
        }
        if (start > 0) episode.shortLabel(start)?.let { label ->
            offer.addView(text("上次看到 · $label", 15).apply { setTextColor(mint) })
        }
        offer.addView(confirm)
        if (start > 0) {
            val replay = currentShort(start)?.let { shorts[it] }
            offer.addView(button(if (replay == null) "从头播放" else "重播本集") {
                playFrom(replay?.startMs ?: 0L)
            })
        }
        if (storage != null) sync.local(storage)?.let { position ->
            offer.addView(button("清除本集进度") {
                val synced = sync.enabled
                val scope = if (synced) "将从本机和当前站点清除，其他设备同步后也会移除。" else "只清除本机的这条进度。"
                dialogBuilder().setTitle("清除观看进度？")
                    .setMessage(listOf(item.title, episode.label, progressClock(position.time)).distinct().joinToString(" · ") + "\n" + scope)
                    .setNegativeButton("取消", null)
                    .setPositiveButton("清除") { _, _ ->
                        if (session === client && variants[episodeIndex].key == episode.key) {
                            request({ sync.clearEpisode(episode.key, position, synced) }) {
                                syncNotice = null
                                showFilm(item, cover)
                            }
                        }
                    }.show()
            })
        }
        body.addView(offer)
        val nextPart = followingShort()
        val nextIndex = if (item.extras) nextPart?.index ?: -1 else stepIndex(true)
        val following = variants.getOrNull(nextIndex)
        if (series && completedKey == variants[episodeIndex].key && following != null &&
            following.key.isNotBlank() && following.key != completedKey) {
            val resume = nextPart?.startMs ?: progressKey(client, following.key)?.let(sync::local)?.time ?: 0L
            val suffix = if (nextPart == null && resume > 0) " · " + progressClock(resume) else ""
            offer.addView(button("播放下一集 · " + (nextPart?.label ?: following.label) + suffix, true) {
                if (stream == null && session === client && variants[episodeIndex].key == completedKey) {
                    episodeIndex = nextIndex
                    playFrom(resume, following)
                }
            })
            offer.post { offer.requestRectangleOnScreen(Rect(0, 0, offer.width, offer.height)) }
        }
        description()
    }

    private fun startStream(client: CatalogClient, episode: Episode, route: String,
                            start: Long, storage: String?, canAdvance: Boolean, picker: ((() -> Unit) -> Unit)?,
                            nextShort: ((Long) -> (() -> Unit)?)?, recovering: Boolean = false) {
        screen()
        var position = start
        val status = text(if (recovering) "正在刷新影片地址…" else "正在获取影片地址", 20)
        body.addView(status)
        body.addView(button("取消播放") { stopStream(true) })
        fun fail(error: Throwable) {
            if (error is CatalogError && error.expired) {
                stopStream(false)
                forgetSession()
                clear()
                login(error.reason)
            } else {
                val restore = returnToFilm
                stopStream(false)
                returnToFilm = restore
                screen()
                body.addView(text((error as? CatalogError)?.reason ?: "播放中断，请检查网络后重试"))
                if (error is java.io.IOException || (error as? CatalogError)?.retryable == true) {
                    val retry = if (position > 0) "从 ${progressClock(position)} 重试" else "重试播放"
                    val retryButton = button(retry, true) {
                        if (stream == null && session === client && returnToFilm === restore &&
                            !isFinishing && !isDestroyed) startStream(client, episode, route, position, storage, canAdvance, picker, nextShort)
                    }
                    body.addView(retryButton)
                    fun refreshRetry() {
                        val wait = client.playbackDelaySeconds()
                        retryButton.isEnabled = wait == 0L
                        retryButton.alpha = if (wait > 0) 0.7f else 1f
                        retryButton.text = if (wait > 0) "$wait 秒后可重试" else retry
                        if (wait > 0) retryButton.postDelayed({
                            if (retryButton.isAttachedToWindow && session === client && !isDestroyed && !isFinishing)
                                refreshRetry()
                        }, 1000)
                    }
                    refreshRetry()
                }
                body.addView(button("返回详情") { stopStream(true) })
            }
        }
        stream = StreamSession(client, worker, episode.key, allowRetry = !recovering,
            waiting = { seconds -> status.text = "正在等待站点响应，已等 $seconds 秒" },
            ready = { grant ->
                val player = MoviePlayer(this, episode.label,
                    captionPrefs = progress, captionId = storage,
                    receivedBytes = grant::receivedBytes,
                    prepare = { engine, from -> engine.setMediaSource(grant.source(),from) },
                    remember = { pos, duration ->
                        position = pos
                        if (storage != null) ProgressSync(client, progress).save(storage, if (pos == 0L) null else Position(pos, duration, route))
                    },
                    onReturn = { stopStream(true) },
                    onFailure = { failure, target ->
                        if (target != null) position = target
                        if (failure == PlayerFailure.EXPIRED && !recovering && session === client && !isFinishing && !isDestroyed) {
                            val restore = returnToFilm
                            stopStream(false)
                            returnToFilm = restore
                            startStream(client, episode, route, position, storage, canAdvance, picker, nextShort, recovering = true)
                        } else fail(CatalogError(failure.message, retryable = true))
                    },
                    minimumProgressMs = 1000, chapters = episode.chapters, episodeTitle = episode::shortLabel,
                    autoplay = if (canAdvance) this::automaticNext else null,
                    onPick = picker,
                    onNext = nextShort ?: if (canAdvance) ({ _ -> { stopStream(true, StreamExit.NEXT) } }) else null,
                    onEnded = { stopStream(true, StreamExit.ENDED) })
                movie = player
                player.start(start)
            },
            failed = { fail(it) })
        stream!!.begin()
    }
}
