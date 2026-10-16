-- Migration 001: lojas, equipe, catálogo e promoções.
-- Pedidos públicos, tracking e Pix ficam para migrações futuras.

create table if not exists public.stores (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  slug text not null unique,
  owner_user_id uuid not null references auth.users(id) on delete restrict,
  phone text,
  logo_path text,
  banner_path text,
  promo_text text,
  is_published boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists public.store_members (
  store_id uuid not null references public.stores(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('owner','admin','kitchen','cashier')),
  created_at timestamptz not null default now(),
  primary key (store_id, user_id)
);

create or replace function public.is_store_member(p_store_id uuid)
returns boolean language sql stable security definer set search_path = ''
as 'select exists (select 1 from public.store_members m where m.store_id = p_store_id and m.user_id = auth.uid())';

create or replace function public.is_store_admin(p_store_id uuid)
returns boolean language sql stable security definer set search_path = ''
as 'select exists (select 1 from public.store_members m where m.store_id = p_store_id and m.user_id = auth.uid() and m.role in (''owner'', ''admin''))';

create or replace function public.add_store_creator_as_owner()
returns trigger language plpgsql security definer set search_path = ''
as 'begin
  insert into public.store_members(store_id, user_id, role)
  values (new.id, new.owner_user_id, ''owner'');
  return new;
end;';

create trigger trg_store_creator_owner
after insert on public.stores
for each row execute function public.add_store_creator_as_owner();

create table if not exists public.categories (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id) on delete cascade,
  name text not null,
  sort_order integer not null default 0,
  is_active boolean not null default true,
  unique (store_id, name),
  unique (store_id, id)
);

create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id) on delete cascade,
  category_id uuid,
  name text not null,
  description text not null default '',
  price numeric(10,2) not null check (price >= 0),
  weight_label text not null default '500 g',
  image_path text,
  is_available boolean not null default true,
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  unique (store_id, id),
  foreign key (store_id, category_id)
    references public.categories(store_id, id) on delete restrict
);

create table if not exists public.promotions (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id) on delete cascade,
  title text not null,
  description text not null default '',
  image_path text,
  starts_at timestamptz,
  ends_at timestamptz,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

alter table public.stores enable row level security;
alter table public.store_members enable row level security;
alter table public.categories enable row level security;
alter table public.products enable row level security;
alter table public.promotions enable row level security;

grant usage on schema public to anon, authenticated;
grant select, insert, update, delete on public.stores, public.store_members,
  public.categories, public.products, public.promotions to authenticated;

revoke all on function public.is_store_member(uuid) from public, anon;
revoke all on function public.is_store_admin(uuid) from public, anon;
revoke all on function public.add_store_creator_as_owner() from public, anon, authenticated;
grant execute on function public.is_store_member(uuid) to authenticated;
grant execute on function public.is_store_admin(uuid) to authenticated;

grant select (id, name, slug, phone, logo_path, banner_path, promo_text, is_published)
  on public.stores to anon;
grant select (id, store_id, name, sort_order, is_active)
  on public.categories to anon;
grant select (id, store_id, category_id, name, description, price, weight_label,
              image_path, is_available, sort_order)
  on public.products to anon;
grant select (id, store_id, title, description, image_path, starts_at, ends_at, is_active)
  on public.promotions to anon;

create policy stores_public_read on public.stores
for select to anon using (is_published);
create policy stores_member_read on public.stores
for select to authenticated using (public.is_store_member(id));
create policy stores_create_owner on public.stores
for insert to authenticated with check (owner_user_id = auth.uid());
create policy stores_admin_update on public.stores
for update to authenticated
using (public.is_store_admin(id))
with check (public.is_store_admin(id));

create policy members_read_store on public.store_members
for select to authenticated using (public.is_store_member(store_id));
create policy members_admin_manage on public.store_members
for all to authenticated
using (public.is_store_admin(store_id))
with check (public.is_store_admin(store_id));

create policy categories_public_read on public.categories
for select to anon
using (is_active and exists (select 1 from public.stores s where s.id = store_id and s.is_published));
create policy categories_member_read on public.categories
for select to authenticated using (public.is_store_member(store_id));
create policy categories_admin_manage on public.categories
for all to authenticated
using (public.is_store_admin(store_id))
with check (public.is_store_admin(store_id));

create policy products_public_read on public.products
for select to anon
using (is_available and exists (select 1 from public.stores s where s.id = store_id and s.is_published));
create policy products_member_read on public.products
for select to authenticated using (public.is_store_member(store_id));
create policy products_admin_manage on public.products
for all to authenticated
using (public.is_store_admin(store_id))
with check (public.is_store_admin(store_id));

create policy promotions_public_read on public.promotions
for select to anon
using (
  is_active
  and (starts_at is null or starts_at <= now())
  and (ends_at is null or ends_at >= now())
  and exists (select 1 from public.stores s where s.id = store_id and s.is_published)
);
create policy promotions_member_read on public.promotions
for select to authenticated using (public.is_store_member(store_id));
create policy promotions_admin_manage on public.promotions
for all to authenticated
using (public.is_store_admin(store_id))
with check (public.is_store_admin(store_id));
