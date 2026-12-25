package local.wwp.cinema

import java.io.InputStream
import java.nio.ByteBuffer

/** Sorted cues with prefix end times for overlapping dialogue and backward seeks. */
internal class SubtitleTrack private constructor(private val cues: List<Cue>) {
    private data class Cue(val start: Long, val end: Long, val text: String, var latestEnd: Long = 0)

    fun textAt(ms: Long): String {
        var low = 0
        var high = cues.size
        while (low < high) {
            val mid = (low + high) ushr 1
            if (cues[mid].start <= ms) low = mid + 1 else high = mid
        }
        val lines = ArrayDeque<String>()
        while (low > 0 && cues[low - 1].latestEnd > ms) {
            val cue = cues[--low]
            if (cue.end > ms) lines.addFirst(cue.text)
        }
        return when (lines.size) {
            0 -> ""
            1 -> lines.first()
            else -> lines.joinToString("\n")
        }
    }

    companion object {
        private val stamp = Regex("""(?:(\d+):)?([0-5]\d):([0-5]\d)[.,](\d{3})""")
        private val space = Regex("""\s+""")
        private val tags = Regex("""<[^>\n]+>""")
        private fun timestamp(raw: String): Long? {
            val parts = stamp.matchEntire(raw)?.groupValues ?: return null
            val hours = parts[1].ifEmpty { "0" }.toIntOrNull() ?: return null
            return ((hours * 60L + parts[2].toInt()) * 60 + parts[3].toInt()) * 1000 + parts[4].toInt()
        }

        fun read(input: InputStream): SubtitleTrack {
            // Document providers can report an unknown size or hand us a video instead.
            val bytes = java.io.ByteArrayOutputStream()
            val buffer = ByteArray(8192)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                require(bytes.size() + count <= 8 * 1024 * 1024)
                bytes.write(buffer, 0, count)
            }
            val data = ByteBuffer.wrap(bytes.toByteArray())
            val charset = when {
                data.remaining() >= 2 && (data.getShort(0).toInt() and 65535) in listOf(0xFEFF, 0xFFFE) -> Charsets.UTF_16
                else -> Charsets.UTF_8
            }
            val source = charset.newDecoder().decode(data).toString().removePrefix("\uFEFF")
            val result = mutableListOf<Cue>()
            val block = mutableListOf<String>()
            fun parseBlock() {
                if (block.isEmpty() || block.first() == "NOTE" || block.first().startsWith("NOTE ")) return
                val index = if ("-->" in block[0]) 0 else 1
                val fields = block.getOrNull(index)?.split(space) ?: return
                if (fields.size < 3 || fields[1] != "-->") return
                val start = timestamp(fields[0]) ?: return
                val end = timestamp(fields[2]) ?: return
                if (end <= start) return
                val text = block.drop(index + 1).joinToString("\n").replace(tags, "")
                    .replace("&lt;", "<").replace("&gt;", ">").replace("&amp;", "&")
                if (text.isNotBlank()) result.add(Cue(start, end, text))
            }
            source.lineSequence().forEach { line ->
                if (line.isBlank()) {
                    parseBlock()
                    block.clear()
                } else block.add(line.trim())
            }
            parseBlock()
            require(result.isNotEmpty())
            result.sortBy { it.start }
            var end = 0L
            for (cue in result) {
                end = maxOf(end, cue.end)
                cue.latestEnd = end
            }
            return SubtitleTrack(result)
        }
    }
}
