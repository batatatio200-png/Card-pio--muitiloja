-- DRAFT ONLY — do not apply to production until the user approves this exact migration.
-- Table reservations (stage 1): opt-in settings, private customer requests,
-- server-validated availability and merchant-only state transitions.
-- Does not change stores' existing table-service flags, orders, or table status.

begin;

alter table public.store_tables
  add column if not exists reservation_capacity integer not null default 4;
alter table public.store_tables
  drop constraint if exists store_tables_reservation_capacity_check;
alter table public.store_tables
  add constraint store_tables_reservation_capacity_check
  check (reservation_capacity between 1 and 20);

create table if not exists public.store_reservation_settings (
  store_id uuid primary key references public.stores(id) on delete cascade,
  enabled boolean not null default false,
  duration_minutes integer not null default 90 check (duration_minutes between 30 and 240),
  slot_interval_minutes integer not null default 30 check (slot_interval_minutes between 15 and 120),
  minimum_notice_minutes integer not null default 120 check (minimum_notice_minutes between 0 and 10080),
  days_ahead integer not null default 30 check (days_ahead between 1 and 90),
  timezone text not null default 'America/Sao_Paulo',
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id)
);

create table if not exists public.store_reservation_hours (
  store_id uuid not null references public.stores(id) on delete cascade,
  weekday_iso integer not null check (weekday_iso between 1 and 7),
  is_open boolean not null default false,
  opens_at time,
  closes_at time,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id),
  primary key (store_id, weekday_iso),
  check ((is_open and opens_at is not null and closes_at is not null and closes_at > opens_at)
      or (not is_open and opens_at is null and closes_at is null))
);

create table if not exists public.store_table_reservations (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id) on delete cascade,
  table_id uuid not null,
  slot_start timestamptz not null,
  slot_end timestamptz not null,
  party_size integer not null check (party_size between 1 and 20),
  customer_name text not null check (length(btrim(customer_name)) between 1 and 100),
  customer_phone text not null check (length(btrim(customer_phone)) between 7 and 30),
  customer_notes text check (customer_notes is null or length(customer_notes) <= 500),
  status text not null default 'pending'
    check (status in ('pending','confirmed','declined','arrived')),
  created_at timestamptz not null default now(),
  handled_at timestamptz,
  handled_by uuid references auth.users(id),
  arrived_at timestamptz,
  foreign key (store_id, table_id)
    references public.store_tables(store_id, id) on delete restrict,
  check (slot_end > slot_start),
  unique (store_id, id)
);

create index if not exists store_table_reservations_lookup_idx
  on public.store_table_reservations(store_id, slot_start, status);
create index if not exists store_table_reservations_table_time_idx
  on public.store_table_reservations(store_id, table_id, slot_start, slot_end)
  where status in ('pending','confirmed','arrived');
-- Cover the nullable actor foreign keys as well as the reservation lookup paths.
create index if not exists store_reservation_settings_updated_by_idx
  on public.store_reservation_settings(updated_by);
create index if not exists store_reservation_hours_updated_by_idx
  on public.store_reservation_hours(updated_by);
create index if not exists store_table_reservations_handled_by_idx
  on public.store_table_reservations(handled_by);

alter table public.store_reservation_settings enable row level security;
alter table public.store_reservation_hours enable row level security;
alter table public.store_table_reservations enable row level security;

revoke all on public.store_reservation_settings from anon, authenticated;
revoke all on public.store_reservation_hours from anon, authenticated;
revoke all on public.store_table_reservations from anon, authenticated;
grant select on public.store_reservation_settings to authenticated;
grant select on public.store_reservation_hours to authenticated;
grant select on public.store_table_reservations to authenticated;

drop policy if exists store_reservation_settings_admin_read on public.store_reservation_settings;
create policy store_reservation_settings_admin_read
on public.store_reservation_settings for select to authenticated
using (public.is_store_admin(store_id));
drop policy if exists store_reservation_hours_admin_read on public.store_reservation_hours;
create policy store_reservation_hours_admin_read
on public.store_reservation_hours for select to authenticated
using (public.is_store_admin(store_id));
drop policy if exists store_table_reservations_admin_read on public.store_table_reservations;
create policy store_table_reservations_admin_read
on public.store_table_reservations for select to authenticated
using (public.is_store_admin(store_id));

create or replace function public.configure_store_reservation_settings(
  p_store_id uuid,
  p_enabled boolean,
  p_duration_minutes integer,
  p_slot_interval_minutes integer,
  p_minimum_notice_minutes integer,
  p_days_ahead integer,
  p_timezone text
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if auth.uid() is null or not public.is_store_admin(p_store_id) then
    raise exception 'Sem permissão para configurar reservas desta loja.';
  end if;
  if p_enabled is null or p_duration_minutes not between 30 and 240
     or p_slot_interval_minutes not between 15 and 120
     or p_minimum_notice_minutes not between 0 and 10080
     or p_days_ahead not between 1 and 90
     or p_timezone is null or not exists (
       select 1 from pg_catalog.pg_timezone_names z where z.name = p_timezone
     ) then
    raise exception 'Confira duração (30–240 min), intervalo (15–120 min), antecedência (0–10080 min), horizonte (1–90 dias) e fuso horário.';
  end if;
  if p_enabled and not exists (
    select 1 from public.stores s
    where s.id = p_store_id and s.approval_status = 'approved'
      and s.is_published and s.table_service_enabled
  ) then
    raise exception 'A loja precisa estar aprovada, publicada e com atendimento por mesa ativo.';
  end if;
  if p_enabled and not exists (
    select 1 from public.store_reservation_hours h
    where h.store_id = p_store_id and h.is_open
  ) then
    raise exception 'Cadastre ao menos um dia e horário de atendimento antes de ativar reservas.';
  end if;
  if p_enabled and not exists (
    select 1 from public.store_tables t
    where t.store_id=p_store_id and t.is_active and t.reservation_capacity between 1 and 20
  ) then
    raise exception 'Cadastre ao menos uma mesa ativa com capacidade para reservas.';
  end if;
  insert into public.store_reservation_settings(
    store_id,enabled,duration_minutes,slot_interval_minutes,
    minimum_notice_minutes,days_ahead,timezone,updated_at,updated_by
  ) values (
    p_store_id,p_enabled,p_duration_minutes,p_slot_interval_minutes,
    p_minimum_notice_minutes,p_days_ahead,p_timezone,now(),auth.uid()
  ) on conflict (store_id) do update set
    enabled=excluded.enabled,
    duration_minutes=excluded.duration_minutes,
    slot_interval_minutes=excluded.slot_interval_minutes,
    minimum_notice_minutes=excluded.minimum_notice_minutes,
    days_ahead=excluded.days_ahead,
    timezone=excluded.timezone,
    updated_at=now(),updated_by=auth.uid();
  return true;
end;
$fn$;
revoke all on function public.configure_store_reservation_settings(uuid,boolean,integer,integer,integer,integer,text) from public, anon;
grant execute on function public.configure_store_reservation_settings(uuid,boolean,integer,integer,integer,integer,text) to authenticated;

create or replace function public.configure_store_reservation_hours(
  p_store_id uuid,
  p_weekday_iso integer,
  p_is_open boolean,
  p_opens_at time,
  p_closes_at time
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if auth.uid() is null or not public.is_store_admin(p_store_id) then
    raise exception 'Sem permissão para configurar horários desta loja.';
  end if;
  if p_weekday_iso not between 1 and 7 or p_is_open is null then
    raise exception 'Dia da semana inválido.';
  end if;
  if p_is_open and (p_opens_at is null or p_closes_at is null or p_closes_at <= p_opens_at) then
    raise exception 'O horário de encerramento precisa ser posterior à abertura no mesmo dia.';
  end if;
  if not p_is_open and (p_opens_at is not null or p_closes_at is not null) then
    raise exception 'Horário fechado não aceita horas de abertura ou encerramento.';
  end if;
  insert into public.store_reservation_settings(store_id)
  values (p_store_id) on conflict (store_id) do nothing;
  insert into public.store_reservation_hours(
    store_id,weekday_iso,is_open,opens_at,closes_at,updated_at,updated_by
  ) values (
    p_store_id,p_weekday_iso,p_is_open,
    case when p_is_open then p_opens_at else null end,
    case when p_is_open then p_closes_at else null end,
    now(),auth.uid()
  ) on conflict (store_id,weekday_iso) do update set
    is_open=excluded.is_open,opens_at=excluded.opens_at,closes_at=excluded.closes_at,
    updated_at=now(),updated_by=auth.uid();
  return true;
end;
$fn$;
revoke all on function public.configure_store_reservation_hours(uuid,integer,boolean,time,time) from public, anon;
grant execute on function public.configure_store_reservation_hours(uuid,integer,boolean,time,time) to authenticated;

create or replace function public.configure_store_reservation_table_capacity(
  p_store_id uuid,
  p_table_id uuid,
  p_capacity integer
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if auth.uid() is null or not public.is_store_admin(p_store_id) then
    raise exception 'Sem permissão para configurar mesas desta loja.';
  end if;
  if p_capacity not between 1 and 20 then
    raise exception 'A capacidade deve ser de 1 a 20 lugares.';
  end if;
  update public.store_tables t set reservation_capacity=p_capacity
  where t.store_id=p_store_id and t.id=p_table_id and t.is_active;
  if not found then
    raise exception 'Mesa ativa não encontrada nesta loja.';
  end if;
  return true;
end;
$fn$;
revoke all on function public.configure_store_reservation_table_capacity(uuid,uuid,integer) from public, anon;
grant execute on function public.configure_store_reservation_table_capacity(uuid,uuid,integer) to authenticated;

create or replace function public.get_public_reservation_settings(p_store_slug text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $fn$
  select jsonb_build_object(
    'enabled',coalesce(r.enabled,false),
    'timezone',coalesce(r.timezone,'America/Sao_Paulo'),
    'duration_minutes',coalesce(r.duration_minutes,90),
    'days_ahead',coalesce(r.days_ahead,30),
    'minimum_notice_minutes',coalesce(r.minimum_notice_minutes,120),
    'max_party_size',coalesce((
      select max(t.reservation_capacity) from public.store_tables t
      where t.store_id=s.id and t.is_active
    ),0)
  )
  from public.stores s
  left join public.store_reservation_settings r on r.store_id=s.id
  where lower(s.slug)=lower(trim(p_store_slug)) and s.is_published
    and s.approval_status='approved' and s.table_service_enabled
  limit 1;
$fn$;
revoke all on function public.get_public_reservation_settings(text) from public;
grant execute on function public.get_public_reservation_settings(text) to anon, authenticated;

create or replace function public.get_public_reservation_slots(
  p_store_slug text,
  p_local_date date,
  p_party_size integer
)
returns table(slot_start timestamptz, time_label text)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  v_store_id uuid;
  v_timezone text;
  v_duration integer;
  v_interval integer;
  v_min_notice integer;
  v_days integer;
begin
  if p_local_date is null or p_party_size is null or p_party_size not between 1 and 20 then
    return;
  end if;
  select s.id,r.timezone,r.duration_minutes,r.slot_interval_minutes,
         r.minimum_notice_minutes,r.days_ahead
  into v_store_id,v_timezone,v_duration,v_interval,v_min_notice,v_days
  from public.stores s
  join public.store_reservation_settings r on r.store_id=s.id and r.enabled
  where lower(s.slug)=lower(trim(p_store_slug)) and s.is_published
    and s.approval_status='approved' and s.table_service_enabled;
  if v_store_id is null then return; end if;
  if p_local_date < (now() at time zone v_timezone)::date
     or p_local_date > ((now() at time zone v_timezone)::date + v_days) then
    return;
  end if;
  return query
  with candidates as (
    select (g.local_start at time zone v_timezone) as starts_at
    from public.store_reservation_hours h
    cross join lateral generate_series(
      p_local_date + h.opens_at,
      p_local_date + h.closes_at - make_interval(mins => v_duration),
      make_interval(mins => v_interval)
    ) as g(local_start)
    where h.store_id=v_store_id and h.weekday_iso=extract(isodow from p_local_date)::integer and h.is_open
  )
  select c.starts_at,
         to_char(c.starts_at at time zone v_timezone,'HH24:MI')
  from candidates c
  where c.starts_at >= now() + make_interval(mins => v_min_notice)
    and c.starts_at <= now() + make_interval(days => v_days)
    and exists (
      select 1 from public.store_tables t
      where t.store_id=v_store_id and t.is_active and t.status='available'
        and t.reservation_capacity >= p_party_size
        and not exists (
          select 1 from public.store_table_reservations r
          where r.store_id=v_store_id and r.table_id=t.id
            and r.status in ('pending','confirmed','arrived')
            and r.slot_start < c.starts_at + make_interval(mins => v_duration)
            and r.slot_end > c.starts_at
        )
        and not exists (
          select 1 from public.orders o
          where o.store_id=v_store_id and o.table_id=t.id
            and o.status <> 'cancelled' and o.payment_status <> 'paid'
        )
    )
  order by c.starts_at;
end;
$fn$;
revoke all on function public.get_public_reservation_slots(text,date,integer) from public;
grant execute on function public.get_public_reservation_slots(text,date,integer) to anon, authenticated;

create or replace function public.create_public_table_reservation(
  p_store_slug text,
  p_slot_start timestamptz,
  p_party_size integer,
  p_customer_name text,
  p_customer_phone text,
  p_customer_notes text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_store_id uuid;
  v_timezone text;
  v_duration integer;
  v_interval integer;
  v_min_notice integer;
  v_days integer;
  v_party_max integer;
  v_local timestamp;
  v_open time;
  v_close time;
  v_table_id uuid;
begin
  if p_slot_start is null or p_party_size is null or p_party_size not between 1 and 20
     or p_customer_name is null or length(btrim(p_customer_name)) not between 1 and 100
     or p_customer_phone is null or length(btrim(p_customer_phone)) not between 7 and 30
     or length(regexp_replace(p_customer_phone,'[^0-9]','','g')) not between 10 and 15
     or (p_customer_notes is not null and length(p_customer_notes)>500) then
    raise exception 'Confira nome, telefone, tamanho do grupo e observação (até 500 caracteres).';
  end if;
  select s.id,r.timezone,r.duration_minutes,r.slot_interval_minutes,
         r.minimum_notice_minutes,r.days_ahead
  into v_store_id,v_timezone,v_duration,v_interval,v_min_notice,v_days
  from public.stores s
  join public.store_reservation_settings r on r.store_id=s.id and r.enabled
  where lower(s.slug)=lower(trim(p_store_slug)) and s.is_published
    and s.approval_status='approved' and s.table_service_enabled;
  if v_store_id is null then
    raise exception 'Esta loja não está recebendo reservas.';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_store_id::text,0));
  if p_slot_start < now() + make_interval(mins => v_min_notice)
     or p_slot_start > now() + make_interval(days => v_days) then
    raise exception 'Esse horário está fora do prazo de reserva. Atualize a disponibilidade.';
  end if;
  v_local := p_slot_start at time zone v_timezone;
  select h.opens_at,h.closes_at into v_open,v_close
  from public.store_reservation_hours h
  where h.store_id=v_store_id and h.weekday_iso=extract(isodow from v_local::date)::integer and h.is_open;
  if v_open is null
     or v_local < v_local::date + v_open
     or v_local + make_interval(mins => v_duration) > v_local::date + v_close
     or mod(extract(epoch from (v_local - (v_local::date + v_open)))::integer,v_interval*60) <> 0
     or extract(second from v_local) <> 0 then
    raise exception 'Esse horário não corresponde à agenda da loja. Atualize a disponibilidade.';
  end if;
  if p_party_size > coalesce((
    select max(t.reservation_capacity) from public.store_tables t
    where t.store_id=v_store_id and t.is_active
  ),0) then
    raise exception 'Não há mesa cadastrada para esse tamanho de grupo.';
  end if;
  select t.id into v_table_id
  from public.store_tables t
  where t.store_id=v_store_id and t.is_active and t.status='available'
    and t.reservation_capacity >= p_party_size
    and not exists (
      select 1 from public.store_table_reservations r
      where r.store_id=v_store_id and r.table_id=t.id
        and r.status in ('pending','confirmed','arrived')
        and r.slot_start < p_slot_start + make_interval(mins => v_duration)
        and r.slot_end > p_slot_start
    )
    and not exists (
      select 1 from public.orders o
      where o.store_id=v_store_id and o.table_id=t.id
        and o.status <> 'cancelled' and o.payment_status <> 'paid'
    )
  order by t.reservation_capacity,t.table_number
  for update;
  if v_table_id is null then
    raise exception 'Este horário acabou de ficar indisponível. Escolha outro.';
  end if;
  insert into public.store_table_reservations(
    store_id,table_id,slot_start,slot_end,party_size,customer_name,customer_phone,customer_notes
  ) values (
    v_store_id,v_table_id,p_slot_start,
    p_slot_start + make_interval(mins => v_duration),p_party_size,
    btrim(p_customer_name),btrim(p_customer_phone),nullif(btrim(coalesce(p_customer_notes,'')),'')
  );
  return jsonb_build_object('status','pending');
end;
$fn$;
revoke all on function public.create_public_table_reservation(text,timestamptz,integer,text,text,text) from public;
grant execute on function public.create_public_table_reservation(text,timestamptz,integer,text,text,text) to anon, authenticated;

create or replace function public.set_store_table_reservation_status(
  p_reservation_id uuid,
  p_new_status text
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_store_id uuid;
  v_table_id uuid;
  v_status text;
  v_slot_start timestamptz;
  v_slot_end timestamptz;
  v_party_size integer;
  v_timezone text;
  v_new_table_id uuid;
begin
  if auth.uid() is null then raise exception 'Entre no painel da loja.'; end if;
  -- Read the store scope without a row lock, then take the shared store lock
  -- before locking the reservation row. Creation and table orders use this same
  -- store-lock-first order, avoiding a row/advisory-lock inversion.
  select r.store_id into v_store_id
  from public.store_table_reservations r
  where r.id=p_reservation_id;
  if v_store_id is null or not public.is_store_admin(v_store_id) then
    raise exception 'Reserva não encontrada ou sem permissão para esta loja.';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_store_id::text,0));
  select r.store_id,r.table_id,r.status,r.slot_start,r.slot_end,r.party_size,s.timezone
  into v_store_id,v_table_id,v_status,v_slot_start,v_slot_end,v_party_size,v_timezone
  from public.store_table_reservations r
  join public.store_reservation_settings s on s.store_id=r.store_id
  where r.id=p_reservation_id
  for update of r;
  if v_store_id is null or not public.is_store_admin(v_store_id) then
    raise exception 'Reserva não encontrada ou sem permissão para esta loja.';
  end if;
  if v_status='pending' and p_new_status='declined' then
    update public.store_table_reservations set status='declined',handled_at=now(),handled_by=auth.uid()
    where id=p_reservation_id and store_id=v_store_id;
    return true;
  end if;
  if v_status='pending' and p_new_status='confirmed' then
    if exists (
      select 1 from public.store_tables t
      where t.store_id=v_store_id and t.id=v_table_id
        and (t.status <> 'available' or not t.is_active or t.reservation_capacity < v_party_size)
    ) or exists (
      select 1 from public.orders o
      where o.store_id=v_store_id and o.table_id=v_table_id
        and o.status <> 'cancelled' and o.payment_status <> 'paid'
    ) then
      select t.id into v_new_table_id
      from public.store_tables t
      where t.store_id=v_store_id and t.is_active and t.status='available'
        and t.id<>v_table_id and t.reservation_capacity>=v_party_size
        and not exists (
          select 1 from public.orders o
          where o.store_id=v_store_id and o.table_id=t.id
            and o.status<>'cancelled' and o.payment_status<>'paid'
        )
        and not exists (
          select 1 from public.store_table_reservations r
          where r.store_id=v_store_id and r.table_id=t.id
            and r.id<>p_reservation_id and r.status in ('pending','confirmed','arrived')
            and r.slot_start<v_slot_end and r.slot_end>v_slot_start
        )
      order by t.reservation_capacity,t.table_number
      for update;
      if v_new_table_id is null then
        raise exception 'Nenhuma outra mesa está livre para comportar este grupo no horário. A solicitação continua pendente.';
      end if;
      v_table_id:=v_new_table_id;
    end if;
    update public.store_table_reservations set status='confirmed',table_id=v_table_id,handled_at=now(),handled_by=auth.uid()
    where id=p_reservation_id and store_id=v_store_id;
    return true;
  end if;
  if v_status='confirmed' and p_new_status='arrived' then
    if now() < v_slot_start - interval '30 minutes' or now() >= v_slot_end then
      raise exception 'A chegada só pode ser marcada até 30 minutos antes e até o fim do horário reservado.';
    end if;
    if exists (
      select 1 from public.store_tables t
      where t.store_id=v_store_id and t.id=v_table_id
        and (not t.is_active or t.reservation_capacity < v_party_size)
    ) then
      raise exception 'A mesa desta reserva não está ativa ou não comporta o grupo.';
    end if;
    update public.store_table_reservations set status='arrived',arrived_at=now(),handled_at=now(),handled_by=auth.uid()
    where id=p_reservation_id and store_id=v_store_id;
    return true;
  end if;
  raise exception 'Transição inválida. Solicitações pendentes podem ser confirmadas ou recusadas; reservas confirmadas podem ser marcadas como chegada.';
end;
$fn$;
revoke all on function public.set_store_table_reservation_status(uuid,text) from public, anon;
grant execute on function public.set_store_table_reservation_status(uuid,text) to authenticated;

-- The existing orders trigger still owns physical table status and payment release.
-- Acquire the per-store lock BEFORE orders_validate_service_mode can lock/update a
-- table row; otherwise reservation creation (lock, then table row) and an order
-- insert (table row, then lock) could deadlock. Trigger names determine execution
-- order for same-event, same-timing triggers, so this aa_ trigger precedes the
-- existing orders_validate_service_mode trigger.
create or replace function public.lock_order_store_for_table_reservation()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if new.fulfillment = 'table' and new.store_id is not null then
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(new.store_id::text,0));
  end if;
  return new;
end;
$fn$;
revoke all on function public.lock_order_store_for_table_reservation() from public, anon, authenticated;
drop trigger if exists aa_orders_reservation_store_lock on public.orders;
create trigger aa_orders_reservation_store_lock
before insert on public.orders
for each row execute function public.lock_order_store_for_table_reservation();

-- This guard runs after orders_validate_service_mode has resolved table_id/status.
-- It takes the same transaction lock before checking reservations (the earlier
-- trigger holds it already, making the repeated acquisition transaction-safe).
-- It only blocks new dine-in orders that would overlap a pending/confirmed booking;
-- an arrived booking can proceed through the existing order flow unchanged.
create or replace function public.guard_order_against_table_reservation()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_duration integer;
begin
  if new.fulfillment is distinct from 'table' or new.table_id is null then return new; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(new.store_id::text,0));
  select coalesce(s.duration_minutes,90) into v_duration
  from public.store_reservation_settings s where s.store_id=new.store_id;
  if exists (
    select 1 from public.store_table_reservations r
    where r.store_id=new.store_id and r.table_id=new.table_id
      and r.status in ('pending','confirmed')
      and r.slot_start < now() + make_interval(mins => coalesce(v_duration,90))
      and r.slot_end > now()
  ) then
    raise exception 'Esta mesa está reservada para um horário próximo. Escolha outra mesa.';
  end if;
  return new;
end;
$fn$;
revoke all on function public.guard_order_against_table_reservation() from public, anon, authenticated;
drop trigger if exists zz_orders_reservation_conflict_guard on public.orders;
create trigger zz_orders_reservation_conflict_guard
before insert on public.orders
for each row execute function public.guard_order_against_table_reservation();

commit;
