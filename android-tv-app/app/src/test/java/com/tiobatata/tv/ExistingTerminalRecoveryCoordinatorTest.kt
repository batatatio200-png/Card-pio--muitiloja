package com.tiobatata.tv

import org.junit.Assert.*
import org.junit.Test
import java.security.MessageDigest
import java.security.SecureRandom

class ExistingTerminalRecoveryCoordinatorTest {
    private val existingTerminalId = "123e4567-e89b-42d3-a456-426614174000"
    private val challengeId = "223e4567-e89b-42d3-a456-426614174000"
    private val now = 1_700_000_000_000L

    private fun fixedRandom() = object : SecureRandom() {
        override fun nextBytes(bytes: ByteArray) { bytes.fill(0) }
    }

    private class FakeTransport : ExistingTerminalRecoveryTransport {
        var verifierHash: String? = null
        var challenge = PendingRecoveryChallenge("223e4567-e89b-42d3-a456-426614174000", "0123456789", 1_700_000_300_000L)
        var approval: TrustedRecoveryApproval? = null
        var receivedChallengeId: String? = null
        var receivedSecret: ByteArray? = null
        var afterStatus: (() -> Unit)? = null

        override fun createUnbound(verifierHash: String): PendingRecoveryChallenge? {
            this.verifierHash = verifierHash
            return challenge
        }

        override fun checkApproved(challengeId: String, deviceSecret: ByteArray): TrustedRecoveryApproval? {
            receivedChallengeId = challengeId
            receivedSecret = deviceSecret.copyOf()
            afterStatus?.invoke()
            return approval
        }
    }

    private class FakeVault(var result: Boolean = true) : ExistingTerminalRecoveryVault {
        var savedId: String? = null
        var savedSecret: ByteArray? = null
        var retainedReference: ByteArray? = null
        override fun storeAfterVerifiedCeremony(terminalId: String, secretBytes: ByteArray): Boolean {
            savedId = terminalId
            retainedReference = secretBytes
            if (result) savedSecret = secretBytes.copyOf()
            return result
        }
    }

    private fun approval(transport: FakeTransport, terminalId: String = existingTerminalId,
                         challenge: String = challengeId, verifier: String = transport.verifierHash ?: "",
                         approvedAt: Long = now) = TrustedRecoveryApproval(
        challenge, terminalId, verifier, now + 300_000L, approvedAt
    )

    @Test fun beginNeedsNoTerminalIdAndVaultWritesOnlyAfterTrustedExistingTerminalApproval() {
        val transport = FakeTransport()
        val vault = FakeVault()
        val coordinator = ExistingTerminalRecoveryCoordinator(transport, vault, { now }, fixedRandom())

        val prompt = coordinator.begin()
        assertNotNull(prompt)
        assertEquals("0123456789", prompt!!.displayCode)
        assertEquals(now + 300_000L, prompt.expiresAtMillis)
        assertEquals(64, transport.verifierHash!!.length)
        assertNull(vault.savedId)
        assertFalse(coordinator.complete())
        assertNull(vault.savedId)

        transport.approval = approval(transport)
        assertTrue(coordinator.complete())
        assertEquals(existingTerminalId, vault.savedId)
        assertArrayEquals(ByteArray(32), vault.savedSecret)
        assertEquals(challengeId, transport.receivedChallengeId)
        assertArrayEquals(ByteArray(32), transport.receivedSecret)
        assertTrue(vault.retainedReference!!.all { it == 0.toByte() })
        assertFalse(prompt.toString().contains("0123456789"))
        assertFalse(transport.approval.toString().contains(transport.verifierHash!!))
    }

    @Test fun mismatchedChallengeTerminalVerifierAndFutureApprovalNeverReachVault() {
        val cases = listOf<(FakeTransport) -> TrustedRecoveryApproval?>(
            { t -> approval(t, challenge = "323e4567-e89b-42d3-a456-426614174000") },
            { t -> approval(t, terminalId = "not-a-terminal-uuid") },
            { t -> approval(t, verifier = "f".repeat(64)) },
            { t -> approval(t, approvedAt = now + 300_001L) },
            { t -> approval(t, approvedAt = now + 20_000_000L) }
        )
        for (makeApproval in cases) {
            val transport = FakeTransport()
            val vault = FakeVault()
            val coordinator = ExistingTerminalRecoveryCoordinator(transport, vault, { now }, fixedRandom())
            assertNotNull(coordinator.begin())
            transport.approval = makeApproval(transport)
            assertFalse(coordinator.complete())
            assertNull(vault.savedId)
        }
    }

    @Test fun invalidOrExpiredBeginAndCancelNeverPersistSecret() {
        val malformed = listOf(
            PendingRecoveryChallenge("not-a-uuid", "0123456789", now + 1000L),
            PendingRecoveryChallenge(challengeId, "123", now + 1000L),
            PendingRecoveryChallenge(challengeId, "0123456789", now),
            PendingRecoveryChallenge(challengeId, "0123456789", now + 300_001L)
        )
        for (reply in malformed) {
            val transport = FakeTransport().also { it.challenge = reply }
            val vault = FakeVault()
            val coordinator = ExistingTerminalRecoveryCoordinator(transport, vault, { now }, fixedRandom())
            assertNull(coordinator.begin())
            assertNull(vault.savedId)
        }

        val transport = FakeTransport()
        val vault = FakeVault()
        var currentTime = now
        val coordinator = ExistingTerminalRecoveryCoordinator(transport, vault, { currentTime }, fixedRandom())
        assertNotNull(coordinator.begin())
        currentTime += 300_000L
        transport.approval = approval(transport, approvedAt = currentTime)
        assertFalse(coordinator.complete())
        assertNull(vault.savedId)

        currentTime = now
        assertNotNull(coordinator.begin())
        transport.approval = approval(transport)
        coordinator.cancel()
        assertFalse(coordinator.complete())
        assertNull(vault.savedId)
    }

    @Test fun cancellationDuringInFlightStatusCannotWriteApprovedSecret() {
        val transport = FakeTransport()
        val vault = FakeVault()
        val cancelled = java.util.concurrent.atomic.AtomicBoolean(false)
        val coordinator = ExistingTerminalRecoveryCoordinator(
            transport, vault, { now }, fixedRandom(), isCancelled = { cancelled.get() }
        )
        assertNotNull(coordinator.begin())
        transport.approval = approval(transport)
        transport.afterStatus = { cancelled.set(true) }
        assertFalse(coordinator.complete())
        assertNull(vault.savedId)
    }

    @Test fun verifierIsSha256OfKeystoreSecretWireEncoding() {
        val transport = FakeTransport()
        val coordinator = ExistingTerminalRecoveryCoordinator(transport, FakeVault(), { now }, fixedRandom())
        assertNotNull(coordinator.begin())
        val expected = MessageDigest.getInstance("SHA-256")
            .digest("AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA".toByteArray(Charsets.US_ASCII))
            .joinToString("") { "%02x".format(it.toInt() and 0xff) }
        assertEquals(expected, transport.verifierHash)
    }
}
