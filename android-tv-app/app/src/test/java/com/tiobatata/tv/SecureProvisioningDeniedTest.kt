package com.tiobatata.tv

import androidx.test.core.app.ApplicationProvider
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import android.content.Context
import org.json.JSONObject

/** Regression guard: until the authenticated one-use server ceremony exists, provisioning stays closed. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class SecureProvisioningDeniedTest {
    private val terminalId = "123e4567-e89b-42d3-a456-426614174000"
    // Synthetic all-zero 32-byte test fixture; this is not a production device credential.
    private val syntheticSecret = "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"

    @Test fun secretVaultProvisionAlwaysReturnsFalse() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val vault = SecretVault(context)

        assertFalse(vault.provision(terminalId, syntheticSecret))
        assertFalse(vault.provision("not-a-terminal", syntheticSecret))
        assertFalse(vault.provision(terminalId, "malformed"))
        assertEquals(null, vault.read(terminalId))
    }

    @Test fun webMessageProvisionRequestIsRejectedEvenForValidShapedInput() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val bridge = OriginBoundCredentialBridge(context)
        val response = JSONObject(bridge.handle(JSONObject()
            .put("requestId", "synthetic-test")
            .put("terminalId", terminalId)
            .put("action", "provisionDeviceSecret")
            .put("secret", syntheticSecret)
            .toString()))

        assertEquals(false, response.getBoolean("ok"))
        assertEquals("authenticated_pairing_ceremony_required", response.getString("error"))
        assertEquals("synthetic-test", response.getString("requestId"))
        assertEquals(null, SecretVault(context).read(terminalId))
    }
}
