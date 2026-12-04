package com.tiobatata.tv

import androidx.test.core.app.ApplicationProvider
import android.content.Context
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Keep the document-start adapter read-only until a server-authorized pairing ceremony is ready. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class CredentialBridgeAssetTest {
    @Test fun bootstrapExposesOnlyReadAndExplicitLocalRevokeOperations() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val source = context.assets.open("tv-device-bridge.js").bufferedReader().use { it.readText() }
        assertTrue(source.contains("getDeviceSecret"))
        assertTrue(source.contains("revokeLocal"))
        assertTrue(source.contains("/tv-screen.html"))
        assertTrue(source.contains("ids.length !== 1"))
        assertFalse(source.contains("storeDeviceSecret"))
        assertFalse(source.contains("provisionDeviceSecret"))
        assertFalse(source.contains("localStorage"))
        assertFalse(source.contains("sessionStorage"))
    }
}
