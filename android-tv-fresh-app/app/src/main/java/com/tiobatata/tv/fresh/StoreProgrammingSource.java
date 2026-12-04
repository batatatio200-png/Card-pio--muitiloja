package com.tiobatata.tv.fresh;

/**
 * Read-only boundary for a future device-authenticated server snapshot of the
 * existing store_tv_settings + store_tv_playlist_items model. The TEST catalog
 * has no customer_tv screen/slot/schedule schema; the verified model is a
 * store-scoped ordered item list, not scheduled screens. Implementations must
 * derive the store from verified terminal proof server-side. A terminal UUID,
 * store slug, URL parameter, or WebView value is never authorization.
 * No network implementation is provided until backend security is reviewed.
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
