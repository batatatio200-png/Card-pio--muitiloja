// Temporary locked-deploy configuration diagnostics; values are never returned.
import { makeBookingHandler } from '../booking-gateway.mjs';
export default async (request, context) => {
 if(request.method!=='GET') return new Response('',{status:405});
 const env=process.env; let hostname=''; try{hostname=new URL(env.SUPABASE_URL||'').hostname}catch{}
 const report={productionProject:hostname==='ghwzufzxshigdglyqksj.supabase.co',urlPresent:Boolean(env.SUPABASE_URL),serviceKeyPresent:Boolean(env.SUPABASE_SERVICE_ROLE_KEY),hmacPresent:Boolean(env.BOOKING_IP_HMAC_SECRET),hmacLengthOkay:Buffer.byteLength(env.BOOKING_IP_HMAC_SECRET||'','utf8')>=32,ipPresent:Boolean(context?.ip)};
 if(!report.productionProject||!report.urlPresent||!report.serviceKeyPresent||!report.hmacLengthOkay||!report.ipPresent) return Response.json(report,{status:200,headers:{'Cache-Control':'no-store'}});
 const body={p_slug:'qa-inexistente-pr140-20261124',p_service_id:'00000000-0000-0000-0000-000000000000',p_resource_id:'00000000-0000-0000-0000-000000000000',p_check_in:'2027-01-10',p_check_out:'2027-01-11',p_guest_count:1,p_customer_name:'Teste sem reserva',p_customer_phone:'11999990000',p_customer_email:null,p_customer_note:null};
 const req=new Request('https://invalid.example/',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(body)});
 const res=await makeBookingHandler('booking_public_request_stay')(req,context);const result=await res.json();
 return Response.json({...report,gatewayStatus:res.status,safeOutcome:result.error||'unexpected_success'},{headers:{'Cache-Control':'no-store'}});
};
