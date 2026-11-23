create or replace function public.waiter_guest_table_statuses(p_store_slug text,p_token text)
returns jsonb
language plpgsql stable security definer
set search_path=''
as $$
declare v_store public.stores%rowtype;
begin
 select * into v_store from public.stores
 where slug=lower(trim(p_store_slug)) and approval_status='approved' and table_service_enabled and is_published;
 if not found then raise exception 'Loja sem atendimento por mesa ou não encontrada.';end if;
 if not exists(select 1 from public.store_guest_waiters w where w.store_id=v_store.id and w.token_hash=extensions.digest(coalesce(p_token,''),'sha256') and w.revoked_at is null) then
  raise exception 'Link do garçom removido ou inválido.';
 end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',t.id,'table_number',t.table_number,'status',t.status) order by t.table_number) from public.store_tables t where t.store_id=v_store.id and t.is_active),'[]'::jsonb);
end;
$$;

create or replace function public.waiter_claimed_table_statuses(p_store_slug text)
returns jsonb
language plpgsql stable security definer
set search_path=''
as $$
declare v_store public.stores%rowtype;
begin
 if auth.uid() is null then raise exception 'Entre no painel do garçom.';end if;
 select s.* into v_store from public.stores s
 join public.store_members m on m.store_id=s.id and m.user_id=auth.uid() and m.role='waiter'
 where s.slug=lower(trim(p_store_slug)) and s.approval_status='approved' and s.table_service_enabled;
 if not found or not exists(select 1 from public.store_waiter_profiles p where p.store_id=v_store.id and p.user_id=auth.uid() and p.active) then
  raise exception 'Acesso de garçom não autorizado ou desativado.';
 end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',t.id,'table_number',t.table_number,'status',t.status) order by t.table_number) from public.store_tables t where t.store_id=v_store.id and t.is_active),'[]'::jsonb);
end;
$$;
revoke all on function public.waiter_guest_table_statuses(text,text) from public;
grant execute on function public.waiter_guest_table_statuses(text,text) to anon,authenticated,service_role;
revoke all on function public.waiter_claimed_table_statuses(text) from public,anon;
grant execute on function public.waiter_claimed_table_statuses(text) to authenticated,service_role;
