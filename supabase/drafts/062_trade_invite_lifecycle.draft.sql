-- DRAFT ONLY — prerequisite: 061_store_trade_credit.draft.sql.
-- No service-role key is required by the invitation Edge Function. Both RPCs are
-- auth-bound SECURITY DEFINER functions with explicit grants and checks.

create or replace function public.trade_invite_create(
  p_store_id uuid, p_recipient_email text, p_customer_type text,
  p_display_name text, p_token_hash text, p_expires_at timestamptz
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare v_id uuid;
begin
  if auth.uid() is null or not public.is_store_admin(p_store_id) then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  if p_customer_type not in ('pf','cnpj')
     or length(trim(p_display_name)) not between 1 and 160
     or length(trim(p_recipient_email)) not between 4 and 254
     or p_recipient_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
     or p_token_hash !~ '^[0-9a-f]{64}$'
     or p_expires_at <= now() or p_expires_at > now() + interval '30 days' then
    raise exception 'invalid invitation' using errcode = '22023';
  end if;
  insert into public.store_trade_invites
    (store_id, recipient_email, customer_type, display_name, token_hash, status, expires_at, invited_by)
  values
    (p_store_id, lower(trim(p_recipient_email)), p_customer_type, trim(p_display_name), p_token_hash, 'approved', p_expires_at, auth.uid())
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.trade_invite_claim(p_token_hash text)
returns uuid
language plpgsql security definer set search_path = ''
as $$
declare v_inv public.store_trade_invites%rowtype; v_email text; v_confirmed timestamptz; v_customer uuid;
begin
  if auth.uid() is null or p_token_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'invalid invitation' using errcode = '42501';
  end if;
  select lower(u.email), u.email_confirmed_at into v_email, v_confirmed
  from auth.users u where u.id = auth.uid();
  if v_email is null or v_confirmed is null then
    raise exception 'verified email required' using errcode = '42501';
  end if;
  select * into v_inv from public.store_trade_invites i
  where i.token_hash = p_token_hash for update;
  if not found or v_inv.status <> 'approved' or v_inv.expires_at <= now()
     or lower(v_inv.recipient_email) <> v_email then
    raise exception 'invalid or expired invitation' using errcode = '22023';
  end if;
  insert into public.store_trade_customers
    (store_id, user_id, customer_type, display_name, email, approval_status)
  values
    (v_inv.store_id, auth.uid(), v_inv.customer_type, v_inv.display_name, v_email, 'approved')
  returning id into v_customer;
  insert into public.store_trade_credit_terms (store_id, customer_id)
  values (v_inv.store_id, v_customer);
  update public.store_trade_invites set status = 'claimed', claimed_by = auth.uid(),
    customer_id = v_customer, claimed_at = now()
  where id = v_inv.id;
  return v_customer;
end;
$$;

revoke all on function public.trade_invite_create(uuid,text,text,text,text,timestamptz) from public, anon;
revoke all on function public.trade_invite_claim(text) from public, anon;
grant execute on function public.trade_invite_create(uuid,text,text,text,text,timestamptz) to authenticated;
grant execute on function public.trade_invite_claim(text) to authenticated;
