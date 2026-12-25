package local.wwp.cinema

import android.net.Uri
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.LruCache
import org.json.JSONObject
import org.json.JSONArray
import java.io.ByteArrayOutputStream
import java.net.CookieManager
import java.net.HttpURLConnection
import java.net.URL

internal class CatalogError(val reason: String, val expired: Boolean = false, val conflict: Boolean = false, val unsupported: Boolean = false,
    val retryable: Boolean = false) : Exception(reason)

internal data class Chapter(val title: String, val startMs: Long, val number: Int = 0) {
    val episodeLabel: String get() {
        val prefix = "第 $number 集"
        return if (prefix == title) prefix else "$prefix · $title"
    }
    val display: String get() {
        val seconds = startMs / 1000
        val time = if (seconds >= 3600) "%d:%02d:%02d".format(seconds / 3600, seconds / 60 % 60, seconds % 60)
            else "%02d:%02d".format(seconds / 60, seconds % 60)
        return "$time    $title"
    }

    companion object {
        fun parse(rows: JSONArray?): List<Chapter> {
            if (rows == null) return emptyList()
            val seen = mutableSetOf<Int>()
            return (0 until rows.length()).mapNotNull { i ->
                val row = rows.optJSONObject(i) ?: return@mapNotNull null
                val number = (row.opt("episodeNumber") as? Number)?.toDouble() ?: return@mapNotNull null
                val seconds = (row.opt("startSeconds") as? Number)?.toDouble() ?: return@mapNotNull null
                val id = number.toInt()
                if (id <= 0 || id.toDouble() != number || !seconds.isFinite() || seconds < 0 || seconds >= 1e10 || !seen.add(id))
                    return@mapNotNull null
                val name = (row.opt("title") as? String)?.trim().orEmpty()
                Chapter(name.ifEmpty { "第 $id 集" }, (seconds * 1000).toLong(), id)
            }.sortedBy { it.startMs }
        }
    }
}

internal data class Episode(val key: String, val label: String, val heading: String = label, val specs: String = "",
    val chapters: List<Chapter> = emptyList(), val durationMs: Long = 0, val number: Int? = null, val extras: Boolean = false,
    val version: SeriesVersion = SeriesVersion(number, null, null, null, null)) {
    fun shortLabel(positionMs: Long): String? {
        if (!extras) return null
        val part = chapters.lastOrNull { it.startMs <= positionMs && (durationMs <= 0 || it.startMs < durationMs) }
            ?: chapters.firstOrNull { durationMs <= 0 || it.startMs < durationMs }
        return part?.episodeLabel ?: number?.let { "第 $it 集" }
    }

    fun startOptions(playedDuration: Long): List<Chapter> {
        val duration = playedDuration.takeIf { it > 0 } ?: durationMs
        return chapters.takeWhile { it.startMs < duration }
    }

    companion object {
        private val languages = mapOf("zh-Hans" to "简中", "zh-Hant" to "繁中", "zh-Mandarin" to "普通话",
            "zh-Cantonese" to "粤语", "zh-Taiwan" to "台配", "en" to "英语", "ja" to "日语", "ko" to "韩语",
            "es" to "西班牙语", "hr" to "克罗地亚语", "commentary" to "评论音轨", "none" to "无")
        fun parse(row: JSONObject, extras: Boolean): Episode {
            val key = row.getString("assetKey")
            val label = row.getString("label")
            val parsed = if (extras) null else episodeLabel(label)
            val meta = row.optJSONObject("metadata") ?: if (parsed == null) return Episode(key, label) else JSONObject()
            fun language(field: String): String? {
                val values = meta.optJSONArray(field) ?: return null
                return List(values.length()) { values.optString(it) }.filter(String::isNotBlank)
                    .joinToString("、") { languages[it] ?: it }.takeIf(String::isNotBlank)
            }
            val number = meta.optInt("episodeNumber").takeIf { it > 0 } ?: parsed?.episode ?: 0
            val end = meta.optInt("episodeEndNumber")
            val heading = buildList {
                parsed?.season?.let { add("第${it}季") }
                if (number > 0) add(if (end > number) "第${number}–${end}集" else "第${number}集")
                meta.text("edition")?.let { add(it) }
            }.joinToString(" · ").ifEmpty { label }
            val specs = buildList {
                for (field in listOf("resolution", "videoDynamicRange", "videoCodec")) meta.text(field)?.let { add(it) }
                language("audioLanguages")?.let { add("音轨 $it") }
                (if (meta.optBoolean("noSubtitles")) "无" else language("subtitleLanguages"))?.let { add("字幕 $it") }
                val gb = meta.optDouble("approximateSizeGb")
                val bytes = meta.optDouble("exactByteSize")
                if (gb.isFinite() && gb > 0) add("约 %.2f GB".format(java.util.Locale.ROOT, gb))
                else if (bytes.isFinite() && bytes > 0) add("%.2f GB".format(java.util.Locale.ROOT, bytes / 1e9))
            }.joinToString(" · ")
            val duration = meta.optDouble("durationSeconds").takeIf { it > 0 && it < 1e10 } ?: 0.0
            return Episode(key, label, heading, specs, Chapter.parse(meta.optJSONArray("chapters")), (duration * 1000).toLong(), number.takeIf { it > 0 }, extras,
                SeriesVersion(number.takeIf { it > 0 }, end, meta.text("resolution"), meta.text("edition"), language("audioLanguages"), parsed?.season))
        }
    }
}
private fun org.json.JSONArray?.containsScope(scope: String): Boolean =
    this != null && (0 until length()).any { optString(it) == scope }

internal enum class Channel(val title: String) {
    recommended("推荐"), extras("短剧"), movie("电影"), tv("剧集"), animation("动画"), children("少儿")
}
internal enum class BrowseSort(val title: String) {
    newGood("近期佳片"), recent("最近更新"), popular("热门佳片"), topRated("评价最高"),
    doubanRank("豆瓣评分"), imdbRank("IMDb 评分"), rottenRank("烂番茄评分"), random("随便看看")
}

internal data class CatalogFilm(val key: String, val reference: String, val title: String,
    val info: String, val description: String, val poster: String?, val episodes: List<Episode>, val episodic: Boolean, val credits: List<String> = emptyList(), val score: Int? = null,
    val extras: Boolean = false, val zone: CatalogZone = CatalogZone.LIBRARY) {
    fun shortEpisodes(): List<ShortEpisode> {
        if (!extras) return emptyList()
        return episodes.flatMapIndexed { index, video ->
            if (video.key.isBlank()) return@flatMapIndexed emptyList()
            val parts = if (video.durationMs > 0) video.startOptions(0) else video.chapters
            if (parts.isEmpty()) listOf(ShortEpisode(index, video.number, video.number?.let { "第 $it 集" } ?: video.label, 0))
            else parts.map { part ->
                ShortEpisode(index, part.number, part.episodeLabel, part.startMs, part.title)
            }
        }.sortedBy { it.number ?: Int.MAX_VALUE }
    }

    companion object {
        fun parse(row: JSONObject): CatalogFilm {
            val meta = row.optJSONObject("metadata")
            val profile = meta?.optJSONObject("work")
            val display = meta?.optJSONObject("display") ?: profile?.optJSONObject("display")
            val posters = meta?.optJSONArray("posters") ?: profile?.optJSONObject("media")?.optJSONArray("posters")
            val variants = row.optJSONArray("variants")
            val key = row.getString("assetKey")
            fun names(array: JSONArray?) = array?.let {
                List(it.length()) { index -> it.optString(index) }.filter(String::isNotBlank)
                    .joinToString("、").takeIf(String::isNotEmpty)
            }
            fun ratings(obj: JSONObject?): List<Pair<String, String>> {
                val values = obj?.optJSONArray("ratings") ?: return emptyList()
                return (0 until values.length()).mapNotNull {
                    val rating = values.optJSONObject(it) ?: return@mapNotNull null
                    val label = rating.text("label") ?: return@mapNotNull null
                    val value = rating.text("value") ?: return@mapNotNull null
                    label to value
                }
            }
            val omdb = meta?.optJSONObject("external")?.optJSONObject("omdb")
            val result = FilmScore.calculate(buildList {
                addAll(ratings(meta))
                addAll(ratings(omdb))
                omdb?.text("imdbRating")?.let { add("IMDb" to it) }
                omdb?.text("metascore")?.let { add("Metacritic" to it) }
            })
            val credits = buildList {
                result.score?.let { add("综合 $it / 100") }
                val scores = result.ratings.ifEmpty { ratings(profile).filter { it.second != "N/A" } }
                    .take(4).map { (key, value) -> "$key $value" }
                if (scores.isNotEmpty()) add("★  " + scores.joinToString("  ·  "))
                names(profile?.optJSONArray("countries"))?.let { add("地区  $it") }
                (profile?.optJSONObject("display")?.text("directorLine") ?: display?.text("directorLine")
                    ?: names(meta?.optJSONArray("directors")))?.let { add("导演  $it") }
                (profile?.optJSONObject("display")?.text("castLine") ?: display?.text("castLine")
                    ?: names(meta?.optJSONArray("people")))?.let { add("主演  $it") }
            }
            val zone = when (val groups = meta?.opt("accessGroups")) {
                null -> CatalogZone.LIBRARY
                is JSONArray -> CatalogZone.classify(List(groups.length()) { groups.opt(it) })
                else -> CatalogZone.HIDDEN
            }
            val info = listOf(
                "BL 短剧".takeIf { zone == CatalogZone.BL },
                display?.text("year") ?: meta?.text("year"), row.text("durationLabel"),
                names(profile?.optJSONArray("genres") ?: meta?.optJSONArray("genres"))).filterNotNull().joinToString("  ·  ")
            return CatalogFilm(key, row.text("publicId") ?: key, display?.text("title") ?: row.getString("title"),
                info, meta?.text("description") ?: row.text("summary").orEmpty(),
                if (posters == null) meta?.text("posterUrl") else posters.optJSONObject(0)?.text("url"),
                List(variants?.length() ?: 0) { Episode.parse(variants!!.getJSONObject(it), meta?.text("catalogSection") == "extras") },
                (profile?.text("kind") ?: meta?.text("kind")) in listOf("series", "season", "episode") ||
                    Regex("tv|series|season|电视|剧集|影集", RegexOption.IGNORE_CASE).containsMatchIn(meta?.text("type").orEmpty()), credits, result.score, meta?.text("catalogSection") == "extras", zone)
        }
    }
}

private fun JSONObject.text(key: String) = if (isNull(key)) null else optString(key).takeIf { it.isNotBlank() }
internal data class CatalogPage(val films: List<CatalogFilm>, val revision: String?, val next: Int?, val reset: Boolean)

internal enum class WatchMark(val wire: String, val title: String) {
    WANT("wantToWatch", "想看"), WATCHING("watching", "在看"), WATCHED("watched", "看过")
}

internal data class ShelfEntry(val film: CatalogFilm, val mark: WatchMark, val date: String)
internal data class Shelf(val revision: String, val entries: List<ShelfEntry>, val conflict: Boolean = false) {
    fun markFor(key: String) = entries.firstOrNull { it.film.key == key }?.mark
}

// All calls are serialized on the activity's worker. Cookies never enter shared browser storage.
internal class CatalogClient(val origin: String, private val installation: String? = null) {
    // One playback deadline per signed-in client, including new detail screens.
    private val playbackDeadline = java.util.concurrent.atomic.AtomicLong()

    fun playbackDelaySeconds(): Long {
        val left = playbackDeadline.get() - android.os.SystemClock.elapsedRealtime()
        return if (left <= 0) 0 else (left - 1) / 1000 + 1
    }

    private fun holdPlayback(connection: HttpURLConnection) {
        val header = connection.getHeaderField("Retry-After")?.trim().orEmpty()
        val supplied = when {
            header.isEmpty() -> 0L
            header.all { it in '0'..'9' } ->
                (header.toLongOrNull() ?: 0L).coerceAtMost(4294967295L) * 1000
            else -> {
                val date = connection.getHeaderFieldDate("Retry-After", -1L)
                val reference = connection.getHeaderFieldDate("Date", System.currentTimeMillis())
                if (date > reference) date - reference else 0L
            }
        }
        val delay = when {
            supplied > 0 -> supplied
            connection.responseCode == 429 -> 10_000L
            else -> return
        }
        val until = android.os.SystemClock.elapsedRealtime() + delay
        playbackDeadline.updateAndGet { maxOf(it, until) }
    }

    private val cookies = CookieManager()
    private var csrf: String? = null
    var member: String? = null
        private set
    var canBrowseExtras = false
        private set
    var canUseShelf = false
        private set
    var canPlay = false
        private set
    var administrator = false
        private set
    var name = ""
        private set

    class InterruptedGrant(cause: java.io.IOException) : java.io.IOException(cause)

    private class TemporaryGateway : Exception()

    private fun fetch(path: String, body: JSONObject? = null, image: Boolean = false, firstCheck: Boolean = false, deleting: Boolean = false, track: ((HttpURLConnection) -> Unit)? = null): ByteArray {
        val url = URL(origin + path)
        val connection = url.openConnection() as HttpURLConnection
        var readingGrant = false
        try {
            connection.instanceFollowRedirects = false
            connection.connectTimeout = 12000
            val login = path == "/api/auth/email-login"
            if (installation != null && (login || path == "/api/auth/check")) {
                connection.setRequestProperty("x-wwpdw-device", "android:$installation")
                val model = android.os.Build.MODEL.orEmpty().trim()
                if (model.matches(Regex("[A-Za-z0-9][A-Za-z0-9 .,()+_-]{0,47}"))) {
                    connection.setRequestProperty("x-wwpdw-model", model)
                }
            }
            connection.readTimeout = if (login || path == "/api/auth/check" || path == "/api/direct-download") 90000 else 18000
            connection.useCaches = false
            cookies.get(url.toURI(), emptyMap()).forEach { (k,v) -> connection.setRequestProperty(k, v.joinToString("; ")) }
            if (deleting) {
                connection.requestMethod = "DELETE"
                connection.setRequestProperty("Origin", origin)
                connection.setRequestProperty("x-wwpdw-csrf-token", csrf ?: throw CatalogError("请重新登录", true))
            } else if (body != null) {
                val data = body.toString().toByteArray()
                connection.requestMethod = "POST"
                connection.doOutput = true
                connection.setFixedLengthStreamingMode(data.size)
                connection.setRequestProperty("Content-Type", "application/json")
                connection.setRequestProperty("Origin", origin)
                csrf?.let { connection.setRequestProperty("x-wwpdw-csrf-token", it) }
                track?.invoke(connection)
                connection.outputStream.use { it.write(data) }
            }
            if (body == null) track?.invoke(connection)
            if (firstCheck && connection.responseCode in listOf(502, 503, 504) &&
                connection.getHeaderField("Retry-After") == null) throw TemporaryGateway()
            if (login) {
                when (connection.responseCode) {
                    400 -> throw CatalogError("请检查邮箱和密码格式")
                    401 -> throw CatalogError("邮箱或密码不正确")
                    409 -> {
                        val limit = JSONObject(connection.errorStream.bufferedReader().use { it.readText() })
                        if (limit.optString("code") != "DEVICE_LIMIT") throw CatalogError("请重新登录")
                        val devices = limit.getJSONArray("devices")
                        val time = java.time.format.DateTimeFormatter.ofPattern("MM-dd HH:mm")
                            .withZone(java.time.ZoneId.systemDefault())
                        remaining = limit.getInt("remaining")
                        deviceChoices = List(devices.length()) { i ->
                            val row = devices.getJSONObject(i)
                            val last = time.format(java.time.Instant.parse(row.getString("lastSeenAt")))
                            Choice(row.getString("device") + " #" + row.getString("suffix") +
                                " · " + last, row.getString("replaceDevice"))
                        }
                        throw CatalogError("已达到 3 台设备上限")
                    }
                    429 -> throw CatalogError("登录请求过于频繁，请稍后再试")
                }
            }
            if (path == "/api/direct-download") {
                if (connection.responseCode == 429 || connection.responseCode == 503) holdPlayback(connection)
                when (connection.responseCode) {
                    403 -> throw CatalogError("当前账号没有这部影片的观看权限")
                    404 -> throw CatalogError("该影片已下架或不可访问")
                    409, 410 -> throw CatalogError("影片地址暂不可用，请稍后重试", retryable = true)
                    429 -> throw CatalogError("请求过于频繁，请稍后重试", retryable = playbackDelaySeconds() > 0)
                    in 500..599 -> throw CatalogError("播放服务暂不可用，请稍后重试", retryable = true)
                }
            }
            when (connection.responseCode) {
                200, 201 -> {
                    val headers = connection.headerFields
                    cookies.put(url.toURI(), headers)
                    // Android treats Max-Age as an RFC 2965 cookie. The API expects a plain name=value.
                    cookies.cookieStore.cookies.filter { it.name == "wwpdw_session" }.forEach { it.version = 0 }
                    if (headers.any { (k, v) -> k.equals("Set-Cookie", true) &&
                        v.any { it.startsWith("wwpdw_session=") } }) cookieReceived = System.currentTimeMillis()
                }
                401 -> throw CatalogError(when (connection.getHeaderField("x-wwpdw-session-end")) {
                    "device_replaced" -> "新设备登录时替换了本设备，请重新登录。"
                    "device_logout" -> "本设备已在其他设备上被移除，请重新登录。"
                    "admin_revoked" -> "管理员已移除本设备，请重新登录。"
                    else -> "登录已过期，请重新登录"
                }, true)
                403 -> throw CatalogError("当前账号无法访问")
                404 -> if (path.startsWith("/api/auth/devices"))
                    throw CatalogError("设备信息不可用，请重新打开登录设备")
                else if (path == "/api/member/progress")
                    throw CatalogError("该站点暂不支持进度同步", unsupported = true)
                else throw CatalogError("未找到影片")
                409 -> throw CatalogError("数据已更新，请刷新后重试", conflict = true)
                429 -> throw CatalogError("访问频繁，请稍后重试")
                else -> throw CatalogError("服务暂时不可用")
            }
            if (image && connection.contentType?.startsWith("image/") != true) throw CatalogError("无海报")
            readingGrant = path == "/api/direct-download"
            return connection.inputStream.use { input ->
                val bytes = ByteArrayOutputStream()
                val buffer = ByteArray(8192)
                while (true) {
                    val n = input.read(buffer)
                    if (n < 0) break
                    if (bytes.size() + n > 8 * 1024 * 1024) throw CatalogError("响应过大")
                    bytes.write(buffer, 0, n)
                }
                if (readingGrant && connection.contentLengthLong > bytes.size()) throw java.io.EOFException()
                bytes.toByteArray()
            }
        } catch (error: java.io.IOException) {
            if (readingGrant && (error is java.io.EOFException || error is java.net.SocketException ||
                    (error is java.net.ProtocolException && error.message?.contains("unexpected end", true) == true)))
                throw InterruptedGrant(error)
            throw error
        } finally { connection.disconnect() }
    }

    private fun json(path: String, body: JSONObject? = null, track: ((HttpURLConnection) -> Unit)? = null) =
        JSONObject(String(fetch("/api/" + path, body, track = track), Charsets.UTF_8))
    fun readProgress(): JSONObject {
        if (!canPlay || member == null) throw CatalogError("请登录可播放的会员账号")
        val snapshot = json("member/progress")
        val entries = snapshot.getJSONArray("entries")
        require(entries.length() <= 50 && snapshot.getString("revision").isNotBlank())
        val keys = mutableSetOf<String>()
        for (i in 0 until entries.length()) {
            val row = entries.getJSONObject(i)
            val time = row.getDouble("seconds")
            val duration = row.getDouble("duration")
            require(keys.add(row.getString("id")) && time >= 1 && time < duration - 0.5 && duration < 1e10)
            require(row.getString("line") in listOf("domestic", "international"))
        }
        return snapshot
    }

    fun progressEntry(film: CatalogFilm, episode: Episode, position: Position): JSONObject {
        require(position.valid)
        val entry = JSONObject().put("assetKey", film.key).put("name", film.title)
            .put("id", episode.key).put("line", position.line)
            .put("seconds", position.time / 1000.0).put("duration", position.duration / 1000.0)
        if (film.reference != film.key) entry.put("publicId", film.reference)
        if (film.episodes.isNotEmpty()) {
            val name = episode.shortLabel(position.time)?.map { if (it.isISOControl()) ' ' else it }
                ?.joinToString("")?.takeIf { it.length <= 512 }
            entry.put("episode", name ?: episode.label)
        }
        return entry
    }

    fun writeProgress(snapshot: JSONObject, changes: Map<String, JSONObject?>) {
        val entries = JSONArray(changes.values.filterNotNull())
        val old = snapshot.getJSONArray("entries")
        for (i in 0 until old.length()) {
            val row = old.getJSONObject(i)
            if (entries.length() < 50 && row.getString("id") !in changes) entries.put(row)
        }
        val result = json("member/progress", JSONObject().put("entries", entries)
            .put("revision", snapshot.getString("revision")))
        val saved = result.getJSONArray("entries")
        require(saved.length() == entries.length())
        for (i in 0 until saved.length()) {
            val row = saved.getJSONObject(i)
            val expected = entries.getJSONObject(i)
            require(row.getString("id") == expected.getString("id") && Position.remote(row) == Position.remote(expected))
        }
    }

    @Volatile var loginCancelled = false
        private set
    @Volatile private var loginConnection: HttpURLConnection? = null

    fun cancelLogin() {
        loginCancelled = true
        loginConnection?.let { active ->
            kotlin.concurrent.thread(name = "WWP-cancel-login", isDaemon = true) {
                runCatching { active.disconnect() }
            }
        }
    }

    private fun confirmLogin(track: (HttpURLConnection) -> Unit): JSONObject {
        val started = android.os.SystemClock.elapsedRealtime()
        try {
            val bytes = fetch("/api/auth/check", firstCheck = true, track = track)
            return JSONObject(String(bytes, Charsets.UTF_8))
        } catch (error: Exception) {
            val interrupted = error is java.io.EOFException || error is java.net.SocketException ||
                (error is java.net.ProtocolException && error.message?.contains("unexpected end", true) == true)
            if (loginCancelled || android.os.SystemClock.elapsedRealtime() - started >= 10000 ||
                !(interrupted || error is TemporaryGateway)) throw error
        }
        Thread.sleep(1000)
        return json("auth/check", track = track)
    }

    private var cookieReceived = 0L

    fun sessionForStorage(): JSONObject? {
        val account = member ?: return null
        val cookie = cookies.cookieStore.get(java.net.URI(origin + "/api/auth/check"))
            .firstOrNull { it.name == "wwpdw_session" && it.isHttpOnly && !it.hasExpired() } ?: return null
        if (cookie.maxAge <= 0 || cookieReceived <= 0) return null
        val expiry = cookieReceived + cookie.maxAge.coerceAtMost(30L * 86400) * 1000
        if (expiry <= System.currentTimeMillis()) return null
        return JSONObject().put("value", cookie.value).put("expires", expiry).put("memberId", account)
    }

    fun restore(data: JSONObject) {
        val remaining = data.getLong("expires") - System.currentTimeMillis()
        if (remaining < 1000) throw CatalogError("登录已过期，请重新登录", true)
        val uri = java.net.URI(origin)
        val cookie = java.net.HttpCookie("wwpdw_session", data.getString("value")).apply {
            version = 0
            path = "/"
            secure = uri.scheme == "https"
            isHttpOnly = true
            maxAge = remaining / 1000
        }
        cookies.cookieStore.add(uri, cookie)
        try {
            val viewer = confirmLogin {
                loginConnection = it
                if (loginCancelled) throw java.util.concurrent.CancellationException()
            }
            accept(viewer, data)
        } finally { loginConnection = null }
    }

    data class Choice(val label: String, val token: String)
    var deviceChoices: List<Choice> = emptyList()
        private set
    var remaining = 0
        private set

    fun login(email: String, password: String, replacement: String? = null) {
        deviceChoices = emptyList()
        val track: (HttpURLConnection) -> Unit = {
            loginConnection = it
            if (loginCancelled) throw java.util.concurrent.CancellationException()
        }
        try {
            if (email.isBlank() || password.isBlank()) throw CatalogError("请输入邮箱地址和密码")
            val credentials = JSONObject().put("email", email.trim()).put("password", password)
            if (replacement != null) credentials.put("replaceDevice", replacement)
            val issued = json("auth/email-login", credentials, track)
            csrf = issued.optString("csrfToken").takeIf { it.isNotBlank() }
            try {
                accept(confirmLogin(track))
            } catch (error: Exception) {
                runCatching { logout() }
                throw error
            }
        } finally {
            loginConnection = null
        }
    }

    private fun accept(viewer: JSONObject, saved: JSONObject? = null) {
        val profile = viewer.optJSONObject("member")
        if (!validLoginIdentity(viewer.opt("role"), profile?.opt("id"), viewer.opt("csrfToken"),
                profile?.opt("emailAccount"), saved != null, saved?.opt("memberId")))
            throw CatalogError("无法确认登录身份，请重新登录", saved != null)
        csrf = viewer.getString("csrfToken").also { require(it.isNotBlank()) }
        member = viewer.optJSONObject("member")?.text("id")
        canBrowseExtras = viewer.getString("role") == "admin" ||
            viewer.optJSONObject("member")?.optJSONArray("contentScopes").containsScope("extras")
        val types = viewer.optJSONObject("member")?.optJSONArray("vipTypes")
        val admin = viewer.getString("role") == "admin"
        administrator = admin
        principal = when {
            admin -> "$origin/admin"
            member != null -> "$origin/member/$member"
            else -> null
        }
        val scopes = types ?: viewer.optJSONObject("member")?.optJSONArray("contentScopes")
        val grants = List(scopes?.length() ?: 0) { CatalogZone.classify(listOf(scopes?.opt(it))) }
        areas = listOf(CatalogZone.BL, CatalogZone.ADULT).filter {
            admin || (member != null && it in grants && (it != CatalogZone.BL || canBrowseExtras))
        }
        canUseShelf = when (viewer.getString("role")) {
            "admin" -> true
            "member" -> member != null
            else -> false
        }
        canPlay = viewer.optJSONObject("member")?.optBoolean("canPlay", true) ?: true
        name = viewer.optJSONObject("member")?.text("name") ?: viewer.getString("role")
    }
    fun refreshAccess(): Boolean {
        if (canPlay) return true
        val id = member ?: throw CatalogError("请重新登录", true)
        val viewer = json("auth/check")
        val profile = viewer.optJSONObject("member")
        if (profile == null || !validLoginIdentity(viewer.opt("role"), profile.opt("id"),
                viewer.opt("csrfToken"), profile.opt("emailAccount"), true, id))
            throw CatalogError("登录账号已变化", true)
        val allowed = profile.opt("canPlay") as? Boolean ?: throw CatalogError("无法确认观看权限")
        csrf = viewer.text("csrfToken") ?: throw CatalogError("无法确认观看权限")
        canPlay = allowed
        return allowed
    }

    data class LoginDevice(val id: String, val title: String, val summary: String, val history: String, val active: Boolean, val current: Boolean) {
        val removable get() = active && !current
    }

    fun devices(): List<LoginDevice> {
        val rows = json("auth/devices").getJSONArray("devices")
        val format = java.time.format.DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm")
            .withZone(java.time.ZoneId.systemDefault())
        fun time(value: String) = format.format(java.time.Instant.parse(value))
        return List(rows.length()) { i ->
            val row = rows.getJSONObject(i)
            val id = row.getString("id")
            val current = row.getBoolean("current")
            val active = row.getInt("activeCount") > 0
            val title = row.getString("device") + " #" + id.take(6)
            val state = if (current) "当前设备" else if (active) "已登录" else "已退出或失效"
            val logins = row.getJSONArray("logins")
            val history = (0 until logins.length()).joinToString("\n") { n ->
                val entry = logins.getJSONObject(n)
                val method = when (entry.optString("provider")) {
                    "password" -> "密码"
                    "passcode" -> "通行码"
                    else -> "其他"
                }
                val status = when (entry.getString("status")) {
                    "active" -> "已登录"
                    "revoked" -> "已退出"
                    else -> "已失效"
                }
                time(entry.getString("createdAt")) + " · " + method + " · " + status
            }
            val latest = if (logins.length() > 0) "\n最近登录 " + time(logins.getJSONObject(0).getString("createdAt")) else ""
            LoginDevice(id, title, state + latest + "\n最近活跃 " + time(row.getString("lastSeenAt")), history, active, current)
        }
    }

    fun revokeDevice(device: LoginDevice) {
        require(device.removable && device.id.matches(Regex("[a-f0-9]{64}")))
        val result = fetch("/api/auth/devices/" + device.id, deleting = true)
        if (JSONObject(String(result, Charsets.UTF_8)).getBoolean("self")) throw CatalogError("请重新登录", true)
    }

    fun logout() {
        try {
            if (csrf != null && !json("auth/logout", JSONObject()).getBoolean("ok")) throw CatalogError("服务器未确认退出")
        } finally { csrf = null; cookies.cookieStore.removeAll(); covers.evictAll() }
    }
    private val zones = CatalogZones()
    private fun parseFilm(row: JSONObject) = CatalogFilm.parse(row).also { zones.observe(it.key, it.zone) }
    @Volatile var activeZone = CatalogZone.LIBRARY
        private set
    var areas = emptyList<CatalogZone>()
        private set
    var principal: String? = null
        private set

    fun selectZone(zone: CatalogZone) {
        require(zone == CatalogZone.LIBRARY || zone in areas)
        activeZone = zone
    }

    fun confirmParent(address: String, password: String): String {
        val probe = CatalogClient(origin, installation)
        try {
            try { probe.login(address, password) }
            catch (_: Exception) { throw CatalogError("账号验证失败，请检查密码和网络") }
            val identity = probe.principal
            if (identity == null || identity != principal) throw CatalogError("请使用当前登录账号验证")
            return identity
        } finally { runCatching { probe.logout() } }
    }

    fun visible(key: String) = zones.permits(key, activeZone)
    private fun requireVisible(key: String) {
        if (!visible(key)) throw CatalogError("该影片当前不可用")
    }

    fun shelf(): Shelf = parseShelf(json("member/collection"))

    fun mark(previous: Shelf, film: CatalogFilm, mark: WatchMark): Shelf {
        requireVisible(film.key)
        val body = JSONObject().put("assetKey", film.key).put("mark", mark.wire)
            .put("active", previous.markFor(film.key) != mark).put("revision", previous.revision)
        return try {
            parseShelf(json("member/collection/mark", body))
        } catch (e: CatalogError) {
            if (!e.conflict) throw e
            // Keep the other device's update until the viewer explicitly chooses again.
            shelf().copy(conflict = true)
        }
    }

    internal fun parseShelf(data: JSONObject): Shelf {
        val rows = data.getJSONArray("entries")
        val entries = List(rows.length()) { i ->
            val row = rows.getJSONObject(i)
            val status = when {
                row.text("watchedAt") != null -> WatchMark.WATCHED
                row.text("watchingAt") != null -> WatchMark.WATCHING
                else -> WatchMark.WANT
            }
            ShelfEntry(parseFilm(row.getJSONObject("result")), status,
                row.text(status.wire + "At") ?: row.text("favoriteAt").orEmpty())
        }
        return Shelf(data.getString("revision"), entries.filter { visible(it.film.key) }.sortedByDescending { it.date })
    }

    fun page(term: String, offset: Int, revision: String?, channel: Channel, sort: BrowseSort): CatalogPage {
        var page = fetchPage(term, offset, revision, channel, sort)
        var reset = page.reset
        // Skip empty filtered pages, bounding work for sparse catalogs and unstable revisions.
        repeat(4) {
            val cursor = page.next ?: return page.copy(reset = reset)
            if (page.films.isNotEmpty() || Thread.currentThread().isInterrupted) return page.copy(reset = reset)
            page = fetchPage(term, cursor, page.revision ?: revision.takeUnless { reset }, channel, sort)
            reset = reset || page.reset
        }
        return page.copy(reset = reset)
    }

    private fun fetchPage(term: String, offset: Int, revision: String?, channel: Channel, sort: BrowseSort): CatalogPage {
        val section = if (channel == Channel.recommended) "" else "&channel=${channel.name}"
        require(channel != Channel.extras || canBrowseExtras)
        val scope = when {
            channel == Channel.extras -> "&section=extras"
            canBrowseExtras -> "&includeExtras=true"
            else -> ""
        }
        val data = if (term.isNotBlank()) json("search?q=" + Uri.encode(term) + scope)
        else if (sort == BrowseSort.random)
            json("browse-assets?limit=24&mode=random&seed=${java.util.UUID.randomUUID()}$section")
        else json("browse-assets?limit=24&mode=paged&offset=$offset&view=${sort.name}$section" +
            (revision?.let { "&revision=" + Uri.encode(it) } ?: ""))
        return parsePage(data, term, offset, sort)
    }

    internal fun parsePage(data: JSONObject, term: String, offset: Int, sort: BrowseSort): CatalogPage {
        val rows = data.getJSONArray("results")
        return CatalogPage(List(rows.length()) { parseFilm(rows.getJSONObject(it)) }.filter { visible(it.key) },
            data.text("catalogRevision"), data.optInt("nextOffset", -1).takeIf {
                term.isEmpty() && sort != BrowseSort.random && data.optBoolean("hasMore") && it > (if (data.optBoolean("reset")) 0 else offset)
            }, data.optBoolean("reset"))
    }
    fun detail(film: CatalogFilm): CatalogFilm {
        requireVisible(film.key)
        require(film.reference !in listOf("", ".", ".."))
        val result = parseFilm(json("library-assets/" + Uri.encode(film.reference)).getJSONObject("result"))
        if (result.key != film.key) throw CatalogError("该影片当前不可用")
        requireVisible(result.key)
        return result
    }
    private val covers = object : LruCache<String, Bitmap>(16 * 1024 * 1024) {
        override fun sizeOf(key: String, value: Bitmap) = value.allocationByteCount
    }

    fun cachedPoster(path: String?) = path?.let { covers.get(it) }

    fun poster(path: String?): Bitmap? {
        if (path == null || !path.startsWith("/api/posters/") ||
            Uri.decode(path).contains("..") || path.any { it in "?#\\" }) return null
        cachedPoster(path)?.let { return it }
        return try {
            val bytes = fetch(path, image = true)
            val options = BitmapFactory.Options().apply { inSampleSize = 1; inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
            if (options.outWidth <= 0 || options.outHeight <= 0) return null
            while (maxOf(options.outWidth, options.outHeight) / options.inSampleSize > 840) options.inSampleSize *= 2
            options.inJustDecodeBounds = false
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)?.also { covers.put(path, it) }
        } catch (_: Exception) { null }
    }

    fun direct(key: String, track: ((HttpURLConnection) -> Unit)? = null): MediaGrant {
        if (!canPlay) throw CatalogError("当前账号仅可浏览")
        if (playbackDelaySeconds() > 0) throw CatalogError("站点暂时限制播放请求", retryable = true)
        val data = json("direct-download", JSONObject().put("assetKey", key), track)
        val uri = java.net.URI(data.getString("downloadUrl"))
        val fixture = BuildConfig.CATALOG_TEST && java.net.URI(origin).host == "127.0.0.1" &&
            uri.host == "127.0.0.1" && uri.scheme == "http"
        if (data.getString("assetKey") != key || uri.host.isNullOrBlank() || uri.userInfo != null ||
            uri.fragment != null || (!fixture && uri.scheme != "https") ||
            (!data.isNull("expiresAt") && !java.time.Instant.parse(data.getString("expiresAt")).isAfter(java.time.Instant.now())))
            throw CatalogError("影片地址暂不可用，请稍后重试", retryable = true)
        return MediaGrant(uri.toURL(), emptyMap())
    }

}
