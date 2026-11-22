from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
SQL = (ROOT / 'supabase' / 'drafts' / '076_table_reservations.draft.sql').read_text()
PUBLIC = (ROOT / 'reserve.html').read_text()
ADMIN = (ROOT / 'reservations-admin.html').read_text()
WEB = (ROOT / 'web.html').read_text()
STORE_ADMIN = (ROOT / 'admin.html').read_text()


class ReservationsContractTests(unittest.TestCase):
    def test_safe_off_by_default_and_no_seeded_hours(self):
        self.assertRegex(SQL, r'enabled\s+boolean\s+not null default false')
        self.assertRegex(SQL, r'duration_minutes\s+integer\s+not null default 90')
        self.assertRegex(SQL, r'slot_interval_minutes\s+integer\s+not null default 30')
        self.assertRegex(SQL, r'minimum_notice_minutes\s+integer\s+not null default 120')
        self.assertRegex(SQL, r'days_ahead\s+integer\s+not null default 30')
        self.assertIn("default 'America/Sao_Paulo'", SQL)
        self.assertNotRegex(SQL, r'insert\s+into\s+public\.store_reservation_hours\s*\([^;]*values\s*\([^;]*true')
        self.assertIn('DRAFT ONLY — do not apply', SQL)

    def test_reservation_actor_foreign_keys_are_indexed(self):
        for index_name in ['store_reservation_settings_updated_by_idx', 'store_reservation_hours_updated_by_idx', 'store_table_reservations_handled_by_idx']:
            self.assertIn(f'create index if not exists {index_name}', SQL)

    def test_private_contact_data_and_admin_rls(self):
        self.assertIn('customer_name text not null', SQL)
        self.assertIn('customer_phone text not null', SQL)
        self.assertIn('revoke all on public.store_table_reservations from anon, authenticated', SQL)
        self.assertIn('grant select on public.store_table_reservations to authenticated', SQL)
        self.assertIn('using (public.is_store_admin(store_id))', SQL)
        self.assertIn('using (public.is_store_admin(store_id))', SQL)
        self.assertIn('get_public_reservation_slots', SQL)
        settings_fn = SQL.split('create or replace function public.get_public_reservation_settings', 1)[1].split('$fn$;', 1)[0]
        self.assertNotIn('customer_name', settings_fn)
        self.assertNotIn('customer_phone', settings_fn)

    def test_server_rechecks_and_serializes_requests(self):
        self.assertIn('pg_advisory_xact_lock', SQL)
        self.assertIn('for update;', SQL.lower())
        self.assertIn("r.status in ('pending','confirmed','arrived')", SQL)
        self.assertIn('r.slot_start < p_slot_start + make_interval(mins => v_duration)', SQL)
        self.assertIn("t.status='available'", SQL)
        self.assertIn("o.payment_status <> 'paid'", SQL)
        self.assertIn('slot_end > slot_start', SQL)
        self.assertIn('get_public_reservation_slots', PUBLIC)
        self.assertIn('create_public_table_reservation', PUBLIC)
        create_fn = SQL.split('create or replace function public.create_public_table_reservation', 1)[1].split('$fn$;', 1)[0]
        self.assertIn('v_local + make_interval(mins => v_duration) > v_local::date + v_close', create_fn)
        self.assertNotIn('v_local::time + make_interval(mins => v_duration)', create_fn)

    def test_no_unpaid_order_or_legacy_table_status_mutation(self):
        self.assertNotRegex(SQL, r'update\s+public\.store_tables\s+set\s+status')
        self.assertNotRegex(SQL, r'update\s+public\.orders\s+set')
        self.assertIn('guard_order_against_table_reservation', SQL)
        self.assertIn("r.status in ('pending','confirmed')", SQL)
        self.assertIn('an arrived booking can proceed through the existing order flow unchanged', SQL)

    def test_order_and_reservation_share_store_lock_without_lock_order_deadlock(self):
        lock_expr = 'pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(new.store_id::text,0))'
        early_lock_fn = SQL.split('create or replace function public.lock_order_store_for_table_reservation', 1)[1].split('$fn$;', 1)[0]
        guard_fn = SQL.split('create or replace function public.guard_order_against_table_reservation', 1)[1].split('$fn$;', 1)[0]
        reservation_fn = SQL.split('create or replace function public.create_public_table_reservation', 1)[1].split('$fn$;', 1)[0]
        self.assertIn(lock_expr, early_lock_fn)
        self.assertIn(lock_expr, guard_fn)
        self.assertIn('pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_store_id::text,0))', reservation_fn)
        status_fn = SQL.split('create or replace function public.set_store_table_reservation_status', 1)[1].split('$fn$;', 1)[0]
        store_lookup = status_fn.index('select r.store_id into v_store_id')
        advisory_lock = status_fn.index('perform pg_catalog.pg_advisory_xact_lock')
        row_lock = status_fn.index('for update of r')
        self.assertLess(store_lookup, advisory_lock)
        self.assertLess(advisory_lock, row_lock)
        self.assertNotIn('for update', status_fn[store_lookup:advisory_lock].lower())
        self.assertLess(SQL.index('create trigger aa_orders_reservation_store_lock'), SQL.index('create trigger zz_orders_reservation_conflict_guard'))
        self.assertIn('BEFORE orders_validate_service_mode can lock/update a', SQL)

    def test_transitions_are_merchant_only_and_limited(self):
        fn = SQL.split('create or replace function public.set_store_table_reservation_status',1)[1].split('$fn$;',1)[0]
        self.assertIn('public.is_store_admin(v_store_id)', fn)
        self.assertIn("v_status='pending' and p_new_status='confirmed'", fn)
        self.assertIn("v_status='pending' and p_new_status='declined'", fn)
        self.assertIn("v_status='confirmed' and p_new_status='arrived'", fn)
        self.assertIn('30 minutes', fn)
        self.assertIn('set_store_table_reservation_status', ADMIN)

    def test_admin_displays_slot_times_in_store_timezone(self):
        self.assertIn("timeZone:el('timezone').value||'America/Sao_Paulo'", ADMIN)
        self.assertIn('timeLabel(r.slot_end)', ADMIN)

    def test_customer_form_and_admin_map_are_real_rpc_integrations(self):
        for field in ['id="day"', 'id="party"', 'id="slot"', 'id="name"', 'id="phone"', 'id="notes"']:
            self.assertIn(field, PUBLIC)
        self.assertIn('store_table_reservations', ADMIN)
        self.assertIn('reservation_capacity', ADMIN)
        self.assertIn('set_store_table_reservation_status', ADMIN)
        self.assertIn('configure_store_reservation_settings', ADMIN)
        self.assertIn('configure_store_reservation_hours', ADMIN)
        self.assertIn('configure_store_reservation_table_capacity', ADMIN)
        self.assertIn('get_public_reservation_settings', WEB)
        self.assertIn('reservations-admin.html?loja=', STORE_ADMIN)

    def test_draft_is_not_applied_or_enabled_by_frontend_when_rpc_unavailable(self):
        self.assertIn('if(!reservationError&&reservationInfo&&reservationInfo.enabled)', WEB)
        self.assertIn('if(settingsError||!settings||!settings.enabled)', PUBLIC)

if __name__ == '__main__':
    unittest.main()
