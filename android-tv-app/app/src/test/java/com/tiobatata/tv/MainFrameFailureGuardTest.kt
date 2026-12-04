package com.tiobatata.tv

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class MainFrameFailureGuardTest {
    @Test fun trailingPageFinishedDoesNotRecoverFailedMainFrame() {
        val guard = MainFrameFailureGuard()
        val url = "https://tio-batata-cardapio.netlify.app/tv.html"
        guard.onPageStarted(url)
        guard.onMainFrameError(url)
        assertFalse(guard.shouldAcceptPageFinished(url))
    }

    @Test fun explicitRetryAtSameUrlCanRecover() {
        val guard = MainFrameFailureGuard()
        val url = "https://tio-batata-cardapio.netlify.app/tv.html"
        guard.onPageStarted(url)
        guard.onMainFrameError(url)
        guard.onPageStarted(url)
        assertTrue(guard.shouldAcceptPageFinished(url))
    }

    @Test fun otherSuccessfulNavigationCanRecover() {
        val guard = MainFrameFailureGuard()
        guard.onMainFrameError("https://tio-batata-cardapio.netlify.app/tv.html")
        assertTrue(guard.shouldAcceptPageFinished("https://tio-batata-cardapio.netlify.app/tv-pair.html"))
    }

    @Test fun allClientHttpErrorsAreRecognized() {
        assertFalse(MainFrameFailureGuard.isHttpFailure(399))
        assertTrue(MainFrameFailureGuard.isHttpFailure(404))
        assertTrue(MainFrameFailureGuard.isHttpFailure(503))
    }
}
