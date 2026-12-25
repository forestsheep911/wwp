package local.wwp.cinema

import org.json.JSONArray

// Fixture APK only. Read anonymous rows from stdin, never authenticate or fetch artwork.
object IndexChecks {
    @JvmStatic fun main(args: Array<String>) {
        val rows = JSONArray(System.`in`.bufferedReader().readText())
        check(rows.length() > 0)
        var specs = 0
        var posters = 0
        for (i in 0 until rows.length()) {
            val row = rows.getJSONObject(i)
            val film = CatalogFilm.parse(row)
            check(film.title == "Sample $i" && film.key == "item-$i")
            if (film.poster != null) posters++
            val versions = row.getJSONArray("variants")
            check(versions.length() == film.episodes.size)
            film.episodes.forEachIndexed { j, episode ->
                check(episode.key == "$i-$j" && episode.heading.isNotEmpty())
                val resolution = versions.getJSONObject(j).getJSONObject("metadata").optString("resolution")
                check(episode.specs.contains(resolution))
                if (episode.specs.isNotEmpty()) specs++
            }
        }
        println("Android decoded ${rows.length()} records, $specs variant specs and $posters poster lists")
    }
}
