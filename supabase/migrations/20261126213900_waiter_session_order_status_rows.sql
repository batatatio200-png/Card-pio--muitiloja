-- Preserve separate order/status rows for every order in the customer's active waiter session.
-- Include cancelled orders rather than silently removing them from the customer's history.
create or replace function public.get_public_waiter_service_session(p_store_slug text,p_token uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_session public.waiter_service_sessions%rowtype;
begin
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and is_published;
 if not found then return jsonb_build_object('active',false,'reason','Loja indisponível.');end if;
 select * into v_session from public.waiter_service_sessions where store_id=v_store.id and public_token=p_token;
 if not found then return jsonb_build_object('active',false,'reason','QR de comanda inválido.');end if;
 if v_session.status='open' and v_session.expires_at<=now() then update public.waiter_service_sessions set status='expired',closed_at=expires_at where id=v_session.id returning * into v_session;end if;
 if v_session.status<>'open' then return jsonb_build_object('active',false,'reason',case when v_session.status='expired' then 'Esta comanda encerrou no fim do dia.' else 'Esta comanda foi encerrada pelo garçom.' end);end if;
 return jsonb_build_object(
  'active',true,'session_id',v_session.id,'customer_name',v_session.customer_name,
  'reference',v_session.location_reference,'store_name',v_store.name,'store_slug',v_store.slug,
  'expires_at',v_session.expires_at,'store_open',v_store.is_open,
  'products',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'price',p.price,'sale_type',p.sale_type,'weight_label',p.weight_label,'prep_station',p.prep_station,'available_when_closed',p.available_when_closed,'category_id',p.category_id,'description',p.description,'image_path',p.image_path) order by p.sort_order,p.name) from public.products p where p.store_id=v_store.id and p.is_available and (v_store.is_open or p.available_when_closed)),'[]'::jsonb),
  'orders',coalesce((select jsonb_agg(jsonb_build_object(
   'order_number',o.order_number,'created_at',o.created_at,'status',o.status,
   'payment_status',o.payment_status,'total',o.total,'tracking_token',o.tracking_token,
   'items',(select coalesce(jsonb_agg(jsonb_build_object('name',i.product_name_snapshot,'quantity',i.quantity,'quantity_unit',coalesce(to_jsonb(i)->>'quantity_unit','unit')) order by i.id),'[]'::jsonb) from public.order_items i where i.order_id=o.id and i.store_id=v_store.id)
  ) order by o.created_at desc) from (select * from public.orders where store_id=v_store.id and service_session_id=v_session.id order by created_at desc limit 30) o),'[]'::jsonb)
 );
end;$$;
