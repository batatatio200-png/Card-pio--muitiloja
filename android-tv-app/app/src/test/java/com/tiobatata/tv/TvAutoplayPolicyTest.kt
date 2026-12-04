package com.tiobatata.tv

import org.junit.Assert.assertTrue
import org.junit.Test

class TvAutoplayPolicyTest {
    @Test fun policyRequestsMutedPlaybackAndHasRejectedPromiseRecovery() {
        assertTrue(TvAutoplayPolicy.INSTALL_SCRIPT.contains("v.muted=true"))
        assertTrue(TvAutoplayPolicy.INSTALL_SCRIPT.contains("p.catch"))
        assertTrue(TvAutoplayPolicy.INSTALL_SCRIPT.contains("Ativar som"))
        assertTrue(TvAutoplayPolicy.INSTALL_SCRIPT.contains("v.muted=!v.muted"))
        assertTrue(TvAutoplayPolicy.INSTALL_SCRIPT.contains("data-tv-play-retry"))
        assertTrue(TvAutoplayPolicy.INSTALL_SCRIPT.contains("Toque/OK para iniciar vídeo (mudo)"))
    }
}
