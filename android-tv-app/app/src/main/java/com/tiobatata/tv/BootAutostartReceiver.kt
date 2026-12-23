package com.tiobatata.tv

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.app.UiModeManager
import android.content.pm.PackageManager

/** Best-effort TV startup only. Platform/firmware may prevent background activity launches. */
class BootAutostartReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        if (intent?.action != Intent.ACTION_BOOT_COMPLETED) return
        val uiMode = context.getSystemService(Context.UI_MODE_SERVICE) as UiModeManager
        val isTv = DisplayProfile.isTelevision(
            uiMode.currentModeType,
            Configuration.UI_MODE_TYPE_TELEVISION,
            context.packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
        )
        if (!isTv) return
        val prefs = context.getSharedPreferences("tv_onboarding_v1", Context.MODE_PRIVATE)
        if (!prefs.getBoolean("onboarded", false) || !prefs.getBoolean("boot_autostart", false)) return
        val launch = Intent(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        runCatching { context.startActivity(launch) }
    }
}
