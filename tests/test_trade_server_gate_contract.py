import pathlib
import unittest
ROOT=pathlib.Path(__file__).resolve().parents[1]
SQL=(ROOT/'supabase/drafts/076_trade_server_feature_gate.draft.sql').read_text().lower()
class GateContract(unittest.TestCase):
 def test_closed_by_default_and_no_client_table_access(self):
  self.assertIn('invitations_enabled boolean not null default false',SQL)
  self.assertIn('ordering_enabled boolean not null default false',SQL)
  self.assertIn('revoke all on table public.trade_platform_controls from public, anon, authenticated',SQL)
 def test_only_platform_admin_can_change_gate(self):
  f=SQL.split('create or replace function public.trade_platform_set_feature',1)[1].split('$$;',1)[0]
  self.assertIn('public.is_platform_admin()',f)
  self.assertIn('auth.uid() is null',f)
 def test_order_and_invite_rows_are_server_gated(self):
  self.assertIn('before insert on public.store_trade_orders',SQL)
  self.assertIn('before insert or update of status on public.store_trade_invites',SQL)
  self.assertIn("when 'ordering' then c.ordering_enabled",SQL)
  self.assertIn("when 'invitations' then c.invitations_enabled",SQL)
 def test_no_client_supplied_guc_or_metadata_gate(self):
  self.assertNotIn('current_setting(',SQL)
  self.assertNotIn('auth.jwt()',SQL)
 def test_product_compatibility_fails_closed(self):
  compat=(ROOT/'supabase/drafts/078_trade_sale_type_compat.draft.sql').read_text().lower()
  self.assertIn("sale_type in ('unit','weight')",compat)
  self.assertIn('else null',compat)
  self.assertIn('trade_sale_type',compat)
  sync=compat.split('create or replace function public.trade_sync_sale_type_marker',1)[1].split('$$;',1)[0]
  self.assertIn("if v_row ? 'sale_type'",sync)
  self.assertIn("new.trade_sale_type := case",sync)
  self.assertIn("else null",sync)
if __name__=='__main__':unittest.main()
