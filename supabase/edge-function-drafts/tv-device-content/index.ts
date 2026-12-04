// DRAFT SOURCE ONLY — not deployed. Minimal JWT verifier + live entitlement recheck.
const corsOrigin = Deno.env.get('TV_DEVICE_ALLOWED_ORIGIN') ?? '';
const enc = new TextEncoder();
const headers = (origin:string) => ({'Access-Control-Allow-Origin':origin===corsOrigin&&corsOrigin?corsOrigin:'null','Access-Control-Allow-Methods':'POST, OPTIONS','Access-Control-Allow-Headers':'authorization, apikey, content-type','Vary':'Origin','Cache-Control':'no-store, private','Pragma':'no-cache','Content-Type':'application/json'});
const out=(s:number,b:unknown,o:string)=>new Response(JSON.stringify(b),{status:s,headers:headers(o)});
const decode=(s:string)=>Uint8Array.from(atob(s.replace(/-/g,'+').replace(/_/g,'/')+'='.repeat((4-s.length%4)%4)),c=>c.charCodeAt(0));
async function verify(unsigned:string, signature:string, key:string){const k=await crypto.subtle.importKey('raw',enc.encode(key),{name:'HMAC',hash:'SHA-256'},false,['verify']);return crypto.subtle.verify('HMAC',k,decode(signature),enc.encode(unsigned));}
Deno.serve(async req=>{
 const origin=req.headers.get('origin')??'';
 if(req.method==='OPTIONS')return new Response(null,{status:204,headers:headers(origin)});
 if(req.method!=='POST'||origin!==corsOrigin||!corsOrigin)return out(403,{error:'forbidden'},origin);
 try {
  const auth=req.headers.get('authorization')||''; const token=auth.startsWith('Bearer ')?auth.slice(7):''; if(token.length>4096)return out(401,{error:'unauthorized'},origin); const parts=token.split('.');
  if(parts.length!==3||parts.some(x=>!x))return out(401,{error:'unauthorized'},origin);
  const signingKey=Deno.env.get('TV_DEVICE_JWT_SECRET')!, base=Deno.env.get('SUPABASE_URL')!, key=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
  if(!signingKey||signingKey.length<32||!base||!key)return out(503,{error:'unavailable'},origin);
  const unsigned=parts.slice(0,2).join('.');if(!await verify(unsigned,parts[2],signingKey))return out(401,{error:'unauthorized'},origin);
  const header=JSON.parse(new TextDecoder().decode(decode(parts[0]))), claims=JSON.parse(new TextDecoder().decode(decode(parts[1]))), now=Math.floor(Date.now()/1000);
  if(header.alg!=='HS256'||header.typ!=='JWT'||claims.iss!=='tv-device'||claims.aud!=='tv-content'||typeof claims.exp!=='number'||typeof claims.iat!=='number'||claims.exp<=now||claims.exp<=claims.iat||claims.exp-claims.iat>300||claims.iat>now+15||!Array.isArray(claims.scope)||!claims.scope.includes('tv:content:read')||typeof claims.sub!=='string'||typeof claims.store!=='string'||!/^[0-9a-f-]{36}$/i.test(claims.sub)||!/^[0-9a-f-]{36}$/i.test(claims.store))return out(401,{error:'unauthorized'},origin);
  // Database rechecks active/paired terminal, store publication and active license every fetch.
  const r=await fetch(`${base}/rest/v1/rpc/tv_device_minimal_content`,{method:'POST',headers:{apikey:key,authorization:`Bearer ${key}`,'content-type':'application/json'},body:JSON.stringify({p_terminal_id:claims.sub,p_expected_store_id:claims.store})});
  if(!r.ok)return out(503,{error:'unavailable'},origin);const content=await r.json();if(!content)return out(401,{error:'revoked'},origin);
  return out(200,content,origin);
 }catch{return out(400,{error:'bad_request'},origin)}
});
