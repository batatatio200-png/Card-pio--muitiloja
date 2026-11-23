alter table public.product_inventory_movements drop constraint if exists product_inventory_movements_quantity_delta_check;
alter table public.product_inventory_movements add constraint product_inventory_movement_delta_check check(quantity_delta<>0 or movement_type='opening');

create or replace function public.get_product_inventory_history(p_product_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_store_id uuid;
begin
 select store_id into v_store_id from public.products where id=p_product_id;
 if v_store_id is null or auth.uid() is null or not public.is_store_admin(v_store_id) then raise exception 'Produto não encontrado ou sem permissão.';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('movement_type',m.movement_type,'quantity_delta',m.quantity_delta,'quantity_after',m.quantity_after,'note',m.note,'order_id',m.order_id,'created_at',m.created_at,'actor_name',coalesce(nullif(p.display_name,''),'ADM')) order by m.created_at desc,m.id desc) from public.product_inventory_movements m left join public.store_members sm on sm.user_id=m.actor_user_id and sm.store_id=m.store_id left join public.store_waiter_profiles p on p.user_id=sm.user_id and p.store_id=sm.store_id where m.product_id=p_product_id and m.store_id=v_store_id),'[]'::jsonb);
end;$$;
revoke all on function public.get_product_inventory_history(uuid) from public,anon;
grant execute on function public.get_product_inventory_history(uuid) to authenticated,service_role;
