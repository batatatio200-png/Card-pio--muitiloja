package com.tiobatata.tv

import android.annotation.SuppressLint
import android.app.Activity
import android.graphics.Color
import android.os.Bundle
import android.os.Build
import android.view.View
import android.view.WindowManager
import android.webkit.SslErrorHandler
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
package com.tiobatata.tv

import android.annotation.SuppressLint
import android.app.Activity
import android.graphics.Color
import android.os.Bundle
import android.os.Build
import android.view.View
import android.view.WindowManager
import android.webkit.SslErrorHandler
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import android.view.Gravity
import android.graphics.Typeface
import android.util.TypedValue
import android.widget.Toast
import android.net.http.SslError

class MainActivity : Activity() {
    private lateinit var root: FrameLayout
    private lateinit var webView: WebView
    private lateinit var errorPanel: LinearLayout

    companion object {
        // Kept in one place so the host can be changed when the production domain is restored.
        private const val TV_PAIRING_URL = "https://tio-batata-cardapio.netlify.app/tv-pair.html"
        private const val ALLOWED_HOST = "tio-batata-cardapio.netlify.app"
    }

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        enterImmersiveMode()

        root = FrameLayout(this).apply {
            setBackgroundColor(Color.rgb(18, 16, 14))
        }

        webView = WebView(this).apply {
            setBackgroundColor(Color.rgb(18, 16, 14))
            settings.javaScriptEnabled = true
            // Required for Supabase pairing and TV playback pages.
            settings.domStorageEnabled = true
            settings.databaseEnabled = true
            settings.cacheMode = WebSettings.LOAD_DEFAULT
            settings.mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            settings.allowFileAccess = false
            settings.allowContentAccess = false
            settings.javaScriptCanOpenWindowsAutomatically = false
            settings.setSupportMultipleWindows(false)
            if (Build.VERSION.SDK_INT >= 26) settings.safeBrowsingEnabled = true
            settings.mediaPlaybackRequiresUserGesture = false
            isFocusable = true
            isFocusableInTouchMode = true

            webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                    val uri = request.url
                    if (!request.isForMainFrame) return false
                    if (uri.scheme != "https" || uri.host != ALLOWED_HOST) {
                        Toast.makeText(this@MainActivity, "Link externo bloqueado na TV", Toast.LENGTH_SHORT).show()
                        return true
                    }
                    return false
                }

                override fun onPageFinished(view: WebView, url: String) {
                    super.onPageFinished(view, url)
                    val uri = android.net.Uri.parse(url)
                    val terminal = uri.getQueryParameter("terminal")
                    val loja = uri.getQueryParameter("loja")
                    if (uri.scheme == "https" && uri.host == ALLOWED_HOST && uri.path == "/tv-screen.html" && terminal != null && terminal.matches(Regex("^[0-9a-fA-F-]{36}$")) && !loja.isNullOrBlank()) {
                        getSharedPreferences("terminal", MODE_PRIVATE).edit().putString("url", url).apply()
                    }
                }

                override fun onReceivedSslError(view: WebView, handler: SslErrorHandler, error: SslError) {
                    handler.cancel()
                    // Never bypass certificate errors.
                    showUnavailable("Falha ao validar a conexão segura. Confira a rede e tente novamente.")
                }

                override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
                    if (request.isForMainFrame) showUnavailable("Não foi possível abrir a ativação da TV. Confira a internet e tente novamente.")
                }

                override fun onReceivedHttpError(view: WebView, request: WebResourceRequest, errorResponse: android.webkit.WebResourceResponse) {
                    if (request.isForMainFrame && errorResponse.statusCode >= 500) {
                        showUnavailable("O site da TV está temporariamente indisponível. Tente novamente mais tarde.")
                    }
                }
            }
        }

        root.addView(webView, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
        errorPanel = buildErrorPanel()
        root.addView(errorPanel)
        setContentView(root)

        val saved = getSharedPreferences("terminal", MODE_PRIVATE).getString("url", null)
        if (saved != null) webView.loadUrl(saved) else openPairingPage()
    }

    private fun buildErrorPanel(): LinearLayout {
        val text = TextView(this).apply {
            this.text = "Tio Batata TV"
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 28f)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
        }
        val detail = TextView(this).apply {
            this.text = "A tela de ativação não está disponível agora."
            setTextColor(Color.LTGRAY)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 18f)
            gravity = Gravity.CENTER
            setPadding(24, 18, 24, 24)
        }
        val retry = Button(this).apply {
            this.text = "Tentar novamente"
            textSize = 18f
            setOnClickListener { errorPanel.visibility = View.GONE; webView.visibility = View.VISIBLE; webView.reload() }
        }
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(48, 32, 48, 32)
            setBackgroundColor(Color.rgb(18, 16, 14))
            addView(text)
            addView(detail)
            addView(retry)
            visibility = View.GONE
        }
    }

    private fun showUnavailable(message: String) {
        if (!::errorPanel.isInitialized) return
        val detail = errorPanel.getChildAt(1) as TextView
        detail.text = message
        webView.visibility = View.GONE
        errorPanel.visibility = View.VISIBLE
    }

    private fun openPairingPage() {
        errorPanel.visibility = View.GONE
        webView.visibility = View.VISIBLE
        webView.loadUrl(TV_PAIRING_URL)
    }

    private fun enterImmersiveMode() {
        @Suppress("DEPRECATION")
        window.decorView.systemUiVisibility = (
            View.SYSTEM_UI_FLAG_FULLSCREEN or
                View.SYSTEM_UI_FLAG_HIDE_NAVIGATION or
                View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY or
                View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN or
                View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION or
                View.SYSTEM_UI_FLAG_LAYOUT_STABLE
            )
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) enterImmersiveMode()
    }

    @Deprecated("Deprecated in Android API 33; kept for older TV remotes")
    override fun onBackPressed() {
        if (::webView.isInitialized && webView.canGoBack()) webView.goBack() else {
            getSharedPreferences("terminal", MODE_PRIVATE).edit().remove("url").apply()
            openPairingPage()
        }
    }

    override fun onDestroy() {
        if (::webView.isInitialized) {
            webView.stopLoading()
            webView.destroy()
        }
        super.onDestroy()
    }
}
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
package com.tiobatata.tv

import android.annotation.SuppressLint
import android.app.Activity
import android.graphics.Color
import android.os.Bundle
import android.os.Build
import android.view.View
import android.view.WindowManager
import android.webkit.SslErrorHandler
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import android.view.Gravity
import android.graphics.Typeface
import android.util.TypedValue
import android.widget.Toast
import android.net.http.SslError

class MainActivity : Activity() {
    private lateinit var root: FrameLayout
    private lateinit var webView: WebView
    private lateinit var errorPanel: LinearLayout

    companion object {
        private const val TV_PAIRING_URL = "https://tio-batata-cardapio.netlify.app/tv-pair.html"
        private const val ALLOWED_HOST = "tio-batata-cardapio.netlify.app"
    }

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        enterImmersiveMode()
        root = FrameLayout(this).apply { setBackgroundColor(Color.rgb(18, 16, 14)) }
        webView = WebView(this).apply {
            setBackgroundColor(Color.rgb(18, 16, 14))
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.databaseEnabled = true
            settings.cacheMode = WebSettings.LOAD_DEFAULT
            settings.mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            settings.allowFileAccess = false
            settings.allowContentAccess = false
            settings.javaScriptCanOpenWindowsAutomatically = false
            settings.setSupportMultipleWindows(false)
            if (Build.VERSION.SDK_INT >= 26) settings.safeBrowsingEnabled = true
            settings.mediaPlaybackRequiresUserGesture = false
            isFocusable = true
            isFocusableInTouchMode = true
            webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                    val uri = request.url
                    if (!request.isForMainFrame) return false
                    if (uri.scheme != "https" || uri.host != ALLOWED_HOST) {
                        Toast.makeText(this@MainActivity, "Link externo bloqueado na TV", Toast.LENGTH_SHORT).show()
                        return true
                    }
                    return false
                }
                override fun onPageFinished(view: WebView, url: String) {
                    super.onPageFinished(view, url)
                    val uri = android.net.Uri.parse(url)
                    val terminal = uri.getQueryParameter("terminal")
                    val loja = uri.getQueryParameter("loja")
                    if (uri.scheme == "https" && uri.host == ALLOWED_HOST && uri.path == "/tv-screen.html" && terminal != null && terminal.matches(Regex("^[0-9a-fA-F-]{36}$")) && !loja.isNullOrBlank()) getSharedPreferences("terminal", MODE_PRIVATE).edit().putString("url", url).apply()
                }
                override fun onReceivedSslError(view: WebView, handler: SslErrorHandler, error: SslError) { handler.cancel(); showUnavailable("Falha ao validar a conexão segura. Confira a rede e tente novamente.") }
                override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) { if (request.isForMainFrame) showUnavailable("Não foi possível abrir a ativação da TV. Confira a internet e tente novamente.") }
                override fun onReceivedHttpError(view: WebView, request: WebResourceRequest, errorResponse: android.webkit.WebResourceResponse) { if (request.isForMainFrame && errorResponse.statusCode >= 500) showUnavailable("O site da TV está temporariamente indisponível. Tente novamente mais tarde.") }
            }
        }
        root.addView(webView, FrameLayout.LayoutParams(-1, -1))
        errorPanel = buildErrorPanel()
        root.addView(errorPanel)
        setContentView(root)
        val saved = getSharedPreferences("terminal", MODE_PRIVATE).getString("url", null)
        if (saved != null) webView.loadUrl(saved) else openPairingPage()
    }

    private fun buildErrorPanel(): LinearLayout {
        val title = TextView(this).apply { text = "Tio Batata TV"; setTextColor(Color.WHITE); setTextSize(TypedValue.COMPLEX_UNIT_SP, 28f); typeface = Typeface.DEFAULT_BOLD; gravity = Gravity.CENTER }
        val detail = TextView(this).apply { text = "A tela de ativação não está disponível agora."; setTextColor(Color.LTGRAY); setTextSize(TypedValue.COMPLEX_UNIT_SP, 18f); gravity = Gravity.CENTER; setPadding(24, 18, 24, 24) }
        val retry = Button(this).apply { text = "Tentar novamente"; textSize = 18f; setOnClickListener { openPairingPage() } }
        return LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; gravity = Gravity.CENTER; setPadding(48, 32, 48, 32); setBackgroundColor(Color.rgb(18, 16, 14)); addView(title); addView(detail); addView(retry); visibility = View.GONE }
    }

    private fun showUnavailable(message: String) { if (!::errorPanel.isInitialized) return; (errorPanel.getChildAt(1) as TextView).text = message; webView.visibility = View.GONE; errorPanel.visibility = View.VISIBLE }
    private fun openPairingPage() { errorPanel.visibility = View.GONE; webView.visibility = View.VISIBLE; webView.loadUrl(TV_PAIRING_URL) }
    private fun enterImmersiveMode() {
        @Suppress("DEPRECATION")
        window.decorView.systemUiVisibility = View.SYSTEM_UI_FLAG_FULLSCREEN or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION or View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY or View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN or View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION or View.SYSTEM_UI_FLAG_LAYOUT_STABLE
    }
    override fun onWindowFocusChanged(hasFocus: Boolean) { super.onWindowFocusChanged(hasFocus); if (hasFocus) enterImmersiveMode() }
    @Deprecated("Deprecated in Android API 33; kept for older TV remotes")
    override fun onBackPressed() { if (::webView.isInitialized && webView.canGoBack()) webView.goBack() else openPairingPage() }
    override fun onDestroy() { if (::webView.isInitialized) { webView.stopLoading(); webView.destroy() }; super.onDestroy() }
}
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import android.view.Gravity
import android.graphics.Typeface
import android.util.TypedValue
import android.widget.Toast
import android.net.http.SslError

class MainActivity : Activity() {
    private lateinit var root: FrameLayout
    private lateinit var webView: WebView
    private lateinit var errorPanel: LinearLayout

    companion object {
        // Kept in one place so the host can be changed when the production domain is restored.
        private const val TV_PAIRING_URL = "https://tio-batata-cardapio.netlify.app/tv-pair.html"
        private const val ALLOWED_HOST = "tio-batata-cardapio.netlify.app"
    }

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        enterImmersiveMode()

        root = FrameLayout(this).apply { setBackgroundColor(Color.rgb(18, 16, 14)) }
        webView = WebView(this).apply {
            setBackgroundColor(Color.rgb(18, 16, 14))
            settings.javaScriptEnabled = true // Required for Supabase pairing and TV playback pages.
            settings.domStorageEnabled = true
            settings.databaseEnabled = true
            settings.cacheMode = WebSettings.LOAD_DEFAULT
            settings.mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            settings.allowFileAccess = false
            settings.allowContentAccess = false
            settings.javaScriptCanOpenWindowsAutomatically = false
            settings.setSupportMultipleWindows(false)
            if (Build.VERSION.SDK_INT >= 26) settings.safeBrowsingEnabled = true
            isFocusable = true
            isFocusableInTouchMode = true
            webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                    val uri = request.url
                    if (!request.isForMainFrame) return false
                    if (uri.scheme != "https" || uri.host != ALLOWED_HOST) {
                        Toast.makeText(this@MainActivity, "Link externo bloqueado na TV", Toast.LENGTH_SHORT).show()
                        return true
                    }
                    return false
                }

                override fun onPageFinished(view: WebView, url: String) {
                    super.onPageFinished(view, url)
                    val uri = android.net.Uri.parse(url)
                    val terminal = uri.getQueryParameter("terminal")
                    val loja = uri.getQueryParameter("loja")
                    if (uri.scheme == "https" && uri.host == ALLOWED_HOST && uri.path == "/tv-screen.html" &&
                        terminal != null && terminal.matches(Regex("^[0-9a-fA-F-]{36}$")) && !loja.isNullOrBlank()) {
                        getSharedPreferences("terminal", MODE_PRIVATE).edit().putString("url", url).apply()
                    }
                }

                override fun onReceivedSslError(view: WebView, handler: SslErrorHandler, error: SslError) {
                    handler.cancel() // Never bypass certificate errors.
                    showUnavailable("Falha ao validar a conexão segura. Confira a rede e tente novamente.")
                }

                override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
                    if (request.isForMainFrame) showUnavailable("Não foi possível abrir a ativação da TV. Confira a internet e tente novamente.")
                }

                override fun onReceivedHttpError(view: WebView, request: WebResourceRequest, errorResponse: android.webkit.WebResourceResponse) {
                    if (request.isForMainFrame && errorResponse.statusCode >= 500) {
                        showUnavailable("O site da TV está temporariamente indisponível. Tente novamente mais tarde.")
                    }
                }
            }
        }
        root.addView(webView, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
        errorPanel = buildErrorPanel()
        root.addView(errorPanel)
        setContentView(root)
        val saved = getSharedPreferences("terminal", MODE_PRIVATE).getString("url", null)
        if (saved != null) webView.loadUrl(saved) else openPairingPage()
    }

    private fun buildErrorPanel(): LinearLayout {
        val text = TextView(this).apply {
            this.text = "Tio Batata TV"
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 28f)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
        }
        val detail = TextView(this).apply {
            this.text = "A tela de ativação não está disponível agora."
            setTextColor(Color.LTGRAY)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 18f)
            gravity = Gravity.CENTER
            setPadding(24, 18, 24, 24)
        }
        val retry = Button(this).apply {
            this.text = "Tentar novamente"
            textSize = 18f
            setOnClickListener {
                errorPanel.visibility = View.GONE
                webView.visibility = View.VISIBLE
                webView.reload()
            }
        }
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(48, 32, 48, 32)
            setBackgroundColor(Color.rgb(18, 16, 14))
            addView(text)
            addView(detail)
            addView(retry)
            visibility = View.GONE
        }
    }

    private fun showUnavailable(message: String) {
        if (!::errorPanel.isInitialized) return
        val detail = errorPanel.getChildAt(1) as TextView
        detail.text = message
        webView.visibility = View.GONE
        errorPanel.visibility = View.VISIBLE
    }

    private fun openPairingPage() {
        errorPanel.visibility = View.GONE
        webView.visibility = View.VISIBLE
        webView.loadUrl(TV_PAIRING_URL)
    }

    private fun enterImmersiveMode() {
        @Suppress("DEPRECATION")
        window.decorView.systemUiVisibility = (
            View.SYSTEM_UI_FLAG_FULLSCREEN or
                View.SYSTEM_UI_FLAG_HIDE_NAVIGATION or
                View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY or
                View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN or
                View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION or
                View.SYSTEM_UI_FLAG_LAYOUT_STABLE
            )
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) enterImmersiveMode()
    }

    @Deprecated("Deprecated in Android API 33; kept for older TV remotes")
    override fun onBackPressed() {
        if (::webView.isInitialized && webView.canGoBack()) webView.goBack() else {
            getSharedPreferences("terminal", MODE_PRIVATE).edit().remove("url").apply()
            openPairingPage()
        }
    }

    override fun onDestroy() {
        if (::webView.isInitialized) {
            webView.stopLoading()
            webView.destroy()
        }
        super.onDestroy()
    }
}
