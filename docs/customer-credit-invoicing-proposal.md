# Customer credit and invoicing portal — safe draft proposal

**Status: design/schema draft only.** This branch does not enable the feature, modify `admin.html` or checkout, create or alter order/payment functions, issue invoices, or apply SQL. The SQL under `supabase/drafts/` is deliberately outside the numbered migration sequence and must not be run against production.

## Goals

A store-scoped PF/CNPJ customer portal that is a completely separate ordering experience from the normal public menu and from `customer_accounts` / loyalty identities. The store owner/admin explicitly approves a customer, creates a private per-customer invitation link, and sends it to that customer. The invited customer signs up/gets their own Supabase Auth login (email/password) by claiming the invite; no shared password is stored. The link is only an onboarding capability, never continuing authorization: after sign-up, authenticated identity, matching store/customer approval, and server-side policy checks are required for every catalog read/order. Revoked/expired/claimed links cannot authorize access. Only that approved customer sees their isolated catalog and own terms/ledger. This portal's cart and order path must be distinct from the normal public menu and may not fall through to its checkout. Existing store members retain their own admin access and are not customer logins by implication.

The store configures, per approved customer:

- which existing products appear in that customer's catalog;
- standard price, a nonnegative fixed price, or a 0–100% discount (never both override modes);
- overall credit ceiling and an independent weekly-spend ceiling, each nonnegative and weekly <= overall;
- daily, weekly, or monthly due schedule; weekly days are ISO Monday–Sunday, monthly dates 1–31 (dates beyond a month's end should fall on that month's last day); and optional term days.

## Accounting/security rules proposed

- Overall available credit is the overall limit minus unpaid purchases and active reservations. Weekly spend is a separate cap for the America/Sao_Paulo calendar week, Monday 00:00 through Sunday 23:59:59.999. Payments reduce outstanding overall exposure but do not replenish the current week's spend allowance. A cancellation/expired hold must have a compensating release event; never delete ledger history.
- Reservation, limit check, and ledger write must be one server-side transaction. The RPC must lock the customer's terms row (`FOR UPDATE`), recheck approval/enabled state, calculate outstanding and week usage from the ledger, reject over-limit requests, and use a unique idempotency key. Client-side calculations are display-only. No purchase can use Pix, cash, card-machine, or existing public order flows as a shortcut; a separately reviewed checkout integration is required.
- Ledger entries are append-only to clients. Payment posting, reservation expiry/release, cancellation, due-date generation, and invoice creation require audited server RPCs and idempotency. No real receivable may be created until those exist.
- Never collect/store CPF/CNPJ in this first schema. If a later invoice requires it, choose a justified secure data handling path first.
- `store_trade_*` entities are independent of loyalty `customer_accounts`; all foreign keys that pair a store and product/customer enforce same-store scope.

## Draft files and next gates

`supabase/drafts/061_store_trade_credit.draft.sql` is an unapplied schema proposal for private invitations, approved customer identity, terms, per-customer catalog overrides, and ledger foundation. The invite table stores only a token hash; secure token generation, email delivery, one-time atomic claim, and invite management RPCs are intentionally not implemented, and the invite table has RLS enabled with explicit revocation of all client-role access; only reviewed server RPCs may create, claim, or revoke invites. The ledger has no direct client write policy by design. It is not operational until token-claim, access, and atomic concurrency-safe credit RPCs are designed/reviewed and tested.

Not in this draft: admin UI, customer portal UI, auth invitation/onboarding, invoice rendering/issuance, order checkout integration, reservation/payment/collection RPCs, reminders/alerts, accounting exports, or production migration. The draft intentionally has no direct client-side customer insertion; only a future one-time invite-claim RPC may provision the row. Customers read only visible catalog entries. Next safe stages should be (1) validate table names, auth/RLS behavior and migration syntax against an isolated local Supabase fixture; (2) implement/test admin approval and terms/catalog editing; (3) implement customer login/read-only catalog; (4) build atomic credit reservation and invoice/receivable lifecycle; (5) test concurrent reservations, idempotent payment/release, boundaries, store isolation, and cancellation in fixtures; only then request a separately authorized production rollout.

## Safety review checklist

- [ ] no modifications to production order/payment RPCs or public checkout
- [ ] DDL is draft-only and unapplied
- [ ] no production orders, charges, store settings, or credentials touched
- [ ] enforce `weekly_limit <= overall_limit`, price/discount bounds at DB and UI
- [ ] member/admin controls store-scoped; customer access approved and own-account scoped
- [ ] separate Auth accounts; no shared passwords
- [ ] concurrent reservations cannot exceed either limit
- [ ] period boundaries use Sao Paulo local week, Monday–Sunday
- [ ] append-only ledger and idempotent compensating events
