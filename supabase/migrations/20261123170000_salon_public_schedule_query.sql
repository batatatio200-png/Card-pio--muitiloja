-- Public, opt-in salon service listing and indicative slots. No booking/payment endpoint.
alter table public.store_salon_settings
  add column if not exists public_listing_enabled boolean not null default false;

create or replace function public.salon_admin_set_public_listing(p_store_id uuid,p_enabled boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or not public.is_store_admin(p_store_id)
     or not exists(select 1 from public.stores where id=p_store_id and business_model in ('salon','catalog_appointments')) then
    raise exception 'Acesso restrito ao administrador de uma loja com serviços e agenda.';
  end if;
  insert into public.store_salon_settings(store_id,public_listing_enabled,updated_at)
  values(p_store_id,coalesce(p_enabled,false),now())
  on conflict(store_id) do update set public_listing_enabled=excluded.public_listing_enabled,updated_at=now();
  return jsonb_build_object('saved',true,'public_listing_enabled',coalesce(p_enabled,false));
end; $$;

create or replace function public.salon_public_get_catalog(p_slug text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_store public.stores%rowtype; v_settings public.store_salon_settings%rowtype; v_result jsonb;
begin
  select * into v_store from public.stores where slug=lower(trim(p_slug)) and approval_status='approved'
    and business_model in ('salon','catalog_appointments') limit 1;
  if not found then raise exception 'Estabelecimento não encontrado.'; end if;
  select * into v_settings from public.store_salon_settings where store_id=v_store.id;
  if not found or not v_settings.public_listing_enabled then raise exception 'A página pública deste estabelecimento ainda não está ativa.'; end if;
  select jsonb_build_object(
    'store',jsonb_build_object('name',v_store.name,'slug',v_store.slug,'phone',v_store.phone),
    'settings',jsonb_build_object('timezone',coalesce(v_settings.timezone,'America/Sao_Paulo'),'days_ahead',coalesce(v_settings.days_ahead,30),'minimum_notice_minutes',coalesce(v_settings.minimum_notice_minutes,120),'slot_interval_minutes',coalesce(v_settings.slot_interval_minutes,15),'today',(now() at time zone v_settings.timezone)::date,'max_date',(now() at time zone v_settings.timezone)::date+v_settings.days_ahead),
    'services',coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'name',s.name,'description',s.description,'duration_minutes',s.duration_minutes,'price_cents',s.price_cents,'deposit_cents',s.deposit_cents) order by s.name) from public.store_salon_services s where s.store_id=v_store.id and s.is_active),'[]'::jsonb)
  ) into v_result;
  return v_result;
end; $$;

create or replace function public.salon_public_list_possible_slots(p_slug text,p_service_id uuid,p_local_date date)
returns table(slot_start timestamptz,local_label text)
language plpgsql stable security definer set search_path = '' as $$
declare v_store public.stores%rowtype; v_settings public.store_salon_settings%rowtype; v_service public.store_salon_services%rowtype; v_hours public.store_salon_hours%rowtype; v_local_now timestamp; v_open timestamp; v_close timestamp;
begin
  select * into v_store from public.stores where slug=lower(trim(p_slug)) and approval_status='approved'
    and business_model in ('salon','catalog_appointments') limit 1;
  if not found then raise exception 'Estabelecimento não encontrado.'; end if;
  select * into v_settings from public.store_salon_settings where store_id=v_store.id and public_listing_enabled;
  if not found then raise exception 'A página pública deste estabelecimento ainda não está ativa.'; end if;
  select * into v_service from public.store_salon_services where id=p_service_id and store_id=v_store.id and is_active;
  if not found then raise exception 'Serviço indisponível.'; end if;
  if p_local_date < (now() at time zone v_settings.timezone)::date
    or p_local_date > (now() at time zone v_settings.timezone)::date + v_settings.days_ahead then
    raise exception 'Data fora do período de consulta.';
  end if;
  select * into v_hours from public.store_salon_hours where store_id=v_store.id and weekday_iso=extract(isodow from p_local_date)::smallint and is_open;
  if not found then return; end if;
  v_open:=p_local_date+v_hours.opens_at; v_close:=p_local_date+v_hours.closes_at;
  v_local_now:=now() at time zone v_settings.timezone;
  return query
    select (g.local_start at time zone v_settings.timezone),to_char(g.local_start,'HH24:MI')
    from generate_series(v_open,v_close-make_interval(mins=>v_service.duration_minutes),make_interval(mins=>v_settings.slot_interval_minutes)) as g(local_start)
    where g.local_start >= v_local_now + make_interval(mins=>v_settings.minimum_notice_minutes)
      and (g.local_start+make_interval(mins=>v_service.duration_minutes))<=v_close
    order by g.local_start;
end; $$;

revoke all on function public.salon_admin_set_public_listing(uuid,boolean) from public,anon;
revoke all on function public.salon_public_get_catalog(text) from public;
revoke all on function public.salon_public_list_possible_slots(text,uuid,date) from public;
grant execute on function public.salon_admin_set_public_listing(uuid,boolean) to authenticated;
grant execute on function public.salon_public_get_catalog(text) to anon,authenticated;
grant execute on function public.salon_public_list_possible_slots(text,uuid,date) to anon,authenticated;
