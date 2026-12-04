package com.tiobatata.tv

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** The success UI must make the deliberate no-resume stop explicit until player auth exists. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class RecoverySafeStopTest {
    @Test fun approvedSecretRestorationDoesNotClaimPlaybackWasResumed() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val status = context.getString(R.string.recovery_stored_not_player)
        assertTrue(status.contains("NÃO foi retomada"))
        assertTrue(status.contains("handshake seguro do servidor"))
        assertTrue(status.contains("Não faça novo pareamento"))
        assertTrue(status.contains("preserve terminal"))
    }
}
