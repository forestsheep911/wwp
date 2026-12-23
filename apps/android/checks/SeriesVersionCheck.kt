package local.wwp.cinema

fun main() {
    fun version(n: Int?, quality: String = "1080p", end: Int? = null,
                edition: String? = null, audio: String? = null) = SeriesVersion(n, end, quality, edition, audio)
    val files = listOf(version(1), version(1, "4K"), version(2), version(2, "２１６０"), version(4))
    check(seriesStep(files, 0, true) == 2)
    check(seriesStep(files, 1, true) == 3)
    check(seriesStep(files, 3, false) == 1)
    check(seriesStep(files, 3, true) == -1)
    check(seriesStep(files, 4, false) == -1)
    val merged = listOf(version(5), version(1, "2160p", 4))
    check(seriesStep(merged, 1, true) == 0 && seriesStep(merged, 0, false) == 1)
    check(VersionSearch("第 ３ 集 4K #2").matches(1, "合辑", merged[1]))
    check(!VersionSearch("第5集 2160").matches(1, "合辑", merged[1]))
    check(VersionSearch("第2集 HDR").matches(0, "第０２集 ＨＤＲ", version(null)))
    check(seriesStep(listOf(version(null), version(null)), 0, true) == 1)
    val preferences = listOf(version(1, "4K", edition = "A", audio = "en"),
        version(2, "2160p", edition = "B", audio = "en"), version(2, edition = "A"),
        version(2, edition = "A", audio = "en"))
    check(seriesStep(preferences, 0, true) == 3)
    val mixed = listOf("第二季第一集", "S01E02", "第２季 第２話", "花絮", "第3集").map {
        val label = episodeLabel(it)
        version(label?.episode, "2160").copy(season = label?.season)
    }
    check(seriesStep(mixed, 0, true) == 2 && seriesStep(mixed, 2, false) == 0)
    check(seriesStep(mixed, 2, true) == -1 && seriesStep(mixed, 4, false) == -1)
    for (query in listOf("S2 4K", "2x02", "第二季第二话", "Ｓ０２Ｅ０２ #3")) {
        val search = VersionSearch(query)
        check(search.matches(2, "UHD", mixed[2]) && !search.matches(1, "UHD", mixed[1]))
    }
    check(episodeLabel("第二季第一百零二集") == EpisodeLabel(2, 102, ""))
    check(episodeLabel("第十二集")?.episode == 12)
    for (invalid in listOf("第二季第三集第四集", "第十十集", "S2", "S2E0", "第3集 花絮", "1080p"))
        check(episodeLabel(invalid) == null)
    println("PASS mixed seasons, missing season, specials, Chinese numerals and full-width queries")
    println("PASS resolution aliases, episode ranges, gaps, legacy order, edition and audio")
}
