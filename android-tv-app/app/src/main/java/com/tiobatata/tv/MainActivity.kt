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
import android.os.Handler
import android.os.Looper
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
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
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
    private val recoveryHandler = Handler(Looper.getMainLooper())
    private var recoveryExecutor: ExecutorService? = null
    private var recoveryCoordinator: ExistingTerminalRecoveryCoordinator? = null
    private var recoveryOperationCancelled = AtomicBoolean(false)
    private var recoveryPrompt: ExistingTerminalRecoveryCoordinator.Prompt? = null
    private var recoveryScreenActive = false
    private var recoveryCompleted = false
    private lateinit var recoveryCode: TextView
    private lateinit var recoveryStatus: TextView
    private lateinit var recoveryCountdown: TextView
    private lateinit var recoveryStartButton: Button
    private lateinit var recoveryCancelButton: Button
    private lateinit var recoveryPoll: Runnable
    private lateinit var recoveryTick: Runnable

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

        model = ViewModelProvider(this)[PlayerViewModel::class.java]
        // In-place update migration: the previous app stored the already-paired player URL
        // in SharedPreferences("terminal", "url"). Reuse it only after strict validation.
        val legacyUrl = getSharedPreferences(LEGACY_PREFS, Context.MODE_PRIVATE).getString(LEGACY_URL, null)
        val hasTrustedLegacyTerminal = SecurityRules.isTrustedLegacyPlayerUrl(legacyUrl)
        if (hasTrustedLegacyTerminal) {
            playerEntryUrl = legacyUrl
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
        val recoveryButton = Button(this).apply {
            text = getString(R.string.recovery_entry)
            contentDescription = getString(R.string.recovery_entry_description)
            isFocusable = true
            isFocusableInTouchMode = true
            setOnClickListener { showRecoveryScreen() }
        }
        root.addView(bootPreference, LinearLayout.LayoutParams(-1, -2))
        root.addView(continueButton, LinearLayout.LayoutParams(-2, -2))
        root.addView(recoveryButton, LinearLayout.LayoutParams(-2, -2))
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

    /** Native D-pad recovery is reachable only from fresh-install onboarding on TV, never mobile. */
    private fun showRecoveryScreen() {
        if (!isTvProfile) return
        recoveryScreenActive = true
        recoveryCompleted = false
        recoveryPrompt = null
        message.text = getString(R.string.recovery_title)
        message.visibility = View.VISIBLE
        root.removeAllViews()
        root.addView(message, LinearLayout.LayoutParams(-1, -2))
        val note = TextView(this).apply {
            text = getString(R.string.recovery_test_note)
            textSize = 18f
            gravity = Gravity.CENTER
            setTextColor(Color.rgb(255, 196, 80))
        }
        root.addView(note, LinearLayout.LayoutParams(-1, -2))
        recoveryCode = TextView(this).apply {
            text = "— — — — — — — — — —"
            textSize = 38f
            gravity = Gravity.CENTER
            setTextColor(Color.WHITE)
            contentDescription = getString(R.string.recovery_code_hidden)
        }
        root.addView(recoveryCode, LinearLayout.LayoutParams(-1, dp(76)))
        recoveryCountdown = TextView(this).apply {
            text = getString(R.string.recovery_no_challenge)
            textSize = 18f
            gravity = Gravity.CENTER
            setTextColor(Color.LTGRAY)
        }
        root.addView(recoveryCountdown, LinearLayout.LayoutParams(-1, -2))
        recoveryStatus = TextView(this).apply {
            text = getString(R.string.recovery_instructions)
            textSize = 18f
            gravity = Gravity.CENTER
            setTextColor(Color.WHITE)
        }
        root.addView(recoveryStatus, LinearLayout.LayoutParams(-1, 0, 1f))
        recoveryStartButton = Button(this).apply {
            text = getString(R.string.recovery_start)
            isFocusable = true
            isFocusableInTouchMode = true
            setOnClickListener { beginRecovery() }
        }
        recoveryCancelButton = Button(this).apply {
            text = getString(R.string.recovery_cancel)
            isFocusable = true
            isFocusableInTouchMode = true
            setOnClickListener { if (recoveryCompleted) finish() else cancelRecovery(returnToOnboarding = true) }
        }
        root.addView(recoveryStartButton, LinearLayout.LayoutParams(-2, -2))
        root.addView(recoveryCancelButton, LinearLayout.LayoutParams(-2, -2))
        recoveryStartButton.requestFocus()
        if (!isTestRecoveryEnabled()) {
            recoveryStatus.text = getString(R.string.recovery_disabled)
            recoveryStartButton.isEnabled = false
        }
    }

    private fun isTestRecoveryEnabled(): Boolean =
        RecoveryEndpointConfig.create(BuildConfig.TEST_RECOVERY_ENABLED, BuildConfig.TEST_RECOVERY_BASE_URL) != null

    private fun beginRecovery() {
        if (!recoveryScreenActive || !isTestRecoveryEnabled()) return
        recoveryStartButton.isEnabled = false
        recoveryStatus.text = getString(R.string.recovery_starting)
        val endpoint = RecoveryEndpointConfig.create(BuildConfig.TEST_RECOVERY_ENABLED, BuildConfig.TEST_RECOVERY_BASE_URL)
        if (endpoint == null) {
            recoveryStatus.text = getString(R.string.recovery_disabled)
            return
        }
        val cancelled = AtomicBoolean(false)
        recoveryOperationCancelled = cancelled
        val coordinator = ExistingTerminalRecoveryCoordinator(
            HttpsExistingTerminalRecoveryTransport(endpoint), SecretVault(applicationContext), isCancelled = { cancelled.get() }
        )
        recoveryCoordinator = coordinator
        val executor = recoveryExecutor ?: Executors.newSingleThreadExecutor().also { recoveryExecutor = it }
        executor.execute {
            val prompt = coordinator.begin()
            runOnUiThread {
                if (!recoveryScreenActive) { coordinator.cancel(); return@runOnUiThread }
                if (prompt == null) {
                    recoveryStatus.text = getString(R.string.recovery_failed)
                    recoveryStartButton.isEnabled = true
                    return@runOnUiThread
                }
                recoveryPrompt = prompt
                recoveryCode.text = prompt.displayCode.chunked(2).joinToString(" ")
                recoveryCode.contentDescription = getString(R.string.recovery_code_accessible, prompt.displayCode)
                recoveryCountdown.contentDescription = getString(R.string.recovery_countdown_description)
                recoveryStatus.text = getString(R.string.recovery_waiting_approval)
                startRecoveryTimers()
            }
        }
    }

    private fun startRecoveryTimers() {
        recoveryHandler.removeCallbacksAndMessages(null)
        recoveryTick = object : Runnable {
            override fun run() {
                val prompt = recoveryPrompt ?: return
                val remaining = (prompt.expiresAtMillis - System.currentTimeMillis()).coerceAtLeast(0L)
                recoveryCountdown.text = getString(R.string.recovery_countdown, remaining / 60_000, (remaining % 60_000) / 1_000)
                if (remaining == 0L) {
                    recoveryHandler.removeCallbacks(recoveryPoll)
                    recoveryOperationCancelled.set(true)
                    clearRecoveryCoordinatorAsync()
                    recoveryPrompt = null
                    recoveryCode.text = "— — — — — — — — — —"
                    recoveryCountdown.text = getString(R.string.recovery_no_challenge)
                    recoveryStatus.text = getString(R.string.recovery_expired)
                    recoveryStartButton.isEnabled = true
                } else recoveryHandler.postDelayed(this, 1000L)
            }
        }
        recoveryPoll = object : Runnable {
            override fun run() {
                val coordinator = recoveryCoordinator ?: return
                if (!recoveryScreenActive || recoveryPrompt == null) return
                val executor = recoveryExecutor ?: return
                executor.execute {
                    val completed = coordinator.complete()
                    runOnUiThread {
                        if (!recoveryScreenActive || recoveryPrompt == null) return@runOnUiThread
                        if (completed) {
                            recoveryHandler.removeCallbacksAndMessages(null)
                            recoveryPrompt = null
                            recoveryCompleted = true
                            recoveryCancelButton.text = getString(R.string.recovery_exit)
                            recoveryCode.text = getString(R.string.recovery_complete_code)
                            recoveryCode.contentDescription = getString(R.string.recovery_complete_code)
                            recoveryCountdown.text = ""
                            recoveryStatus.text = getString(R.string.recovery_stored_not_player)
                            recoveryStartButton.text = getString(R.string.recovery_start_again)
                            recoveryStartButton.isEnabled = false
                        } else recoveryHandler.postDelayed(this, 3000L)
                    }
                }
            }
        }
        recoveryHandler.post(recoveryTick)
        recoveryHandler.postDelayed(recoveryPoll, 3000L)
    }

    private fun clearRecoveryCoordinatorAsync() {
        val coordinator = recoveryCoordinator ?: return
        recoveryCoordinator = null
        val executor = recoveryExecutor
        if (executor != null && !executor.isShutdown) executor.execute { coordinator.cancel() }
        else coordinator.cancel()
    }

    private fun cancelRecovery(returnToOnboarding: Boolean) {
        recoveryHandler.removeCallbacksAndMessages(null)
        recoveryOperationCancelled.set(true)
        clearRecoveryCoordinatorAsync()
        recoveryPrompt = null
        recoveryScreenActive = false
        if (returnToOnboarding && isTvProfile) {
            root.removeAllViews()
            showOnboarding()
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
        installReadOnlyCredentialBridge(webView)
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

    /** Installs a read-only JS adapter before page scripts. No credential provisioning is exposed. */
    private fun installReadOnlyCredentialBridge(target: WebView) {
        if (!WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER)) return
        OriginBoundCredentialBridge(applicationContext).install(target)
        if (!WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)) return
        runCatching {
            val bootstrap = assets.open("tv-device-bridge.js").bufferedReader().use { it.readText() }
            WebViewCompat.addDocumentStartJavaScript(target, bootstrap, setOf(SecurityRules.ORIGIN))
        }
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
        if (isTvProfile && keyCode == KeyEvent.KEYCODE_BACK) {
            if (recoveryCompleted) finish()
            else if (recoveryScreenActive) cancelRecovery(returnToOnboarding = true)
            return true
        }
        return super.onKeyDown(keyCode, event)
    }
    override fun onDestroy() {
        cancelRecovery(returnToOnboarding = false)
        recoveryExecutor?.shutdownNow()
        if (::webView.isInitialized) webView.destroy()
        super.onDestroy()
    }

    companion object {
        private const val PREFS = "tv_onboarding_v1"
        private const val LEGACY_PREFS = "terminal"
        private const val LEGACY_URL = "url"
        private const val KEY_ONBOARDED = "onboarded"
        private const val KEY_BOOT_AUTOSTART = "boot_autostart"
    }
}
