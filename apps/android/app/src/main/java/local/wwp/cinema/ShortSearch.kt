package local.wwp.cinema

import java.text.Normalizer

internal data class ShortEpisode(val index: Int, val number: Int?, val label: String, val startMs: Long,
                                val title: String = label)

internal class ShortSearch(query: String) {
    private companion object {
        val episode = Regex("""^(?:第\s*|#\s*)?([0-9]+)\s*集""")
        val prefix = Regex("""^(?:第|#)\s*(?=[0-9])""")
        val separator = Regex("""[\s·]+""")
        fun fold(value: String) = Normalizer.normalize(value, Normalizer.Form.NFKC)
    }

    private val tokens = fold(query).trim().replaceFirst(episode, "$1 ")
        .replaceFirst(prefix, "").split(separator).filter(String::isNotBlank)
    private val number = tokens.firstOrNull()?.toIntOrNull()
    private val terms = if (number == null) tokens else tokens.drop(1)

    fun matches(item: ShortEpisode): Boolean {
        if (number != null && item.number != number) return false
        if (terms.isEmpty()) return true
        val title = fold(item.title)
        return terms.all { title.contains(it, ignoreCase = true) }
    }
}
