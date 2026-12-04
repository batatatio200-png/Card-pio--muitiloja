-- DRAFT ONLY — do not apply to production.
-- Prerequisite: migrations 001_core.sql and 005_platform_onboarding.sql.
-- The guide is opt-in: a profile is public only while active, published,
-- and its store is approved. No customer data or reservation inventory here.

create table if not exists public.partner_profiles (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null unique references public.stores(id) on delete cascade,
  category text not null check (category in (
    'hospedagem', 'camping', 'barraca', 'beleza', 'lazer', 'mesa', 'outro'
  )),
  title text not null check (length(trim(title)) between 1 and 100),
  description text not null default '' check (length(description) <= 1000),
  city text not null check (length(trim(city)) between 1 and 100),
  neighborhood text not null default '' check (length(neighborhood) <= 100),
  min_price numeric(10,2) check (min_price is null or min_price >= 0),
  max_price numeric(10,2) check (max_price is null or max_price >= 0),
  capacity integer check (capacity is null or capacity between 1 and 10000),
  cover_url text check (cover_url is null or cover_url ~ '^https://'),
  is_active boolean not null default false,
  created_at timestamptz not null default now(),
  constraint partner_profiles_price_range_check
    check (min_price is null or max_price is null or max_price >= min_price)
);

create index if not exists partner_profiles_public_filter_idx
  on public.partner_profiles (category, city, neighborhood, min_price, capacity)
  where is_active;

alter table public.partner_profiles enable row level security;

-- A narrowly scoped SECURITY DEFINER predicate avoids granting anonymous users
-- direct SELECT permission to stores.approval_status.
create or replace function public.is_partner_store_public(p_store_id uuid)
returns boolean
language sql stable security definer set search_path = ''
as 'select exists (
  select 1 from public.stores s
  where s.id = p_store_id
    and s.is_published = true
    and s.approval_status = ''approved''
)';
revoke all on function public.is_partner_store_public(uuid) from public, anon;
grant execute on function public.is_partner_store_public(uuid) to anon, authenticated;

-- Re-create only the policies owned by this draft; unrelated storefront_cards policies remain untouched.
drop policy if exists partner_profiles_public_read on public.partner_profiles;
drop policy if exists partner_profiles_member_read on public.partner_profiles;
drop policy if exists partner_profiles_admin_manage on public.partner_profiles;

create policy partner_profiles_public_read on public.partner_profiles
for select to anon, authenticated
using (
  is_active
  and public.is_partner_store_public(store_id)
);

create policy partner_profiles_member_read on public.partner_profiles
for select to authenticated
using (public.is_store_member(store_id));

create policy partner_profiles_admin_manage on public.partner_profiles
for all to authenticated
using (
  public.is_store_admin(store_id)
  and exists (
    select 1 from public.stores s
    where s.id = partner_profiles.store_id and s.approval_status = 'approved'
  )
)
with check (
  public.is_store_admin(store_id)
  and exists (
    select 1 from public.stores s
    where s.id = partner_profiles.store_id and s.approval_status = 'approved'
  )
);

grant select on public.partner_profiles to anon, authenticated;
grant insert, update, delete on public.partner_profiles to authenticated;
