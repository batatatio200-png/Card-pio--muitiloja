package com.tiobatata.tv

import android.net.http.SslError
import android.webkit.SslErrorHandler
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient

/** Navigation gate and fail-closed TLS/error handling for the sole trusted web player. */
internal class PlayerWebViewClient(
    private val model: PlayerViewModel,
    private val onReady: (String) -> Unit,
    private val onFailure: (String) -> Unit
) : WebViewClient() {
    override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
        val raw = request.url.toString()
        val trusted = modelMayNavigate(raw)
        val externalMedia = !request.isForMainFrame && SecurityRules.isAllowedEmbeddedMedia(raw)
        if (!trusted && !externalMedia) onFailure("Blocked untrusted navigation")
        // Allow only known HTTPS video-provider iframes; top-level navigation stays exact-origin.
        return !trusted && !externalMedia
    }
    private fun modelMayNavigate(url: String) = SecurityRules.isTrustedUrl(url)

    override fun onPageStarted(view: WebView, url: String?, favicon: android.graphics.Bitmap?) {
        if (!modelMayNavigate(url.orEmpty())) { view.stopLoading(); onFailure("Blocked untrusted navigation") }
        else model.onPageStarted(url)
    }
    override fun onPageFinished(view: WebView, url: String?) {
        if (!modelMayNavigate(url.orEmpty())) { view.stopLoading(); onFailure("Blocked untrusted navigation") }
        else {
            model.onPageFinished(url)
            // The legacy player already requests muted autoplay for its cross-origin video embeds.
            // For any future same-origin HTML5 video, ask for muted playback and surface a retry on policy rejection.
            view.evaluateJavascript(TvAutoplayPolicy.INSTALL_SCRIPT, null)
            onReady(url.orEmpty())
        }
    }
    override fun onReceivedSslError(view: WebView, handler: SslErrorHandler, error: SslError) {
        handler.cancel()
        model.onTlsFailure()
        onFailure("Secure connection failed. Check the network and retry.")
    }
    override fun onReceivedError(view: WebView, request: WebResourceRequest, error: android.webkit.WebResourceError) {
        if (request.isForMainFrame) {
            model.onMainFrameError(request.url.toString())
            onFailure("Player unavailable. Check the network and retry.")
        }
    }
}
