package local.wwp.cinema

import org.json.JSONArray
import org.json.JSONObject

object ZoneChecks {
    @JvmStatic fun main(args: Array<String>) {
        val client = CatalogClient("https://invalid.invalid")
        fun row(key: String, groups: Any) = JSONObject().put("assetKey", key).put("title", key)
            .put("metadata", JSONObject().put("catalogSection", "extras").put("accessGroups", groups))
        val normal = row("normal", JSONArray().put("extras"))
        val sparse = row("private", JSONArray())
        val restricted = row("private", JSONArray().put(" ＢＬ "))
        val adult = row("adult", JSONArray().put("18+"))
        val malformed = row("bad", "bl")
        fun page(query: String, vararg items: JSONObject) = client.parsePage(
            JSONObject().put("results", JSONArray(items.toList())), query, 0, BrowseSort.recent).films
        check(page("", sparse, normal, restricted, adult, malformed).single().key == "normal")
        check(page("search", normal, sparse).single().key == "normal")
        val entries = JSONArray(listOf(normal, sparse, adult).map { JSONObject().put("result", it) })
        check(client.parseShelf(JSONObject().put("revision", "1").put("entries", entries))
            .entries.single().film.key == "normal")
        val history = JSONArray(listOf("normal", "private", "adult", "unseen").map {
            JSONObject().put("assetKey", it).put("name", it).put("id", it)
                .put("seconds", 3).put("duration", 60).put("line", "domestic")
        })
        check(SiteResume.parse(client, history).single().asset == "normal")
        check(history.length() == 4)
        check(runCatching { client.detail(CatalogFilm.parse(sparse)) }.exceptionOrNull() is CatalogError)
        println("Android zone checks passed")
    }
}
