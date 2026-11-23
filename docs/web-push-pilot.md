# Web Push pilot — gated, TEST-first

This PR adds an opt-in Web Push pilot for signed-in store owners/admins, signed-in waiter accounts, and the platform owner account. It does **not** support anonymous customer/order-tracking subscriptions or bearer-link waiter accounts yet. It does not send pushes by itself.

## Security boundaries

- The browser requests permission only from an explicit **Ativar alertas** click and only when a Supabase-authenticated user and app context exist.
- Only user/store/audience scope is retained. The waiter invite `acesso` bearer value, customer tracking tokens, sessions, order details, names, addresses, phones, and payment data are never added to a push subscription or push payload/click URL.
- Database subscription, delivery, and outbox tables have RLS enabled with no `anon`/`authenticated` grants or policies; the Edge Function's service role is the sole table client.
- Push subscription JSON (including endpoint and encryption keys) is AES-GCM encrypted in the database; the endpoint is stored separately only as a SHA-256 deduplication key. Encryption and VAPID private keys are Edge Function secrets, never client data.
- Server-side authorization revalidates `platform_admins`, `store_members`, and active waiter profiles on subscribe and before dispatch. Unsubscribe revokes the record and removes the browser subscription.
- A new-order trigger writes a generic, deduplicated outbox record. Payload text is generic; the click path is a same-origin `/admin.html?loja=<public-slug>` path. Dead endpoint responses 404/410 revoke the subscription; other send errors are retried with bounded backoff. Notification tags deduplicate duplicate deliveries at the UI.

## Required TEST setup before any end-to-end test

Do not apply to production. In the isolated Supabase TEST project only:

1. Review and apply `20261124110000_push_notifications_pilot.sql`.
2. Deploy the `push-notifications` Edge Function with `verify_jwt=false` (the function validates user JWT itself; its dispatch path instead requires `PUSH_DISPATCH_SECRET`).
3. Set `PUSH_VAPID_PUBLIC_KEY`, `PUSH_VAPID_PRIVATE_KEY`, `PUSH_SUBSCRIPTION_ENCRYPTION_KEY` (32 random bytes, hex), and a separate random `PUSH_DISPATCH_SECRET` using the dashboard secret form. Do not put any private values in repo, SQL, HTML, logs, or chat.
4. Exercise only a dedicated TEST account/device after explicit notification permission. Insert a clearly labeled test order only in TEST, then invoke dispatch with the dispatch secret. Confirm opt-in/opt-out, correct scope, click URL, 404/410 cleanup, and retries. Do not dispatch to production or real customers.

## Known gates and limitations

- TEST was read-only inspected while Supabase displayed a technical-issue banner. The project UI showed healthy; the read-only extension query showed `pgcrypto` only (neither `pg_net` nor `pg_cron`). No DDL, secrets, deployment, subscriptions, orders, or sends were performed in this PR task.
- The outbox currently requires a private scheduler/worker invocation with `PUSH_DISPATCH_SECRET`. Since neither `pg_cron` nor `pg_net` is enabled and no tested scheduler was configured, automatic background dispatch is intentionally not wired. Do not call this end-to-end live push until a scheduler is tested in TEST.
- No customer/anonymous order-tracking consent flow or guest waiter-link flow is enabled. That requires a narrowly scoped, server-validated proof design without keeping/transmitting customer tracking/session tokens as subscription metadata. Guest waiter access tokens are not used by this pilot.
- Current Tio Batata store modes/logo remain untouched; the customer install icon stays governed by the existing delivery/pickup rule. No install/push option is added to mesa/session QR pages.
