-- Record manually verified, paid salon appointments and remove them from public slot suggestions.
create table if not exists public.store_salon_appointments (
 id uuid primary key default gen_random_uuid(),
 store_id uuid not null references public.stores(id) on delete cascade,
 service_id uuid not null,
 starts_at timestamptz not null,
 ends_at timestamptz not null,
 customer_name text not null check(length(trim(customer_name)) between 1 and 120),
 customer_phone text not null check(length(trim(customer_phone)) between 8 and 30),
 customer_email text,
 payment_reference text not null check(length(trim(payment_reference)) between 1 and 160),
 status text not null default 'confirmed' check(status in ('confirmed','cancelled')),
 created_by uuid not null references auth.users(id),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 foreign key(service_id,store_id) references public.store_salon_services(id,store_id),
 check(ends_at>starts_at)
);
create index if not exists salon_appointments_store_time_idx on public.store_salon_appointments(store_id,starts_at) where status='confirmed';
alter table public.store_salon_appointments enable row level security;
revoke all on public.store_salon_appointments from public,anon,authenticated;

create or replace function public.salon_admin_list_appointments(p_store_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not public.is_store_admin(p_store_id) or not exists(select 1 from public.stores where id=p_store_id and business_model in ('salon','catalog_appointments')) then raise exception 'Acesso restrito ao administrador de uma loja com serviços e agenda.'; end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',a.id,'service_id',a.service_id,'service_name',v.name,'starts_at',a.starts_at,'ends_at',a.ends_at,'customer_name',a.customer_name,'customer_phone',a.customer_phone,'customer_email',a.customer_email,'payment_reference',a.payment_reference,'status',a.status) order by a.starts_at) from public.store_salon_appointments a join public.store_salon_services v on v.id=a.service_id and v.store_id=a.store_id where a.store_id=p_store_id and a.status='confirmed' and a.starts_at>now()-interval '1 day'),'[]'::jsonb);
end; $$;

create or replace function public.salon_admin_record_paid_appointment(p_store_id uuid,p_service_id uuid,p_local_date date,p_local_time time,p_customer_name text,p_customer_phone text,p_customer_email text,p_payment_reference text)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_settings public.store_salon_settings%rowtype; v_service public.store_salon_services%rowtype; v_hour public.store_salon_hours%rowtype; v_start_local timestamp; v_open timestamp; v_close timestamp; v_start timestamptz; v_end timestamptz; v_id uuid;
begin
 if auth.uid() is null or not public.is_store_admin(p_store_id) or not exists(select 1 from public.stores where id=p_store_id and business_model in ('salon','catalog_appointments') and approval_status='approved') then raise exception 'Acesso restrito ao administrador de uma loja aprovada com serviços e agenda.'; end if;
 if length(trim(coalesce(p_customer_name,''))) not between 1 and 120 or length(trim(coalesce(p_customer_phone,''))) not between 8 and 30 or length(trim(coalesce(p_payment_reference,''))) not between 1 and 160 or (p_customer_email is not null and length(trim(p_customer_email))>254) then raise exception 'Dados do cliente ou referência do sinal inválidos.'; end if;
 select * into v_service from public.store_salon_services where id=p_service_id and store_id=p_store_id and is_active and deposit_cents>0;
 if not found then raise exception 'O serviço precisa estar ativo e ter um sinal positivo configurado.'; end if;
 select * into v_settings from public.store_salon_settings where store_id=p_store_id;
 if not found then v_settings.timezone:='America/Sao_Paulo';v_settings.minimum_notice_minutes:=120;v_settings.days_ahead:=30;v_settings.slot_interval_minutes:=15; end if;
 if p_local_date is null or p_local_time is null or p_local_date<(now() at time zone v_settings.timezone)::date or p_local_date>(now() at time zone v_settings.timezone)::date+v_settings.days_ahead then raise exception 'Horário fora da janela configurada.'; end if;
 v_start_local:=p_local_date+p_local_time;
 v_start:=v_start_local at time zone v_settings.timezone;
 if v_start<=now()+make_interval(mins=>v_settings.minimum_notice_minutes) then raise exception 'Horário fora da janela configurada.'; end if;
 select * into v_hour from public.store_salon_hours where store_id=p_store_id and weekday_iso=extract(isodow from v_start_local)::smallint and is_open;
 if not found then raise exception 'O estabelecimento não atende nessa data.'; end if;
 v_open:=v_start_local::date+v_hour.opens_at;v_close:=v_start_local::date+v_hour.closes_at;
 if v_start_local<v_open or v_start_local+make_interval(mins=>v_service.duration_minutes)>v_close or mod(extract(epoch from (v_start_local-v_open))::integer, v_settings.slot_interval_minutes*60)<>0 then raise exception 'Horário não corresponde ao expediente ou intervalo disponível.'; end if;
 v_end:=v_start+make_interval(mins=>v_service.duration_minutes);
 perform pg_advisory_xact_lock(hashtextextended(p_store_id::text,0));
 if exists(select 1 from public.store_salon_appointments where store_id=p_store_id and status='confirmed' and tstzrange(starts_at,ends_at,'[)') && tstzrange(v_start,v_end,'[)')) then raise exception 'Este horário conflita com outra reserva.'; end if;
 insert into public.store_salon_appointments(store_id,service_id,starts_at,ends_at,customer_name,customer_phone,customer_email,payment_reference,created_by)
 values(p_store_id,p_service_id,v_start,v_end,trim(p_customer_name),trim(p_customer_phone),nullif(trim(coalesce(p_customer_email,'')),''),trim(p_payment_reference),auth.uid()) returning id into v_id;
 return v_id;
end; $$;

create or replace function public.salon_admin_cancel_appointment(p_store_id uuid,p_appointment_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not public.is_store_admin(p_store_id) or not exists(select 1 from public.stores where id=p_store_id and business_model in ('salon','catalog_appointments')) then raise exception 'Acesso restrito ao administrador de uma loja com serviços e agenda.'; end if;
 update public.store_salon_appointments set status='cancelled',updated_at=now() where id=p_appointment_id and store_id=p_store_id and status='confirmed';
 if not found then raise exception 'Reserva não encontrada ou já cancelada.'; end if;
 return jsonb_build_object('cancelled',true);
end; $$;

create or replace function public.salon_public_list_possible_slots(p_slug text,p_service_id uuid,p_local_date date)
returns table(slot_start timestamptz,local_label text)
language plpgsql stable security definer set search_path = '' as $$
declare v_store public.stores%rowtype; v_settings public.store_salon_settings%rowtype; v_service public.store_salon_services%rowtype; v_hours public.store_salon_hours%rowtype; v_local_now timestamp; v_open timestamp; v_close timestamp;
begin
 select * into v_store from public.stores where slug=lower(trim(p_slug)) and approval_status='approved' and business_model in ('salon','catalog_appointments') limit 1;
 if not found then raise exception 'Estabelecimento não encontrado.'; end if;
 select * into v_settings from public.store_salon_settings where store_id=v_store.id and public_listing_enabled;
 if not found then raise exception 'A página pública deste estabelecimento ainda não está ativa.'; end if;
 select * into v_service from public.store_salon_services where id=p_service_id and store_id=v_store.id and is_active;
 if not found then raise exception 'Serviço indisponível.'; end if;
 if p_local_date < (now() at time zone v_settings.timezone)::date or p_local_date > (now() at time zone v_settings.timezone)::date + v_settings.days_ahead then raise exception 'Data fora do período de consulta.'; end if;
 select * into v_hours from public.store_salon_hours where store_id=v_store.id and weekday_iso=extract(isodow from p_local_date)::smallint and is_open;
 if not found then return; end if;
 v_open:=p_local_date+v_hours.opens_at;v_close:=p_local_date+v_hours.closes_at;v_local_now:=now() at time zone v_settings.timezone;
 return query select (g.local_start at time zone v_settings.timezone),to_char(g.local_start,'HH24:MI') from generate_series(v_open,v_close-make_interval(mins=>v_service.duration_minutes),make_interval(mins=>v_settings.slot_interval_minutes)) as g(local_start)
 where g.local_start>=v_local_now+make_interval(mins=>v_settings.minimum_notice_minutes) and g.local_start+make_interval(mins=>v_service.duration_minutes)<=v_close
 and not exists(select 1 from public.store_salon_appointments a where a.store_id=v_store.id and a.status='confirmed' and tstzrange(a.starts_at,a.ends_at,'[)') && tstzrange(g.local_start at time zone v_settings.timezone,(g.local_start+make_interval(mins=>v_service.duration_minutes)) at time zone v_settings.timezone,'[)'))
 order by g.local_start;
end; $$;

revoke all on function public.salon_admin_list_appointments(uuid) from public,anon;
revoke all on function public.salon_admin_record_paid_appointment(uuid,uuid,date,time,text,text,text,text) from public,anon;
revoke all on function public.salon_admin_cancel_appointment(uuid,uuid) from public,anon;
grant execute on function public.salon_admin_list_appointments(uuid) to authenticated;
grant execute on function public.salon_admin_record_paid_appointment(uuid,uuid,date,time,text,text,text,text) to authenticated;
grant execute on function public.salon_admin_cancel_appointment(uuid,uuid) to authenticated;
