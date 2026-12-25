package local.wwp.cinema

import java.text.Normalizer

internal enum class CatalogZone {
    LIBRARY, BL, ADULT, HIDDEN;

    companion object {
        private val adult = setOf("adult", "18+", "成人", "成人向", "成人短剧", "bl成人",
            "成人bl", "bl成人短剧", "成人bl短剧", "bl 成人", "成人 bl")
        private val general = setOf("", "extras", "extra", "public", "everyone", "all", "全部",
            "全员", "全員", "公开", "公開", "短剧入口", "周边", "周邊", "周边视频", "周邊視頻", "周边入口")
        private val spaces = Regex("[\\p{javaWhitespace}\\p{Z}]+")

        fun classify(raw: List<Any?>): CatalogZone {
            if (raw.any { it !is String }) return HIDDEN
            val groups = raw.map {
                Normalizer.normalize(it as String, Normalizer.Form.NFKC).lowercase().trim().replace(spaces, " ")
            }
            return when {
                groups.any { it in adult } -> ADULT
                "bl" in groups -> BL
                groups.all { it in general } -> LIBRARY
                else -> HIDDEN
            }
        }
    }
}

// Per client. Sparse responses may omit restrictions found on another surface.
internal class CatalogZones {
    private val restrictions = mutableMapOf<String, CatalogZone>()

    @Synchronized fun observe(key: String, zone: CatalogZone) {
        if (zone == CatalogZone.LIBRARY && key in restrictions) return
        val prior = restrictions[key]
        restrictions[key] = if (prior == null || prior == CatalogZone.LIBRARY || prior == zone) zone else CatalogZone.HIDDEN
    }

    @Synchronized fun permits(key: String, active: CatalogZone): Boolean =
        key.isNotBlank() && active != CatalogZone.HIDDEN &&
            restrictions[key] == active
}
