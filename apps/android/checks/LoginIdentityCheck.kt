package local.wwp.cinema

fun main() {
    fun valid(role: Any? = "member", id: Any? = "a", token: Any? = "csrf",
              email: Any? = null, restore: Boolean = false, saved: Any? = null) =
        validLoginIdentity(role, id, token, email, restore, saved)
    check(valid() && valid(role = "admin", id = null))
    check(!valid(role = "guest") && !valid(email = false))
    for (bad in listOf(null, "", "  ", 7, false)) {
        check(!valid(id = bad) && !valid(token = bad))
    }
    check(!valid(restore = true) && valid(restore = true, email = true))
    check(valid(restore = true, saved = "a"))
    check(!valid(restore = true, saved = "b", email = true))
    check(!valid(restore = true, saved = "a", email = false))
    check(!valid(restore = true, role = "admin", email = true))
    println("Login identity checks passed")
}
