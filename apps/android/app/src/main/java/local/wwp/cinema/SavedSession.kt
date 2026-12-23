package local.wwp.cinema

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import org.json.JSONObject
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

internal class SavedSession(context: Context) {
    private val prefs = context.getSharedPreferences("online-session", Context.MODE_PRIVATE)
    private val alias = "wwp.online.session.v1"
    val site get() = prefs.getString("site", null)
    fun clear() = prefs.edit().clear().commit()
    fun save(origin: String, sealed: String) =
        prefs.edit().putString("site", origin).putString("data", sealed).commit()

    private fun key(create: Boolean): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(alias, null) as? SecretKey)?.let { return it }
        if (!create) throw CatalogError("设备登录信息已失效，请重新登录", true)
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
            init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
            generateKey()
        }
    }

    fun seal(client: CatalogClient): String? {
        val session = client.sessionForStorage() ?: return null
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key(true))
        cipher.updateAAD(client.origin.toByteArray())
        val data = session.toString().toByteArray()
        require(cipher.iv.size == 12)
        return Base64.encodeToString(cipher.iv + cipher.doFinal(data), Base64.NO_WRAP)
    }

    fun restore(client: CatalogClient) {
        val stored = prefs.getString("data", null) ?: throw CatalogError("请重新登录", true)
        val key = key(false)
        val data = try {
            val bytes = Base64.decode(stored, Base64.NO_WRAP)
            require(bytes.size > 28)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, bytes, 0, 12))
            cipher.updateAAD(client.origin.toByteArray())
            JSONObject(String(cipher.doFinal(bytes, 12, bytes.size - 12), Charsets.UTF_8))
        } catch (_: javax.crypto.AEADBadTagException) {
            throw CatalogError("设备登录信息已失效，请重新登录", true)
        } catch (_: IllegalArgumentException) {
            throw CatalogError("设备登录信息已失效，请重新登录", true)
        }
        if (data.optBoolean("passcodeMode")) throw CatalogError("请使用邮箱重新登录", true)
        client.restore(data)
    }
}
