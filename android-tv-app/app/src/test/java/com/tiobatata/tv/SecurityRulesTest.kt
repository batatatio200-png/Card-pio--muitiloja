package com.tiobatata.tv

import org.junit.Assert.*
import org.junit.Test

class SecurityRulesTest {
    @Test fun exactHttpsHostOnly() {
        assertTrue(SecurityRules.isTrustedUrl("https://tio-batata-cardapio.netlify.app/tv.html"))
        assertTrue(SecurityRules.isTrustedUrl("https://tio-batata-cardapio.netlify.app:443/tv.html"))
        assertTrue(SecurityRules.isAllowedEmbeddedMedia("https://www.youtube-nocookie.com/embed/demo?autoplay=1&mute=1"))
        assertTrue(SecurityRules.isAllowedEmbeddedMedia("https://www.tiktok.com/player/v1/123"))
        assertFalse(SecurityRules.isAllowedEmbeddedMedia("https://evil.example/embed/video"))
        assertFalse(SecurityRules.isAllowedEmbeddedMedia("http://www.youtube-nocookie.com/embed/demo"))
        assertFalse(SecurityRules.isAllowedEmbeddedMedia("https://youtube-nocookie.com.evil.example/embed/demo"))
        listOf("http://tio-batata-cardapio.netlify.app/", "https://sub.tio-batata-cardapio.netlify.app/", "https://tio-batata-cardapio.netlify.app.evil.example/", "https://user@tio-batata-cardapio.netlify.app/", "https://tio-batata-cardapio.netlify.app:444/").forEach { assertFalse(it, SecurityRules.isTrustedUrl(it)) }
    }
    @Test fun strictUuidAndSecretShapes() {
        assertTrue(SecurityRules.isTerminalId("123e4567-e89b-42d3-a456-426614174000"))
        assertFalse(SecurityRules.isTerminalId("123e4567-e89b-02d3-a456-426614174000"))
        assertFalse(SecurityRules.isTerminalId("not-a-uuid"))
        assertEquals(32, SecurityRules.decodeSecret("AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA")?.size)
        assertNull(SecurityRules.decodeSecret("too-short"))
        assertNull(SecurityRules.decodeSecret("AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="))
    }
}
