-- Phase 5 security draft: require server-side Netlify gateway for public booking writes.
-- The only IP source is Netlify Functions context.ip, HMACed in the gateway.
-- Never derive identity from request.headers / X-Forwarded-For in PostgREST.
-- Apply this after 083-090 and only after the Netlify gateway environment is configured.

CREATE SCHEMA IF NOT EXISTS booking_private;
REVOKE ALL ON SCHEMA booking_private FROM PUBLIC, anon, authenticated, service_role;

CREATE TABLE IF NOT EXISTS booking_private.public_booking_ip_rate_limits (
  ip_fingerprint text PRIMARY KEY CHECK (ip_fingerprint ~ '^[0-9a-f]{64}$'),
  window_started_at timestamptz NOT NULL,
  request_count integer NOT NULL CHECK (request_count >= 1),
  updated_at timestamptz NOT NULL DEFAULT now()
);
REVOKE ALL ON TABLE booking_private.public_booking_ip_rate_limits FROM PUBLIC, anon, authenticated, service_role;
CREATE INDEX IF NOT EXISTS public_booking_ip_rate_limits_updated_idx
  ON booking_private.public_booking_ip_rate_limits(updated_at);

-- One durable, atomic bucket per HMACed client IP (/32 IPv4 or /64 IPv6), shared
-- by both appointment and stay writes. A single stored row per IP avoids unbounded
-- growth. Requests after the ceiling still update only the saturated count.
CREATE OR REPLACE FUNCTION public.booking_public_ip_rate_limit(p_ip_fingerprint text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=''
AS $$
DECLARE
  v_now timestamptz := pg_catalog.clock_timestamp();
  v_window timestamptz;
  v_count integer;
  v_bucket_window timestamptz;
  v_limit constant integer := 12;
  v_window_seconds constant integer := 600;
BEGIN
  IF p_ip_fingerprint IS NULL OR p_ip_fingerprint !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'Trusted client fingerprint required.';
  END IF;

  v_window := pg_catalog.to_timestamp(
    pg_catalog.floor(extract(epoch FROM v_now) / v_window_seconds) * v_window_seconds
  );

  INSERT INTO booking_private.public_booking_ip_rate_limits AS current_bucket
    (ip_fingerprint, window_started_at, request_count, updated_at)
  VALUES (p_ip_fingerprint, v_window, 1, v_now)
  ON CONFLICT (ip_fingerprint) DO UPDATE
    SET window_started_at = greatest(current_bucket.window_started_at, v_window),
        request_count = CASE
          WHEN current_bucket.window_started_at < v_window THEN 1
          ELSE least(current_bucket.request_count + 1, v_limit + 1)
        END,
        updated_at = v_now
  RETURNING request_count, window_started_at INTO v_count, v_bucket_window;

  -- Keep storage bounded without requiring pg_cron: remove at most 256 stale
  -- prefixes older than a day on each call. Recheck updated_at before deletion.
  DELETE FROM booking_private.public_booking_ip_rate_limits AS stale_bucket
  WHERE stale_bucket.ip_fingerprint IN (
    SELECT candidate.ip_fingerprint
    FROM booking_private.public_booking_ip_rate_limits AS candidate
    WHERE candidate.updated_at < v_now - interval '1 day'
    ORDER BY candidate.updated_at
    LIMIT 256
  )
    AND stale_bucket.updated_at < v_now - interval '1 day';

  RETURN pg_catalog.jsonb_build_object(
    'allowed', v_count <= v_limit,
    'retry_after_seconds', CASE
      WHEN v_count <= v_limit THEN 0
      ELSE greatest(1, pg_catalog.ceil(extract(epoch FROM (v_bucket_window + pg_catalog.make_interval(secs => v_window_seconds) - pg_catalog.clock_timestamp())))::integer)
    END
  );
END;
$$;

-- No browser role may call the limiter or either write RPC directly. Netlify's
-- function holds the service-role secret and calls these RPCs server-to-server.
REVOKE ALL ON FUNCTION public.booking_public_ip_rate_limit(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.booking_public_ip_rate_limit(text) TO service_role;

REVOKE ALL ON FUNCTION public.booking_public_request_appointment(text,uuid,uuid,date,time,text,text,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.booking_public_request_appointment(text,uuid,uuid,date,time,text,text,text,text) TO service_role;

REVOKE ALL ON FUNCTION public.booking_public_request_stay(text,uuid,uuid,date,date,integer,text,text,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.booking_public_request_stay(text,uuid,uuid,date,date,integer,text,text,text,text) TO service_role;

COMMENT ON TABLE booking_private.public_booking_ip_rate_limits IS
  'One 10-minute booking-write rate bucket per HMAC-SHA256 IP prefix; no clear IP address is stored.';
COMMENT ON FUNCTION public.booking_public_ip_rate_limit(text) IS
  'Server-only atomic IP limiter; callable only by service_role held by the trusted Netlify gateway.';
