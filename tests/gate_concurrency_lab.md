# Gate/admission concurrency test (isolated lab only)

Run only against a disposable lab with drafts 061-079 installed and both controls initially closed. Never point this at production. Create an approved synthetic invitation and verified synthetic auth user before running the claim cases; use the same fixture cleanup procedure as the runtime lab tests.

The test requires two independent PostgreSQL sessions using `READ COMMITTED`; do not combine statements into one MCP `execute_sql` request because that tool can serialize or reorder request start times. A run is valid only when session B's start is observed after session A has returned from `trade_platform_assert_feature` while A's transaction remains open.

## A admitted first; shutdown must wait

Session A:

```sql
begin;
select public.trade_platform_assert_feature('invitations'); -- must return while gate is on; retains FOR SHARE lock
select pg_sleep(5); -- hold the transaction after admission
-- For the order variant, call the order reservation RPC here.
-- For the invite variant, set the synthetic invitee JWT claims and call trade_invite_claim(token_hash) here.
commit;
```

While A is sleeping (after the assertion returned), run in session B as a platform admin:

```sql
begin;
select public.trade_platform_set_feature('invitations', false);
commit;
```

Expected: B blocks until A commits; then B succeeds. A's admitted operation succeeds. Measure B's elapsed time and ensure it is at least the remaining sleep time (allow for network jitter).

## Shutdown first; later admission must fail

With the feature on, start B as platform admin and run:

```sql
begin;
select public.trade_platform_set_feature('invitations', false);
commit;
```

After B commits, in a separate session set verified synthetic invitee claims and call `trade_invite_claim(token_hash)` for another approved fixture. Expected: SQLSTATE `55000`, `trade feature is disabled`; no customer, order, reservation, or ledger rows are created.

Repeat both scenarios for `ordering` using `trade_order_reserve` and an isolated eligible synthetic product/customer. Assert transaction state and DB rows after each operation. Use only unique test fixtures and remove them afterward.

## Isolation levels

The admission RPCs run under the service's configured isolation level (normally `READ COMMITTED`). At `REPEATABLE READ`/`SERIALIZABLE`, an update that conflicts with a previously established snapshot may raise SQLSTATE `40001`; do not treat that as admission. Confirm caller behavior retries the whole transaction safely or surfaces a retryable error. No automatic retry is added by the gate.
