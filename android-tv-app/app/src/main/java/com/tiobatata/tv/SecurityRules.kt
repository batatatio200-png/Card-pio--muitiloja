package com.tiobatata.tv

import android.net.Uri
import java.util.UUID

internal object SecurityRules {
    const val HOST = "tio-batata-cardapio.netlify.app"
    const val ORIGIN = "https://$HOST"

    fun isTrustedUrl(raw: String?): Boolean {
        if (raw.isNullOrBlank()) return false
        return try {
            val uri = Uri.parse(raw)
            uri.scheme == "https" && uri.host == HOST && (uri.port == -1 || uri.port == 443) &&
                uri.userInfo == null && uri.fragment == null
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
        return try {
            val bytes = android.util.Base64.decode(value, android.util.Base64.URL_SAFE or android.util.Base64.NO_PADDING or android.util.Base64.NO_WRAP)
            bytes.takeIf { it.size == 32 }
        } catch (_: IllegalArgumentException) { null }
    }
}
