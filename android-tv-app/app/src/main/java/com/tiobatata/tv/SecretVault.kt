package com.tiobatata.tv

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.spec.GCMParameterSpec

/** Stores only AES-GCM ciphertext in private app preferences. The AES key never leaves AndroidKeyStore. */
internal class SecretVault(context: Context) : ExistingTerminalRecoveryVault {
    private val prefs = context.getSharedPreferences("device_secret_v1", Context.MODE_PRIVATE)
    private val alias = "tio_batata_tv_device_secret_v1"

    @Synchronized fun read(terminalId: String): ByteArray? {
        if (!SecurityRules.isTerminalId(terminalId)) return null
        val packed = prefs.getString(storageKey(terminalId), null) ?: return null
        return try {
            val bytes = Base64.decode(packed, Base64.NO_WRAP)
            if (bytes.size < 12 + 16) return null
            val iv = bytes.copyOfRange(0, 12)
            val ciphertext = bytes.copyOfRange(12, bytes.size)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, getKey(), GCMParameterSpec(128, iv))
            cipher.updateAAD(terminalId.toByteArray(Charsets.UTF_8))
            cipher.doFinal(ciphertext).takeIf { it.size == 32 }
        } catch (_: Exception) { null }
    }

    /** Intentionally denied until an authenticated, one-use server pairing response is specified and verified. */
    @Synchronized fun provision(terminalId: String, secret: String): Boolean {
        if (!SecurityRules.isTerminalId(terminalId) || SecurityRules.decodeSecret(secret) == null) return false
        return false
    }

    /** Called only by the native recovery coordinator after its fixed-HTTPS transport verifies server approval; never by the WebView bridge. */
    @Synchronized override fun storeAfterVerifiedCeremony(terminalId: String, secretBytes: ByteArray): Boolean {
        if (!SecurityRules.isTerminalId(terminalId) || secretBytes.size != 32) return false
        val key = storageKey(terminalId)
        // Recovery may only restore a missing local credential; never silently replace an existing one.
        if (prefs.contains(key)) return false
        return try {
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.ENCRYPT_MODE, getKey())
            cipher.updateAAD(terminalId.toByteArray(Charsets.UTF_8))
            val ciphertext = cipher.doFinal(secretBytes)
            val packed = cipher.iv + ciphertext
            prefs.edit().putString(key, Base64.encodeToString(packed, Base64.NO_WRAP)).commit()
        } catch (_: Exception) { false }
    }

    @Synchronized fun revoke(terminalId: String): Boolean {
        if (!SecurityRules.isTerminalId(terminalId)) return false
        return prefs.edit().remove(storageKey(terminalId)).commit()
    }

    private fun storageKey(id: String) = "terminal_${id.lowercase()}"

    private fun getKey(): java.security.Key {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        store.getKey(alias, null)?.let { return it }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setRandomizedEncryptionRequired(true)
            .build())
        return generator.generateKey()
    }
}
