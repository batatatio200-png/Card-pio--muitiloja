from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
context = (ROOT / '062_partner_guide_context.sql').read_text()
location = (ROOT / 'supabase/drafts/077_partner_location_proximity.draft.sql').read_text()

# Canonical 062 must be ordered after 061, additive, and strict about drift.
assert '061 partner_profiles' in context and '$preflight$' in context
assert context.index('DO $preflight$') < context.index('ALTER TABLE public.partner_profiles')
assert not re.search(r'\b(?:ADD\s+COLUMN|CREATE\s+(?:TABLE|INDEX|FUNCTION))\s+IF\s+NOT\s+EXISTS\b|\bDROP\s+(?:POLICY|TRIGGER|FUNCTION|TABLE|INDEX)\b|CREATE\s+OR\s+REPLACE', context, re.I)
for field in ('entry_contexts', 'welcome_featured', 'welcome_feature_priority', 'welcome_feature_note'):
    assert field in context
for allowed in ("'general'", "'table'", "'restaurant'", "'lodging'", "'beach'", "'camping'", "'event'"):
    assert allowed in context
assert 'cardinality(entry_contexts) BETWEEN 1 AND 10' in context
assert 'length(welcome_feature_note) <= 240' in context
assert 'public.is_platform_admin()' in context
assert 'CREATE POLICY partner_profiles_master_manage' in context
assert 'REVOKE SELECT ON public.partner_profiles FROM PUBLIC, anon' in context
assert 'GRANT EXECUTE ON FUNCTION public.get_public_partner_guide(text,text,integer,numeric,text) TO anon, authenticated' in context
assert 'GRANT EXECUTE ON FUNCTION public.get_featured_partner_for_entry(text) TO anon, authenticated' in context
assert 'owner_user_id' not in context and 'store_id uuid,' not in context

# Keep both public-guide signatures routable by exact arity. The legacy 4-arg
# signature is not recreated; the 5-arg context overload must have no defaults.
five = context[context.index('CREATE FUNCTION public.get_public_partner_guide('):]
five = five[:five.index('RETURNS TABLE')]
assert 'p_context text\n)' in five
assert 'DEFAULT' not in five
assert 'legacy four-argument function from 061 intact' in context

# 077 is downstream of 062, checks its exact contract, and fails on drift instead
# of accepting pre-existing tables/columns or deleting named policies/triggers.
assert '062 partner_profiles contract' in location
assert 'entry_contexts' in location and 'welcome_featured' in location
assert 'partner_profiles_location_approval_status_check' in location
assert 'p_context text\n)' in location
location_five = location[location.index('CREATE OR REPLACE FUNCTION public.get_public_partner_guide(', location.index('CREATE OR REPLACE FUNCTION public.get_public_partner_guide(') + 1):]
location_five = location_five[:location_five.index('RETURNS TABLE')]
assert 'DEFAULT' not in location_five
assert not re.search(r'CREATE\s+TABLE\s+IF\s+NOT\s+EXISTS|ADD\s+COLUMN\s+IF\s+NOT\s+EXISTS|CREATE\s+INDEX\s+IF\s+NOT\s+EXISTS|DROP\s+(?:POLICY|TRIGGER|FUNCTION|TABLE|INDEX)', location, re.I)
assert 'CREATE TABLE public.store_locations' in location
assert 'CREATE TABLE public.store_qr_origins' in location
assert 'CREATE TABLE public.external_partner_profiles' in location
assert 'REVOKE ALL ON public.store_locations FROM PUBLIC, anon, authenticated' in location
assert 'REVOKE ALL ON public.store_qr_origins FROM PUBLIC, anon, authenticated' in location
assert 'CREATE POLICY external_partner_profiles_owner_read' in location
print('partner-guide context migration source contract checks passed')
