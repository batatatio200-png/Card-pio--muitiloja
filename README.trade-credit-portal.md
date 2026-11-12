# Private customer credit portal — isolated implementation draft

**Not operational. Do not merge/deploy/apply any SQL.** Isolated UI under `/trade-admin.html` and `/trade-portal.html` remains separate from public admin/menu/checkout. No production database writes, deployment, key storage, public order/payment RPC changes, or real order/checkout tests occurred.

## Added in this draft follow-up
- Store admin creates a customer invitation through a Supabase Edge Function, authenticated by the caller's JWT. The function uses only Supabase URL + anon/publishable key, verifies the caller via Auth, generates a cryptographically random token, stores only its SHA-256 hash via an auth-bound RPC, and returns a seven-day invitation URL for the admin to deliver manually to the exact recipient email. It has no service-role dependency or email provider integration.
- Draft SQL checks `is_store_admin(store_id)` at the creation RPC; claim requires a verified Auth email matching the invitation, locks the invite row, provisions customer + default disabled terms, and atomically marks the invite claimed. Claim RPC can only be called by authenticated users; no direct invite/customer insert access. Reuse/expired/wrong-email claims reject.
- Admin UI adds invite form; separate customer portal can create an Auth account from the invite, carry the invite through the email-confirmation redirect, then claim it on sign-in. The Auth confirmation redirect URL must be explicitly allow-listed on the Supabase project before any isolated test. Customer-facing credit order remains disabled.
- Added static invitation contract checks. Earlier read-only portal/admin and schema tests retained.

## Still unimplemented / gates
- No atomic credit reservation/order draft, catalog quantity/price calculation, overall/weekly limit locking, idempotency, invoice/receivable state, payment/reversal/release, or due-date lifecycle. There is **no order endpoint**; do not enable credit purchasing.
- Invitation link delivery is manual, not email-provider integration. The customer must complete verification in the browser/tab that has the invite token in session storage; cross-device verification/recovery and resend/revoke UI are not yet provided. Rate limiting/abuse controls and production email security review are still required.
- SQL has not been executed or syntax-validated in isolated Supabase. Static contract tests are not SQL execution, Deno typecheck, RLS integration or concurrency tests. A local Supabase fixture must test two stores, owner/admin/customer/anon access, wrong-email/expired/replay/concurrent claims, and verified-email flow. Independent review required.
- No service-role key is present or used. Anon key is expected from Edge Function environment only; required deployment settings must be documented and tested before any activation.

## Safety boundaries
No CPF/CNPJ collected. Public checkout, orders, payments, store settings and production database were not modified or used. Keep PR in draft; do not merge/deploy/apply SQL until the gates above pass and separate authorization is received.
