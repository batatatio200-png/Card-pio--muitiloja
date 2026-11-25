export default async (request, context) => {
  if (request.method !== 'POST') return new Response(null, {status:405});
  if (request.headers.get('apikey') !== 'isolated-dummy-key-no-real-access') return new Response(null, {status:401});
  const {name} = context.params;
  if (name === 'tour_public_ip_rate_limit') return Response.json({allowed:false,retry_after_seconds:120});
  if (name === 'tour_public_request_reservation') {
    const body = await request.json();
    if (body.p_store_slug === 'test-error') return Response.json({message:'Loja indisponível.'},{status:400});
    return Response.json([{reservation_id:'TEST-ONLY-NO-RECORD',booking_status:'pending_confirmation',payment_status:'not_required'}]);
  }
  return new Response(null, {status:404});
};
export const config = {path:'/rest/v1/rpc/:name'};
