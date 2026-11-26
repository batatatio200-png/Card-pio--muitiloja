# Tio Batata TV — offline DEMO APK

This PR now produces an installable Android debug APK so the screen and remote/touch interaction can be tried immediately. Package ID remains `com.tiobatata.tv.fresh`; the launcher app name/label is unchanged.

## What this demo does

- Runs entirely offline: no Internet permission, backend URL, account, pairing, or store data.
- Shows a synthetic food-programming screen with four sample items, illustrative emoji/poster gradients, descriptions and sample prices.
- Tap a playlist item or use the Android TV remote's D-pad and OK to select it.
- Use Previous / Pause-Resume / Next; when playing, the demo automatically advances every 7 seconds.
- Layout adapts to portrait phones and landscape TV screens. It keeps the display awake while open.

All content is fictitious and is not a live Tio Batata store menu. This is an interaction demo, **not** real store programming, image/video delivery, or a production player. The secure backend adapter remains deliberately unconfigured and is not called by Demo Mode. In particular, no endpoint uses `device_verifier_hash`: authenticated store admins can read that value from the existing terminal table, so treating it as an HMAC secret would let an admin forge device proofs.

## Download and install

On PR #150, open **Checks** and select the successful **Fresh Android TV debug APK artifact** workflow run. Download the artifact named `fresh-android-tv-debug-untested`, unzip it, then open the APK on an Android phone/TV and allow installation from the file manager if Android prompts. For USB debugging, use:

```sh
adb install -r app-debug.apk
```

The artifact is a debug build for immediate test only, not signed for store release. CI retains it for 7 days. If Android refuses to install because a same-package build is already present with a different signing key, uninstall only the **separate fresh demo app** (`com.tiobatata.tv.fresh`) and try again; do not uninstall or alter the existing TV application.

## Build and checks

With JDK 17 and Android SDK platform 35:

```sh
gradle --no-daemon :app:testDebugUnitTest :app:assembleDebug
python3 tests/fresh-install-contract.py
python3 tests/native-schedule-contract.py
```

CI runs Android unit tests/build and the Python source contracts on this PR. No physical-device test was performed by this change. Actual authenticated store playback remains blocked until a safe device-secret/public-key provisioning and server-verifiable endpoint are implemented and tested separately.
