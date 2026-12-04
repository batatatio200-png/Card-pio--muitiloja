# Draft: secure recovery of an existing paired Android TV terminal

**Design only. Not implemented or deployable. No production schema, API, TV terminal or license was changed.**

## Goal and invariants

Recover the already paired physical TV after app uninstall/device-local data loss without making a new terminal, claiming another TV seat, changing its store/license, or losing its schedule. A terminal UUID alone is an identifier, never a credential. Do not unlink/re-pair as a workaround.

## Proposed in-place recovery ceremony (requires review and implementation)

1. The replacement player starts in a recovery-only screen. It must not silently call the existing “new terminal” pairing/claim-seat path. It creates a random 256-bit secret locally, protected by a non-exportable Android Keystore key, and computes a verifier. It requests a short-lived recovery challenge for the *existing* terminal; request bodies and codes must not be logged or placed in URL parameters.
2. The server can create only an expiring, single-use pending challenge. It must not alter the terminal or license. Rate-limit challenge requests and allow bounded concurrent/retry behavior.
3. Display the challenge on the physical TV. The TV code is a presence/transaction confirmation, not authentication: a known terminal UUID cannot prove which device is physically present.
4. A logged-in store admin selects the exact existing terminal in the same store, compares the terminal identity and code with the physical TV, and explicitly approves. A server-side transaction locks the terminal/challenge and verifies admin authorization, same-store ownership, matching code, expiry, single-use, active paired terminal and active matching license, plus verifier not previously enrolled. It updates only the credential verifier and consumes the challenge. It must preserve terminal ID, store ID, license ID, active status, schedule/playlist association and seat count.
5. Only after success does the TV prove possession of its new secret and resume the existing player/schedule. Failure or timeout leaves the old server-side pairing untouched and allows a new challenge. The TV must not mark recovery complete based only on an HTTP success from the begin step.

## Security and delivery gates

- Resolve how a new installation discovers the intended existing terminal without a saved URL. Never accept a UUID from a URL as proof. Ensure the TV/admin compare enough identity information to avoid approving another screen.
- Implement narrow server endpoints and an atomic database function against a separate isolated test project first. Require admin JWT, fixed `search_path`, least-privilege grants, strict input/body validation, constant-time comparison, server-side attempt limits, expiry/replay protection and no secret/code logging. Review schema and APIs before any migration.
- Preserve existing legacy playback if enrollment fails. Do not modify legacy auth as a side effect of starting recovery.
- Test synthetic rows only: correct same-terminal recovery; wrong admin/store/code; inactive, unpaired or revoked terminal/license; expired/replayed challenge; concurrency/double approval; failed transaction; rate limit; no seat allocation; unchanged schedule and all terminal identity fields.
- Test Android Keystore behavior, uninstall/reinstall, retry UX, D-pad use and HTTPS/pairing flow on the actual target hardware. Review threat model and backend before enabling.

## Current limitation

The v2 foundation in PR #52 migrates a legacy player URL only when Android still has the old app's local preferences. After uninstall those preferences are gone. Its secure provisioning path intentionally denies enrollment, and the existing ordinary pairing flow is for a new terminal, not an in-place recovery. Thus neither the current debug APK nor a new QR/pairing attempt is a safe recovery path for the live terminal. Do not install/distribute the incomplete APK, start ordinary pairing, unlink the terminal, buy a seat, or use live production for recovery testing.


## Isolated backend prototype (2026-11-09)

A separate `tv_recovery_lab` schema was created only in isolated Supabase project `ejsiymcevzdxeefptvmq`; it has fictional fixtures and no dependency on production table/API. The SQL draft defines service-role-only challenge creation (server generates a random display code and stores its SHA-256; caller supplies only a verifier hash), five-minute expiry, per-terminal throttling, admin-only atomic approval, owner/admin same-store and active license/paired-terminal checks, constant-work digest comparison, wrong-code attempt counting, single-use approval, and row locks. Assertion script exercises these transactions against fictional records.

This remains a backend prototype, not an app feature: no Edge Function wrapper, HTTP input/rate-limit controls, Android Keystore proof exchange, code UI, or physical-presence validation is wired. Review threat model and run true concurrent transaction tests before any integration.
