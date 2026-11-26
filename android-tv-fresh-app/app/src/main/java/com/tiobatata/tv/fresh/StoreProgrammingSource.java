package com.tiobatata.tv.fresh;

/**
 * Narrow read-only boundary between the TV UI and an approved programming API.
 * Implementations must authenticate the device natively and return only the
 * screen/program assigned to that still-active terminal and license. A terminal
 * UUID, store slug, URL parameter, or WebView value is never authorization.
 * No network implementation is provided until that backend contract is reviewed.
 */
public interface StoreProgrammingSource {
    void load(Callback callback);

    interface Callback {
        void onLoaded(StoreProgramming programming);
        void onUnavailable(Failure failure);
    }

    enum Failure {
        SECURE_READ_API_NOT_CONFIGURED
    }
}
