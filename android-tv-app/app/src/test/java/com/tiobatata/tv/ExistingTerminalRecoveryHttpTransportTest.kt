package com.tiobatata.tv

import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class ExistingTerminalRecoveryHttpTransportTest {
    private val challengeId = "123e4567-e89b-42d3-a456-426614174000"
    private val terminalId = "323e4567-e89b-42d3-a456-426614174000"
    private val verifierHash = "a".repeat(64)
    private val now = ExistingTerminalRecoveryResponseParser.parseIsoMillis("2030-01-01T00:00:00Z")!!

    @Test fun endpointIsDisabledByDefaultAndRejectsProductionOrUntrustedTargets() {
        assertNull(RecoveryEndpointConfig.create(false, "https://ejsiymcevzdxeefptvmq.supabase.co/functions/v1/"))
        assertNull(RecoveryEndpointConfig.create(true, ""))
        assertNull(RecoveryEndpointConfig.create(true, "http://ejsiymcevzdxeefptvmq.supabase.co/functions/v1/"))
        assertNull(RecoveryEndpointConfig.create(true, "https://ejsiymcevzdxeefptvmq.supabase.co.evil.test/functions/v1/"))
        assertNull(RecoveryEndpointConfig.create(true, "https://ejsiymcevzdxeefptvmq.supabase.co/functions/v1/?redirect=x"))
        assertNull(RecoveryEndpointConfig.create(true, "https://user@ejsiymcevzdxeefptvmq.supabase.co/functions/v1/"))
        val testOnly = RecoveryEndpointConfig.create(true, "https://ejsiymcevzdxeefptvmq.supabase.co/functions/v1/")
        assertNotNull(testOnly)
        assertEquals("ejsiymcevzdxeefptvmq.supabase.co", testOnly!!.host)
    }

    @Test fun beginParserAcceptsOnlyExactShortLivedContract() {
        val good = """{"challenge_id":"$challengeId","display_code":"0123456789","expires_at":"2030-01-01T00:05:00Z"}"""
        val parsed = ExistingTerminalRecoveryResponseParser.parseBegin(good, now)
        assertNotNull(parsed)
        assertEquals("0123456789", parsed!!.displayCode)
        assertEquals(now + 300_000, parsed.expiresAtMillis)
        assertNull(ExistingTerminalRecoveryResponseParser.parseBegin(good.replace("0123456789", "123"), now))
        assertNull(ExistingTerminalRecoveryResponseParser.parseBegin(good.replace(",\"display_code\":\"0123456789\"", ""), now))
        assertNull(ExistingTerminalRecoveryResponseParser.parseBegin(good.replace("00:05:00", "00:05:01"), now))
        assertNull(ExistingTerminalRecoveryResponseParser.parseBegin(good.dropLast(1) + ",\"terminal_id\":\"$terminalId\"}", now))
        assertNull(ExistingTerminalRecoveryResponseParser.parseBegin(good + " {}", now))
        assertNull(ExistingTerminalRecoveryResponseParser.parseBegin(" ".repeat(2049), now))
    }

    @Test fun statusParserRequiresExactApprovedShapeAndMatchesChallenge() {
        val good = """{"approved":true,"challenge_id":"$challengeId","terminal_id":"$terminalId","expires_at":"2030-01-01T00:05:00Z","approved_at":"2030-01-01T00:00:00Z"}"""
        val approval = ExistingTerminalRecoveryResponseParser.parseStatus(good, challengeId, verifierHash, now)
        assertNotNull(approval)
        assertEquals(terminalId, approval!!.terminalId)
        assertEquals(verifierHash, approval.verifierHash)
        assertNull(ExistingTerminalRecoveryResponseParser.parseStatus("{\"approved\":false}", challengeId, verifierHash, now))
        assertNull(ExistingTerminalRecoveryResponseParser.parseStatus("{\"approved\":false,\"terminal_id\":\"$terminalId\"}", challengeId, verifierHash, now))
        assertNull(ExistingTerminalRecoveryResponseParser.parseStatus(good.replace(challengeId, "423e4567-e89b-42d3-a456-426614174000"), challengeId, verifierHash, now))
        assertNull(ExistingTerminalRecoveryResponseParser.parseStatus(good.replace(terminalId, "not-a-uuid"), challengeId, verifierHash, now))
        assertNull(ExistingTerminalRecoveryResponseParser.parseStatus(good.replace("00:05:00", "00:00:00"), challengeId, verifierHash, now))
        assertNull(ExistingTerminalRecoveryResponseParser.parseStatus(good.replace("00:00:00", "00:06:00"), challengeId, verifierHash, now))
        assertNull(ExistingTerminalRecoveryResponseParser.parseStatus(good.dropLast(1) + ",\"device_secret\":\"never-returned\"}", challengeId, verifierHash, now))
        assertNull(ExistingTerminalRecoveryResponseParser.parseStatus(good + " null", challengeId, verifierHash, now))
    }

    @Test fun timestampsRejectInvalidAndHandleOffsetsAndFractions() {
        assertEquals(now + 123, ExistingTerminalRecoveryResponseParser.parseIsoMillis("2030-01-01T01:00:00.123+01:00"))
        assertNull(ExistingTerminalRecoveryResponseParser.parseIsoMillis("2030-02-30T00:00:00Z"))
        assertNull(ExistingTerminalRecoveryResponseParser.parseIsoMillis("2030-01-01T00:00:00"))
        assertNull(ExistingTerminalRecoveryResponseParser.parseIsoMillis("2030-01-01T00:00:00+99:00"))
    }
}
