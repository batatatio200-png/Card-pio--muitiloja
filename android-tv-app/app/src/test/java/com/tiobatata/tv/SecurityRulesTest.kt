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
    @Test fun secretBridgeIsRestrictedToExactTrustedPlayerAndMatchingTerminal() {
        val terminal = "123e4567-e89b-42d3-a456-426614174000"
        assertTrue(SecurityRules.isTrustedSecretBridgeUrl("https://tio-batata-cardapio.netlify.app/tv-screen.html?terminal=$terminal&loja=demo", terminal))
        assertTrue(SecurityRules.isTrustedSecretBridgeUrl("https://tio-batata-cardapio.netlify.app/tv-screen.html?loja=demo&terminal=$terminal", terminal))
        listOf(
            "https://tio-batata-cardapio.netlify.app/",
            "https://tio-batata-cardapio.netlify.app/tv.html?terminal=$terminal",
            "https://tio-batata-cardapio.netlify.app/tv-screen.html/extra?terminal=$terminal",
            "https://sub.tio-batata-cardapio.netlify.app/tv-screen.html?terminal=$terminal",
            "http://tio-batata-cardapio.netlify.app/tv-screen.html?terminal=$terminal",
            "https://tio-batata-cardapio.netlify.app:444/tv-screen.html?terminal=$terminal",
            "https://user@tio-batata-cardapio.netlify.app/tv-screen.html?terminal=$terminal",
            "https://tio-batata-cardapio.netlify.app/tv-screen.html?terminal=$terminal#fragment",
            "https://tio-batata-cardapio.netlify.app/tv-screen.html?terminal=$terminal&terminal=$terminal",
            "https://tio-batata-cardapio.netlify.app/tv-screen.html"
        ).forEach { assertFalse(it, SecurityRules.isTrustedSecretBridgeUrl(it, terminal)) }
        assertFalse(SecurityRules.isTrustedSecretBridgeUrl("https://tio-batata-cardapio.netlify.app/tv-screen.html?terminal=$terminal", "123e4567-e89b-42d3-a456-426614174001"))
        assertFalse(SecurityRules.isTrustedSecretBridgeUrl("https://tio-batata-cardapio.netlify.app/tv-screen.html?terminal=$terminal", "not-a-uuid"))
    }

    @Test fun legacyTerminalRouteIsResumedOnlyWhenStrictlyValid() {
        val id = "123e4567-e89b-42d3-a456-426614174000"
        assertTrue(SecurityRules.isTrustedLegacyPlayerUrl("https://tio-batata-cardapio.netlify.app/tv-screen.html?terminal=$id&loja=tio-batata"))
        assertFalse(SecurityRules.isTrustedLegacyPlayerUrl("https://evil.example/tv-screen.html?terminal=$id&loja=tio-batata"))
        assertFalse(SecurityRules.isTrustedLegacyPlayerUrl("https://tio-batata-cardapio.netlify.app/tv.html?terminal=$id&loja=tio-batata"))
        assertFalse(SecurityRules.isTrustedLegacyPlayerUrl("https://tio-batata-cardapio.netlify.app/tv-screen.html?terminal=$id&terminal=$id&loja=tio-batata"))
        assertFalse(SecurityRules.isTrustedLegacyPlayerUrl("https://tio-batata-cardapio.netlify.app/tv-screen.html?terminal=bad&loja=tio-batata"))
        assertFalse(SecurityRules.isTrustedLegacyPlayerUrl("https://tio-batata-cardapio.netlify.app/tv-screen.html?terminal=$id&loja=tio-batata#fragment"))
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
