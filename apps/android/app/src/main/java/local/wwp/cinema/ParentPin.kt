package local.wwp.cinema

import android.content.Context
import android.os.SystemClock
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import java.security.MessageDigest
import java.security.SecureRandom
import javax.crypto.KeyGenerator
import javax.crypto.Mac
import javax.crypto.SecretKey
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.PBEKeySpec

internal class ParentPin(context: Context, namespace: String = "parent-pin") {
    private val prefs = context.getSharedPreferences(namespace, Context.MODE_PRIVATE)
    private val boot = Settings.Global.getInt(context.contentResolver, Settings.Global.BOOT_COUNT, -1)

    private companion object {
        const val alias = "wwp.parent.v1"
        val lock = Any()
    }

    val configured get() = prefs.contains("owner")
    private fun encode(bytes: ByteArray) = Base64.encodeToString(bytes, Base64.NO_WRAP)
    private fun owner(id: String) = encode(MessageDigest.getInstance("SHA-256").digest(id.toByteArray()))
    fun belongsTo(id: String) = prefs.getString("owner", null) == owner(id)

    private fun digest(pin: String, salt: ByteArray, create: Boolean): ByteArray {
        require(pin.matches(Regex("[0-9]{6}")))
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val key = store.getKey(alias, null) as? SecretKey ?: run {
            if (!create) throw CatalogError("请用账号密码重置 PIN")
            KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_HMAC_SHA256, "AndroidKeyStore").apply {
                init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_SIGN).build())
            }.generateKey()
        }
        val spec = PBEKeySpec(pin.toCharArray(), salt, 600000, 256)
        val derived = try { SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).encoded }
            finally { spec.clearPassword() }
        return try { Mac.getInstance("HmacSHA256").apply { init(key) }.doFinal(derived) }
            finally { derived.fill(0) }
    }

    // Caller has authenticated this principal in a separate, temporary session.
    fun replace(id: String, pin: String, reset: Boolean) = synchronized(lock) {
        if (id.isBlank() || configured != reset || (reset && !belongsTo(id)))
            throw CatalogError("请使用最初设置 PIN 的家长账号")
        val salt = ByteArray(32).also { SecureRandom().nextBytes(it) }
        val value = digest(pin, salt, true)
        if (!prefs.edit().clear().putString("owner", owner(id)).putString("salt", encode(salt))
                .putString("value", encode(value)).commit()) throw CatalogError("无法保存 PIN")
    }

    private fun cooldown(failures: Int) = if (failures < 5) 0L else 30000L shl minOf(5, failures - 5)

    fun verify(pin: String) = synchronized(lock) {
        // Wall-clock changes must not end a cooldown within the same device boot.
        val delay = if (boot >= 0 && prefs.getInt("boot", -1) == boot)
            prefs.getLong("elapsedUntil", 0) - SystemClock.elapsedRealtime()
        else {
            val failures = prefs.getInt("failures", 0)
            val remaining = (prefs.getLong("until", 0) - System.currentTimeMillis())
                .coerceIn(0L, cooldown(failures))
            // Rebase once after reboot so a clock rollback cannot extend the wait indefinitely.
            if (boot >= 0 && !prefs.edit().putInt("boot", boot)
                    .putLong("elapsedUntil", SystemClock.elapsedRealtime() + remaining).commit())
                throw CatalogError("无法保存验证状态")
            remaining
        }
        if (delay > 0) throw CatalogError("请在 ${(delay + 999) / 1000} 秒后重试")
        val salt = Base64.decode(prefs.getString("salt", null) ?: error("salt"), Base64.NO_WRAP)
        val expected = Base64.decode(prefs.getString("value", null) ?: error("value"), Base64.NO_WRAP)
        val valid = MessageDigest.isEqual(expected, digest(pin, salt, false))
        val failures = if (valid) 0 else prefs.getInt("failures", 0) + 1
        val duration = cooldown(failures)
        val until = if (duration == 0L) 0L else System.currentTimeMillis() + duration
        if (!prefs.edit().putInt("failures", failures).putLong("until", until)
                .putInt("boot", boot).putLong("elapsedUntil", SystemClock.elapsedRealtime() + duration).commit())
            throw CatalogError("无法保存验证状态")
        if (!valid) throw CatalogError(if (duration > 0) "尝试过多，请稍后重试" else "PIN 不正确")
    }
}
