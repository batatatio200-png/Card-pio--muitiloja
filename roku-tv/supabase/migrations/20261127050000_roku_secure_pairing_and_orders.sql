-- Roku uses a separate, high-entropy device token; terminal UUID is never an authenticator.
-- Validated in the dedicated TEST project before additive deployment to production.
ALTER TABLE public.store_tv_terminals
  ADD COLUMN IF NOT EXISTS device_verifier_hash text;

DO $roku_device_hash_check$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid='public.store_tv_terminals'::regclass
      AND conname='store_tv_terminals_device_verifier_hash_check'
  ) THEN
    ALTER TABLE public.store_tv_terminals
      ADD CONSTRAINT store_tv_terminals_device_verifier_hash_check
      CHECK (device_verifier_hash IS NULL OR device_verifier_hash ~ '^[0-9a-f]{64}$');
  END IF;
END;
$roku_device_hash_check$;

CREATE UNIQUE INDEX IF NOT EXISTS store_tv_terminals_device_verifier_hash_key
  ON public.store_tv_terminals(device_verifier_hash)
  WHERE device_verifier_hash IS NOT NULL;

CREATE OR REPLACE FUNCTION public.create_roku_tv_pairing_request(
  p_terminal_name text DEFAULT 'Tio Batata Roku'
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
DECLARE
  v_id uuid;
  v_pair_token text;
  v_device_token text;
  v_code text;
  v_name text;
BEGIN
  PERFORM pg_advisory_xact_lock(407249102813::bigint);
  DELETE FROM public.store_tv_terminals
  WHERE store_id IS NULL AND paired_at IS NULL AND pairing_expires_at<=now();
  v_name:=left(coalesce(nullif(trim(p_terminal_name),''),'Tio Batata Roku'),80);
  v_pair_token:=encode(extensions.gen_random_bytes(32),'hex');
  v_device_token:=encode(extensions.gen_random_bytes(32),'hex');
  v_code:=lpad(mod(
    pg_catalog.get_byte(pg_catalog.decode(substr(v_pair_token,1,8),'hex'),0)::bigint*16777216 +
    pg_catalog.get_byte(pg_catalog.decode(substr(v_pair_token,1,8),'hex'),1)::bigint*65536 +
    pg_catalog.get_byte(pg_catalog.decode(substr(v_pair_token,1,8),'hex'),2)::bigint*256 +
    pg_catalog.get_byte(pg_catalog.decode(substr(v_pair_token,1,8),'hex'),3)::bigint,
    100000000
  )::text,8,'0');
  INSERT INTO public.store_tv_terminals(
    store_id,terminal_name,pairing_token_hash,pairing_code_hash,pairing_attempts,
    pairing_expires_at,device_verifier_hash,paired_at,is_active,updated_at
  ) VALUES(
    NULL,v_name,encode(extensions.digest(v_pair_token,'sha256'),'hex'),
    encode(extensions.digest(v_code,'sha256'),'hex'),0,now()+interval '5 minutes',
    encode(extensions.digest(v_device_token,'sha256'),'hex'),NULL,true,now()
  ) RETURNING id INTO v_id;
  RETURN jsonb_build_object(
    'terminal_id',v_id,'code',v_code,'device_token',v_device_token,
    'expires_at',now()+interval '5 minutes'
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_roku_tv_terminal_content(
  p_terminal_id uuid,p_device_token text
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
DECLARE v_store_id uuid; v_slug text; v_store_name text; v_logo text; v_playlist_id uuid;
BEGIN
  IF p_terminal_id IS NULL OR p_device_token IS NULL
     OR p_device_token !~ '^[0-9a-f]{64}$' THEN RETURN NULL; END IF;
  SELECT t.store_id,s.slug,s.name,s.logo_path,t.playlist_id
    INTO v_store_id,v_slug,v_store_name,v_logo,v_playlist_id
  FROM public.store_tv_terminals t
  JOIN public.stores s ON s.id=t.store_id
  JOIN public.store_tv_licenses l ON l.id=t.license_id AND l.store_id=t.store_id AND l.status='active'
  WHERE t.id=p_terminal_id AND t.is_active=true AND t.paired_at IS NOT NULL
    AND t.device_verifier_hash=encode(extensions.digest(p_device_token,'sha256'),'hex')
    AND s.is_published=true AND s.approval_status='approved';
  IF v_store_id IS NULL THEN RETURN NULL; END IF;
  UPDATE public.store_tv_terminals SET last_seen_at=now() WHERE id=p_terminal_id;
  RETURN jsonb_build_object(
    'terminal_id',p_terminal_id,'store_id',v_store_id,'store_slug',v_slug,
    'store_name',v_store_name,'logo_path',v_logo,'playlist_id',v_playlist_id
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_roku_tv_order_notifications(
  p_terminal_id uuid,p_device_token text
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
DECLARE v_store_id uuid;
BEGIN
  SELECT t.store_id INTO v_store_id
  FROM public.store_tv_terminals t
  JOIN public.stores s ON s.id=t.store_id
  JOIN public.store_tv_licenses l ON l.id=t.license_id AND l.store_id=t.store_id AND l.status='active'
  WHERE t.id=p_terminal_id AND t.is_active=true AND t.paired_at IS NOT NULL
    AND t.device_verifier_hash=encode(extensions.digest(coalesce(p_device_token,''),'sha256'),'hex')
    AND s.is_published=true AND s.approval_status='approved';
  IF v_store_id IS NULL THEN RAISE EXCEPTION 'Terminal Roku não autorizado.'; END IF;
  RETURN (
    SELECT COALESCE(jsonb_agg(
      jsonb_build_object(
        'order_number',q.order_number,'status',q.status,'updated_at',q.updated_at,
        'first_name',q.first_name,'table_number',q.table_number,
        'waiter_name',q.waiter_name,'items',q.items
      ) ORDER BY CASE WHEN q.status='ready' THEN 0 ELSE 1 END,q.updated_at DESC
    ),'[]'::jsonb)
    FROM (
      SELECT o.order_number,o.status,o.updated_at,
        NULLIF(split_part(trim(coalesce(o.customer_name,'')),' ',1),'') AS first_name,
        COALESCE(NULLIF(trim(o.table_number),''),t.table_number::text) AS table_number,
        COALESCE(NULLIF(trim(o.assigned_waiter_name),''),NULLIF(trim(o.created_by_display_name),'')) AS waiter_name,
        (
          SELECT COALESCE(jsonb_agg(jsonb_build_object(
            'name',i.product_name_snapshot,'quantity',i.quantity,
            'quantity_unit',COALESCE(to_jsonb(i)->>'quantity_unit','unit')
          ) ORDER BY i.id),'[]'::jsonb)
          FROM public.order_items i
          WHERE i.store_id=o.store_id AND i.order_id=o.id
            AND COALESCE(i.service_status,'pending')<>'delivered'
        ) AS items
      FROM public.orders o
      JOIN public.store_tv_settings tv ON tv.store_id=o.store_id
      LEFT JOIN public.store_tables t ON t.id=o.table_id AND t.store_id=o.store_id
      WHERE o.store_id=v_store_id AND tv.show_order_notifications=true
        AND o.status IN ('preparing','ready')
      ORDER BY CASE WHEN o.status='ready' THEN 0 ELSE 1 END,o.updated_at DESC
      LIMIT 12
    ) q
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.create_roku_tv_pairing_request(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_roku_tv_pairing_request(text) TO anon,authenticated;
REVOKE ALL ON FUNCTION public.get_roku_tv_terminal_content(uuid,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_roku_tv_terminal_content(uuid,text) TO anon,authenticated;
REVOKE ALL ON FUNCTION public.get_roku_tv_order_notifications(uuid,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_roku_tv_order_notifications(uuid,text) TO anon,authenticated;
