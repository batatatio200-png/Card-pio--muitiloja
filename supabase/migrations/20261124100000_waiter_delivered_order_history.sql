create or replace function public.waiter_delivered_order_history(p_store_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_name text;
begin
 if auth.uid() is null then raise exception 'Entre para consultar o histórico.';end if;
 select p.display_name into v_name from public.store_waiter_profiles p join public.store_members m on m.store_id=p.store_id and m.user_id=p.user_id and m.role='waiter' where p.store_id=p_store_id and p.user_id=auth.uid() and p.active;
 if v_name is null then raise exception 'Acesso de garçom não autorizado nesta loja.';end if;
 return coalesce((select jsonb_agg(jsonb_build_object(
  'id',o.id,'order_number',o.order_number,'status',o.status,'created_at',o.created_at,
  'waiter_handed_off_at',o.waiter_handed_off_at,'waiter_handed_off_by_name',o.waiter_handed_off_by_name,
  'customer_name',o.customer_name,'table_number',o.table_number,'service_session_id',o.service_session_id,
  'reference',case when o.service_session_id is not null then coalesce(s.location_reference,'Comanda avulsa') else null end,
  'total',o.total,'payment_status',o.payment_status,
  'items',(select coalesce(jsonb_agg(jsonb_build_object('name',i.product_name_snapshot,'quantity',i.quantity,'quantity_unit',coalesce(to_jsonb(i)->>'quantity_unit','unit')) order by i.id),'[]'::jsonb) from public.order_items i where i.order_id=o.id and i.store_id=p_store_id)
 ) order by o.waiter_handed_off_at desc nulls last) from (select * from public.orders where store_id=p_store_id and status='delivered' and (waiter_handed_off_by_user_id=auth.uid() or assigned_waiter_user_id=auth.uid()) order by coalesce(waiter_handed_off_at,updated_at) desc limit 100) o left join public.waiter_service_sessions s on s.id=o.service_session_id),'[]'::jsonb);
end;$$;

create or replace function public.waiter_guest_delivered_order_history(p_store_slug text,p_token text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_guest public.store_guest_waiters%rowtype;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and table_service_enabled and is_published;
 if not found then raise exception 'Loja sem atendimento por mesa ou não encontrada.';end if;
 select * into v_guest from public.store_guest_waiters where store_id=v_store.id and token_hash=extensions.digest(coalesce(p_token,''),'sha256') and revoked_at is null;
 if not found then raise exception 'Este link foi removido ou é inválido.';end if;
 return coalesce((select jsonb_agg(jsonb_build_object(
  'id',o.id,'order_number',o.order_number,'status',o.status,'created_at',o.created_at,
  'waiter_handed_off_at',o.waiter_handed_off_at,'waiter_handed_off_by_name',o.waiter_handed_off_by_name,
  'customer_name',o.customer_name,'table_number',o.table_number,'service_session_id',o.service_session_id,
  'reference',case when o.service_session_id is not null then coalesce(s.location_reference,'Comanda avulsa') else null end,
  'total',o.total,'payment_status',o.payment_status,
  'items',(select coalesce(jsonb_agg(jsonb_build_object('name',i.product_name_snapshot,'quantity',i.quantity,'quantity_unit',coalesce(to_jsonb(i)->>'quantity_unit','unit')) order by i.id),'[]'::jsonb) from public.order_items i where i.order_id=o.id and i.store_id=v_store.id)
 ) order by o.waiter_handed_off_at desc nulls last) from (select * from public.orders where store_id=v_store.id and status='delivered' and (waiter_handed_off_by_guest_id=v_guest.id or assigned_waiter_guest_id=v_guest.id) order by coalesce(waiter_handed_off_at,updated_at) desc limit 100) o left join public.waiter_service_sessions s on s.id=o.service_session_id),'[]'::jsonb);
end;$$;

grant execute on function public.waiter_delivered_order_history(uuid) to authenticated;
grant execute on function public.waiter_guest_delivered_order_history(text,text) to anon,authenticated;
