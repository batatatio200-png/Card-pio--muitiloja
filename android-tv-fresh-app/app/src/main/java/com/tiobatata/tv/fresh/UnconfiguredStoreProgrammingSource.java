package com.tiobatata.tv.fresh;

import java.util.Objects;

/** Safe default until a device-authenticated, read-only backend route is approved. */
public final class UnconfiguredStoreProgrammingSource implements StoreProgrammingSource {
    @Override
    public void load(Callback callback) {
        Objects.requireNonNull(callback, "callback").onUnavailable(Failure.SECURE_READ_API_NOT_CONFIGURED);
    }
}
