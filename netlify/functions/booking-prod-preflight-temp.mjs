// Temporary locked-deploy production gateway preflight. Uses a nonexistent slug; creates no reservation.
import { makeBookingHandler } from '../booking-gateway.mjs';
export default async (request, context) => {
 if(request.method!=='GET') return new Response('',{status:405});
 let hostname='';try{hostname=new URL(process.env.SUPABASE_URL||'').hostname}catch{}
 if(hostname!=='ghwzufzxshigdglyqksj.supabase.co') return Response.json({productionProject:false},{status:503,headers:{'Cache-Control':'no-store'}});
 const body={p_slug:'qa-inexistente-pr140-20261124',p_service_id:'00000000-0000-0000-0000-000000000000',p_resource_id:'00000000-0000-0000-0000-000000000000',p_check_in:'2027-01-10',p_check_out:'2027-01-11',p_guest_count:1,p_customer_name:'Teste sem reserva',p_customer_phone:'11999990000',p_customer_email:null,p_customer_note:null};
 const req=new Request('https://invalid.example/',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(body)});
 const res=await makeBookingHandler('booking_public_request_stay')(req,context);const result=await res.json();
 const expected=res.status===400&&result.error==='Hospedagem não encontrada.';
 return Response.json({productionProject:true,gatewayStatus:res.status,expectedNoStore:expected},{headers:{'Cache-Control':'no-store'}});
};
