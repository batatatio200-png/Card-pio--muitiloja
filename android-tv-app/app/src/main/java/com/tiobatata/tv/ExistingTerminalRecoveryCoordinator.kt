package com.tiobatata.tv

import java.security.MessageDigest
import java.security.SecureRandom

/**
 * Native-only in-place recovery core. It deliberately asks for no terminal UUID when starting.
 * No WebView/Javascript input can supply approval: the production transport must be native, use
 * the fixed HTTPS endpoint, validate the server response, and create TrustedRecoveryApproval only
 * after the server reports the same one-use challenge approved for an existing terminal.
 */
internal class ExistingTerminalRecoveryCoordinator(
    private val transport: ExistingTerminalRecoveryTransport,
    private val vault: ExistingTerminalRecoveryVault,
    private val clock: () -> Long = System::currentTimeMillis,
    private val random: SecureRandom = SecureRandom(),
    private val isCancelled: () -> Boolean = { false }
) {
    internal class Prompt(val displayCode: String, val expiresAtMillis: Long) {
        override fun toString() = "RecoveryPrompt([REDACTED])"
    }

    private data class Pending(
        val challengeId: String,
        val displayCode: String,
        val createdAtMillis: Long,
        val expiresAtMillis: Long,
        val verifierHash: String,
        val secret: ByteArray
    )

    private var pending: Pending? = null

    /** Starts an unbound challenge; no terminal ID, URL, or seat claim is accepted here. */
    @Synchronized fun begin(): Prompt? {
        clearPending()
        if (isCancelled()) return null
        val secret = ByteArray(32).also(random::nextBytes)
        var encoded: ByteArray? = null
        return try {
            encoded = encodeBase64Url(secret)
            val verifierHash = sha256Hex(encoded)
            val challenge = transport.createUnbound(verifierHash) ?: return null
            if (isCancelled()) return null
            val now = clock()
            if (!SecurityRules.isTerminalId(challenge.challengeId) ||
                !challenge.displayCode.matches(Regex("^[0-9]{10}$")) ||
                challenge.expiresAtMillis <= now ||
                challenge.expiresAtMillis - now > MAX_CHALLENGE_MS) return null
            pending = Pending(
                challenge.challengeId,
                challenge.displayCode,
                now,
                challenge.expiresAtMillis,
                verifierHash,
                secret
            )
            Prompt(challenge.displayCode, challenge.expiresAtMillis)
        } catch (_: Exception) {
            null
        } finally {
            encoded?.fill(0)
            if (pending?.secret !== secret) secret.fill(0)
        }
    }

    /**
     * Polls only through the native transport. A pending/invalid response never reaches the vault.
     * On success, persist under the server-verified existing terminal UUID and clear RAM material.
     */
    @Synchronized fun complete(): Boolean {
        if (isCancelled()) { clearPending(); return false }
        val current = pending ?: return false
        if (clock() >= current.expiresAtMillis) {
            clearPending()
            return false
        }
        return try {
            val approval = transport.checkApproved(current.challengeId, current.secret) ?: return false
            if (isCancelled()) { clearPending(); return false }
            val now = clock()
            if (approval.challengeId != current.challengeId ||
                !SecurityRules.isTerminalId(approval.terminalId) ||
                approval.verifierHash != current.verifierHash ||
                approval.expiresAtMillis != current.expiresAtMillis ||
                approval.approvedAtMillis !in current.createdAtMillis..current.expiresAtMillis ||
                approval.approvedAtMillis > now) return false
            val stored = vault.storeAfterVerifiedCeremony(approval.terminalId, current.secret)
            if (stored) clearPending()
            stored
        } catch (_: Exception) {
            false
        }
    }

    /** Cancelling/expiring a challenge only erases local pending bytes; it never unpairs the TV. */
    @Synchronized fun cancel() = clearPending()

    private fun clearPending() {
        pending?.secret?.fill(0)
        pending = null
    }

    private fun encodeBase64Url(bytes: ByteArray): ByteArray {
        val alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_".toByteArray(Charsets.US_ASCII)
        val result = ByteArray((bytes.size * 8 + 5) / 6)
        var acc = 0
        var bits = 0
        var out = 0
        for (byte in bytes) {
            acc = (acc shl 8) or (byte.toInt() and 0xff)
            bits += 8
            while (bits >= 6) {
                bits -= 6
                result[out++] = alphabet[(acc ushr bits) and 63]
                acc = acc and ((1 shl bits) - 1)
            }
        }
        if (bits > 0) result[out] = alphabet[(acc shl (6 - bits)) and 63]
        return result
    }

    private fun sha256Hex(bytes: ByteArray): String = MessageDigest.getInstance("SHA-256")
        .digest(bytes).joinToString("") { "%02x".format(it.toInt() and 0xff) }

    private companion object { const val MAX_CHALLENGE_MS = 5 * 60 * 1000L }
}

/** Draft transport contract: implementation must be native-only and fixed-origin HTTPS. */
internal interface ExistingTerminalRecoveryTransport {
    fun createUnbound(verifierHash: String): PendingRecoveryChallenge?
    /** deviceSecret is sent only in the fixed HTTPS request body; do not log, retain or mutate it. */
    fun checkApproved(challengeId: String, deviceSecret: ByteArray): TrustedRecoveryApproval?
}

/** Unbound begin reply: no terminal ID or terminal/license/seat mutation is represented. */
internal class PendingRecoveryChallenge(
    val challengeId: String,
    val displayCode: String,
    val expiresAtMillis: Long
) {
    override fun toString() = "PendingRecoveryChallenge([REDACTED])"
}

/**
 * This type is the native trust boundary. Only a reviewed fixed-HTTPS transport may construct it
 * after validating its origin, TLS response, challenge ID and verifier proof. It must never be
 * populated from WebView messages, a URL, or client-provided booleans.
 */
internal class TrustedRecoveryApproval internal constructor(
    val challengeId: String,
    val terminalId: String,
    val verifierHash: String,
    val expiresAtMillis: Long,
    val approvedAtMillis: Long
) {
    override fun toString() = "TrustedRecoveryApproval([REDACTED])"
}

/** Native Keystore-backed implementation must refuse overwrite and retain no caller byte array. */
internal interface ExistingTerminalRecoveryVault {
    fun storeAfterVerifiedCeremony(terminalId: String, secretBytes: ByteArray): Boolean
}
