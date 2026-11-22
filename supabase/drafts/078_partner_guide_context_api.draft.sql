-- DRAFT for isolated test only. Follow-up to 077_partner_profiles.draft.sql.
-- In the production flow, apply only after schema/policy review and approval.
alter table public.partner_profiles
  add column if not exists entry_contexts text[] not null default '{general}',
  add column if not exists welcome_featured boolean not null default false,
  add column if not exists welcome_feature_priority integer not null default 100,
  add column if not exists welcome_feature_note text not null default '';
do $$ begin
  if not exists (select 1 from pg_constraint where conrelid='public.partner_profiles'::regclass and conname='partner_profiles_entry_contexts_check') then
    alter table public.partner_profiles add constraint partner_profiles_entry_contexts_check check (cardinality(entry_contexts) between 1 and 10 and entry_contexts <@ array['general','table','restaurant','lodging','beach','camping','event']::text[]);
  end if;
  if not exists (select 1 from pg_constraint where conrelid='public.partner_profiles'::regclass and conname='partner_profiles_feature_note_length_check') then
    alter table public.partner_profiles add constraint partner_profiles_feature_note_length_check check (length(welcome_feature_note) <= 240);
  end if;
end $$;

-- Store admins may edit their own opt-in listing. Only Painel Mestre admins may
-- set/alter the central welcome feature fields.
create or replace function public.guard_partner_master_fields()
returns trigger language plpgsql security definer set search_path = ''
as 'begin
  if tg_op = ''INSERT'' then
    if (new.welcome_featured or new.welcome_feature_priority <> 100 or new.welcome_feature_note <> '''') and not public.is_platform_admin() then
      raise exception ''Only platform admins can curate welcome features'';
    end if;
  elsif (new.welcome_featured is distinct from old.welcome_featured or new.welcome_feature_priority is distinct from old.welcome_feature_priority or new.welcome_feature_note is distinct from old.welcome_feature_note) and not public.is_platform_admin() then
    raise exception ''Only platform admins can curate welcome features'';
  end if;
  return new;
end;';
drop trigger if exists partner_profiles_guard_master_fields on public.partner_profiles;
create trigger partner_profiles_guard_master_fields before insert or update on public.partner_profiles for each row execute function public.guard_partner_master_fields();

drop policy if exists partner_profiles_master_manage on public.partner_profiles;
create policy partner_profiles_master_manage on public.partner_profiles for all to authenticated using (public.is_platform_admin()) with check (public.is_platform_admin());
-- Remove any earlier broad table grant/policy; public access is through the RPC projection only.
revoke select on public.partner_profiles from public, anon;
drop policy if exists partner_profiles_public_read on public.partner_profiles;
revoke all on function public.is_partner_store_public(uuid) from public, anon, authenticated;

-- Filterable public API; callers receive a limited projection, never store IDs or contacts.
create or replace function public.get_public_partner_guide(p_place text default null, p_category text default null, p_group_size integer default null, p_max_price numeric default null, p_context text default null)
returns table(title text, category text, description text, city text, neighborhood text, min_price numeric, max_price numeric, capacity integer, cover_url text, catalog_url text, store_name text)
language sql stable security definer set search_path = ''
as 'select pp.title, pp.category, pp.description, pp.city, pp.neighborhood, pp.min_price, pp.max_price, pp.capacity, pp.cover_url, pp.catalog_url, s.name from public.partner_profiles pp join public.stores s on s.id = pp.store_id where pp.is_active is true and s.is_published is true and s.approval_status = ''approved'' and (nullif(btrim(p_place), '''') is null or pp.city ilike ''%'' || btrim(p_place) || ''%'' or pp.neighborhood ilike ''%'' || btrim(p_place) || ''%'') and (nullif(btrim(p_category), '''') is null or pp.category = btrim(p_category)) and (p_group_size is null or pp.capacity is not null and pp.capacity >= p_group_size) and (p_max_price is null or pp.min_price is not null and pp.min_price <= p_max_price) and (nullif(btrim(p_context), '''') is null or btrim(p_context) = any(pp.entry_contexts)) order by pp.city, pp.neighborhood, pp.category, pp.title';
revoke all on function public.get_public_partner_guide(text,text,integer,numeric,text) from public, anon, authenticated;
grant execute on function public.get_public_partner_guide(text,text,integer,numeric,text) to anon, authenticated;

-- Read only the Master-curated suggestion for a QR context. This function does not
-- verify that a real order completed; the real post-checkout hook is not implemented.
create or replace function public.get_featured_partner_for_entry(p_context text default 'general')
returns table(title text, category text, description text, city text, neighborhood text, min_price numeric, max_price numeric, capacity integer, cover_url text, catalog_url text, store_name text, master_note text)
language sql stable security definer set search_path = ''
as 'select pp.title, pp.category, pp.description, pp.city, pp.neighborhood, pp.min_price, pp.max_price, pp.capacity, pp.cover_url, pp.catalog_url, s.name, pp.welcome_feature_note from public.partner_profiles pp join public.stores s on s.id = pp.store_id where pp.is_active is true and pp.welcome_featured is true and s.is_published is true and s.approval_status = ''approved'' and btrim(p_context) = any(pp.entry_contexts) order by pp.welcome_feature_priority, pp.title limit 1';
revoke all on function public.get_featured_partner_for_entry(text) from public, anon, authenticated;
grant execute on function public.get_featured_partner_for_entry(text) to anon, authenticated;
