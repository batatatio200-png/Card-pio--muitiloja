package com.tiobatata.tv

/** Prevents WebView's trailing onPageFinished callback from undoing a main-frame error. */
internal class MainFrameFailureGuard {
    private var failedUrl: String? = null

    fun onPageStarted(@Suppress("UNUSED_PARAMETER") url: String?) {
        // A new navigation/retry may recover from the previous failed load, even at the same URL.
        failedUrl = null
    }

    fun onMainFrameError(url: String?) {
        failedUrl = url
    }

    fun shouldAcceptPageFinished(url: String?): Boolean = url == null || url != failedUrl

    companion object {
        fun isHttpFailure(statusCode: Int): Boolean = statusCode >= 400
    }
}
