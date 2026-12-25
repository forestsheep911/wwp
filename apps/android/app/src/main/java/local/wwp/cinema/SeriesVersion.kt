package local.wwp.cinema

import java.text.Normalizer

private fun foldWidth(text: String) = Normalizer.normalize(text, Normalizer.Form.NFKC)
private fun quality(text: String?) = text?.trim()?.takeIf { it.isNotEmpty() }?.let {
    when (val value = foldWidth(it).lowercase()) {
        "4k", "2160", "2160p" -> "2160p"
        else -> value
    }
}

private const val DIGITS = "零一二三四五六七八九"
private const val NUMBER = "([0-9]+|[零〇一二两兩三四五六七八九十百千]+)"
private val chinese = Regex("""^(?:第\s*$NUMBER\s*季\s*)?(?:第\s*$NUMBER\s*[集話话])?""")
private val western = Regex("""^(?:S\s*(\d+)\s*(?:E\s*(\d+))?|(\d+)\s*x\s*(\d+)|E(?:p(?:isode)?)?\.?\s*(\d+))""", RegexOption.IGNORE_CASE)

private fun numeral(raw: String): Int? {
    raw.toIntOrNull()?.let { return it }
    val text = raw.replace('两','二').replace('兩','二').replace('〇','零')
    if (text == "零") return 0
    var value = 0
    var digit = 0
    for (char in text) {
        val unit = when (char) { '千' -> 1000; '百' -> 100; '十' -> 10; else -> 0 }
        if (unit == 0) digit = DIGITS.indexOf(char)
        else {
            value += maxOf(1, digit) * unit
            digit = 0
            if (value > 9999) return null
        }
    }
    value += digit
    if (value !in 1..9999) return null
    val canonical = buildString {
        var zero = false
        for (unit in listOf(1000, 100, 10, 1)) {
            val n = value / unit % 10
            if (n == 0) { zero = isNotEmpty(); continue }
            if (zero) append('零')
            zero = false
            if (unit != 10 || n != 1 || isNotEmpty()) append(DIGITS[n])
            if (unit > 1) append(when (unit) { 1000 -> '千'; 100 -> '百'; else -> '十' })
        }
    }
    return value.takeIf { canonical == text }
}

internal data class EpisodeLabel(val season: Int?, val episode: Int?, val rest: String)
internal fun episodeLabel(raw: String, query: Boolean = false): EpisodeLabel? {
    val text = foldWidth(raw).trim()
    val english = western.find(text)
    val match = english ?: chinese.find(text) ?: return null
    val rest = text.drop(match.value.length)
    if (match.value.isEmpty() || (!query && rest.isNotEmpty())) return null
    val groups = match.groupValues
    val s = if (english == null) groups[1] else groups[1] + groups[3]
    val e = if (english == null) groups[2] else groups[2] + groups[4] + groups[5]
    val season = if (s.isEmpty()) null else numeral(s) ?: return null
    val episode = if (query && e.isEmpty()) null else numeral(e)?.takeIf { it > 0 } ?: return null
    return EpisodeLabel(season, episode, rest)
}

internal data class SeriesVersion(val first: Int?, private val end: Int?, private val resolution: String?, val edition: String?, val audio: String?, val season: Int? = null) {
    val last = first?.let { maxOf(it, end ?: it) }
    val resolutionKey = quality(resolution)

    fun preference(other: SeriesVersion): Int =
        (if (!edition.isNullOrBlank() && edition == other.edition) 4 else 0) +
        (if (!audio.isNullOrBlank() && audio == other.audio) 2 else 0) +
        (if (resolutionKey != null && resolutionKey == other.resolutionKey) 1 else 0)
}

internal fun seriesStep(rows: List<SeriesVersion>, index: Int, forward: Boolean): Int {
    val current = rows[index]
    val step = if (forward) 1 else -1
    if (current.first == null) return index + step
    val wanted = if (forward) current.last!!.toLong() + 1 else current.first.toLong() - 1
    val candidates = rows.indices.filter {
        val other = rows[it]
        other.season == current.season && (if (forward) other.first else other.last)?.toLong() == wanted
    }
    if (candidates.isNotEmpty()) return candidates.maxBy { current.preference(rows[it]) }
    if (rows.any { it.season != null }) return -1
    // Keep file-order navigation for legacy entries without episode metadata.
    var i = index + step
    while (i in rows.indices && rows[i].first == current.first && rows[i].last == current.last) i += step
    return if (i in rows.indices && rows[i].first == null) i else -1
}

internal class VersionSearch(query: String) {
    private val text = foldWidth(query).trim()
    private val prefix = episodeLabel(text, query = true)
    private val number = prefix?.episode
    private val terms = (prefix?.rest ?: text)
        .split(Regex("\\s+")).filter(String::isNotEmpty)

    fun matches(index: Int, label: String, version: SeriesVersion): Boolean {
        if (prefix?.season != null && prefix.season != version.season) return false
        val details = foldWidth(label)
        if (number != null) {
            if (version.first != null) {
                if (number !in version.first..version.last!!) return false
            } else if (!Regex("第\\s*0*$number\\s*集").containsMatchIn(details)) return false
        }
        return terms.all { term ->
            if (term.startsWith("#")) term == "#${index + 1}"
            else (quality(term) == "2160p" && version.resolutionKey == "2160p") || details.contains(term, ignoreCase = true)
        }
    }
}
