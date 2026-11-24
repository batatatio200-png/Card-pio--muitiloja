-- 092: Keep public write RPCs closed until the trusted Netlify gateway is deployed.
-- Browser roles must never call the write endpoints directly.
REVOKE ALL ON FUNCTION public.booking_public_request_appointment(text,uuid,uuid,date,time,text,text,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.booking_public_request_appointment(text,uuid,uuid,date,time,text,text,text,text) TO service_role;
REVOKE ALL ON FUNCTION public.booking_public_request_stay(text,uuid,uuid,date,date,integer,text,text,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.booking_public_request_stay(text,uuid,uuid,date,date,integer,text,text,text,text) TO service_role;
