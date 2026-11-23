-- Return the ordering name and waiter attribution only through the bearer token for this order.
-- Never expose phone, email, or another order's details on the public tracking page.
create or replace function public.get_public_order_receipt(p_token uuid)
returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object(
 'fulfillment',o.fulfillment,
 'table_number',case when o.fulfillment='table' then o.table_number else null end,
 'customer_name',case
   when o.created_by_display_name is not null and o.fulfillment='table'
        and o.customer_name like 'Mesa '||coalesce(o.table_number,'')||' — %' then null
   else o.customer_name end,
 'created_by_display_name',o.created_by_display_name,
 'subtotal',o.subtotal,'delivery_fee',o.delivery_fee,'discount',o.discount,'total',o.total,
 'items',coalesce((select jsonb_agg(jsonb_build_object('name',i.product_name_snapshot,'quantity',i.quantity,'quantity_unit',coalesce(to_jsonb(i)->>'quantity_unit','unit'),'unit_price',i.unit_price,'line_total',i.line_total,'service_status',i.service_status) order by i.id) from public.order_items i where i.order_id=o.id and i.store_id=o.store_id),'[]'::jsonb))
 from public.orders o where o.tracking_token=p_token;
$$;
revoke all on function public.get_public_order_receipt(uuid) from public;
grant execute on function public.get_public_order_receipt(uuid) to anon,authenticated,service_role;
