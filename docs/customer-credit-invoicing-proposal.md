# Private customer credit and invoicing portal — staged safe draft

**Implementation draft only. Not operational; do not merge, deploy, or apply the SQL.** This portal is separate from the public menu, public checkout, existing orders/payment methods and loyalty customer accounts.

## In this draft branch

- `/trade-admin.html`: isolated admin screen for existing customer records, with approval/suspension controls, terms editing, due schedule fields, and customer-specific catalog visibility/price overrides. UI bounds are also required at database level. It relies on store-admin RLS.
- `/trade-portal.html`: separate authenticated, read-only customer screen showing the signed-in user's approved private catalog, credit terms, and ledger rows. No credit purchase UI or order API exists; buying on terms remains disabled.
- `supabase/drafts/061_store_trade_credit.draft.sql`: schema foundation and RLS. Invite table has RLS and all client privileges revoked; customer self-registration insert policy removed; customer writes are admin scoped; customer catalog policy requires visibility.
- `supabase/drafts/061_trade_portal_access.draft.sql`: additional store/product scoped read policies required to resolve the store and read only products assigned to the current approved customer; admin insert grants for terms/catalog remain RLS scoped.
- Static contract tests only; they do not execute SQL or prove live RLS behavior.

## Business design

Store owner/admin approves each individual PF/CNPJ customer and sends a distinct private onboarding link. Customer establishes their own email/password identity. Customer sees only their own prices/catalog, own terms and account history. Per-customer configuration includes visible products, standard/fixed/discounted prices, overall and weekly credit limits, and daily/weekly/monthly due schedules. Weekly schedule follows São Paulo time, Monday–Sunday. Monthly days beyond month end should resolve to month end.

Weekly expenditure cap must not be replenished by payments during the week; overall exposure is unpaid obligations plus active reservations less valid payments/releases. Database transaction must lock the terms/customer row and atomically validate both limits, insert an idempotent reservation/order, and support compensating release/payment events. Invoices/receivables, delivery/collection, aging, notifications and export require their own reviewed lifecycle. No CPF/CNPJ number is collected in this iteration.

## Explicit gaps / blockers

There is currently no safe admin-created invite, invite sending, one-time claim/signup provisioning, invitation revoke/expiry RPC, or way for a new customer to create an Auth account through the app. The admin UI can only operate on records already created through a future trusted provisioning flow. There is no transactional order/reservation API, due-date/invoice issuance, payment or cancellation workflow, reminders, or server-side weekly accounting. Portal intentionally has no order action, and the client cannot write ledger entries. Do not expose as an operating purchase channel.

## Required next gates

1. Execute SQL only on a local isolated Supabase fixture; verify syntax, grants, RLS for anon, two stores' owners/admins and customers, including hidden products, cross-customer reads, suspension, and guessed store slug.
2. Implement secure random one-use invitation tokens (hash persisted only), email match, expiry/revocation, atomic claim under authenticated user, no public self-provisioning; test collision/replay and race.
3. Implement a separate atomic/idempotent credit order transaction with row locks and stored/verified prices, overall and São Paulo week limits, ledger and receivable snapshot, plus payment/reversal/cancellation and due-date rules.
4. Test concurrent requests, idempotency, week/year/month boundaries, rounding, partial payments, store isolation and permission revocation in fixtures.
5. Independent review before requesting production migration or activation.

## Safety actions taken

Only new isolated draft files and this documentation are intended to change. No public menu/checkout or existing order/payment RPC is touched. No production Supabase/database, store configuration, real order, charge, or credential was accessed/changed. Do not merge/deploy/apply this draft until all blockers have passed tests and a separate approval gate.