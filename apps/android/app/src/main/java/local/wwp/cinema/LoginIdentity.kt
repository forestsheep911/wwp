package local.wwp.cinema

internal fun validLoginIdentity(role: Any?, id: Any?, token: Any?, emailAccount: Any?,
                                restoring: Boolean, savedId: Any?): Boolean {
    if (token !is String || token.isBlank()) return false
    if (emailAccount != null && emailAccount != true) return false
    if (role == "admin") return !restoring
    if (role != "member" || id !is String || id.isBlank()) return false
    if (!restoring) return true
    return if (savedId == null) emailAccount == true else id == savedId
}
