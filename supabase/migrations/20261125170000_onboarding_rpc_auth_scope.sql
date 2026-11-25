-- Keep store-onboarding RPCs available to signed-in users only.
-- Authorization checks inside SECURITY DEFINER functions remain in place;
-- this removes the unnecessary anonymous/PostgREST execute surface.

revoke all on function public.request_store(text,text,text)
  from public, anon;
grant execute on function public.request_store(text,text,text)
  to authenticated;

revoke all on function public.request_store(text,text,text,text)
  from public, anon;
grant execute on function public.request_store(text,text,text,text)
  to authenticated;

revoke all on function public.report_store_setup_payment(uuid)
  from public, anon;
grant execute on function public.report_store_setup_payment(uuid)
  to authenticated;

revoke all on function public.get_store_setup_payment_info(uuid)
  from public, anon;
grant execute on function public.get_store_setup_payment_info(uuid)
  to authenticated;

revoke all on function public.get_platform_settings()
  from public, anon;
grant execute on function public.get_platform_settings()
  to authenticated;

revoke all on function public.save_platform_settings(boolean,numeric,text,text)
  from public, anon;
grant execute on function public.save_platform_settings(boolean,numeric,text,text)
  to authenticated;

revoke all on function public.save_platform_settings(boolean,numeric,text,text,text)
  from public, anon;
grant execute on function public.save_platform_settings(boolean,numeric,text,text,text)
  to authenticated;

revoke all on function public.get_platform_admin_queue()
  from public, anon;
grant execute on function public.get_platform_admin_queue()
  to authenticated;

revoke all on function public.decide_store_setup_payment(uuid,text)
  from public, anon;
grant execute on function public.decide_store_setup_payment(uuid,text)
  to authenticated;
