package com.tiobatata.tv

import java.security.MessageDigest
import java.security.SecureRandom

/**
 * Isolated pairing building block, not connected to a WebView or a real endpoint.
 * A production transport MUST use the fixed, reviewed HTTPS endpoint and authenticated server
 * response; callers must never supply an endpoint or a server response from JavaScript.
 */
internal class SecurePairingCoordinator(
    private val transport: PairingTransport,
    private val vault: PendingCredentialVault,
    private val clock: () -> Long = System::currentTimeMillis,
    private val random: SecureRandom = SecureRandom()
) {
    /** A bearer token; must not be logged, placed in long-lived storage, or exposed before persistence. */
    internal class PairingTicket(val terminalId: String, val token: String, val expiresAtMillis: Long) {
        override fun toString() = "PairingTicket([REDACTED])"
    }

    fun begin(terminalName: String): PairingTicket? {
        val secret = ByteArray(32)
        random.nextBytes(secret)
        var encoded: ByteArray? = null
        return try {
            encoded = encodeBase64Url(secret)
            val hash = MessageDigest.getInstance("SHA-256").digest(encoded)
                .joinToString("") { "%02x".format(it.toInt() and 0xff) }
            val name = terminalName.trim().ifBlank { "TV / Totem" }.take(80)
            val pending = transport.create(name, hash) ?: return null
            val now = clock()
            if (!SecurityRules.isTerminalId(pending.terminalId) ||
                !pending.token.matches(Regex("^[0-9a-f]{64}$")) ||
                pending.expiresAtMillis <= now || pending.expiresAtMillis - now > MAX_PENDING_MS) return null
            // Never return a usable pairing token unless a new secret has been durably stored.
            // storeNew must refuse overwrites and retain no reference to the mutable byte array.
            if (!vault.storeNew(pending.terminalId, secret)) return null
            PairingTicket(pending.terminalId, pending.token, pending.expiresAtMillis)
        } catch (_: Exception) {
            null
        } finally {
            secret.fill(0)
            encoded?.fill(0)
        }
    }

    private fun encodeBase64Url(bytes: ByteArray): ByteArray {
        val alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_".toByteArray(Charsets.US_ASCII)
        val result = ByteArray((bytes.size * 8 + 5) / 6)
        var acc = 0; var bits = 0; var out = 0
        for (byte in bytes) {
            acc = (acc shl 8) or (byte.toInt() and 0xff); bits += 8
            while (bits >= 6) {
                bits -= 6
                result[out++] = alphabet[(acc ushr bits) and 63]
                acc = acc and ((1 shl bits) - 1)
            }
        }
        if (bits > 0) result[out] = alphabet[(acc shl (6 - bits)) and 63]
        return result
    }

    private companion object { const val MAX_PENDING_MS = 6 * 60 * 1000L }
}

/** Testable boundary. No real implementation is enabled yet. */
internal interface PairingTransport {
    fun create(terminalName: String, verifierHash: String): PendingPairing?
}
internal class PendingPairing(val terminalId: String, val token: String, val expiresAtMillis: Long) {
    override fun toString() = "PendingPairing([REDACTED])"
}
/** A production adapter must persist with Keystore encryption and atomically refuse replacement. */
internal interface PendingCredentialVault {
    fun storeNew(terminalId: String, secret: ByteArray): Boolean
}
