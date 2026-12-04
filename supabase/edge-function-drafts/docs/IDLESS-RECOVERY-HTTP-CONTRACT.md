# Existing-terminal ID-less recovery — draft HTTP contract

**Draft source only.** Intended Supabase Edge Function slugs (not live/deployed):
- `tv-terminal-recovery-begin`
- `tv-terminal-recovery-status`
- `tv-terminal-recovery-admin-approve`

All use HTTPS `POST` with `Content-Type: application/json`, exact configured `TV_DEVICE_ALLOWED_ORIGIN`, strict small body parsing (2 KiB maximum), and `Cache-Control: no-store`. No query parameters. `OPTIONS` is CORS preflight only. Public calls require Cloudflare's trusted `cf-connecting-ip`; forwarding headers are ignored. Service-role credentials stay server-side. RPC calls select the `tv_recovery_lab` schema via PostgREST profile headers. SQL expiry, replay and rate limits remain authoritative.

## Begin (TV)
Request body (exact keys):
```json
{"verifier_hash":"<64 lowercase hex chars>"}
```
The server derives its hashed rate key from `cf-connecting-ip`; the client cannot supply the rate key. It accepts no terminal UUID or device secret. Success (HTTP 200):
```json
{"challenge_id":"<uuid>","display_code":"<10 digits>","expires_at":"<ISO timestamp>"}
```
The 10-digit code is shown on the TV for the admin to enter. It is short-lived (SQL currently 5 minutes). Rate limit returns HTTP 429; malformed request 400; unavailable dependency 503.

## Status (TV polling)
Request body (exact keys; raw device secret only here, only in POST body):
```json
{"challenge_id":"<uuid>","device_secret":"<43-char base64url secret>"}
```
Pending, expired, unknown challenge, or wrong secret all return the same HTTP 200 body:
```json
{"approved":false}
```
After approval and successful SQL proof, HTTP 200:
```json
{"approved":true,"challenge_id":"<uuid>","terminal_id":"<existing terminal uuid>","expires_at":"<ISO timestamp>","approved_at":"<ISO timestamp>"}
```
The terminal UUID is not returned before the secret proves the approved challenge. Neither secret nor verifier hash is returned.

## Admin approval
Request headers: `Authorization: Bearer <Supabase user access JWT>`; body exact keys:
```json
{"terminal_id":"<explicitly selected existing terminal uuid>","display_code":"<10 digits>"}
```
The endpoint validates the JWT with Supabase Auth, then calls `approve_unbound_recovery` using that same user JWT (not service-role context), allowing `auth.uid()` plus SQL same-store owner/admin checks to enforce authorization. Terminal UUID is only a selector, never proof. HTTP 200 `{ "approved": true }` only on success; false is deliberately generic for invalid code, unauthorized store, replay, or ineligible terminal. HTTP 401 for absent/invalid JWT.

No request bodies, secrets, codes, JWTs or upstream error bodies are logged. This contract is not yet wired to the native D-pad screen or admin UI, and requires reviewed schema exposure/RPC deployment and endpoint env configuration before it can run.
