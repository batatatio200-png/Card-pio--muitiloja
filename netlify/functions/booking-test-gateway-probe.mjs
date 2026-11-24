import { makeBookingHandler } from '../booking-gateway.mjs';
export default async (request, context) => {
  if (request.method !== 'GET') return new Response('', {status:405});
  let hostname=''; try { hostname=new URL(process.env.SUPABASE_URL).hostname } catch {}
  if(hostname !== 'ejsiymcevzdxeefptvmq.supabase.co') return Response.json({testProject:false},{status:503});
  const payload={p_slug:'qa-isolation-nonexistent-20261124',p_service_id:'00000000-0000-0000-0000-000000000000',p_resource_id:'00000000-0000-0000-0000-000000000000',p_check_in:'2027-01-10',p_check_out:'2027-01-11',p_guest_count:1,p_customer_name:'Teste',p_customer_phone:'11999990000',p_customer_email:null,p_customer_note:null};
  const fake=new Request('https://example.invalid/',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(payload)});
  const response=await makeBookingHandler('booking_public_request_stay')(fake,context);
  const result=await response.json();
  return Response.json({testProject:true,gatewayStatus:response.status, outcome:result.error || 'unexpected_success'},{headers:{'Cache-Control':'no-store'}});
};
