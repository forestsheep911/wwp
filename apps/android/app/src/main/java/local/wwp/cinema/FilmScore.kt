package local.wwp.cinema

import kotlin.math.roundToInt

// Source priority and rounding follow web/src/cinema/composite-rating.ts.
internal object FilmScore {
    private class Source(expression: String, val weight: Int, val tenPoint: Boolean = false) {
        val pattern = Regex(expression, RegexOption.IGNORE_CASE)
    }
    private val sources = listOf(
        Source("douban|豆瓣", 13, true), Source("imdb", 27, true),
        Source("^rt$|rotten|tomato|tomatometer|烂番茄|爛番茄", 25),
        Source("""^meta$|metacritic|meta\s*critic|metascore|metamatrix|metamatrices""", 35)
    )
    private val number = Regex("""[0-9]+(?:\.[0-9]+)?""")
    data class Result(val score: Int?, val ratings: List<Pair<String, String>>)

    fun calculate(input: List<Pair<String, String>>): Result {
        val values = input.filter { (key, value) -> key.isNotEmpty() && value.isNotEmpty() && value != "N/A" }
        var total = 0.0
        var weights = 0
        val chosen = mutableListOf<Pair<String, String>>()
        for (source in sources) {
            val rating = values.firstOrNull { source.pattern.containsMatchIn(it.first) } ?: continue
            chosen.add(rating)
            val n = number.find(rating.second)?.value?.toDoubleOrNull() ?: continue
            if (!n.isFinite() || n <= 0) continue
            total += minOf(100.0, if (source.tenPoint && n <= 10) n * 10 else n) * source.weight
            weights += source.weight
        }
        return Result(if (weights == 0) null else (total / weights).roundToInt(), chosen.ifEmpty { values })
    }
}
