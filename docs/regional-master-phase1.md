# Scoped Regional Master — phase 1 (draft, not deployed)

This additive slice models a platform-owner controlled, finite delegation without promoting any regional account to `platform_admins` and without reusing TV license records. No real user, grant, payment, store, or license was added.

## What is included

- Owner-only RPCs create a grant for an existing Auth user with a confirmed matching e-mail; list, edit the scope/quota, manually confirm payment and activate, suspend, and permanently revoke grants.
- A grant starts as `pending_payment`. Only the owner can activate it after checking receipt outside the product. No price is invented or stored here. Unknown/unconfirmed e-mails are refused; this phase does not send an invitation.
- The owner UI currently exposes only `catalog_store`, the module whose enforcement is implemented here. Its quota is a finite count of base card-menu/store licenses. Unknown capability keys are rejected. Further module keys must be added only with matching server-side authorization and tests.
- A regional account sees only its own active scope and may create stores through a row-locked RPC. Quota is atomically consumed/reserved; zero/exhausted quota is refused. Direct store inserts and `request_store()` are blocked for accounts with pending, active, or suspended grants, preventing a quota bypass.
- Each newly created delegated store is unpublished and remains at the ordinary platform approval state. Its base store license stays `pending_store_approval` until the existing platform owner approves the store; then the row becomes active. No old store receives a license.
- TV/device and partner entitlements are intentionally not included; TV remains a separate add-on, never inferred from a base store license. There is no TV/device quota in this phase.
- RLS/private tables, owner-gated RPCs, current-user scope RPC, append-only grant audit snapshots, and an `is_platform_admin()`-guarded owner interface. The regional page never calls owner queue/grant-management RPCs.

## Security boundary and limits

- Existing Master SQL/admin RPCs remain gated by `is_platform_admin()`; a regional user is never inserted in `platform_admins` and cannot receive the global owner page's data through these new APIs.
- This phase does not create delegated TV, partner-directory, appointment, or other operational module routes. `regional_has_capability()` provides a server-side per-grant/per-store capability predicate for future gated operations, but existing application operations must not be exposed under an unimplemented module.
- New stores still require the platform's existing approval/payment process; the delegated store-license reservation is not itself a public store activation. Existing store-member permissions remain scoped to stores that user owns.
- If a delegated account's grant is suspended/revoked, it immediately loses regional scope and cannot create more quota stores. Its membership in already created stores is intentionally not removed to avoid disrupting those stores.
- Identity is bound to an existing confirmed Auth account; an invite flow is not included. The owner should have the recipient create/confirm the account first.

## Required validation before merge/deploy/onboarding

1. Apply this migration only to isolated TEST project `ejsiymcevzdxeefptvmq` after peer review. Do not apply it to production as part of this slice.
2. Execute authenticated integration scenarios using synthetic owner/regional/unrelated users: anon denied; non-owner cannot list/create/update/activate/suspend/revoke or widen scope; user A sees only own grants; unknown capability and unconfirmed email rejected; direct INSERT and `request_store()` do not bypass quota; quota exhausted/concurrent final reservation yields at most one store; new store unpublished/pending; cross-grant/store capability false; another user's stores denied; owner remains full platform admin; suspend/revoke blocks the next scope/create call; legacy owner Master calls remain owner-only.
3. Inspect TEST ACLs/RLS and confirm all required DB objects/columns/functions from migrations 001/005 and current active schema before applying; check SQL function signatures/search paths and `has_function_privilege` for anon/authenticated.
4. Test both HTML pages with the existing Supabase Auth session and synthetic users; verify owner navigation/menu and regional access states, then check the Netlify preview if the branch's CI/deploy is available.
5. Keep this PR draft/unmerged and production unchanged until those tests pass and the current owner's Master-login identity is resolved separately. Do not bootstrap or transfer platform ownership from this feature.

The included Python contract test is static source checking only; it is not evidence that TEST or production database permissions have been exercised.
