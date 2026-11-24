-- Eu Tô Na Praia wristband MVP foundation (DRAFT ONLY).
-- Do not apply to production/shared Supabase. Requires existing MultiLoja public.stores,
-- public.store_members, auth.uid(), and pgcrypto in schema extensions.
-- Review against current tenant/licensing and consent model before any deployment.

begin;

create schema if not exists wristband_private;
revoke all on schema wristband_private from public, anon, authenticated;

create table wristband_private.guardian_accounts (
  user_id uuid primary key references auth.users(id) on delete cascade,
  store_id uuid not null references public.stores(id) on delete restrict,
  guardian_name text not null check (char_length(btrim(guardian_name)) between 1 and 80),
  guardian_phone text not null check (guardian_phone ~ '^\+?[0-9 ()-]{7,24}$'),
  show_first_name boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (store_id, user_id)
);

create table wristband_private.child_profiles (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null,
  guardian_user_id uuid not null,
  child_display_name text not null check (char_length(btrim(child_display_name)) between 1 and 60),
  manual_meeting_point text not null check (char_length(btrim(manual_meeting_point)) between 1 and 120),
  show_child_name boolean not null default false,
  show_meeting_point boolean not null default false,
  qr_token_sha256 bytea unique,
  qr_active boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  foreign key (store_id, guardian_user_id)
    references wristband_private.guardian_accounts(store_id, user_id) on delete cascade,
  check ((qr_active and qr_token_sha256 is not null) or (not qr_active and qr_token_sha256 is null))
);
create index child_profiles_guardian_idx
  on wristband_private.child_profiles(guardian_user_id, created_at);

-- Single mutable rate bucket per profile; request-level/IP limits still belong at Edge/WAF.
create table wristband_private.qr_rate_bucket (
  profile_id uuid primary key references wristband_private.child_profiles(id) on delete cascade,
  minute_bucket timestamptz not null,
  hits integer not null check (hits >= 0)
);

alter table wristband_private.guardian_accounts enable row level security;
alter table wristband_private.guardian_accounts force row level security;
alter table wristband_private.child_profiles enable row level security;
alter table wristband_private.child_profiles force row level security;
alter table wristband_private.qr_rate_bucket enable row level security;
alter table wristband_private.qr_rate_bucket force row level security;
-- Intentionally no client policies and no direct table privileges. Access only via audited RPCs.
revoke all on all tables in schema wristband_private from public, anon, authenticated;

create or replace function wristband_private.can_manage_store(p_store_id uuid)
returns boolean language sql stable security definer
set search_path = pg_catalog, public, auth
as $$
  select auth.uid() is not null and exists (
    select 1 from public.store_members sm
    where sm.store_id = p_store_id and sm.user_id = auth.uid()
      and sm.role in ('owner','admin')
  );
$$;
revoke all on function wristband_private.can_manage_store(uuid) from public, anon, authenticated;

-- Guardian phone stays in the private schema and is never returned by a public RPC.
create or replace function public.wristband_save_guardian(
  p_store_id uuid, p_guardian_name text, p_guardian_phone text, p_show_first_name boolean default false
) returns void language plpgsql security definer
set search_path = pg_catalog, public, wristband_private, auth
as $$
begin
  if auth.uid() is null or not wristband_private.can_manage_store(p_store_id) then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  if p_guardian_name is null or char_length(btrim(p_guardian_name)) not between 1 and 80
     or p_guardian_phone is null or p_guardian_phone !~ '^\+?[0-9 ()-]{7,24}$' then
    raise exception 'invalid guardian details' using errcode = '22023';
  end if;
  insert into wristband_private.guardian_accounts(user_id, store_id, guardian_name, guardian_phone, show_first_name)
  values (auth.uid(), p_store_id, btrim(p_guardian_name), btrim(p_guardian_phone), coalesce(p_show_first_name,false))
  on conflict (user_id) do update set
    guardian_name = excluded.guardian_name, guardian_phone = excluded.guardian_phone,
    show_first_name = excluded.show_first_name, updated_at = now()
  where wristband_private.guardian_accounts.store_id = excluded.store_id;
  if not found then raise exception 'store cannot be changed for this account' using errcode = '42501'; end if;
end;
$$;

-- At most two profiles per authenticated account. Row lock serializes concurrent creates.
-- The raw 256-bit QR secret is returned once; only SHA-256 is persisted.
create or replace function public.wristband_create_profile(
  p_child_name text, p_manual_point text,
  p_show_child_name boolean default false, p_show_manual_point boolean default false
) returns table(profile_id uuid, qr_secret text)
language plpgsql security definer
set search_path = pg_catalog, wristband_private, public, auth, extensions
as $$
declare v_store_id uuid; v_secret text; v_id uuid;
begin
  if auth.uid() is null then raise exception 'authentication required' using errcode = '42501'; end if;
  if p_child_name is null or char_length(btrim(p_child_name)) not between 1 and 60
     or p_manual_point is null or char_length(btrim(p_manual_point)) not between 1 and 120 then
    raise exception 'invalid profile fields' using errcode = '22023';
  end if;
  select ga.store_id into v_store_id from wristband_private.guardian_accounts ga
   where ga.user_id = auth.uid() for update;
  if v_store_id is null then raise exception 'guardian account not configured' using errcode = '42501'; end if;
  if (select count(*) from wristband_private.child_profiles cp where cp.guardian_user_id = auth.uid()) >= 2 then
    raise exception 'maximum of two child profiles reached' using errcode = '23514';
  end if;
  v_secret := encode(extensions.gen_random_bytes(32), 'hex');
  insert into wristband_private.child_profiles(
    store_id, guardian_user_id, child_display_name, manual_meeting_point,
    show_child_name, show_meeting_point, qr_token_sha256, qr_active
  ) values (
    v_store_id, auth.uid(), btrim(p_child_name), btrim(p_manual_point),
    coalesce(p_show_child_name,false), coalesce(p_show_manual_point,false),
    extensions.digest(convert_to(v_secret,'UTF8'),'sha256'), true
  ) returning id into v_id;
  return query select v_id, v_secret;
end;
$$;

create or replace function public.wristband_list_profiles()
returns table(profile_id uuid, child_name text, manual_point text, show_child boolean,
  show_point boolean, qr_active boolean, created_at timestamptz)
language sql stable security definer
set search_path = pg_catalog, wristband_private, auth
as $$
  select cp.id, cp.child_display_name, cp.manual_meeting_point, cp.show_child_name,
         cp.show_meeting_point, cp.qr_active, cp.created_at
  from wristband_private.child_profiles cp
  where cp.guardian_user_id = auth.uid()
  order by cp.created_at;
$$;

create or replace function public.wristband_update_profile(
  p_profile_id uuid, p_child_name text, p_manual_point text,
  p_show_child_name boolean, p_show_manual_point boolean
) returns boolean language plpgsql security definer
set search_path = pg_catalog, wristband_private, auth
as $$
begin
  if auth.uid() is null then raise exception 'authentication required' using errcode = '42501'; end if;
  if p_child_name is null or char_length(btrim(p_child_name)) not between 1 and 60
     or p_manual_point is null or char_length(btrim(p_manual_point)) not between 1 and 120 then
    raise exception 'invalid profile fields' using errcode = '22023';
  end if;
  update wristband_private.child_profiles set child_display_name=btrim(p_child_name),
    manual_meeting_point=btrim(p_manual_point), show_child_name=coalesce(p_show_child_name,false),
    show_meeting_point=coalesce(p_show_manual_point,false), updated_at=now()
  where id=p_profile_id and guardian_user_id=auth.uid();
  return found;
end;
$$;

create or replace function public.wristband_rotate_qr(p_profile_id uuid)
returns text language plpgsql security definer
set search_path = pg_catalog, wristband_private, auth, extensions
as $$
declare v_secret text;
begin
  if auth.uid() is null then raise exception 'authentication required' using errcode = '42501'; end if;
  v_secret := encode(extensions.gen_random_bytes(32), 'hex');
  update wristband_private.child_profiles set
    qr_token_sha256=extensions.digest(convert_to(v_secret,'UTF8'),'sha256'), qr_active=true, updated_at=now()
  where id=p_profile_id and guardian_user_id=auth.uid();
  if not found then return null; end if;
  return v_secret;
end;
$$;

create or replace function public.wristband_revoke_qr(p_profile_id uuid)
returns boolean language plpgsql security definer
set search_path = pg_catalog, wristband_private, auth
as $$
begin
  if auth.uid() is null then raise exception 'authentication required' using errcode = '42501'; end if;
  update wristband_private.child_profiles set qr_token_sha256=null, qr_active=false, updated_at=now()
    where id=p_profile_id and guardian_user_id=auth.uid();
  return found;
end;
$$;

-- Public QR lookup returns only the opt-in name/point and optional first name; never the phone.
-- A replacement/link proxy for calls is deliberately NOT implemented here.
create or replace function public.wristband_resolve_qr(p_qr_secret text)
returns table(store_name text, child_name text, meeting_point text, guardian_first_name text)
language plpgsql security definer
set search_path = pg_catalog, wristband_private, public, extensions
as $$
declare v_profile_id uuid; v_hits integer; v_bucket timestamptz := date_trunc('minute', clock_timestamp());
begin
  if p_qr_secret is null or p_qr_secret !~ '^[0-9a-f]{64}$' then return; end if;
  select cp.id into v_profile_id from wristband_private.child_profiles cp
   where cp.qr_active and cp.qr_token_sha256=extensions.digest(convert_to(p_qr_secret,'UTF8'),'sha256');
  if v_profile_id is null then return; end if;
  insert into wristband_private.qr_rate_bucket(profile_id,minute_bucket,hits)
    values(v_profile_id,v_bucket,1)
  on conflict(profile_id) do update set
    minute_bucket=excluded.minute_bucket,
    hits=case when wristband_private.qr_rate_bucket.minute_bucket=excluded.minute_bucket
      then wristband_private.qr_rate_bucket.hits+1 else 1 end
  returning hits into v_hits;
  if v_hits > 30 then return; end if;
  return query
    select s.name,
      case when cp.show_child_name then cp.child_display_name else null end,
      case when cp.show_meeting_point then cp.manual_meeting_point else null end,
      case when ga.show_first_name then split_part(ga.guardian_name,' ',1) else null end
    from wristband_private.child_profiles cp
    join wristband_private.guardian_accounts ga on ga.user_id=cp.guardian_user_id
    join public.stores s on s.id=cp.store_id
    where cp.id=v_profile_id and cp.qr_active and s.is_published and s.approval_status='approved';
end;
$$;

revoke all on function public.wristband_save_guardian(uuid,text,text,boolean) from public, anon, authenticated;
revoke all on function public.wristband_create_profile(text,text,boolean,boolean) from public, anon, authenticated;
revoke all on function public.wristband_list_profiles() from public, anon, authenticated;
revoke all on function public.wristband_update_profile(uuid,text,text,boolean,boolean) from public, anon, authenticated;
revoke all on function public.wristband_rotate_qr(uuid) from public, anon, authenticated;
revoke all on function public.wristband_revoke_qr(uuid) from public, anon, authenticated;
revoke all on function public.wristband_resolve_qr(text) from public, anon, authenticated;
grant execute on function public.wristband_save_guardian(uuid,text,text,boolean) to authenticated;
grant execute on function public.wristband_create_profile(text,text,boolean,boolean) to authenticated;
grant execute on function public.wristband_list_profiles() to authenticated;
grant execute on function public.wristband_update_profile(uuid,text,text,boolean,boolean) to authenticated;
grant execute on function public.wristband_rotate_qr(uuid) to authenticated;
grant execute on function public.wristband_revoke_qr(uuid) to authenticated;
grant execute on function public.wristband_resolve_qr(text) to anon, authenticated;

commit;
