package com.tiobatata.tv

import org.junit.Assert.*
import org.junit.Test
import java.security.MessageDigest
import java.security.SecureRandom

class SecurePairingCoordinatorTest {
    private val id = "123e4567-e89b-42d3-a456-426614174000"
    private val now = 1_700_000_000_000L
    private val token = "a".repeat(64)
    private fun fixedRandom() = object : SecureRandom() {
        override fun nextBytes(bytes: ByteArray) { bytes.fill(0) }
    }
    private class FakeVault(var result: Boolean = true) : PendingCredentialVault {
        var received: ByteArray? = null
        var retainedReference: ByteArray? = null
        var savedId: String? = null
        override fun storeNew(terminalId: String, secret: ByteArray): Boolean {
            savedId = terminalId
            retainedReference = secret
            if (result) received = secret.copyOf()
            return result
        }
    }

    @Test fun ticketIsReturnedOnlyAfterSecretPersistedAndVerifierMatchesWireEncoding() {
        val vault = FakeVault()
        var verifier = ""
        val transport = object : PairingTransport {
            override fun create(terminalName: String, verifierHash: String): PendingPairing {
                assertEquals("TV / Totem", terminalName)
                verifier = verifierHash
                return PendingPairing(id, token, now + 300_000)
            }
        }
        val ticket = SecurePairingCoordinator(transport, vault, { now }, fixedRandom()).begin("  ")
        assertNotNull(ticket)
        assertEquals(id, ticket!!.terminalId)
        assertEquals(id, vault.savedId)
        assertEquals(32, vault.received!!.size)
        val expected = MessageDigest.getInstance("SHA-256")
            .digest("AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA".toByteArray(Charsets.US_ASCII))
            .joinToString("") { "%02x".format(it.toInt() and 0xff) }
        assertEquals(expected, verifier)
        assertFalse(ticket.toString().contains(token))
        assertTrue(vault.retainedReference!!.all { it == 0.toByte() })
    }

    @Test fun storageFailureNeverReturnsToken() {
        val transport = object : PairingTransport {
            override fun create(terminalName: String, verifierHash: String) = PendingPairing(id, token, now + 300_000)
        }
        val vault = FakeVault(false)
        assertNull(SecurePairingCoordinator(transport, vault, { now }, fixedRandom()).begin("TV"))
        assertTrue(vault.retainedReference!!.all { it == 0.toByte() })
    }

    @Test fun invalidOrExpiredResponsesNeverStoreOrReturnTicket() {
        val invalid = listOf(
            PendingPairing("not-a-uuid", token, now + 1000),
            PendingPairing(id, "not-a-token", now + 1000),
            PendingPairing(id, token, now),
            PendingPairing(id, token, now + 360_001)
        )
        for (reply in invalid) {
            val vault = FakeVault()
            val transport = object : PairingTransport {
                override fun create(terminalName: String, verifierHash: String) = reply
            }
            assertNull(SecurePairingCoordinator(transport, vault, { now }, fixedRandom()).begin("TV"))
            assertNull(vault.savedId)
        }
    }

    @Test fun transportExceptionFailsClosed() {
        val vault = FakeVault()
        val transport = object : PairingTransport {
            override fun create(terminalName: String, verifierHash: String): PendingPairing = throw IllegalStateException("offline")
        }
        assertNull(SecurePairingCoordinator(transport, vault, { now }, fixedRandom()).begin("TV"))
        assertNull(vault.savedId)
    }
}
