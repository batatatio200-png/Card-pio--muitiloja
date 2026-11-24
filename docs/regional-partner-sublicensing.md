# Regional client catalog sublicensing (stacked draft)

A package may explicitly include `catalog_sublicense` in addition to `catalog_store`. It is only a server-side permission bit; the UI is not authoritative. A licensed regional client can grant catalog-only accounts to confirmed existing users. There are no invitations or automatic email messages.

Each child grant points to the parent root grant and begins `pending_payment`. The distributor can confirm receipt from its client panel; this sets the child grant active and records the distributor and time. The platform owner's root approval flow refuses child grants. Child grants cannot issue further grants or add marketing, partner, TV, or other modules.

Quota is reserved atomically under the parent-grant row lock. The root's own consumed store count plus each live child's assigned quota may not exceed the root quota. Revoked children release unused allocation but retain allocation corresponding to already consumed stores. Root store creation can use only the quota not reserved for child grants; child store creation consumes only its own grant quota.

The child has no editable region row. Store creation and later location edits resolve the live parent region on the server and use the existing point-in-boundary validation. Parent boundary changes are refused if they would exclude any already licensed child or parent store. Parent suspension suspends active child grants; reactivating the parent never silently reactivates children. A permanently revoked parent revokes its children.

A TEST runtime check found a security defect in the first draft: a regional user could forge the `app.regional_store_create` custom GUC and directly insert a store without consuming quota or creating a regional license. `20261124140000_regional_store_create_context_hardening.sql` replaces that trust with a private, single-use context row bound to backend PID, transaction ID, user, grant, and exact store UUID. The insert trigger consumes that context; caller-set GUC values alone no longer authorize a store. The ordinary regional store-creation RPC creates and consumes this context transactionally.

## Verification

- `tests/regional_sublicense_contract.py`, `tests/regional_master_contract.py`, and `tests/regional_package_contract.py` pass as static source checks.
- `tests/regional_sublicense_schema_rollback.sql` passed against Supabase TEST for RPC ACLs, base-table write restrictions, RLS, and lifecycle triggers.
- `tests/regional_sublicense_runtime_rollback.sql` passed against Supabase TEST in one transaction with `SET ROLE authenticated` and mocked `request.jwt.claim.sub` values. It creates synthetic `example.invalid` auth rows directly in the transaction, then rolls everything back; it does not create real Auth sessions, call the Auth API, send email, create persistent users/stores/grants, or make payments. It exercises over-allocation, root/child quota conservation, cross-tenant list/write and self-activation rejection, direct grant/region/store RLS paths (including forged custom GUCs), successful authorized root/child store creation, inherited-geography rejection, capability gating for pending stores, and suspend/reactivate lifecycle.
- Parent-row locking and the root-first/child-second lock order were reviewed in the SQL, but true simultaneous multi-session allocation stress testing was not run. Production is untouched. Keep these PRs draft; do not merge or publish until concurrency and actual authenticated-session tests are completed.
