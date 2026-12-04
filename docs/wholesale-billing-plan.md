# Wholesale billing portal — staged plan

**Documentation-only draft.** No feature is enabled; do not merge or deploy. No database changes or customer data were made.

## Goal
Optional, separate billing portal per store for store-approved customers (individual CPF or business CNPJ). Reuse the existing active product catalog without duplicate products and without changing public prices. Admin assigns per-customer/per-product either a fixed special unit price or percent discount. Portal supports credit orders, balances/receivables, customer credit limit, daily/weekly/monthly terms, due dates, and near-limit/due/overdue alerts. Existing public menu, checkout, Pix/email, delivery/card-machine, loyalty and TV must remain unchanged.

## Architecture found in repository
- Supabase Auth identities; `store_members` links Auth users to stores with roles owner/admin/kitchen/cashier. `001_core.sql` defines `is_store_admin(store_id)` and RLS.
- Existing canonical `products` table is tenant scoped by `store_id`, includes public `price`, `is_available`, and product metadata. Keep the public price canonical and untouched; per-customer rules are separate records.
- App is static HTML/JS using `config.js`; public/admin pages include `index.html`, `web.html`, `admin.html`.
- Orders and financial behavior are migration/RPC-driven, layered with Pix, delivery, service mode and loyalty changes. Do not repurpose public `orders` or modify RPC chain until dependencies/signatures/triggers are audited.
- Existing loyalty customer tables/functions (`024` onward) serve rewards, not approved business credit accounts; do not assume their auth/privacy semantics fit this feature.
- Repo has sequential migrations through `056`. Existing project notes say migrations have previously been applied; no live schema/current migration audit was performed here. Do not infer live state from repository files.

## Proposed domain model (not applied)
1. `billing_customers`: tenant, linked Auth user, individual/business kind, legal name, minimally necessary CPF/CNPJ, contact, status pending/approved/rejected/suspended, credit limit, payment frequency/due rule, timestamps/approver. Unique per store. Mask identifiers in admin views; isolate highly sensitive document data with strict access or encryption. Never expose document values in portal/public API/logs.
2. `billing_customer_prices`: tenant/customer/product composite references, fixed or percentage mode, value, active/timestamps. Validate nonnegative fixed prices and discount 0–100%; catalog product itself remains unchanged.
3. `billing_invoices` and immutable `billing_invoice_items`: customer/store scope, canonical product ID, name/quantity/public price snapshot, applied pricing rule snapshot, final unit/line amounts, status and created/due/paid dates. Later catalog/rule edits must not rewrite prior transactions.
4. Append-only receivable/payment ledger; derive balance from posted invoices less confirmed allocations. Do not trust client-supplied balances.
5. Per-store feature flag, default OFF. Portal inaccessible if disabled; no default public menu link.

## Security gates
- Enforce store and current Auth-user ownership on every read/write. Admin actions restricted to `is_store_admin` for that store. Customer can see only their own approved account and invoices.
- Pending/rejected/suspended users blocked server-side even after successful Auth login. Admin must explicitly approve and link/provision identity; no public self-approval or attaching an account using an unverified document.
- Price, customer/store/product IDs, credit limit, balance and due date are not trusted from browser. Server transaction loads approved customer, active product belonging to same store, applies authoritative rule, rounds to cents and checks available credit. Fixed/discount precedence must be explicitly defined. Reject malformed/out-of-range rules.
- Credit purchase/invoice and credit reservation must be atomic, concurrency safe, and snapshot final pricing. Deny direct writes to financial rows; use narrowly granted RPCs, fixed `search_path`, explicit authorization, RLS and tenant composite foreign keys.
- Alerts derive from invoices/limits and use `America/Sao_Paulo`; choose threshold, notification channel and consent rules before enabling messages.
- CPF/CNPJ are protected personal data: avoid exposing to other customers, URLs, logs, analytics, or broad admin listings.

## Stages and approval gates
1. Read-only audit through official Supabase MCP: current tables, RLS, Auth/profile/loyalty model, function signatures, triggers, migration history, order wrappers, frontend config and deploy configuration. No DDL.
2. Draft migration/security tests in isolated project only, with fixture identities/data. Review RLS, tenant isolation, unauthorized price tampering, approval denial, concurrency and feature flag OFF. Require explicit approval before any DB change.
3. Admin-only prototype: invite/link, approve/reject/suspend, masked CPF/CNPJ, credit/terms and per-product rules; all mutations server authorized with audit trail.
4. Isolated customer preview: separate login, approval gate, own-store and own-account isolation, server-priced active catalog. No real customers.
5. Add credit ledger, due dates and alerts only after transaction and privacy review.
6. Production migration and deployment are separate gates; require explicit approval for each. Feature stays OFF until explicitly enabled. Preserve rollback/disable path.

## State of this change
Implemented: architecture/security design and staged plan only.
Not implemented: database migration, screens, customer accounts/invitations, approval workflow, personalized prices, credit orders/ledger, receivables, due dates, alerts.
Not performed: live Supabase audit, DB/data changes, test orders/payments, merge, deployment, preview or feature enablement. This notes-only change does not provide a running feature or testable preview. Next safe gate: official read-only Supabase audit before drafting migration or UI.
