package local.wwp.cinema

fun main() {
    fun expect(zone: CatalogZone, vararg groups: Any?) = check(CatalogZone.classify(groups.toList()) == zone)
    expect(CatalogZone.LIBRARY)
    expect(CatalogZone.LIBRARY, "短剧入口", "周邊視頻", " PUBLIC ", "Extras")
    expect(CatalogZone.BL, "extras", " ＢＬ ")
    expect(CatalogZone.ADULT, "bl", "１８＋")
    expect(CatalogZone.ADULT, " 成人　 \tBL ")
    expect(CatalogZone.HIDDEN, "extras", "future")
    expect(CatalogZone.HIDDEN, null)
    expect(CatalogZone.HIDDEN, 1)
    val zones = CatalogZones()
    fun allowed(vararg expected: CatalogZone) =
        check(CatalogZone.entries.filter { zones.permits("a", it) } == expected.toList())
    allowed()
    zones.observe("a", CatalogZone.LIBRARY)
    allowed(CatalogZone.LIBRARY)
    zones.observe("a", CatalogZone.BL)
    zones.observe("a", CatalogZone.LIBRARY)
    allowed(CatalogZone.BL)
    zones.observe("a", CatalogZone.ADULT)
    zones.observe("a", CatalogZone.BL)
    allowed()
    zones.observe("b", CatalogZone.HIDDEN)
    zones.observe("b", CatalogZone.LIBRARY)
    check(CatalogZone.entries.none { zones.permits("b", it) })
    println("CatalogZone checks passed")
}
