package com.tiobatata.tv

import android.annotation.SuppressLint
import androidx.activity.ComponentActivity
import android.app.UiModeManager
import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Color
import android.os.Bundle
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.WindowManager
import android.webkit.CookieManager
import android.webkit.WebChromeClient
import android.webkit.WebView
import android.widget.Button
import android.widget.CheckBox
import android.widget.LinearLayout
import android.widget.TextView
import androidx.lifecycle.ViewModelProvider
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature

/** One package, two profiles. Handhelds show a feature gate; TV runs a D-pad kiosk player. */
class MainActivity : ComponentActivity() {
    private lateinit var model: PlayerViewModel
    private lateinit var root: LinearLayout
    private lateinit var message: TextView
    private lateinit var retry: Button
    private lateinit var webView: WebView
    private var isTvProfile = false
    private var playerStarted = false
    private var playerEntryUrl: String? = null
    private var demoControl: Button? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        isTvProfile = isTelevision()
        if (isTvProfile) {
            requestedOrientation = android.content.pm.ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            enterImmersive()
        }
        root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(dp(28), dp(20), dp(28), dp(20))
            setBackgroundColor(Color.rgb(16, 14, 13))
        }
        message = TextView(this).apply {
            text = if (isTvProfile) getString(R.string.onboarding_title) else getString(R.string.mobile_unavailable)
            textSize = if (isTvProfile) 22f else 20f
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
        }
        root.addView(message, LinearLayout.LayoutParams(-1, 0, 1f))
        setContentView(root)
        if (!isTvProfile) return // No kiosk, autostart, or keep-screen-on policy on handheld devices.
        val demoButton = Button(this).apply {
            text = getString(R.string.demo_mode_button)
            contentDescription = getString(R.string.demo_mode_description)
            isFocusable = true
            isFocusableInTouchMode = true
            setOnClickListener { toggleDemoMode() }
        }
        demoControl = demoButton
        root.addView(demoButton, LinearLayout.LayoutParams(-2, -2))

        model = ViewModelProvider(this)[PlayerViewModel::class.java]
        // In-place update migration: the previous app stored the already-paired player URL
        // in SharedPreferences("terminal", "url"). Reuse it only after strict validation.
        val legacyUrl = getSharedPreferences(LEGACY_PREFS, Context.MODE_PRIVATE).getString(LEGACY_URL, null)
        val hasTrustedLegacyTerminal = SecurityRules.isTrustedLegacyPlayerUrl(legacyUrl)
        if (hasTrustedLegacyTerminal) {
            playerEntryUrl = legacyUrl
            val demoRequested = getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean(KEY_DEMO_MODE, false)
            if (demoRequested) playerEntryUrl = buildDemoUrl(legacyUrl!!)
            // Do not interrupt the already-paired TV with a first-run onboarding screen.
            getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putBoolean(KEY_ONBOARDED, true).apply()
            startPlayer()
        } else if (getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean(KEY_ONBOARDED, false)) {
            startPlayer()
        } else {
            showOnboarding()
        }
    }

    private fun showOnboarding() {
        demoControl?.visibility = View.GONE
        message.text = getString(R.string.onboarding_message)
        val bootPreference = CheckBox(this).apply {
            text = getString(R.string.onboarding_boot)
            setTextColor(Color.WHITE)
            isChecked = false
            textSize = 18f
            isFocusable = true
            isFocusableInTouchMode = true
        }
        val continueButton = Button(this).apply {
            text = getString(R.string.onboarding_continue)
            isFocusable = true
            isFocusableInTouchMode = true
        }
        root.addView(bootPreference, LinearLayout.LayoutParams(-1, -2))
        root.addView(continueButton, LinearLayout.LayoutParams(-2, -2))
        continueButton.setOnClickListener {
            getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putBoolean(KEY_ONBOARDED, true)
                .putBoolean(KEY_BOOT_AUTOSTART, bootPreference.isChecked)
                .apply()
            setBootAutostartEnabled(bootPreference.isChecked)
            startPlayer()
        }
        continueButton.requestFocus()
    }

    private fun buildDemoUrl(realUrl: String): String {
        val uri = android.net.Uri.parse(realUrl)
        return uri.buildUpon().appendQueryParameter("demo", "1").build().toString()
    }

    private fun toggleDemoMode() {
        if (!::model.isInitialized) return
        val current = getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean(KEY_DEMO_MODE, false)
        val next = !current
        getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putBoolean(KEY_DEMO_MODE, next).apply()
        playerEntryUrl = if (next) {
            val real = getSharedPreferences(LEGACY_PREFS, Context.MODE_PRIVATE).getString(LEGACY_URL, null)
            if (SecurityRules.isTrustedLegacyPlayerUrl(real)) buildDemoUrl(real!!) else null
        } else {
            getSharedPreferences(LEGACY_PREFS, Context.MODE_PRIVATE).getString(LEGACY_URL, null)
                ?.takeIf(SecurityRules::isTrustedLegacyPlayerUrl)
        }
        if (playerEntryUrl != null) model.retry()
        else {
            // Do not navigate or re-pair if the old, strictly validated terminal URL is absent.
            getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putBoolean(KEY_DEMO_MODE, false).apply()
            playerEntryUrl = null
            message.text = "Demonstração indisponível: não encontrei um terminal pareado salvo. Não foi feito novo pareamento."
            message.visibility = View.VISIBLE
        }
    }

    private fun setBootAutostartEnabled(enabled: Boolean) {
        val state = if (enabled) PackageManager.COMPONENT_ENABLED_STATE_ENABLED else PackageManager.COMPONENT_ENABLED_STATE_DISABLED
        packageManager.setComponentEnabledSetting(
            ComponentName(this, BootAutostartReceiver::class.java), state, PackageManager.DONT_KILL_APP
        )
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun startPlayer() {
        if (playerStarted) return
        playerStarted = true
        demoControl?.visibility = View.VISIBLE
        root.removeAllViews()
        root.addView(message, LinearLayout.LayoutParams(-1, 0, 1f))
        message.text = getString(R.string.player_connecting)
        retry = Button(this).apply {
            text = getString(R.string.player_retry)
            contentDescription = getString(R.string.player_retry_description)
            setOnClickListener { model.retry() }
            isFocusable = true
            isFocusableInTouchMode = true
            visibility = View.GONE
        }
        root.addView(retry, LinearLayout.LayoutParams(-2, -2))
        webView = WebView(this).apply {
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.allowFileAccess = false
            settings.allowContentAccess = false
            settings.javaScriptCanOpenWindowsAutomatically = false
            settings.mediaPlaybackRequiresUserGesture = false
            settings.setSupportMultipleWindows(false)
            settings.mixedContentMode = android.webkit.WebSettings.MIXED_CONTENT_NEVER_ALLOW
            if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) settings.safeBrowsingEnabled = true
        }
        CookieManager.getInstance().setAcceptThirdPartyCookies(webView, false)
        webView.webChromeClient = object : WebChromeClient() {
            override fun onPermissionRequest(request: android.webkit.PermissionRequest) = request.deny()
            override fun onCreateWindow(view: WebView?, isDialog: Boolean, isUserGesture: Boolean, resultMsg: android.os.Message?) = false
        }
        webView.webViewClient = PlayerWebViewClient(model, ::onPlayerPageReady, ::showFailure)
        if (WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER)) OriginBoundCredentialBridge(applicationContext).install(webView)
        root.addView(webView, 0, LinearLayout.LayoutParams(-1, 0, 1f))
        model.state.observe(this) { state ->
            when (state) {
                PlayerState.Connecting -> { showConnecting(); webView.loadUrl(model.entryUrl(playerEntryUrl)) }
                PlayerState.Ready -> showPage()
                is PlayerState.Failed -> showFailure(state.message)
            }
        }
        model.load()
    }

    private fun isTelevision(): Boolean {
        val uiMode = getSystemService(Context.UI_MODE_SERVICE) as UiModeManager
        return DisplayProfile.isTelevision(uiMode.currentModeType, Configuration.UI_MODE_TYPE_TELEVISION,
            packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK))
    }
    private fun showConnecting() {
        message.text = getString(R.string.player_connecting)
        message.visibility = View.VISIBLE
        retry.visibility = View.GONE
        if (::webView.isInitialized) webView.visibility = View.GONE
    }
    private fun onPlayerPageReady(url: String) {
        // Persist only a strictly validated terminal route after the pairing page redirects.
        // The server's legacy player still checks active pairing/license on each load.
        if (SecurityRules.isTrustedLegacyPlayerUrl(url)) {
            getSharedPreferences(LEGACY_PREFS, Context.MODE_PRIVATE).edit().putString(LEGACY_URL, url).apply()
            playerEntryUrl = url
        }
        showPage()
    }
    private fun showPage() {
        message.visibility = View.GONE
        retry.visibility = View.GONE
        webView.visibility = View.VISIBLE
    }
    private fun showFailure(text: String) {
        runOnUiThread {
            webView.visibility = View.GONE
            message.text = text
            message.visibility = View.VISIBLE
            retry.visibility = View.VISIBLE
            retry.requestFocus()
        }
    }
    private fun enterImmersive() {
        @Suppress("DEPRECATION")
        window.decorView.systemUiVisibility = (View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY or View.SYSTEM_UI_FLAG_FULLSCREEN or
            View.SYSTEM_UI_FLAG_HIDE_NAVIGATION or View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN or
            View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION or View.SYSTEM_UI_FLAG_LAYOUT_STABLE)
    }
    private fun dp(value: Int): Int = (value * resources.displayMetrics.density).toInt()
    override fun onWindowFocusChanged(hasFocus: Boolean) { super.onWindowFocusChanged(hasFocus); if (hasFocus && isTvProfile) enterImmersive() }
    override fun onBackPressed() { if (!isTvProfile) super.onBackPressed() }
    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        if (isTvProfile && keyCode == KeyEvent.KEYCODE_BACK) return true
        return super.onKeyDown(keyCode, event)
    }
    override fun onDestroy() { if (::webView.isInitialized) webView.destroy(); super.onDestroy() }

    companion object {
        private const val PREFS = "tv_onboarding_v1"
        private const val LEGACY_PREFS = "terminal"
        private const val LEGACY_URL = "url"
        private const val KEY_ONBOARDED = "onboarded"
        private const val KEY_BOOT_AUTOSTART = "boot_autostart"
        private const val KEY_DEMO_MODE = "local_demo_mode"
    }
}
