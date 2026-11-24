// Temporary unpublished diagnostics. Never return secret values or customer data.
export default async (request) => {
 if(request.method!=='GET') return new Response('',{status:405});
 const env=process.env;let hostname='';try{hostname=new URL(env.SUPABASE_URL||'').hostname}catch{}
 if(hostname!=='ghwzufzxshigdglyqksj.supabase.co') return Response.json({productionProject:false});
 const headers={'apikey':env.SUPABASE_SERVICE_ROLE_KEY||'', 'Authorization':'Bearer '+(env.SUPABASE_SERVICE_ROLE_KEY||''),'Content-Type':'application/json'};
 const res=await fetch(env.SUPABASE_URL.replace(/\/$/,'')+'/rest/v1/rpc/booking_public_ip_rate_limit',{method:'POST',headers,body:JSON.stringify({p_ip_fingerprint:'invalid-diagnostic'})});
 let code='';try{const result=await res.json();if(typeof result.code==='string' && /^[A-Za-z0-9_-]{1,32}$/.test(result.code))code=result.code}catch{}
 return Response.json({productionProject:true,limiterHttpStatus:res.status,errorCode:code},{headers:{'Cache-Control':'no-store'}});
};
