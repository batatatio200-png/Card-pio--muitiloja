# Table reservations — stage 1 (draft; not production-enabled)

## Scope

Adds the first real, opt-in restaurant table-reservation request flow to Cardápio MultiLoja. Customers choose a local date, group size, server-returned available time, name, phone and optional note. Requests are created as `pending` only after the server rechecks availability. The authenticated store manager can configure weekly hours and table capacity, view requests and update request status. The customer link is rendered only after the merchant explicitly enables reservations.

This remains phase 1 of the product work. It is not a generic booking system for salons, camping or lodging; those broader local-guide / marketplace categories are later phases under a brand name still to be decided.

## Production status / safe rollout

- The migration remains a draft in PR #65 and has **not** been applied to production Supabase project `ghwzufzxshigdglyqksj`. Production has no reservation tables or reservation order triggers as of the latest read-only audit; no production store settings, hours, bookings, orders or table statuses were changed.
- The corrected migration was applied only to the isolated test project `ejsiymcevzdxeefptvmq` under a test-only migration record. That test database already had a synthetic demo store, enabled test settings/hours and one pre-existing pending synthetic reservation before this run. The pre-existing fixture was left untouched.
- PR #66 is a **draft, test-only, never-merge** branch that points only at the isolated test project and prominently labels the preview `TEST-ONLY`. Its deployment is private. Do not merge, cherry-pick or copy its `config.js` into production.
- The public form integration was exercised on the isolated preview with synthetic-only data. Temporary QA reservations were deleted after tests; test minimum-notice and closing-hour values used for edge-case tests were restored. No real customer details, payment, production order or production reservation was used.
- Reservations default to disabled, and the migration seeds no settings or hours. The merchant must explicitly enable the feature and save at least one open day/hour; this has not been done on any production store.

## Defaults and boundaries

- Reservations are off by default (`enabled = false`); no schedule rows are seeded.
- A separate `reservation_capacity` column defaults to 4 for existing tables. This does not change `status`, `is_active`, order rows or table-service settings.
- When a merchant first saves configuration, defaults are 90-minute duration, 30-minute start interval, 120-minute minimum notice, 30-day horizon and `America/Sao_Paulo`; all seven weekdays start closed until explicitly saved.
- The editor supports one opening period per weekday, and deliberately disallows overnight hours. Table capacity is independently configurable from 1–20 guests.

## Conflict, privacy and security rules

- Public availability is informational; request creation revalidates published/approved store, table-service mode, enablement, timezone, hours, notice/horizon, group size, table capacity, current unpaid orders and overlap.
- Reservation creation, table-service order insertion and merchant state transitions acquire the same per-store advisory transaction lock before locking a table or reservation row. The migration also retains a post-table-resolution order conflict guard. This standard lock order avoids deadlocks between table orders, request creation and merchant actions.
- Pending, confirmed and arrived requests occupy reservation slots without changing legacy table status or order/payment state. Existing unpaid table orders remain unavailable. Confirmation may reassign to another suitable table; otherwise it stays pending.
- Reservation contact data has no anonymous table read or insert/update grants. The store-admin RLS policy scopes reads; public RPCs disclose availability or a static pending result only. Merchant transition/configuration RPCs require an authenticated store admin.
- Arrival remains a reservation state only; it does not free a table, settle an order or trigger payment. It is limited to the 30 minutes before the reserved start through the end of the slot.

## Included files

- `supabase/drafts/076_table_reservations.draft.sql` — DDL, RLS/grants, RPCs and order-conflict guard. Review/apply separately; no production automation applies this draft.
- `reserve.html` — public form using the availability and create RPCs; fails closed if disabled or unavailable.
- `reservations-admin.html` — authenticated configuration, weekly hours, table capacity/map and request transitions.
- `web.html` — shows the reservation entry point only when the public settings RPC confirms enablement.
- `admin.html` — store-scoped link to the reservation manager.
- `tests/test_reservations_contract.py` — static regression contract checks; these do not replace physical-phone testing.

## Validation completed on the isolated test project

- 10 static contract tests passed, including regression assertions for full local-date closing validation, lock order, RLS/grants and safe defaults.
- Python's HTML parser accepted `admin.html`, `web.html`, `reserve.html` and `reservations-admin.html`.
- The latest PR #66 isolated preview loaded the integrated customer form and returned test availability; a synthetic-only submission succeeded and displayed the expected pending confirmation.
- The corrected RPC rejected a 23:00 local start whose 90-minute duration would cross a 23:59 close, instead of accepting a wrapped time. The test schedule was restored afterward.
- A same-slot parallel test produced one pending result and one correct unavailable-slot rejection; no duplicate booking was assigned. The synthetic rows were cleaned up.
- The merchant status RPC accepted synthetic `pending → confirmed → arrived` transitions when exercised with the seeded test-store admin identity. This was a database-level actor simulation, not a logged-in browser session.
- An order-insert conflict-guard check was run in a rollback-safe nested test; it raised the expected reservation-conflict error and left no order behind.
- Production was checked read-only: its project is healthy, and no reservation tables or reservation order triggers exist. Security-advisor output for the isolated project had no findings; the performance advisor still reports unrelated existing project warnings (including unindexed foreign keys / policy efficiency).

## Still required before merge or production migration

- Test the authenticated reservations admin UI in a real browser session on the isolated preview. The admin page correctly blocks unauthenticated access, but no dedicated test-admin login was available in this run, so the real logged-in UI flow has not been exercised.
- Complete the two-physical-phone check (customer device plus authenticated merchant device). No physical-phone test is claimed.
- Review the final PR diff/status after those checks. Keep PR #65 draft and do not merge or apply the migration to production until all gates pass. Do not create a real customer reservation for testing.

## Not included in stage 1

No reminders, customer self-cancellation, no-show tracking, split/overnight hours, floorplan editor, deposits/payments, automatic confirmation, or reservation-to-order linkage. The table view is a list/grid, not a floorplan. A displayed availability slot is a snapshot, not a confirmed service promise.
