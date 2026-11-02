# TV device authentication — isolated synthetic reference

This draft does **not** change the deployed TV pages, RPCs, database schema, queue, pairing flow, licenses, or player behavior. It contains a small in-memory protocol reference and synthetic tests only; it does not connect to Supabase or use real device/store data or credentials.

## Invariants modeled

- A device secret is 256-bit random material provided by the client; only its SHA-256 verifier is retained in pending/paired state. The raw secret is never echoed by the modeled server.
- Pairing tokens expire after five minutes and are consumed once. Requests are independent; creating one does not delete other pending pairings. The in-memory per-IP rate limit is illustrative, not durable abuse prevention.
- Device session is terminal-scoped, audience-restricted and short-lived; all content reads verify current active state and store approval/publication/license eligibility. UUID-only access is denied by the model.
- Content response intentionally uses a minimal allowlist; revocation and entitlement loss deny subsequent reads, including reads with a previously issued session.

## Run synthetic tests

From repository root: `python3 -m unittest discover -s tv-device-auth/draft/tests -v`

## Not production-ready / required before real integration

This Python model is a test oracle, **not** a cryptographic production service. Its HMAC token is deliberately not a replacement for a reviewed JWT implementation/managed signing key. The current browser TV client exposes identifiers in URLs and uses anonymous UUID-based RPC; this draft does not fix that client or production RPC. Production design still needs a reviewed Edge Function/session issuer, secure Android Keystore or documented browser storage threat model, durable rate limiting, constant-time verifier comparison in vetted runtime code, non-logging request handling, strict CORS/no-store headers, schema/migration + grants review, legacy transition and revocation/rotation plan, exact license/store authorization checks, and end-to-end tests in a disposable Supabase project. No migration, deploy, merge, real pairing, or real terminal/order/configuration writes are authorized by this draft.
