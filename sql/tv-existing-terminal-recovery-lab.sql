-- Isolated prototype only. Apply ONLY to Supabase project ejsiymcevzdxeefptvmq.
-- This schema intentionally does not integrate with public production tables/APIs.
create schema if not exists tv_recovery_lab;
revoke all on schema tv_recovery_lab from public, anon, authenticated;
grant usage on schema tv_recovery_lab to authenticated;

create table if not exists tv_recovery_lab.stores (id uuid primary key, name text not null);
create table if not exists tv_recovery_lab.store_admins (
  store_id uuid not null references tv_recovery_lab.stores(id), user_id uuid not null,
  role text not null check (role in ('owner','admin','editor')), primary key (store_id,user_id)
);
create table if not exists tv_recovery_lab.licenses (
  id uuid primary key, store_id uuid not null references tv_recovery_lab.stores(id),
  status text not null check (status in ('active','revoked','suspended'))
);
create table if not exists tv_recovery_lab.terminals (
  id uuid primary key, store_id uuid not null references tv_recovery_lab.stores(id),
  license_id uuid not null references tv_recovery_lab.licenses(id), name text not null,
  paired_at timestamptz not null, active boolean not null default true, verifier_hash text,
  schedule_ref text not null, seat_number integer not null check (seat_number > 0)
);
create table if not exists tv_recovery_lab.challenges (
  id uuid primary key default gen_random_uuid(), terminal_id uuid not null references tv_recovery_lab.terminals(id),
  store_id uuid not null, code_hash bytea not null, verifier_hash text not null check (verifier_hash ~ '^[0-9a-f]{64}$'),
  created_at timestamptz not null default clock_timestamp(), expires_at timestamptz not null,
  consumed_at timestamptz, failed_attempts integer not null default 0 check (failed_attempts between 0 and 5)
);
create unique index tv_recovery_one_pending_per_terminal on tv_recovery_lab.challenges(terminal_id) where consumed_at is null;
create table if not exists tv_recovery_lab.begin_limits (
 terminal_id uuid primary key references tv_recovery_lab.terminals(id), window_started_at timestamptz not null,
 requests integer not null check (requests between 1 and 5)
);
revoke all on all tables in schema tv_recovery_lab from public, anon, authenticated;


-- Isolated-lab backend prototype: only the server-side service role can begin.
-- The returned 8-digit code is intended for the physical TV display only and must not be logged.
drop function if exists tv_recovery_lab.begin_recovery(uuid,text,text);
create or replace function tv_recovery_lab.begin_recovery(p_terminal_id uuid,p_verifier_hash text)
returns table(challenge_id uuid,display_code text,expires_at timestamptz)
language plpgsql security definer set search_path=pg_catalog,tv_recovery_lab,extensions
as $$
declare t tv_recovery_lab.terminals%rowtype; v_now timestamptz:=clock_timestamp(); v_code text; v_bytes bytea; v_sample bigint;
begin
 if p_terminal_id is null or p_verifier_hash !~ '^[0-9a-f]{64}$' then raise exception 'invalid request' using errcode='22023'; end if;
 select * into t from tv_recovery_lab.terminals where id=p_terminal_id for update;
 if not found or not t.active or t.paired_at is null or t.verifier_hash is not null then raise exception 'recovery unavailable' using errcode='42501'; end if;
 if not exists(select 1 from tv_recovery_lab.licenses l where l.id=t.license_id and l.store_id=t.store_id and l.status='active') then raise exception 'recovery unavailable' using errcode='42501'; end if;
 if exists(select 1 from tv_recovery_lab.begin_limits b where b.terminal_id=t.id and b.window_started_at>v_now-interval '10 minutes' and b.requests>=5) then raise exception 'rate limited' using errcode='54000'; end if;
 insert into tv_recovery_lab.begin_limits(terminal_id,window_started_at,requests) values(t.id,v_now,1)
 on conflict(terminal_id) do update set requests=case when tv_recovery_lab.begin_limits.window_started_at<=v_now-interval '10 minutes' then 1 else tv_recovery_lab.begin_limits.requests+1 end, window_started_at=case when tv_recovery_lab.begin_limits.window_started_at<=v_now-interval '10 minutes' then v_now else tv_recovery_lab.begin_limits.window_started_at end;
 delete from tv_recovery_lab.challenges where terminal_id=t.id and consumed_at is null;
 v_bytes:=gen_random_bytes(4);
 v_sample:=get_byte(v_bytes,0)::bigint*16777216+get_byte(v_bytes,1)::bigint*65536+get_byte(v_bytes,2)::bigint*256+get_byte(v_bytes,3)::bigint;
 v_code:=lpad((v_sample%100000000)::text,8,'0');
 return query insert into tv_recovery_lab.challenges(terminal_id,store_id,code_hash,verifier_hash,expires_at)
 values(t.id,t.store_id,digest(v_code,'sha256'),p_verifier_hash,v_now+interval '5 minutes') returning id,v_code,tv_recovery_lab.challenges.expires_at;
end $$;

create or replace function tv_recovery_lab.digest_equal(p_a bytea,p_b bytea)
returns boolean language plpgsql immutable strict set search_path=pg_catalog
as $$
declare i integer; v_diff integer:=0;
begin
 if octet_length(p_a)<>octet_length(p_b) then return false; end if;
 for i in 0..octet_length(p_a)-1 loop v_diff:=v_diff | (get_byte(p_a,i) # get_byte(p_b,i)); end loop;
 return v_diff=0;
end $$;
revoke all on function tv_recovery_lab.digest_equal(bytea,bytea) from public,anon,authenticated;

create or replace function tv_recovery_lab.approve_recovery(p_challenge_id uuid,p_terminal_id uuid,p_display_code text)
returns boolean language plpgsql security definer set search_path=pg_catalog,tv_recovery_lab,extensions
as $$
declare c tv_recovery_lab.challenges%rowtype; t tv_recovery_lab.terminals%rowtype; v_actor uuid:=auth.uid(); v_now timestamptz:=clock_timestamp();
begin
 if v_actor is null or p_challenge_id is null or p_terminal_id is null or p_display_code !~ '^[0-9]{8}$' then return false; end if;
 select * into c from tv_recovery_lab.challenges where id=p_challenge_id and terminal_id=p_terminal_id for update;
 if not found or c.consumed_at is not null or c.expires_at<=v_now or c.failed_attempts>=5 then return false; end if;
 select * into t from tv_recovery_lab.terminals where id=c.terminal_id for update;
 if not found or not t.active or t.paired_at is null or t.store_id<>c.store_id or t.verifier_hash is not null then return false; end if;
 if not exists(select 1 from tv_recovery_lab.store_admins a where a.store_id=c.store_id and a.user_id=v_actor and a.role in ('owner','admin')) then return false; end if;
 if not exists(select 1 from tv_recovery_lab.licenses l where l.id=t.license_id and l.store_id=t.store_id and l.status='active') then return false; end if;
 if not tv_recovery_lab.digest_equal(digest(p_display_code,'sha256'),c.code_hash) then update tv_recovery_lab.challenges set failed_attempts=failed_attempts+1 where id=c.id; return false; end if;
 update tv_recovery_lab.terminals set verifier_hash=c.verifier_hash where id=t.id;
 update tv_recovery_lab.challenges set consumed_at=v_now where id=c.id;
 return true;
end $$;

revoke all on function tv_recovery_lab.begin_recovery(uuid,text) from public,anon,authenticated;
revoke all on function tv_recovery_lab.approve_recovery(uuid,uuid,text) from public,anon;
grant execute on function tv_recovery_lab.begin_recovery(uuid,text) to service_role;
grant execute on function tv_recovery_lab.approve_recovery(uuid,uuid,text) to authenticated;
