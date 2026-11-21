# Table reservations — stage 1 (review draft; not production-enabled)

## Scope

This change adds a real Supabase-backed reservation request flow to the multi-store app. A customer chooses a local date, party size, server-returned available time, name, telephone and optional note; the server rechecks the request and stores it as `pending`. The store dashboard shows a table-card map, each table's existing service occupancy and reservation schedule, capacity, requests, contact details, and merchant actions to confirm, decline, or mark arrival. The storefront link is shown only when a store has explicitly enabled reservations.

It is **not** a generic mockup. The two HTML pages call the migration's RPCs and use the connected Supabase project. The migration remains a reviewed draft in this PR; after the user's explicit authorization, it was applied **only to the isolated Supabase test project** `ejsiymcevzdxeefptvmq` (test migration records `table_reservations_stage1_test` and `table_reservations_actor_fk_indexes_test`). Production project `ghwzufzxshigdglyqksj` was not touched. Reservations remain off by default and no schedule/settings rows were seeded.

## Defaults / opt-in

- Reservations are off by default (`enabled = false`). The migration creates no settings or service-hour rows for any store; it does not turn on a store, table service, or public availability.
- Existing active restaurant tables get a separate `reservation_capacity` column default of 4; this does not change `status`, `is_active`, or any order.
- Initial settings, when the merchant first saves them: 90-minute reservation, 30-minute start interval, 120-minute minimum notice, a 30-day booking horizon, and `America/Sao_Paulo`. All seven days begin closed and have no opening hours until the merchant enters them.
- The first editor supports one opening interval per weekday (no overnight interval/split shifts). Each table has an independent 1–20 seat reservation capacity; the merchant must verify it.

## Conflict and safety rules

- Availability returned by the public RPC is informational and may become stale; the create-request RPC validates published/approved store state, table-service mode, enabled settings, weekday hours, timezone, notice/horizon, party size, table capacity, table availability, current unpaid orders, and time overlap again inside a transaction.
- Request creation serializes by store and locks a candidate table row. Pending, confirmed, and arrived requests reserve that table/time independently of ordinary dining occupancy.
- A separate `BEFORE INSERT` guard runs after the existing order/table trigger and rejects a new ordinary table-service order if it would overlap a pending/confirmed reservation. To avoid a lock-order deadlock, an earlier `BEFORE INSERT` trigger first takes the same per-store advisory transaction lock used by reservation creation, before the legacy order trigger can lock/update the physical table row; the later conflict guard repeats that lock before checking the slot. The legacy order trigger remains the owner of `store_tables.status`; requests/confirmation/decline/arrival do not update the old table status or any order. Unpaid table orders keep the table unavailable to reservations, even if their nominal service time has passed.
- If a table becomes occupied after a future request is submitted, merchant confirmation attempts a different suitable free table; if none is available, the request remains pending and cannot be falsely confirmed.
- Only the store admin can read personally identifiable reservation data or call merchant state transitions. Public RPCs return availability or a static `pending` result only; there is no anonymous SELECT policy or public insert/update grant on reservation tables.
- Arrival can be marked only from 30 minutes before slot start up to slot end. It is a reservation state only; it does not silently mark a restaurant table available, settle an order, or perform payment actions.

## Included files

- `supabase/drafts/076_table_reservations.draft.sql` — DDL, RLS/grants, server RPCs, and order conflict guard. Review/apply separately; do not run from this PR automatically.
- `reserve.html` — public request form, connected to availability/create RPCs, fails closed if disabled or unavailable.
- `reservations-admin.html` — authenticated admin configuration, weekly hours, table capacity/map and request transitions.
- `web.html` — adds a reservation entry point only when the public settings RPC says the store has enabled the feature.
- `admin.html` — adds a store-scoped link to the reservation manager.
- `tests/test_reservations_contract.py` — static contract checks. These do not substitute for PostgreSQL execution or two-phone testing.

## Not in this first stage / validation needed

- No reminders, customer self-cancellation, no-show tracking, split service periods/overnight hours, drag-and-drop floor plan, payments/deposits, automatic confirmation, or reservation-to-order linkage.
- The displayed table map is a live list/grid of tables and their existing occupancy, not a floorplan drawing and not a promise that a table will remain available. The customer explicitly sees that the request is not confirmed until the store confirms.
- The availability query is a read-only snapshot; only a successful request plus later merchant confirmation creates a confirmed booking. If competing dining activity makes the selected table unavailable before confirmation, the admin confirms only after a suitable replacement is found.
- The SQL draft has not been executed against any database. Static tests and code review are not a substitute for applying it in a controlled project, checking actual RLS/grants/advisors, and running parallel conflict and state-transition tests with disposable fixtures. Do not create a real customer reservation for testing.
- After the user approves the exact SQL, validate on an isolated/test deployment first. Then test with two phones (client request; authenticated store admin accept/decline/arrival); confirm disabled-by-default behavior, privacy/RLS, concurrent same-slot requests, conflicts with occupied/unpaid tables, confirmation reassignment, and no writes to live order/table states. Merge/deploy only after these gates and explicit operational approval.
