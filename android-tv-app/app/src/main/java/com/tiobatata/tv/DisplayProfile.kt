package com.tiobatata.tv

/** Device role selection is intentionally independent of provisioning and backend state. */
internal object DisplayProfile {
    fun isTelevision(currentModeType: Int, televisionModeType: Int, hasLeanback: Boolean): Boolean =
        currentModeType == televisionModeType || hasLeanback
}
}
