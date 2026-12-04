# Platform licensing foundation — design draft (not an applied migration)

Status: design-only. Do not execute or deploy licensing changes from this draft. No real license, payment, buyer, or customer records were created. This slice intentionally avoids changing the existing platform-admin UI/database because the current TV licensing model is not the requested product model.

## Audit of current main (2026-11-22)

- `005_platform_onboarding.sql` defines `platform_admins` / `is_platform_admin()` and a manual onboarding-payment flow (`reported` then `confirmed` or `rejected`). `decide_store_setup_payment()` is platform-admin-only; store approval is separate from the buyer's report. This is a useful manual-approval pattern, but it is for store onboarding, not product entitlements.
- `051_store_tv_license_units.sql` creates `store_tv_licenses` with `base` and `addon` units, inserts one **active base TV license for every store** (active for approved/published stores), and limits each license to one active terminal. `054_tv_license_addon_management.sql` exposes platform-admin RPC `issue_store_tv_addon_license()` which directly inserts an active add-on; terminal pairing/deactivation are also present. `049`, `052`, `053`, `055` and later TV migrations add pairing/runtime guards and bridges.
- No reviewed main migration defines one catalog/base product license per independent store, a Master entitlement, per-Master capability grants, explicit Master store/device/feature scopes, or a dedicated owner-confirmed Master activation flow. `platform-admin.html` is the existing control surface; it has no safe granular Master capability/scope assignment screen.
- **Risk:** Reusing `store_tv_licenses.license_kind='base'` for the requested catalog entitlement conflates catalog access with TV and contradicts “TV is optional”; the automatic base-TV backfill would give stores a TV entitlement by default. A UI toggle or hidden button alone cannot enforce Master privileges server-side. Reusing onboarding approval/payment rows also mixes setup fees with product licensing.

## Target model (proposal, not implemented)

1. **Independent store/catalog base:** one active base entitlement attaches to exactly one store/catalog. It grants neither a TV nor Master powers.
2. **TV add-on:** optional entitlement, one active device/terminal per unit. More devices require additional per-device units. Enforce unit-to-terminal limits server-side; never infer TV access from a catalog entitlement.
3. **Master:** optional account entitlement with explicitly selected capabilities and explicitly attached store/device/feature scopes. Only selected capabilities apply; no implied full-superadmin role. The platform owner alone defines/changes allowed capabilities and confirms, suspends, or revokes grants.
4. **Payment ≠ entitlement:** a buyer request/order and payment report/evidence remain pending. Only authenticated platform-owner confirmation can atomically record confirmation and activate the requested grant. A buyer claim, uploaded evidence, or unverified webhook must never activate Master.
5. **Revocation/suspension:** owner action immediately changes authorization results; retain an audit trail with actor, action, timestamp, old/new state, and scope delta.

## Safe implementation boundary

Do not extend the legacy TV base-license backfill into catalog licenses. Before executable migration/UI work, inspect the actual TEST project's schema, Auth/profile roles, ACLs, RLS and existing data model. Design separate entitlements and transaction-safe owner-only RPCs for request/report, confirm-and-activate, scoped capability edits, suspend/revoke; use explicit `search_path`, auth checks, revoked public/anon execute, and server authorization. UI must call these RPCs and cannot be the security boundary. Do not mix with onboarding approvals, TV pairing, store settings, production, or the separate partner-guide PR #67.

## TEST-only verification contract for later implementation

Synthetic TEST Auth users/stores only. These expected outcomes are **not yet run against Supabase**.

| Scenario | Expected result |
|---|---|
| Normal client requests/reports Master payment | Request/report remains pending only; no Master profile, capabilities, or protected calls available. |
| Normal client directly invokes confirmation/assignment RPC or edits grant rows | Denied, no state change. |
| Owner confirms a reported Master request with only `catalog_manage` for Store A | Active only after confirmation; Store A catalog allowed; TV/partner-guide and Store B denied. |
| Owner grants TV management for one explicitly assigned terminal | That terminal only; another device/store denied. |
| Owner submits unknown capability, empty/out-of-contract scope, cross-tenant target, or assignment exceeding request | Atomic rejection, no partial grant. |
| Owner suspends/revokes Master | Privileged operations fail on the next server check; audit retained. |
| Buyer reports payment without owner confirmation | Never activates, including after refresh/session change. |

Before deployment, database tests must cover pending-before-confirm, manual confirmation, per-capability and per-store isolation, direct-RPC privilege-escalation rejection, invalid/empty scope rejection, suspension/revocation, and audit completeness. Also verify TV unit count and pairing cannot bypass the add-on entitlement. This design-only change has no executable tests.

## Next safe step

Review this model, then implement a database-only slice in TEST project `ejsiymcevzdxeefptvmq` with a dedicated migration and synthetic fixtures; never touch production `ghwzufzxshigdglyqksj`. Only after SQL/RLS/ACL tests pass should a separately gated platform-owner screen be added. This draft authorizes no merge, deploy, real customer activation, payment claim, or resource creation.
