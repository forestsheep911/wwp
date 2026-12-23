package local.wwp.cinema

import android.app.Activity
import android.app.Instrumentation
import android.os.Bundle
import android.os.SystemClock

// Run each phase in a fresh fixture process. Never modify the interactive PIN record.
class PinChecks : Instrumentation() {
    private lateinit var phase: String
    override fun onCreate(arguments: Bundle) {
        phase = arguments.getString("phase") ?: error("Missing phase")
        start()
    }

    override fun onStart() {
        val result = runCatching { exercise() }
        finish(if (result.isSuccess) Activity.RESULT_OK else Activity.RESULT_CANCELED, Bundle().apply {
            putString("checks", result.exceptionOrNull()?.stackTraceToString() ?: "passed $phase")
        })
    }

    private fun exercise() {
        val namespace = "fixture-pin-check"
        val prefs = targetContext.getSharedPreferences(namespace, 0)
        val pin = ParentPin(targetContext, namespace)
        val owner = "site/member/parent"
        fun rejected(reason: String, action: () -> Unit) {
            val failure = runCatching(action).exceptionOrNull()
            check(failure is CatalogError && failure.reason.contains(reason)) { "Expected $reason, got $failure" }
        }
        when (phase) {
            "lock" -> {
                check(prefs.edit().clear().commit())
                pin.replace(owner, "091452", false)
                for (other in listOf("site/member/other", "other/member/parent", "site/admin")) {
                    rejected("家长账号") { pin.replace(other, "852093", true) }
                    rejected("家长账号") { pin.replace(other, "852093", false) }
                }
                pin.verify("091452")
                repeat(4) { rejected("不正确") { pin.verify("123456") } }
                rejected("尝试过多") { pin.verify("123456") }
                rejected("秒后") { pin.verify("091452") }
            }
            "restart" -> {
                check(pin.belongsTo(owner))
                check(prefs.getInt("boot", -1) >= 0)
                check(prefs.edit().putLong("until", 0).commit())
                rejected("秒后") { pin.verify("091452") }
                check(prefs.getInt("failures", 0) == 5)
                val left = prefs.getLong("elapsedUntil", 0) - SystemClock.elapsedRealtime()
                check(left in 1..30000)
                SystemClock.sleep(left + 100)
                rejected("尝试过多") { pin.verify("123456") }
                check(prefs.getLong("elapsedUntil", 0) - SystemClock.elapsedRealtime() in 55000..60000)
                check(prefs.edit().putInt("boot", -1).putLong("until", Long.MAX_VALUE).commit())
                rejected("秒后") { pin.verify("091452") }
                check(prefs.getInt("boot", -1) >= 0)
                check(prefs.getLong("elapsedUntil", 0) - SystemClock.elapsedRealtime() in 55000..60000)
                pin.replace(owner, "852093", true)
                pin.verify("852093")
                check(prefs.getInt("failures", -1) == 0)
            }
            else -> error("Unknown phase")
        }
    }
}
