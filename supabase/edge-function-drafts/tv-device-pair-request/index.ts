// DRAFT SOURCE ONLY — enforces per-IP request throttling before creating pending device.
const corsOrigin=Deno.env.get('TV_DEVICE_ALLOWED_ORIGIN')??'';
const enc=new TextEncoder();const hex=(b:Uint8Array)=>[...b].map(x=>x.toString(16).padStart(2,'0')).join('');
const h=(o:string)=>({'Access-Control-Allow-Origin':o===corsOrigin&&corsOrigin?corsOrigin:'null','Access-Control-Allow-Methods':'POST, OPTIONS','Access-Control-Allow-Headers':'authorization, apikey, content-type','Vary':'Origin','Cache-Control':'no-store, private','Content-Type':'application/json'});
const out=(s:number,b:unknown,o:string)=>new Response(JSON.stringify(b),{status:s,headers:h(o)});
Deno.serve(async req=>{
 const origin=req.headers.get('origin')??'';if(req.method==='OPTIONS')return new Response(null,{status:204,headers:h(origin)});
 if(req.method!=='POST'||origin!==corsOrigin||!corsOrigin)return out(403,{error:'forbidden'},origin);
 try{
  const {terminal_name,device_verifier_hash}=await req.json();
  if(typeof device_verifier_hash!=='string'||!/^[0-9a-f]{64}$/.test(device_verifier_hash))return out(400,{error:'bad_request'},origin);
  // Rely on trusted gateway-injected address; ignore arbitrary client forwarded headers unless platform strips/sets them.
  const ip=req.headers.get('cf-connecting-ip')||req.headers.get('x-real-ip')||'unknown';
  const rateKey=hex(new Uint8Array(await crypto.subtle.digest('SHA-256',enc.encode(ip))));
  const base=Deno.env.get('SUPABASE_URL')!, key=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
  const limit=await fetch(`${base}/rest/v1/rpc/tv_device_auth_rate_limit`,{method:'POST',headers:{apikey:key,authorization:`Bearer ${key}`,'content-type':'application/json'},body:JSON.stringify({p_rate_key:rateKey})});
// DRAFT SOURCE ONLY — enforces per-IP request throttling before creating pending device.
const corsOrigin=Deno.env.get('TV_DEVICE_ALLOWED_ORIGIN')??'';
const enc=new TextEncoder();const hex=(b:Uint8Array)=>[...b].map(x=>x.toString(16).padStart(2,'0')).join('');
const h=(o:string)=>({'Access-Control-Allow-Origin':o===corsOrigin&&corsOrigin?corsOrigin:'null','Access-Control-Allow-Methods':'POST, OPTIONS','Access-Control-Allow-Headers':'authorization, apikey, content-type','Vary':'Origin','Cache-Control':'no-store, private','Content-Type':'application/json'});
const out=(s:number,b:unknown,o:string)=>new Response(JSON.stringify(b),{status:s,headers:h(o)});
Deno.serve(async req=>{
 const origin=req.headers.get('origin')??'';if(req.method==='OPTIONS')return new Response(null,{status:204,headers:h(origin)});
 if(req.method!=='POST'||origin!==corsOrigin||!corsOrigin)return out(403,{error:'forbidden'},origin);
 try{
  const {terminal_name,device_verifier_hash}=await req.json();
  if(typeof device_verifier_hash!=='string'||!/^[0-9a-f]{64}$/.test(device_verifier_hash))return out(400,{error:'bad_request'},origin);
  // Use only the platform-injected Cloudflare client address. Never trust caller-controlled forwarded headers.
  const ip=req.headers.get('cf-connecting-ip');
  if(!ip)return out(503,{error:'rate_limit_unavailable'},origin);
  const rateKey=hex(new Uint8Array(await crypto.subtle.digest('SHA-256',enc.encode(ip))));
  const base=Deno.env.get('SUPABASE_URL')!, key=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
  const limit=await fetch(`${base}/rest/v1/rpc/tv_device_auth_rate_limit`,{method:'POST',headers:{apikey:key,authorization:`Bearer ${key}`,'content-type':'application/json'},body:JSON.stringify({p_rate_key:rateKey})});
  if(!limit.ok||await limit.json()!==true)return out(429,{error:'rate_limited'},origin);
  const created=await fetch(`${base}/rest/v1/rpc/create_tv_terminal_pairing_request_secure`,{method:'POST',headers:{apikey:key,authorization:`Bearer ${key}`,'content-type':'application/json'},body:JSON.stringify({p_terminal_name:typeof terminal_name==='string'?terminal_name:'TV / Totem',p_device_verifier_hash:device_verifier_hash,p_rate_key:rateKey})});
  if(!created.ok)return out(429,{error:'pairing_unavailable'},origin);
  return out(200,await created.json(),origin);
 }catch{return out(400,{error:'bad_request'},origin)}
});
  if(!limit.ok||await limit.json()!==true)return out(429,{error:'rate_limited'},origin);
  const created=await fetch(`${base}/rest/v1/rpc/create_tv_terminal_pairing_request_secure`,{method:'POST',headers:{apikey:key,authorization:`Bearer ${key}`,'content-type':'application/json'},body:JSON.stringify({p_terminal_name:typeof terminal_name==='string'?terminal_name:'TV / Totem',p_device_verifier_hash:device_verifier_hash,p_rate_key:rateKey})});
  if(!created.ok)return out(429,{error:'pairing_unavailable'},origin);
  return out(200,await created.json(),origin);
 }catch{return out(400,{error:'bad_request'},origin)}
});
