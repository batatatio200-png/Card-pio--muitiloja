# Private customer invoicing portal — isolated implementation draft

**Not operational. Do not merge/deploy/apply the SQL.** The UI files are isolated at `/trade-admin.html` and `/trade-portal.html`; they do not replace public `admin.html` or public menu/checkout. Both require the draft database objects and rely on Supabase Auth plus RLS. No invitations, onboarding, purchases or invoice issuance are enabled.

## Included in this follow-up
- Admin UI for already-provisioned customer rows: approve/suspend; edit existing per-customer overall/weekly credit terms and due schedule; edit existing catalog visibility and standard/fixed/discount price. UI validates nonnegative amounts, weekly <= overall, fixed price >= 0, discount 0–100; DB constraints must also enforce them.
- Separate read-only customer portal: email/password login, shows only the logged-in approved customer's visible catalog, terms, and ledger via RLS. There is deliberately no order button or order RPC.
- Draft SQL addendum for store/product read policies needed by the private UI; grants only create managed terms/catalog rows for store admins under RLS; invite and ledger writes remain revoked.
- Static contract tests.

## Still gated (must not activate)
No admin-created private invitation, claim/signup flow, outbound invitation delivery, or customer provisioning exists; therefore a new customer cannot safely enter the portal. No transactional credit reservation/order/invoice/payment/release/aging/reminder system exists. Credit purchasing is explicitly unavailable in the portal and there is no client-callable credit order endpoint. Weekly spend accounting semantics are design only; an atomic server RPC and tested ledger lifecycle are required. The SQL has not been executed against local or production Supabase; test suite is contract/static only and not RLS integration or SQL execution.

## Safety boundaries
No CPF/CNPJ captured. Existing public checkout, card payments, order RPCs, store settings, credentials, and production database were not modified or used. PR should remain draft and unmerged. Before production use: create isolated local Supabase fixture, execute reviewed SQL, test exact RLS/grants as anon/customer/admin across two stores, implement secure one-time invite create/claim and email delivery, then implement serializable/locked idempotent credit reservation plus due/receivable/payment/release flows and concurrency tests. Only request production rollout after independent review.