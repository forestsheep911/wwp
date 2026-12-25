package local.wwp.cinema

import android.content.SharedPreferences

internal class LocalBookmarks(private val prefs: SharedPreferences, uri: String) {
    private val key = "bookmarks:" + uri

    fun times(): List<Long> = prefs.getStringSet(key, emptySet()).orEmpty()
        .mapNotNull { it.toLongOrNull() }.filter { it in 0..Long.MAX_VALUE / 1000 }.sorted()

    fun add(second: Long): Boolean {
        val times = times()
        if (second in times) return false
        save(times + second)
        return true
    }

    fun remove(second: Long) = save(times() - second)

    private fun save(times: List<Long>) {
        val edit = prefs.edit()
        if (times.isEmpty()) edit.remove(key)
        else edit.putStringSet(key, times.map { it.toString() }.toSet())
        edit.apply()
    }
}
