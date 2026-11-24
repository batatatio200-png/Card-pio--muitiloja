# Regional client catalog sublicensing (stacked draft)

A package may explicitly include `catalog_sublicense` in addition to `catalog_store`. It is only a server-side permission bit; the UI is not authoritative. A licensed regional client can grant catalog-only accounts to confirmed existing users. There are no invitations or automatic email messages.

Each child grant points to the parent root grant and begins `pending_payment`. The distributor can confirm receipt from its client panel; this sets the child grant active and records the distributor and time. The platform owner's root approval flow refuses child grants. Child grants cannot issue further grants or add marketing, partner, TV, or other modules.

Quota is reserved atomically under the parent-grant row lock. The root's own consumed store count plus each live child's assigned quota may not exceed the root quota. Revoked children release unused allocation but retain allocation corresponding to already consumed stores. Root store creation can use only the quota not reserved for child grants; child store creation consumes only its own grant quota.

The child has no editable region row. Store creation and later location edits resolve the live parent region on the server and use the existing point-in-boundary validation. Parent boundary changes are refused if they would exclude any already licensed child or parent store. Parent suspension suspends active child grants; reactivating the parent never silently reactivates children. A permanently revoked parent revokes its children.

## Verification

`tests/regional_sublicense_contract.py` checks source-level security invariants. `tests/regional_sublicense_schema_rollback.sql` checks function ACLs, base-table write restrictions, RLS, and lifecycle triggers inside a read-only transaction. Neither creates users, grants, shops, payments, nor sends messages. Run the SQL check only after applying the migration to TEST. This change is draft only: do not apply to production, merge, deploy, or create actual customer/partner accounts until TEST runtime/RLS review is complete.
