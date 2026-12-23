package com.tiobatata.tv

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class DisplayProfileTest {
    @Test fun leanbackCapabilitySelectsTvProfile() {
        assertTrue(DisplayProfile.isTelevision(1, 4, true))
    }

    @Test fun televisionUiModeSelectsTvProfile() {
        assertTrue(DisplayProfile.isTelevision(4, 4, false))
    }

    @Test fun handheldWithoutLeanbackStaysHandheld() {
        assertFalse(DisplayProfile.isTelevision(1, 4, false))
    }
}
