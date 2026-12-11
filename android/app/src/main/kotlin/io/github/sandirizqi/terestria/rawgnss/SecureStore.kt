package io.github.sandirizqi.terestria.rawgnss

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Penyimpanan rahasia kecil (password caster NTRIP) di perangkat:
 * AES-256-GCM dengan kunci Android Keystore (tidak bisa diekspor),
 * ciphertext di SharedPreferences privat. Nilai tidak pernah dicatat di log.
 */
class SecureStore(context: Context) {
    private val prefs = context.getSharedPreferences("terestria_secure", Context.MODE_PRIVATE)

    companion object {
        private const val ALIAS = "terestria_secure_v1"
        private const val IV_LEN = 12
    }

    private fun key(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        gen.init(
            KeyGenParameterSpec.Builder(
                ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build()
        )
        return gen.generateKey()
    }

    fun write(name: String, value: String) {
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.ENCRYPT_MODE, key())
        val ct = c.doFinal(value.toByteArray(Charsets.UTF_8))
        prefs.edit().putString(name, Base64.encodeToString(c.iv + ct, Base64.NO_WRAP)).apply()
    }

    /** null bila tidak ada atau tidak bisa didekripsi (mis. kunci direset). */
    fun read(name: String): String? {
        val stored = prefs.getString(name, null) ?: return null
        return try {
            val raw = Base64.decode(stored, Base64.NO_WRAP)
            if (raw.size <= IV_LEN) return null
            val c = Cipher.getInstance("AES/GCM/NoPadding")
            c.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, raw, 0, IV_LEN))
            String(c.doFinal(raw, IV_LEN, raw.size - IV_LEN), Charsets.UTF_8)
        } catch (_: Exception) {
            null
        }
    }

    fun delete(name: String) {
        prefs.edit().remove(name).apply()
    }

    fun deleteAll(prefix: String, except: String?) {
        prefs.edit().apply {
            prefs.all.keys.filter { it.startsWith(prefix) && it != except }.forEach(::remove)
        }.apply()
    }
}
