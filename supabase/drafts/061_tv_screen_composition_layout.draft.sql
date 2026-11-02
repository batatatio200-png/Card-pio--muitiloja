-- DRAFT ONLY — not applied. Per-terminal layout storage proposal for TV composition.
-- Validate this policy design on a disposable test project/branch before adoption.
create table if not exists public.customer_tv_screen_layouts (
  screen_id uuid primary key references public.customer_tv_screens(id) on delete cascade,
  layout_version smallint not null default 1 check (layout_version = 1),
  layout jsonb not null default '{"version":1,"modules":[]}'::jsonb,
  updated_at timestamptz not null default now(),
  constraint customer_tv_screen_layouts_shape check (
    jsonb_typeof(layout) = 'object'
    and layout ->> 'version' = '1'
    and jsonb_typeof(layout -> 'modules') = 'array'
    and jsonb_array_length(layout -> 'modules') <= 30
    and octet_length(layout::text) <= 65536
  )
);

alter table public.customer_tv_screen_layouts enable row level security;
revoke all on public.customer_tv_screen_layouts from anon, authenticated;
grant select on public.customer_tv_screen_layouts to anon, authenticated;
grant insert, update, delete on public.customer_tv_screen_layouts to authenticated;

create policy customer_tv_screen_layouts_admin_read
  on public.customer_tv_screen_layouts for select to authenticated
  using (public.customer_can_manage_tv_screen(screen_id));
create policy customer_tv_screen_layouts_admin_insert
  on public.customer_tv_screen_layouts for insert to authenticated
  with check (public.customer_can_manage_tv_screen(screen_id));
create policy customer_tv_screen_layouts_admin_update
  on public.customer_tv_screen_layouts for update to authenticated
  using (public.customer_can_manage_tv_screen(screen_id))
  with check (public.customer_can_manage_tv_screen(screen_id));
create policy customer_tv_screen_layouts_admin_delete
  on public.customer_tv_screen_layouts for delete to authenticated
  using (public.customer_can_manage_tv_screen(screen_id));
create policy customer_tv_screen_layouts_player_read
  on public.customer_tv_screen_layouts for select to anon, authenticated
  using (public.customer_tv_screen_is_public(screen_id));

comment on table public.customer_tv_screen_layouts is
  'Optional custom composition for a licensed TV screen. Not active until ADM/player integration is released.';
