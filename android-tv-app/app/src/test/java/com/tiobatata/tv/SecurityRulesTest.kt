package com.tiobatata.tv

import org.junit.Assert.*
import org.junit.Test

class SecurityRulesTest {
    @Test fun exactHttpsHostOnly() {
        assertTrue(SecurityRules.isTrustedUrl("https://tio-batata-cardapio.netlify.app/tv.html"))
        assertTrue(SecurityRules.isTrustedUrl("https://tio-batata-cardapio.netlify.app:443/tv.html"))
        listOf("http://tio-batata-cardapio.netlify.app/", "https://sub.tio-batata-cardapio.netlify.app/", "https://tio-batata-cardapio.netlify.app.evil.example/", "https://user@tio-batata-cardapio.netlify.app/", "https://tio-batata-cardapio.netlify.app:444/").forEach { assertFalse(it, SecurityRules.isTrustedUrl(it)) }
    }
    @Test fun strictUuidAndSecretShapes() {
        assertTrue(SecurityRules.isTerminalId("123e4567-e89b-42d3-a456-426614174000"))
        assertFalse(SecurityRules.isTerminalId("123e4567-e89b-02d3-a456-426614174000"))
        assertFalse(SecurityRules.isTerminalId("not-a-uuid"))
        assertEquals(32, SecurityRules.decodeSecret("AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA")?.size)
        assertNull(SecurityRules.decodeSecret("too-short"))
    }
}
