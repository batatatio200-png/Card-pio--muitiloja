# Web Push pilot — TEST-only validation, gated for release

This branch adds an explicit opt-in Web Push path for signed-in store owners/admins and separately authorized signed-in waiters. The current event is only `order_created`, which is delivered to the store's current ADM (owner/admin) subscriptions. It intentionally does not notify waiters or platform master about a new store order. A future waiter `order_ready` event must be scoped to a specific waiter assignment or explicitly shared pool; it must not reuse the generic ADM order-created link. Anonymous customer tracking and bearer-link waiter subscriptions remain unsupported pending a server-validated scoped-proof design.

## Security boundaries

- Browser permission is requested only after a direct **Ativar alertas** click and only with a Supabase-authenticated user and app context.
- Only the authenticated user, store and audience are retained as scope. Waiter invite `acesso` values, customer tracking tokens, session tokens, order details, names, addresses, phones, and payment data are never added to subscriptions, payloads, or click URLs.
- RLS is enabled and there are no `anon`/`authenticated` grants or policies on subscription, delivery and outbox data. The Edge Function's service role is the only table client.
- Subscription JSON (including endpoint and encryption keys) is AES-GCM encrypted in the database. Endpoint hash is SHA-256. Encryption and VAPID private keys are Edge Function secrets only.
- Subscribe and dispatch revalidate current `platform_admins` / `store_members` access. Waiter subscribe requires an active signed-in waiter profile, but waiter receives no order-created notification.
- Order-created payload is generic, with a same-origin `/admin.html?loja=<public-slug>` ADM path. Subscriptions are selected by exact store and `store_admin` audience only. There is no master or waiter fan-out for this event.
- Claims are atomic with `FOR UPDATE SKIP LOCKED`; a per-claim random lease token fences stale workers. Every relevant Supabase read/write error fails dispatch rather than being treated as success. Attempts are read and incremented from delivery history; HTTP 404/410 revokes that endpoint.
- Delivery is **at-least-once, not exactly-once**. If a push provider accepts a notification but the worker cannot persist the success record, a retry can cause a duplicate. Notification tags may suppress visible duplicates but are not a delivery guarantee.

## TEST-only setup and gates

1. Apply the original pilot migration and the corrective lease migration to isolated Supabase TEST only.
2. Deploy the `push-notifications` Edge Function to TEST with `verify_jwt=false`; the function authenticates user requests itself and requires the private `PUSH_DISPATCH_SECRET` for dispatcher calls.
3. For actual browser push only, set all four secrets via the Supabase secret form: `PUSH_VAPID_PUBLIC_KEY`, `PUSH_VAPID_PRIVATE_KEY`, `PUSH_SUBSCRIPTION_ENCRYPTION_KEY` (32 random bytes, hex), and independent `PUSH_DISPATCH_SECRET`. Never put secrets in repository, SQL, logs, or chat.
4. No real orders, recipients, subscriptions, browser permission prompts, or sends were used in functional tests. Test queue/lease behavior with transaction-rollback synthetic fixtures only.
5. Scheduler setup remains deliberately inactive unless TEST `pg_cron` + `pg_net` invocation can be configured and tested without exposing the dispatch secret (e.g., through a managed vault secret). If that secure path is not available, dispatch remains manual and no automatic delivery is claimed.

## Explicitly pending

- Customer/order-tracking and guest waiter-link opt-in and notifications are not implemented. Guest bearer tokens must not be retained as subscription metadata; add only after scoped server-side proof is designed and tested.
- Waiter-ready notification event and assignment/shared-pool scoping are not implemented.
- Browser push permission, real provider delivery, click UX, 404/410 against a controlled endpoint, and physical-device opt-in are not tested. No production changes are authorized by this pilot.
