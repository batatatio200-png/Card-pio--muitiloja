# Public appointment/stay write gateway (draft)

## Decision on client IP trust

The current public pages call Supabase PostgREST directly. A value read from `request.headers` (including `X-Forwarded-For` / `X-Real-IP`) is not accepted as proof of client identity here: a direct caller can supply those headers, and these RPCs have no configured trusted-proxy sanitization boundary. The existing `booking_customers.phone_digits` count remains useful but is caller-selected and therefore insufficient on its own.

Netlify Functions expose the visitor address as `context.ip`; Netlify documents it as the visitor IP (and distinguishes it from client-controlled request headers) ([Netlify Functions API](https://docs.netlify.com/build/functions/api/)). Supabase documents that PostgREST exposes `X-Forwarded-For` through `request.headers` ([Supabase API security](https://supabase.com/docs/guides/api/securing-your-api)), but the app has no trusted-proxy sanitization boundary that would make a browser-supplied header a safe identity here. The gateway uses only Netlify's server-provided `context.ip`, fails closed if it is absent, normalizes IPv4 and groups IPv6 by /64, then HMAC-SHA256 fingerprints the prefix using a server-only secret. It stores no clear IP address. There is no client-side limiter and no trust in forwarded headers.

The gateway is the smallest architecture that can safely add a trusted source IP without adding another vendor: same-origin Netlify Functions proxy the two write RPCs; the existing Supabase project provides atomic, shared rate-limit storage. Netlify's Functions runtime and the existing Supabase service-role API are required. No Redis or separate gateway vendor is required.

## Draft behavior

- The appointment and stay pages POST only to `/.netlify/functions/booking-appointment-request` and `/.netlify/functions/booking-stay-request` for writes. Public catalog, availability, and stay-search reads remain unchanged.
- The Netlify functions apply one shared limit of **12 write attempts per client IP prefix per fixed 10-minute window** across both write types, before invoking either booking RPC. The database upsert is atomic under concurrency; the counter saturates, and one HMAC row per prefix is retained.
- Existing per-store/per-phone limit (3 recent bookings / 10 minutes) is unchanged and still runs inside each booking RPC.
- The two write RPCs and the rate-limit RPC are executable only by `service_role`, not `anon`/`authenticated`. A browser cannot bypass the gateway with a direct PostgREST call. Missing trusted IP, required environment variables, or a confirmed rate-limit response fails closed.
- Errors are generic except for a small allowlist of existing user-facing booking validation messages. No customer payload, IP, key, or database body is logged by the gateway.

## Required Netlify configuration before any booking store is enabled

Set these as **server-side Netlify environment variables for Functions only** (never `NEXT_PUBLIC_*`, `booking-preview-config.js`, or client build-time config), then redeploy:

1. `SUPABASE_URL` — the current project's HTTPS Supabase URL.
2. `SUPABASE_SERVICE_ROLE_KEY` — that same project's service-role key. Keep it exclusively in Netlify's encrypted environment; never commit or put it in the browser.
3. `BOOKING_IP_HMAC_SECRET` — a newly generated random secret of at least 32 bytes. Store it only in Netlify. Rotation resets IP buckets, which expire on the next bucket anyway.

The Netlify deploy must include the two functions from `netlify/functions/`. Do not enable appointment/stay listing or a booking store until the Functions are deployed, all three variables are set, and both public write paths have been verified. Until then, direct public RPC writes are denied and the gateway returns 503. If the site is ever moved off Netlify, do not replace `context.ip` with browser headers; first install a trusted ingress that strips client-supplied forwarding headers and authenticates its database caller.

## Limits and residual risks

IP controls are abuse friction, not identity verification: VPN/proxy rotation and botnets can distribute traffic; many legitimate users behind one NAT share a bucket. Adjust the 12/10-minute ceiling after observing real usage. IPv6 aggregation is /64. Phone throttling still applies as a second independent check. Rate-limited attempts consume the Netlify function invocation and one database RPC. The single-row-per-IP table avoids unbounded per-request history; the RPC also deletes up to 256 prefixes idle for over a day on each call, so stale unique prefixes are reclaimed without requiring pg_cron.

## Validation

- `tests/booking_public_ip_gateway_contract.py` checks the draft grants, storage, trusted source, frontend routing, and absence of server secrets in client HTML.
- `node --test tests/booking_public_gateway_runtime.test.mjs` exercises HMAC source selection, IPv6 /64 normalization, fail-closed behavior, and that a denied IP never reaches a booking write.
- Before merge, validate the SQL draft and direct-RPC denial in the isolated Supabase TEST project inside one transaction ending in `ROLLBACK`. Do not apply this draft migration or alter active stores in production.
