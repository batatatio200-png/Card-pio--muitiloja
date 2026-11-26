package com.tiobatata.tv.fresh;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.util.Log;

/** Optional user-enabled TEST-only launch after Android reports that boot has completed. */
public final class BootReceiver extends BroadcastReceiver {
    private static final String TAG = "TioBatataTvTest";

    @Override public void onReceive(Context context, Intent intent) {
        if (intent == null || !Intent.ACTION_BOOT_COMPLETED.equals(intent.getAction())) return;
        boolean optedIn = context.getSharedPreferences(MainActivity.PREFS, Context.MODE_PRIVATE)
                .getBoolean(MainActivity.PREF_AUTO_START, false);
        if (!optedIn) return;

        Intent launch = new Intent(context, MainActivity.class);
        launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
        try {
            context.startActivity(launch);
        } catch (RuntimeException blockedByAndroid) {
            // Newer Android/TV builds may forbid background Activity launches. Do not bypass it.
            Log.w(TAG, "Android TV blocked the optional TEST app boot launch; start it from the TV launcher.");
        }
    }
}
