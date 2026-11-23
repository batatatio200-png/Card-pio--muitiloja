-- Draft foundation: salon/barber service catalog and weekly schedule.
-- No public booking endpoints are introduced in this phase.

create table if not exists public.store_salon_settings (
  store_id uuid primary key references public.stores(id) on delete cascade,
  timezone text not null default 'America/Sao_Paulo',
  minimum_notice_minutes integer not null default 120 check (minimum_notice_minutes between 0 and 10080),
  days_ahead integer not null default 30 check (days_ahead between 1 and 90),
  slot_interval_minutes integer not null default 15 check (slot_interval_minutes between 5 and 120),
  updated_at timestamptz not null default now()
);

create table if not exists public.store_salon_services (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 100),
  description text,
  duration_minutes integer not null check (duration_minutes between 5 and 480),
  price_cents integer check (price_cents is null or price_cents >= 0),
  deposit_cents integer check (deposit_cents is null or deposit_cents >= 0),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (id, store_id),
  check (price_cents is null or deposit_cents is null or deposit_cents <= price_cents)
);
create index if not exists store_salon_services_store_active_idx
  on public.store_salon_services(store_id, is_active, name);

create table if not exists public.store_salon_hours (
  store_id uuid not null references public.stores(id) on delete cascade,
  weekday_iso smallint not null check (weekday_iso between 1 and 7),
  is_open boolean not null default false,
  opens_at time,
  closes_at time,
  updated_at timestamptz not null default now(),
  primary key (store_id, weekday_iso),
  check ((is_open and opens_at is not null and closes_at is not null and closes_at > opens_at)
      or (not is_open and opens_at is null and closes_at is null))
);

alter table public.store_salon_settings enable row level security;
alter table public.store_salon_services enable row level security;
alter table public.store_salon_hours enable row level security;
revoke all on public.store_salon_settings, public.store_salon_services, public.store_salon_hours from public, anon, authenticated;

-- No direct table writes; the authenticated store manager uses guarded RPCs.
drop policy if exists store_salon_settings_admin_read on public.store_salon_settings;
create policy store_salon_settings_admin_read on public.store_salon_settings
  for select to authenticated using (public.is_store_admin(store_id));
drop policy if exists store_salon_services_admin_read on public.store_salon_services;
create policy store_salon_services_admin_read on public.store_salon_services
  for select to authenticated using (public.is_store_admin(store_id));
drop policy if exists store_salon_hours_admin_read on public.store_salon_hours;
create policy store_salon_hours_admin_read on public.store_salon_hours
  for select to authenticated using (public.is_store_admin(store_id));
grant select on public.store_salon_settings, public.store_salon_services, public.store_salon_hours to authenticated;

create or replace function public.salon_admin_get_setup(p_store_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_result jsonb;
begin
  if auth.uid() is null or not public.is_store_admin(p_store_id) or not exists (select 1 from public.stores where id=p_store_id and business_model in ('salon','catalog_appointments')) then
    raise exception 'Acesso restrito ao administrador de uma loja com serviços e agenda.';
  end if;
  select jsonb_build_object(
    'settings', coalesce((select to_jsonb(s) from public.store_salon_settings s where s.store_id=p_store_id),
      jsonb_build_object('timezone','America/Sao_Paulo','minimum_notice_minutes',120,'days_ahead',30,'slot_interval_minutes',15)),
    'services', coalesce((select jsonb_agg(to_jsonb(v) order by v.name) from public.store_salon_services v where v.store_id=p_store_id),'[]'::jsonb),
    'hours', coalesce((select jsonb_agg(to_jsonb(h) order by h.weekday_iso) from public.store_salon_hours h where h.store_id=p_store_id),'[]'::jsonb)
  ) into v_result;
  return v_result;
end; $$;

create or replace function public.salon_admin_save_settings(
  p_store_id uuid,p_timezone text,p_minimum_notice_minutes integer,p_days_ahead integer,p_slot_interval_minutes integer
)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or not public.is_store_admin(p_store_id) or not exists (select 1 from public.stores where id=p_store_id and business_model in ('salon','catalog_appointments')) then raise exception 'Acesso restrito ao administrador de uma loja com serviços e agenda.'; end if;
  if p_timezone is null or not exists(select 1 from pg_catalog.pg_timezone_names where name=p_timezone)
     or p_minimum_notice_minutes not between 0 and 10080
     or p_days_ahead not between 1 and 90
     or p_slot_interval_minutes not between 5 and 120 then
    raise exception 'Configuração de agenda inválida.';
  end if;
  insert into public.store_salon_settings(store_id,timezone,minimum_notice_minutes,days_ahead,slot_interval_minutes,updated_at)
  values(p_store_id,p_timezone,p_minimum_notice_minutes,p_days_ahead,p_slot_interval_minutes,now())
  on conflict(store_id) do update set timezone=excluded.timezone,minimum_notice_minutes=excluded.minimum_notice_minutes,
    days_ahead=excluded.days_ahead,slot_interval_minutes=excluded.slot_interval_minutes,updated_at=now();
  return jsonb_build_object('saved',true);
end; $$;

create or replace function public.salon_admin_save_hours(
  p_store_id uuid,p_weekday_iso smallint,p_is_open boolean,p_opens_at time,p_closes_at time
)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or not public.is_store_admin(p_store_id) or not exists (select 1 from public.stores where id=p_store_id and business_model in ('salon','catalog_appointments')) then raise exception 'Acesso restrito ao administrador de uma loja com serviços e agenda.'; end if;
  if p_weekday_iso not between 1 and 7 or (p_is_open and (p_opens_at is null or p_closes_at is null or p_closes_at <= p_opens_at)) then
    raise exception 'Informe um período válido no mesmo dia; horários que atravessam a meia-noite não são aceitos.';
  end if;
  insert into public.store_salon_hours(store_id,weekday_iso,is_open,opens_at,closes_at,updated_at)
  values(p_store_id,p_weekday_iso,p_is_open,case when p_is_open then p_opens_at end,case when p_is_open then p_closes_at end,now())
  on conflict(store_id,weekday_iso) do update set is_open=excluded.is_open,opens_at=excluded.opens_at,closes_at=excluded.closes_at,updated_at=now();
  return jsonb_build_object('saved',true);
end; $$;

create or replace function public.salon_admin_save_service(
  p_store_id uuid,p_service_id uuid,p_name text,p_description text,p_duration_minutes integer,
  p_price_cents integer,p_deposit_cents integer,p_is_active boolean
)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  if auth.uid() is null or not public.is_store_admin(p_store_id) or not exists (select 1 from public.stores where id=p_store_id and business_model in ('salon','catalog_appointments')) then raise exception 'Acesso restrito ao administrador de uma loja com serviços e agenda.'; end if;
  if p_name is null or length(trim(p_name)) not between 1 and 100
     or p_duration_minutes not between 5 and 480
     or (p_price_cents is not null and p_price_cents < 0)
     or (p_deposit_cents is not null and p_deposit_cents < 0)
     or (p_price_cents is not null and p_deposit_cents is not null and p_deposit_cents > p_price_cents)
     or length(coalesce(p_description,'')) > 1000 then raise exception 'Dados do serviço inválidos.'; end if;
  if p_service_id is null then
    insert into public.store_salon_services(store_id,name,description,duration_minutes,price_cents,deposit_cents,is_active)
    values(p_store_id,trim(p_name),nullif(trim(coalesce(p_description,'')),''),p_duration_minutes,p_price_cents,p_deposit_cents,coalesce(p_is_active,true)) returning id into v_id;
  else
    update public.store_salon_services set name=trim(p_name),description=nullif(trim(coalesce(p_description,'')),''),
      duration_minutes=p_duration_minutes,price_cents=p_price_cents,deposit_cents=p_deposit_cents,
      is_active=coalesce(p_is_active,false),updated_at=now()
      where id=p_service_id and store_id=p_store_id returning id into v_id;
    if v_id is null then raise exception 'Serviço não encontrado nesta loja.'; end if;
  end if;
  return v_id;
end; $$;

create or replace function public.salon_admin_set_service_active(p_store_id uuid,p_service_id uuid,p_is_active boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or not public.is_store_admin(p_store_id) or not exists (select 1 from public.stores where id=p_store_id and business_model in ('salon','catalog_appointments')) then raise exception 'Acesso restrito ao administrador de uma loja com serviços e agenda.'; end if;
  update public.store_salon_services set is_active=p_is_active,updated_at=now() where id=p_service_id and store_id=p_store_id;
  if not found then raise exception 'Serviço não encontrado nesta loja.'; end if;
  return jsonb_build_object('saved',true);
end; $$;

revoke all on function public.salon_admin_get_setup(uuid) from public,anon;
revoke all on function public.salon_admin_save_settings(uuid,text,integer,integer,integer) from public,anon;
revoke all on function public.salon_admin_save_hours(uuid,smallint,boolean,time,time) from public,anon;
revoke all on function public.salon_admin_save_service(uuid,uuid,text,text,integer,integer,integer,boolean) from public,anon;
revoke all on function public.salon_admin_set_service_active(uuid,uuid,boolean) from public,anon;
grant execute on function public.salon_admin_get_setup(uuid) to authenticated;
grant execute on function public.salon_admin_save_settings(uuid,text,integer,integer,integer) to authenticated;
grant execute on function public.salon_admin_save_hours(uuid,smallint,boolean,time,time) to authenticated;
grant execute on function public.salon_admin_save_service(uuid,uuid,text,text,integer,integer,integer,boolean) to authenticated;
grant execute on function public.salon_admin_set_service_active(uuid,uuid,boolean) to authenticated;
