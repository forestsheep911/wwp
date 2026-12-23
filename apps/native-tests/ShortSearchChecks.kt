package local.wwp.cinema

fun main() {
    val items = listOf(ShortEpisode(0, 26, "第 26 集", 0),
        ShortEpisode(0, 27, "第 27 集 · 湖心", 11000, "湖心"),
        ShortEpisode(1, 29, "第 29 集 · ＷＷＰ", 0, "ＷＷＰ"))
    fun checkQuery(term: String, expected: List<Int>) {
        val actual = items.filter(ShortSearch(term)::matches).map { it.number }
        check(actual == expected) { "$term -> $actual" }
    }
    for (term in listOf("27", "第27集", "第 27 集 · 湖心", "２７ 湖心", "#27", "第２７集湖心", "湖心",
        "27 湖 心", "第 27 集", "２７", "27 湖心", "＃０２７")) checkQuery(term, listOf(27))
    for (term in listOf("7", "26 湖心", "27 未知", "#127")) checkQuery(term, emptyList())
    checkQuery("wwp", listOf(29))
    checkQuery("　", listOf(26, 27, 29))
    println("PASS 18 short episode searches")
}
