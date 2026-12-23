package local.wwp.cinema

import android.content.SharedPreferences
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.roundToLong

internal data class Position(val time: Long, val duration: Long, val line: String) {
    val stamp get() = "$time/$duration"
    val valid get() = time >= 1000 && time < duration - 500

    companion object {
        fun remote(row: JSONObject) = Position((row.getDouble("seconds") * 1000).roundToLong(),
            (row.getDouble("duration") * 1000).roundToLong(), row.getString("line"))
    }
}

internal fun progressClock(ms: Long): String {
    val seconds = ms / 1000
    return if (seconds >= 3600) "%d:%02d:%02d".format(seconds / 3600, seconds / 60 % 60, seconds % 60)
        else "%02d:%02d".format(seconds / 60, seconds % 60)
}

internal data class SiteResume(val asset: String, val reference: String, val title: String, val id: String,
                              val episode: String?, val position: Position) {
    val label get() = listOfNotNull(title, episode).distinct().joinToString(" · ") +
        "\n" + progressClock(position.time) + " / " + progressClock(position.duration)

    fun resolve(client: CatalogClient): Pair<CatalogFilm, Int> {
        val film = client.detail(CatalogFilm(asset, reference, title, "", "", null, emptyList(), false))
        val episodes = film.episodes.ifEmpty { listOf(Episode(film.key, film.title)) }
        val index = episodes.indices.singleOrNull { episodes[it].key == id }
        if (film.key != asset || index == null) throw CatalogError("原片源已不可用，请在片库重新选集")
        if (this !in read(client)) throw CatalogError("站点进度已更新，请重新打开站点续播")
        return film to index
    }

    companion object {
        fun read(client: CatalogClient) = parse(client, client.readProgress().getJSONArray("entries"))

        internal fun parse(client: CatalogClient, rows: JSONArray): List<SiteResume> {
            return (0 until rows.length()).mapNotNull { i ->
                val row = rows.getJSONObject(i)
                val asset = row.getString("assetKey")
                if (!client.visible(asset)) return@mapNotNull null
                SiteResume(asset, if (row.isNull("publicId")) asset else row.getString("publicId"),
                    row.getString("name"), row.getString("id"),
                    if (row.isNull("episode")) null else row.getString("episode"), Position.remote(row))
            }
        }
    }
}

internal fun progressKey(client: CatalogClient, key: String): String? = client.member?.let {
    val raw = JSONArray(listOf(client.origin, it, key)).toString()
    java.security.MessageDigest.getInstance("SHA-256").digest(raw.toByteArray())
        .joinToString("") { byte -> "%02x".format(byte) }
}

internal class ProgressSync(private val client: CatalogClient, private val prefs: SharedPreferences) {
    private val flag = "sync." + progressKey(client, "")
    var enabled: Boolean
        get() = client.member != null && client.canPlay && prefs.getBoolean(flag, false)
        set(value) { prefs.edit().putBoolean(flag, value).apply() }

    fun local(key: String): Position? {
        val time = prefs.getLong(key, 0L)
        if (time == 0L) return null
        return Position(time, prefs.getLong("$key.duration", 0L), prefs.getString("$key.line", null) ?: "domestic")
    }

    fun save(key: String, value: Position?, matched: Boolean = false) {
        val edit = prefs.edit()
        if (value == null) edit.remove(key).remove("$key.time").remove("$key.line").remove("$key.duration")
        else edit.putLong(key, value.time).putLong("$key.time", System.currentTimeMillis())
            .putString("$key.line", value.line).putLong("$key.duration", value.duration)
        if (matched) edit.putString("$key.base", value?.stamp)
        edit.apply()
    }

    fun clearEpisode(id: String, expected: Position, synced: Boolean) {
        val key = progressKey(client, id) ?: throw CatalogError("请重新登录", true)
        if (local(key) != expected || synced != enabled) throw CatalogError("进度已变化，请重新确认")
        if (synced) {
            val snapshot = client.readProgress()
            val rows = snapshot.getJSONArray("entries")
            val row = (0 until rows.length()).map { rows.getJSONObject(it) }.firstOrNull { it.getString("id") == id }
            if (row != null) {
                val remote = Position.remote(row).stamp
                val base = prefs.getString("$key.base", null)
                    ?.removeSuffix("/domestic")?.removeSuffix("/international")
                if (remote != base && remote != expected.stamp) throw CatalogError("站点进度已变化，请先比较本集进度")
                client.writeProgress(snapshot, mapOf(id to null))
            }
        }
        // Forget the baseline too, so a local removal cannot propagate when sync is re-enabled.
        save(key, null, matched = true)
    }

    // One bounded snapshot per work. Commit the baseline only after the server accepts the revision.
    fun reconcile(film: CatalogFilm, enable: Boolean = false): String? {
        if (!enabled && !enable) return null
        try {
            val snapshot = client.readProgress()
            if (enable) enabled = true
            val rows = snapshot.getJSONArray("entries")
            val remote = (0 until rows.length()).map { rows.getJSONObject(it) }.associateBy { it.getString("id") }
            val uploads = mutableMapOf<String, JSONObject?>()
            val downloads = mutableMapOf<String, Position?>()
            val changes = mutableMapOf<String, Position?>()
            val conflicts = mutableListOf<String>()
            val episodes = film.episodes.ifEmpty { listOf(Episode(film.key, film.title)) }
            for (episode in episodes) {
                val key = progressKey(client, episode.key) ?: return null
                val base = prefs.getString("$key.base", null)
                    ?.removeSuffix("/domestic")?.removeSuffix("/international")
                val here = local(key)
                val there = remote[episode.key]?.let(Position::remote)
                when {
                    here?.stamp == there?.stamp -> if (base != here?.stamp) changes[key] = here
                    here?.stamp == base -> downloads[episode.key] = there
                    there?.stamp == base && here?.valid != false -> {
                        uploads[episode.key] = here?.let { client.progressEntry(film, episode, it) }
                        changes[key] = here
                    }
                    else -> conflicts.add(episode.label)
                }
            }
            if (uploads.isNotEmpty()) {
                val ordered = uploads.entries.sortedByDescending {
                    prefs.getLong(progressKey(client, it.key) + ".time", 0)
                }
                if (ordered.count { it.value != null } > 50) return "待同步集数超过 50，请逐集比较"
                client.writeProgress(snapshot, ordered.associate { it.key to it.value })
            }
            // Apply older records first so the most recent episode remains selected.
            for (id in remote.keys.reversed() + downloads.keys.filterNot(remote::containsKey)) {
                if (downloads.containsKey(id)) save(progressKey(client, id)!!, downloads[id], true)
            }
            val edit = prefs.edit()
            for ((key, value) in changes) edit.putString("$key.base", value?.stamp)
            edit.apply()
            return conflicts.firstOrNull()?.let { "进度有差异，请选择「$it」并比较本集进度" }
        } catch (error: Exception) {
            if (error is CatalogError && error.expired) throw error
            if (error is CatalogError && error.unsupported) return error.reason
            return if (enabled) "同步未完成，已保留本机记录。再次打开详情时重试"
                else "未能开启同步，已保留本机记录"
        }
    }
}
