package com.tiobatata.tv

import android.annotation.SuppressLint
import android.app.Activity
import android.graphics.Color
import android.os.Bundle
import android.view.View
import android.view.WindowManager
import android.webkit.CookieManager
import android.webkit.SslErrorHandler
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import androidx.webkit.SafeBrowsingResponseCompat
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import androidx.webkit.WebViewAssetLoader
import androidx.webkit.WebViewClientCompat
import androidx.webkit.WebResourceErrorCompat
import androidx.webkit.WebResourceRequestCompat
import org.json.JSONObject

class MainActivity : Activity() {
    private lateinit var root: LinearLayout
    private lateinit var webView: WebView
    private lateinit var status: TextView
    private lateinit var retry: Button
    private var pageLoaded = false
    private val entryUrl = "${SecurityRules.ORIGIN}/tv.html"

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        enterImmersive()
        root = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setBackgroundColor(Color.rgb(16, 14, 13)); gravity = android.view.Gravity.CENTER }
        status = TextView(this).apply { text = "Conectando à tela da loja…"; textSize = 22f; setTextColor(Color.WHITE); gravity = android.view.Gravity.CENTER }
        retry = Button(this).apply { text = "Tentar novamente"; setOnClickListener { loadEntry() }; visibility = View.GONE }
        root.addView(status, LinearLayout.LayoutParams(-1, 0, 1f))
        root.addView(retry, LinearLayout.LayoutParams(-2, -2))
        setContentView(root)
        webView = WebView(this)
        webView.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            allowFileAccess = false
            allowContentAccess = false
            javaScriptCanOpenWindowsAutomatically = false
            setSupportMultipleWindows(false)
            mixedContentMode = android.webkit.WebSettings.MIXED_CONTENT_NEVER_ALLOW
            if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) safeBrowsingEnabled = true
        }
        CookieManager.getInstance().setAcceptThirdPartyCookies(webView, false)
        webView.webChromeClient = object : WebChromeClient() {
            override fun onPermissionRequest(request: android.webkit.PermissionRequest) { request.deny() }
            override fun onCreateWindow(view: WebView?, isDialog: Boolean, isUserGesture: Boolean, resultMsg: android.os.Message?) = false
        }
        webView.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean = !SecurityRules.isTrustedUrl(request.url.toString())
            override fun onPageStarted(view: WebView, url: String?, favicon: android.graphics.Bitmap?) {
                if (!SecurityRules.isTrustedUrl(url)) { view.stopLoading(); showError(); return }
                showWeb()
            }
            override fun onPageFinished(view: WebView, url: String?) {
                if (!SecurityRules.isTrustedUrl(url)) { view.stopLoading(); showError(); return }
                pageLoaded = true
            }
            override fun onReceivedSslError(view: WebView, handler: SslErrorHandler, error: android.net.http.SslError) { handler.cancel(); showError() }
            override fun onReceivedError(view: WebView, request: WebResourceRequest, error: android.webkit.WebResourceError) {
                if (request.isForMainFrame) showError()
            }
        }
        installOriginBoundBridge()
        loadEntry()
    }

    private fun installOriginBoundBridge() {
        if (!WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER)) return
        WebViewCompat.addWebMessageListener(webView, "TvDevice", setOf(SecurityRules.ORIGIN)) { _, message, sourceOrigin, isMainFrame, replyProxy ->
            // Do not honor messages from subframes, opaque origins or unexpected ports.
            if (!isMainFrame || sourceOrigin.scheme != "https" || sourceOrigin.host != SecurityRules.HOST || sourceOrigin.port != 443) return@addWebMessageListener
            val result = try {
                val input = JSONObject(message.data ?: "")
                val requestId = input.optString("requestId", "")
                val terminalId = input.optString("terminalId", "")
                val action = input.optString("action", "")
                val vault = SecretVault(applicationContext)
                val response = JSONObject().put("requestId", requestId)
                when (action) {
                    "getDeviceSecret" -> {
                        if (!SecurityRules.isTerminalId(terminalId)) response.put("ok", false).put("error", "invalid_terminal_id")
                        else {
                            val secret = vault.read(terminalId)
                            if (secret == null) response.put("ok", true).put("secret", JSONObject.NULL).put("provisioned", false)
                            else response.put("ok", true).put("secret", android.util.Base64.encodeToString(secret, android.util.Base64.URL_SAFE or android.util.Base64.NO_PADDING or android.util.Base64.NO_WRAP)).put("provisioned", true)
                            secret?.fill(0)
                        }
                    }
                    "provisionDeviceSecret" -> {
                        val secret = input.optString("secret", "")
                        val valid = SecurityRules.isTerminalId(terminalId) && SecurityRules.decodeSecret(secret) != null
                        response.put("ok", false).put("error", if (valid) "authenticated_pairing_ceremony_required" else "invalid_input")
                    }
                    "revokeDeviceSecret" -> {
                        val revoked = vault.revoke(terminalId)
                        response.put("ok", revoked).put("revoked", revoked)
                    }
                    else -> response.put("ok", false).put("error", "unsupported_action")
                }
                response.toString()
            } catch (_: Exception) { "{\"ok\":false,\"error\":\"invalid_request\"}" }
            replyProxy.postMessage(result)
        }
    }

    private fun loadEntry() {
        pageLoaded = false
        status.text = "Conectando à tela da loja…"
        retry.visibility = View.GONE
        if (::webView.isInitialized) webView.loadUrl(entryUrl)
    }
    private fun showWeb() {
        if (webView.parent == null) root.addView(webView, 0, LinearLayout.LayoutParams(-1, 0, 1f))
        status.visibility = View.GONE
        retry.visibility = View.GONE
        webView.visibility = View.VISIBLE
    }
    private fun showError() {
        runOnUiThread {
            if (::webView.isInitialized) webView.visibility = View.GONE
            status.visibility = View.VISIBLE
            status.text = "Não foi possível carregar a tela. Verifique a internet e tente novamente."
            retry.visibility = View.VISIBLE
        }
    }
    private fun enterImmersive() {
        @Suppress("DEPRECATION")
        window.decorView.systemUiVisibility = (View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY or View.SYSTEM_UI_FLAG_FULLSCREEN or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION or View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN or View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION or View.SYSTEM_UI_FLAG_LAYOUT_STABLE)
    }
    override fun onWindowFocusChanged(hasFocus: Boolean) { super.onWindowFocusChanged(hasFocus); if (hasFocus) enterImmersive() }
    override fun onBackPressed() { /* TV player stays in kiosk mode; no WebView back-navigation. */ }
    override fun onDestroy() { if (::webView.isInitialized) webView.destroy(); super.onDestroy() }
}
