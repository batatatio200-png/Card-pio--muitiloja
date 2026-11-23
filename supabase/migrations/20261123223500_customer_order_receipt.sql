-- Only the bearer tracking token identifies a single order; no customer identity or other table orders are exposed.
create or replace function public.get_public_order_receipt(p_token uuid)
returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object(
 'fulfillment',o.fulfillment,'table_number',case when o.fulfillment='table' then o.table_number else null end,
 'subtotal',o.subtotal,'delivery_fee',o.delivery_fee,'discount',o.discount,'total',o.total,
 'items',coalesce((select jsonb_agg(jsonb_build_object('name',i.product_name_snapshot,'quantity',i.quantity,'quantity_unit',coalesce(to_jsonb(i)->>'quantity_unit','unit'),'unit_price',i.unit_price,'line_total',i.line_total,'service_status',i.service_status) order by i.id) from public.order_items i where i.order_id=o.id and i.store_id=o.store_id),'[]'::jsonb))
 from public.orders o where o.tracking_token=p_token;
$$;
revoke all on function public.get_public_order_receipt(uuid) from public;
grant execute on function public.get_public_order_receipt(uuid) to anon,authenticated,service_role;
-- Existing waiter access functions enforce the correct store, table, identity and revocation.
create or replace function public.waiter_guest_order_tracking_token(p_store_slug text,p_token text,p_table_id uuid,p_order_id uuid)
returns uuid language plpgsql stable security definer set search_path='' as $$
declare v_orders jsonb;v_tracking uuid;
begin
 v_orders:=public.waiter_guest_table_orders(p_store_slug,p_token,p_table_id);
 if not exists(select 1 from jsonb_array_elements(v_orders) x where x->>'id'=p_order_id::text) then raise exception 'Pedido não encontrado nesta mesa.';end if;
 select o.tracking_token into v_tracking from public.orders o where o.id=p_order_id and o.table_id=p_table_id;
 return v_tracking;
end;$$;
revoke all on function public.waiter_guest_order_tracking_token(text,text,uuid,uuid) from public;
grant execute on function public.waiter_guest_order_tracking_token(text,text,uuid,uuid) to anon,authenticated,service_role;
create or replace function public.waiter_order_tracking_token(p_store_id uuid,p_table_id uuid,p_order_id uuid)
returns uuid language plpgsql stable security definer set search_path='' as $$
declare v_orders jsonb;v_tracking uuid;
begin
 v_orders:=public.waiter_table_orders(p_store_id,p_table_id);
 if not exists(select 1 from jsonb_array_elements(v_orders) x where x->>'id'=p_order_id::text) then raise exception 'Pedido não encontrado nesta mesa.';end if;
 select o.tracking_token into v_tracking from public.orders o where o.id=p_order_id and o.store_id=p_store_id and o.table_id=p_table_id;
 return v_tracking;
end;$$;
revoke all on function public.waiter_order_tracking_token(uuid,uuid,uuid) from public,anon;
grant execute on function public.waiter_order_tracking_token(uuid,uuid,uuid) to authenticated,service_role;
