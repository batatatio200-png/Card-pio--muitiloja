alter table public.store_waiter_invites add column if not exists invited_display_name text;

create or replace function public.create_waiter_invite(p_store_id uuid,p_display_name text)
returns text language plpgsql security definer set search_path='' as $$
declare v_token text;v_store public.stores%rowtype;v_name text;
begin
 v_name:=trim(coalesce(p_display_name,''));
 if length(v_name) not between 2 and 80 then raise exception 'Informe o nome do garçom (2 a 80 caracteres).';end if;
 if auth.uid() is null or not public.is_store_admin(p_store_id) then raise exception 'Somente o responsável da loja pode convidar garçons.';end if;
 select * into v_store from public.stores where id=p_store_id and approval_status='approved' and table_service_enabled;
 if not found then raise exception 'A loja precisa estar aprovada e aceitar atendimento por mesa.';end if;
 v_token:=encode(extensions.gen_random_bytes(24),'hex');
 insert into public.store_waiter_invites(store_id,token_hash,created_by,expires_at,invited_display_name) values(p_store_id,extensions.digest(v_token,'sha256'),auth.uid(),now()+interval '7 days',v_name);
 return v_token;
end;$$;

-- Prevent older panels from issuing new invitations without a name.
create or replace function public.create_waiter_invite(p_store_id uuid)
returns text language plpgsql security definer set search_path='' as $$
begin
 raise exception 'Informe o nome do garçom para criar o convite.';
end;$$;

create or replace function public.claim_waiter_invite(p_store_slug text,p_token text,p_display_name text,p_phone text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_store public.stores%rowtype;v_invite public.store_waiter_invites%rowtype;v_display_name text;
begin
 if auth.uid() is null then raise exception 'Entre ou crie sua conta antes de aceitar o convite.';end if;
 if length(regexp_replace(coalesce(p_phone,''),'[^0-9]','','g'))<8 then raise exception 'Informe um telefone válido.';end if;
 select * into v_store from public.stores where slug=lower(trim(p_store_slug)) and approval_status='approved' and table_service_enabled;
 if not found then raise exception 'Loja sem atendimento por mesa ou não encontrada.';end if;
 select * into v_invite from public.store_waiter_invites where store_id=v_store.id and token_hash=extensions.digest(coalesce(p_token,''),'sha256') and claimed_at is null and expires_at>now() for update;
 if not found then raise exception 'Convite inválido, expirado ou já utilizado.';end if;
 v_display_name:=coalesce(nullif(trim(v_invite.invited_display_name),''),nullif(trim(coalesce(p_display_name,'')),''));
 if length(coalesce(v_display_name,'')) not between 2 and 80 then raise exception 'Convite sem nome de garçom válido; peça um novo convite ao responsável.';end if;
 if exists(select 1 from public.store_members where store_id=v_store.id and user_id=auth.uid() and role in ('owner','admin','cashier','kitchen')) then raise exception 'Esta conta já possui acesso de equipe nesta loja.';end if;
 insert into public.store_members(store_id,user_id,role) values(v_store.id,auth.uid(),'waiter') on conflict(store_id,user_id) do update set role='waiter';
 insert into public.store_waiter_profiles(store_id,user_id,display_name,phone,active) values(v_store.id,auth.uid(),v_display_name,trim(p_phone),true)
 on conflict(store_id,user_id) do update set display_name=excluded.display_name,phone=excluded.phone,active=true;
 update public.store_waiter_invites set claimed_by=auth.uid(),claimed_at=now() where id=v_invite.id;
 return jsonb_build_object('store_id',v_store.id,'store_name',v_store.name,'slug',v_store.slug,'display_name',v_display_name);
end;$$;

create or replace function public.claim_waiter_invite(p_store_slug text,p_token text,p_phone text)
returns jsonb language sql security definer set search_path='' as $$
 select public.claim_waiter_invite(p_store_slug,p_token,'',p_phone);
$$;

revoke all on function public.create_waiter_invite(uuid,text) from public,anon;
grant execute on function public.create_waiter_invite(uuid,text) to authenticated;
revoke all on function public.claim_waiter_invite(text,text,text) from public,anon;
grant execute on function public.claim_waiter_invite(text,text,text) to authenticated;
revoke all on function public.claim_waiter_invite(text,text,text,text) from public,anon;
grant execute on function public.claim_waiter_invite(text,text,text,text) to authenticated;
