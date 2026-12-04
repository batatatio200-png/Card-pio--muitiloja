package com.tiobatata.tv

import java.net.URI
import java.util.UUID

internal object SecurityRules {
    const val HOST = "tio-batata-cardapio.netlify.app"
    const val ORIGIN = "https://$HOST"
    private val MEDIA_HOSTS = setOf("youtube-nocookie.com", "www.youtube-nocookie.com", "www.tiktok.com", "www.canva.com")

    /** Restrictive HTTPS allowlist for the existing public video iframe providers only. */
    fun isAllowedEmbeddedMedia(raw: String?): Boolean {
        if (raw.isNullOrBlank()) return false
        return try {
            val uri = URI(raw)
            uri.scheme.equals("https", ignoreCase = true) && uri.port.let { it == -1 || it == 443 } &&
                uri.rawUserInfo == null && uri.host in MEDIA_HOSTS
        } catch (_: RuntimeException) { false }
    }

    fun isTrustedUrl(raw: String?): Boolean {
        if (raw.isNullOrBlank()) return false
        return try {
            val uri = URI(raw)
            uri.scheme.equals("https", ignoreCase = true) && uri.host == HOST && (uri.port == -1 || uri.port == 443) &&
                uri.rawUserInfo == null && uri.rawFragment == null
        } catch (_: RuntimeException) { false }
    }

    /** Existing paired TV URLs may be resumed after app update; never trust arbitrary saved URLs. */
    fun isTrustedLegacyPlayerUrl(raw: String?): Boolean {
        if (!isTrustedUrl(raw)) return false
        return try {
            val uri = URI(raw)
            if (uri.rawPath != "/tv-screen.html" || uri.rawFragment != null) return false
            val values = uri.rawQuery.orEmpty().split('&').mapNotNull { part ->
                val pieces = part.split('=', limit = 2)
                if (pieces.size == 2) pieces[0] to java.net.URLDecoder.decode(pieces[1], "UTF-8") else null
            }.groupBy({ it.first }, { it.second })
            val terminals = values["terminal"].orEmpty()
            val stores = values["loja"].orEmpty()
            terminals.size == 1 && isTerminalId(terminals.single()) &&
                stores.size == 1 && stores.single().matches(Regex("^[a-z0-9][a-z0-9-]{0,62}$")) &&
                values.keys.all { it == "terminal" || it == "loja" }
        } catch (_: Exception) { false }
    }

    /** Secret reads are scoped to the exact trusted player document and its terminal UUID. */
    fun isTrustedSecretBridgeUrl(raw: String?, requestedTerminalId: String?): Boolean {
        if (!isTrustedUrl(raw) || !isTerminalId(requestedTerminalId)) return false
        return try {
            val uri = URI(raw)
            if (uri.rawPath != "/tv-screen.html") return false
            val terminalValues = uri.rawQuery.orEmpty().split('&').mapNotNull { part ->
                val pieces = part.split('=', limit = 2)
                if (pieces.size == 2 && pieces[0] == "terminal") pieces[1] else null
            }
            terminalValues.size == 1 && terminalValues.single().equals(requestedTerminalId, ignoreCase = true)
        } catch (_: RuntimeException) { false }
    }

    fun isTerminalId(value: String?): Boolean {
        if (value == null) return false
        return try { UUID.fromString(value).toString() == value.lowercase() && value.matches(Regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$")) }
        catch (_: IllegalArgumentException) { false }
    }

    /** Accept exactly 32 bytes in unpadded base64url form. */
    fun decodeSecret(value: String?): ByteArray? {
        if (value == null || !value.matches(Regex("^[A-Za-z0-9_-]{43}$"))) return null
        val alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
        val out = ByteArray(32)
        var accumulator = 0
        var bitCount = 0
        var outIndex = 0
        for (character in value) {
            val digit = alphabet.indexOf(character)
            if (digit < 0) return null
            accumulator = (accumulator shl 6) or digit
            bitCount += 6
            if (bitCount >= 8) {
                bitCount -= 8
                if (outIndex >= out.size) return null
                out[outIndex++] = ((accumulator shr bitCount) and 0xff).toByte()
                accumulator = accumulator and ((1 shl bitCount) - 1)
            }
        }
        // 43 base64url characters encode 32 bytes; the final 2 padding bits must be zero.
        return out.takeIf { outIndex == 32 && bitCount == 2 && accumulator == 0 }
    }
}
