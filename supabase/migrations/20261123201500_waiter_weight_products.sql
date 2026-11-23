-- Expose every available product to the waiter; sale_type and price are already
-- used by the public-order server pipeline to validate and total weighted items.
create or replace function public.waiter_claimed_context(p_store_slug text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_profile public.store_waiter_profiles%rowtype;
begin
 if auth.uid() is null then raise exception 'Entre para abrir o painel do garçom.'; end if;
 select s.* into v_store from public.stores s join public.store_members m on m.store_id=s.id and m.user_id=auth.uid() and m.role='waiter' where s.slug=lower(trim(p_store_slug)) and s.approval_status='approved' and s.table_service_enabled;
 if not found then raise exception 'Acesso de garçom não autorizado para esta loja.'; end if;
 select * into v_profile from public.store_waiter_profiles where store_id=v_store.id and user_id=auth.uid() and active;
 if not found then raise exception 'Acesso de garçom desativado.'; end if;
 return jsonb_build_object('store',jsonb_build_object('id',v_store.id,'name',v_store.name,'slug',v_store.slug),'waiter',jsonb_build_object('name',v_profile.display_name,'phone',v_profile.phone),
 'tables',coalesce((select jsonb_agg(jsonb_build_object('id',t.id,'table_number',t.table_number,'status',t.status) order by t.table_number) from public.store_tables t where t.store_id=v_store.id and t.is_active),'[]'::jsonb),
 'products',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'price',p.price,'category_id',p.category_id,'sale_type',p.sale_type,'weight_label',p.weight_label) order by p.sort_order,p.name) from public.products p where p.store_id=v_store.id and p.is_available),'[]'::jsonb));
end; $$;
