# Regional licenses by business model and owner workspace

## Branch-scoped entitlements
Regional package templates and grant snapshots may authorize one or more store business models: catalog/retail, catalog with appointments, salon/services, and hospitality. Each created store persists the selected model. Root distributors may assign a subset of their own model entitlements to each child; the child cannot widen that list, and its geographic scope and quota remain inherited/limited by the parent. Legacy creation/distribution RPCs are retained as catalog-only wrappers so cached clients cannot use old endpoints to bypass a newer branch restriction.

This authorization does not by itself complete a branch's product. Salon and lodging public publication/booking/payment are still governed by their server-side gates; listing a model in a private license template does not remove those gates. No prices, package templates, customer licenses, or purchase transactions are created by the migration.

## Owner workspace and upgrades
The shared owner-workspace header makes store panels, branch-specific setup, partner/banner administration, and platform-owner panels reachable from one authenticated account. The central workspace shows each store's own logo and business model. Platform controls appear only when `is_platform_admin()` returns true for the authenticated user.

The upgrades page renders an honest empty state until the platform owner publishes priced license offers. Partner-ad applications use only configured, currently available ad slots with prices; proposals remain private until the existing manual receipt confirmation and approval. The current public partner-ad application workflow is a pilot for Tio Batata, not a general all-store checkout. It does not collect payment or activate an ad.
