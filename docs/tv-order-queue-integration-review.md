# TV orders and composition integration — review state

## What this review change does
- Adds independent, default-off options in the existing TV ADM: show the active order queue, and separately show the customer's first name only when an order is ready.
- Keeps the existing short-lived new/ready order notifications independent.
- In the deployed TV player, queue reads are requested only for the paired-terminal URL and only when the queue option is enabled; the RPC is designed to validate active pairing, store publication/approval, active license, and opt-in. The queue is cleared on read errors and stale responses/unpair.
- Queue states: confirmed, preparing, ready; up to 20 recent-by-status rows. A ready name is sanitized and returned only when both database opt-in and client opt-in are true. No phone, address, notes, items, or surname is returned.
- Adds isolated browser fixture with fictional data; no real database/order writes.

## Not live / not complete
- SQL remains under `supabase/drafts/`; it is NOT applied to Supabase. No production page, operational setting, order or terminal was changed.
- Preview is private. Validate its deployed page and actual rendering in landscape and portrait before merge.
- Existing flow polls every 10 seconds; confirm expected traffic and display behavior.
- The free-composition editor in PR #44 remains a localStorage-only laboratory. It is not yet connected to the real ADM or player. There is no persistent per-terminal composition record, server-side validation/save API, or real player rendering for arbitrary boxes. Separate architecture and implementation stages are required; this PR does not claim the composition editor is connected.
- The proposed queue and name options are store-wide TV settings, separately opt-in and default false. Name display is public by nature on a customer-facing TV and must be consciously enabled by a store admin.

## Security review before any migration
- The queue RPC takes `p_terminal_id`, not store slug; returns nothing unless the terminal is active, paired, store published/approved, licensed, and queue opted in.
- TV pairing/status lookup functions may update last-seen fields, so queue polling does not call them; it validates the read-only tables directly.
- Review SQL and grants, then execute synthetic CTE fixture checks in a separate dev project before considering production migration. The current repo/preview is private and protected.
