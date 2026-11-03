package com.tiobatata.tv

import android.content.Context
import android.util.Base64
import android.webkit.WebView
import androidx.webkit.WebViewCompat
import org.json.JSONObject

/** Narrow JSON bridge. Origin/main-frame checks are repeated in code and by WebView's allowlist. */
internal class OriginBoundCredentialBridge(context: Context) {
    private val vault = SecretVault(context.applicationContext)

    fun install(webView: WebView) {
        WebViewCompat.addWebMessageListener(webView, "TvDevice", setOf(SecurityRules.ORIGIN)) { _, message, sourceOrigin, isMainFrame, reply ->
            if (!isMainFrame || sourceOrigin.toString() != SecurityRules.ORIGIN) return@addWebMessageListener
            reply.postMessage(handle(message.data))
        }
    }

    internal fun handle(raw: String?): String {
        return try {
            val input = JSONObject(raw ?: "")
            val requestId = input.optString("requestId", "").take(80)
            val terminalId = input.optString("terminalId", "")
            val action = input.optString("action", "")
            val response = JSONObject().put("requestId", requestId)
            if (!SecurityRules.isTerminalId(terminalId)) return response.put("ok", false).put("error", "invalid_terminal_id").toString()
            when (action) {
                "getDeviceSecret" -> {
                    val secret = vault.read(terminalId)
                    response.put("ok", true)
                    if (secret == null) response.put("secret", JSONObject.NULL).put("provisioned", false)
                    else {
                        response.put("secret", Base64.encodeToString(secret, Base64.URL_SAFE or Base64.NO_PADDING or Base64.NO_WRAP))
                            .put("provisioned", true)
                        secret.fill(0)
                    }
                }
                "provisionDeviceSecret" -> {
                    val rawSecret = input.optString("secret", "")
                    val decoded = SecurityRules.decodeSecret(rawSecret)
                    decoded?.fill(0)
                    response.put("ok", false).put("error", if (decoded != null) "authenticated_pairing_ceremony_required" else "invalid_secret")
                }
                "revoke" -> {
                    val revoked = vault.revoke(terminalId)
                    response.put("ok", revoked).put("revoked", revoked)
                }
                else -> response.put("ok", false).put("error", "unsupported_action")
            }
            response.toString()
        } catch (_: Exception) { "{\"ok\":false,\"error\":\"invalid_request\"}" }
    }
}
