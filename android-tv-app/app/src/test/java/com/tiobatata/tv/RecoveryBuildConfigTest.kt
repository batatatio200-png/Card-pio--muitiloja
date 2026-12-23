package com.tiobatata.tv

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

class RecoveryBuildConfigTest {
    @Test fun testEndpointIsEnabledOnlyInExplicitInternalTestDebugVariant() {
        val shouldEnable = BuildConfig.FLAVOR == "internalTest" && BuildConfig.BUILD_TYPE == "debug"
        assertEquals(shouldEnable, BuildConfig.TEST_RECOVERY_ENABLED)
        if (shouldEnable) {
            assertEquals("https://ejsiymcevzdxeefptvmq.supabase.co/functions/v1/", BuildConfig.TEST_RECOVERY_BASE_URL)
            assertNotNull(RecoveryEndpointConfig.create(BuildConfig.TEST_RECOVERY_ENABLED, BuildConfig.TEST_RECOVERY_BASE_URL))
        } else {
            assertEquals("", BuildConfig.TEST_RECOVERY_BASE_URL)
            assertNull(RecoveryEndpointConfig.create(BuildConfig.TEST_RECOVERY_ENABLED, BuildConfig.TEST_RECOVERY_BASE_URL))
        }
    }
}
