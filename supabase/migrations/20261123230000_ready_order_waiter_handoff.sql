alter table public.orders
 add column assigned_waiter_guest_id uuid references public.store_guest_waiters(id) on delete set null,
 add column assigned_waiter_user_id uuid references auth.users(id) on delete set null,
 add column assigned_waiter_name text,
 add column waiter_picked_up_at timestamptz,
 add column waiter_picked_up_by_user_id uuid references auth.users(id) on delete set null,
 add column waiter_picked_up_by_guest_id uuid references public.store_guest_waiters(id) on delete set null,
 add column waiter_picked_up_by_name text,
 add column waiter_handed_off_at timestamptz,
 add column waiter_handed_off_by_user_id uuid references auth.users(id) on delete set null,
 add column waiter_handed_off_by_guest_id uuid references public.store_guest_waiters(id) on delete set null,
 add column waiter_handed_off_by_name text;

create or replace function public.assign_ready_table_order(p_order_id uuid,p_guest_waiter_id uuid default null,p_user_id uuid default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_order public.orders%rowtype;v_name text;
begin
 select * into v_order from public.orders where id=p_order_id for update;
 if not found or auth.uid() is null or not public.is_store_admin(v_order.store_id) then raise exception 'Pedido não encontrado ou sem permissão.';end if;
 if v_order.fulfillment<>'table' or v_order.status<>'ready' then raise exception 'Só é possível liberar um pedido de mesa marcado como pronto.';end if;
 if v_order.waiter_picked_up_at is not null then raise exception 'O garçom já confirmou a retirada; não é possível trocar a atribuição.';end if;
 if (p_guest_waiter_id is null)=(p_user_id is null) then raise exception 'Escolha exatamente um garçom ativo.';end if;
 if p_guest_waiter_id is not null then
  select display_name into v_name from public.store_guest_waiters where id=p_guest_waiter_id and store_id=v_order.store_id and revoked_at is null;
  if v_name is null then raise exception 'Link do garçom indisponível ou removido.';end if;
 else
  select p.display_name into v_name from public.store_waiter_profiles p join public.store_members m on m.store_id=p.store_id and m.user_id=p.user_id and m.role='waiter' where p.store_id=v_order.store_id and p.user_id=p_user_id and p.active;
  if v_name is null then raise exception 'Garçom indisponível ou desativado.';end if;
 end if;
 update public.orders set assigned_waiter_guest_id=p_guest_waiter_id,assigned_waiter_user_id=p_user_id,assigned_waiter_name=v_name,waiter_picked_up_at=null,waiter_picked_up_by_user_id=null,waiter_picked_up_by_guest_id=null,waiter_picked_up_by_name=null,waiter_handed_off_at=null,waiter_handed_off_by_user_id=null,waiter_handed_off_by_guest_id=null,waiter_handed_off_by_name=null,updated_at=now() where id=p_order_id;
 return jsonb_build_object('order_id',p_order_id,'assigned_waiter_name',v_name);
end;$$;
revoke all on function public.assign_ready_table_order(uuid,uuid,uuid) from public,anon;
grant execute on function public.assign_ready_table_order(uuid,uuid,uuid) to authenticated,service_role;

create or replace function public.waiter_guest_assigned_ready_orders(p_store_slug text,p_token text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_guest public.store_guest_waiters%rowtype;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and table_service_enabled and is_published;
 if not found then raise exception 'Loja sem atendimento por mesa ou não encontrada.';end if;
 select * into v_guest from public.store_guest_waiters where store_id=v_store.id and token_hash=extensions.digest(coalesce(p_token,''),'sha256') and revoked_at is null;
 if not found then raise exception 'Este link foi removido ou é inválido.';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',o.id,'order_number',o.order_number,'table_number',o.table_number,'status',o.status,'created_at',o.created_at,'customer_name',o.customer_name,'total',o.total,'payment_status',o.payment_status,'assigned_waiter_name',o.assigned_waiter_name,'picked_up_at',o.waiter_picked_up_at,'picked_up_by_name',o.waiter_picked_up_by_name,'items',(select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'name',i.product_name_snapshot,'quantity',i.quantity,'quantity_unit',coalesce(to_jsonb(i)->>'quantity_unit','unit')) order by i.id),'[]'::jsonb) from public.order_items i where i.order_id=o.id and i.store_id=v_store.id)) order by o.created_at desc) from public.orders o where o.store_id=v_store.id and o.fulfillment='table' and o.status='ready' and o.assigned_waiter_guest_id=v_guest.id and o.waiter_handed_off_at is null),'[]'::jsonb);
end;$$;
revoke all on function public.waiter_guest_assigned_ready_orders(text,text) from public;
grant execute on function public.waiter_guest_assigned_ready_orders(text,text) to anon,authenticated,service_role;

create or replace function public.waiter_assigned_ready_orders(p_store_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_name text;
begin
 if auth.uid() is null then raise exception 'Entre para consultar pedidos liberados.';end if;
 select p.display_name into v_name from public.store_waiter_profiles p join public.store_members m on m.store_id=p.store_id and m.user_id=p.user_id and m.role='waiter' where p.store_id=p_store_id and p.user_id=auth.uid() and p.active;
 if v_name is null then raise exception 'Acesso de garçom não autorizado nesta loja.';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',o.id,'order_number',o.order_number,'table_number',o.table_number,'status',o.status,'created_at',o.created_at,'customer_name',o.customer_name,'total',o.total,'payment_status',o.payment_status,'assigned_waiter_name',o.assigned_waiter_name,'picked_up_at',o.waiter_picked_up_at,'picked_up_by_name',o.waiter_picked_up_by_name,'items',(select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'name',i.product_name_snapshot,'quantity',i.quantity,'quantity_unit',coalesce(to_jsonb(i)->>'quantity_unit','unit')) order by i.id),'[]'::jsonb) from public.order_items i where i.order_id=o.id and i.store_id=p_store_id)) order by o.created_at desc) from public.orders o where o.store_id=p_store_id and o.fulfillment='table' and o.status='ready' and o.assigned_waiter_user_id=auth.uid() and o.waiter_handed_off_at is null),'[]'::jsonb);
end;$$;
revoke all on function public.waiter_assigned_ready_orders(uuid) from public,anon;
grant execute on function public.waiter_assigned_ready_orders(uuid) to authenticated,service_role;

create or replace function public.waiter_guest_pickup_ready_order(p_store_slug text,p_token text,p_order_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_guest public.store_guest_waiters%rowtype;v_order public.orders%rowtype;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and table_service_enabled and is_published;
 if not found then raise exception 'Loja não encontrada.';end if;
 select * into v_guest from public.store_guest_waiters where store_id=v_store.id and token_hash=extensions.digest(coalesce(p_token,''),'sha256') and revoked_at is null;
 if not found then raise exception 'Este link foi removido ou é inválido.';end if;
 select * into v_order from public.orders where id=p_order_id and store_id=v_store.id and fulfillment='table' for update;
 if not found or v_order.assigned_waiter_guest_id is distinct from v_guest.id then raise exception 'Este pedido não foi liberado para você.';end if;
 if v_order.status<>'ready' or v_order.waiter_handed_off_at is not null then raise exception 'Este pedido não está disponível para retirada.';end if;
 if v_order.waiter_picked_up_at is null then update public.orders set waiter_picked_up_at=now(),waiter_picked_up_by_guest_id=v_guest.id,waiter_picked_up_by_name=v_guest.display_name,updated_at=now() where id=p_order_id;end if;
 return jsonb_build_object('picked_up',true,'picked_up_at',coalesce(v_order.waiter_picked_up_at,now()),'picked_up_by_name',v_guest.display_name);
end;$$;
revoke all on function public.waiter_guest_pickup_ready_order(text,text,uuid) from public;
grant execute on function public.waiter_guest_pickup_ready_order(text,text,uuid) to anon,authenticated,service_role;

create or replace function public.waiter_pickup_ready_order(p_store_id uuid,p_order_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_order public.orders%rowtype;v_name text;
begin
 if auth.uid() is null then raise exception 'Entre para confirmar a retirada.';end if;
 select p.display_name into v_name from public.store_waiter_profiles p join public.store_members m on m.store_id=p.store_id and m.user_id=p.user_id and m.role='waiter' where p.store_id=p_store_id and p.user_id=auth.uid() and p.active;
 if v_name is null then raise exception 'Acesso de garçom não autorizado nesta loja.';end if;
 select * into v_order from public.orders where id=p_order_id and store_id=p_store_id and fulfillment='table' for update;
 if not found or v_order.assigned_waiter_user_id is distinct from auth.uid() then raise exception 'Este pedido não foi liberado para você.';end if;
 if v_order.status<>'ready' or v_order.waiter_handed_off_at is not null then raise exception 'Este pedido não está disponível para retirada.';end if;
 if v_order.waiter_picked_up_at is null then update public.orders set waiter_picked_up_at=now(),waiter_picked_up_by_user_id=auth.uid(),waiter_picked_up_by_name=v_name,updated_at=now() where id=p_order_id;end if;
 return jsonb_build_object('picked_up',true,'picked_up_at',coalesce(v_order.waiter_picked_up_at,now()),'picked_up_by_name',v_name);
end;$$;
revoke all on function public.waiter_pickup_ready_order(uuid,uuid) from public,anon;
grant execute on function public.waiter_pickup_ready_order(uuid,uuid) to authenticated,service_role;

create or replace function public.waiter_guest_handoff_ready_order(p_store_slug text,p_token text,p_order_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_guest public.store_guest_waiters%rowtype;v_order public.orders%rowtype;v_item public.order_items%rowtype;v_count integer:=0;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and table_service_enabled and is_published;
 if not found then raise exception 'Loja não encontrada.';end if;
 select * into v_guest from public.store_guest_waiters where store_id=v_store.id and token_hash=extensions.digest(coalesce(p_token,''),'sha256') and revoked_at is null;
 if not found then raise exception 'Este link foi removido ou é inválido.';end if;
 select * into v_order from public.orders where id=p_order_id and store_id=v_store.id and fulfillment='table' for update;
 if not found or v_order.assigned_waiter_guest_id is distinct from v_guest.id then raise exception 'Este pedido não foi liberado para você.';end if;
 if v_order.status='delivered' and v_order.waiter_handed_off_at is not null then return jsonb_build_object('delivered',true,'already_delivered',true,'actor',v_order.waiter_handed_off_by_name,'delivered_at',v_order.waiter_handed_off_at);end if;
 if v_order.status<>'ready' or v_order.waiter_picked_up_at is null then raise exception 'Confirme a retirada antes de confirmar a entrega.';end if;
 for v_item in select * from public.order_items where order_id=p_order_id and store_id=v_store.id and service_status<>'delivered' for update loop
  update public.order_items set service_status='delivered',delivered_by=null,delivered_by_display_name=v_guest.display_name,delivered_at=now() where id=v_item.id;
  insert into public.order_item_delivery_audit(store_id,order_id,order_item_id,action,actor_user_id,actor_display_name,guest_waiter_id) values(v_store.id,p_order_id,v_item.id,'delivered',null,v_guest.display_name,v_guest.id);
  v_count:=v_count+1;
 end loop;
 update public.orders set status='delivered',waiter_handed_off_at=now(),waiter_handed_off_by_guest_id=v_guest.id,waiter_handed_off_by_name=v_guest.display_name,updated_at=now() where id=p_order_id;
 return jsonb_build_object('delivered',true,'already_delivered',false,'actor',v_guest.display_name,'delivered_at',now(),'items_marked',v_count);
end;$$;
revoke all on function public.waiter_guest_handoff_ready_order(text,text,uuid) from public;
grant execute on function public.waiter_guest_handoff_ready_order(text,text,uuid) to anon,authenticated,service_role;

create or replace function public.waiter_handoff_ready_order(p_store_id uuid,p_order_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_order public.orders%rowtype;v_item public.order_items%rowtype;v_name text;v_count integer:=0;
begin
 if auth.uid() is null then raise exception 'Entre para confirmar a entrega.';end if;
 select p.display_name into v_name from public.store_waiter_profiles p join public.store_members m on m.store_id=p.store_id and m.user_id=p.user_id and m.role='waiter' where p.store_id=p_store_id and p.user_id=auth.uid() and p.active;
 if v_name is null then raise exception 'Acesso de garçom não autorizado nesta loja.';end if;
 select * into v_order from public.orders where id=p_order_id and store_id=p_store_id and fulfillment='table' for update;
 if not found or v_order.assigned_waiter_user_id is distinct from auth.uid() then raise exception 'Este pedido não foi liberado para você.';end if;
 if v_order.status='delivered' and v_order.waiter_handed_off_at is not null then return jsonb_build_object('delivered',true,'already_delivered',true,'actor',v_order.waiter_handed_off_by_name,'delivered_at',v_order.waiter_handed_off_at);end if;
 if v_order.status<>'ready' or v_order.waiter_picked_up_at is null then raise exception 'Confirme a retirada antes de confirmar a entrega.';end if;
 for v_item in select * from public.order_items where order_id=p_order_id and store_id=p_store_id and service_status<>'delivered' for update loop
  update public.order_items set service_status='delivered',delivered_by=auth.uid(),delivered_by_display_name=v_name,delivered_at=now() where id=v_item.id;
  insert into public.order_item_delivery_audit(store_id,order_id,order_item_id,action,actor_user_id,actor_display_name,guest_waiter_id) values(p_store_id,p_order_id,v_item.id,'delivered',auth.uid(),v_name,null);
  v_count:=v_count+1;
 end loop;
 update public.orders set status='delivered',waiter_handed_off_at=now(),waiter_handed_off_by_user_id=auth.uid(),waiter_handed_off_by_name=v_name,updated_at=now() where id=p_order_id;
 return jsonb_build_object('delivered',true,'already_delivered',false,'actor',v_name,'delivered_at',now(),'items_marked',v_count);
end;$$;
revoke all on function public.waiter_handoff_ready_order(uuid,uuid) from public,anon;
grant execute on function public.waiter_handoff_ready_order(uuid,uuid) to authenticated,service_role;

create or replace function public.waiter_claimed_context(p_store_slug text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_profile public.store_waiter_profiles%rowtype;
begin
 if auth.uid() is null then raise exception 'Entre para abrir o painel do garçom.';end if;
 select s.* into v_store from public.stores s join public.store_members m on m.store_id=s.id and m.user_id=auth.uid() and m.role='waiter' where s.slug=lower(trim(p_store_slug)) and s.approval_status='approved' and s.table_service_enabled;
 if not found then raise exception 'Acesso de garçom não autorizado para esta loja.';end if;
 select * into v_profile from public.store_waiter_profiles where store_id=v_store.id and user_id=auth.uid() and active;
 if not found then raise exception 'Acesso de garçom desativado.';end if;
 return jsonb_build_object('store',jsonb_build_object('id',v_store.id,'name',v_store.name,'slug',v_store.slug),'waiter',jsonb_build_object('name',v_profile.display_name,'phone',v_profile.phone),'tables',coalesce((select jsonb_agg(jsonb_build_object('id',t.id,'table_number',t.table_number,'status',t.status) order by t.table_number) from public.store_tables t where t.store_id=v_store.id and t.is_active),'[]'::jsonb),'products',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'price',p.price,'category_id',p.category_id,'sale_type',p.sale_type,'weight_label',p.weight_label) order by p.sort_order,p.name) from public.products p where p.store_id=v_store.id and p.is_available),'[]'::jsonb));
end;$$;
revoke all on function public.waiter_claimed_context(text) from public,anon;
grant execute on function public.waiter_claimed_context(text) to authenticated,service_role;
