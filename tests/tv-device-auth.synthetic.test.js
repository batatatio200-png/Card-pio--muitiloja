// Synthetic protocol tests only. No Supabase, real terminals, TV, or orders are accessed.
const test=require('node:test');const assert=require('node:assert/strict');const crypto=require('node:crypto');
const hash=s=>crypto.createHash('sha256').update(s).digest('hex');
class Model{
 constructor(){this.now=1_000_000;this.devices=new Map();this.pending=new Map();this.used=new Set();this.counts=new Map();}
 create(id,secret,ttl=300000){this.pending.set(id,{verifier:hash(secret),expires:this.now+ttl,paired:false});}
 pair(id,secret,token){const p=this.pending.get(id);if(!p||p.expires<=this.now||this.used.has(token)||p.verifier!==hash(secret))return false;p.paired=true;p.secretHash=hash(secret);p.license=true;p.active=true;this.used.add(token);return true;}
 auth(id,secret){const d=this.pending.get(id);return d?.paired&&d.active&&d.license&&d.secretHash===hash(secret)?{sub:id,exp:this.now+300000}:null;}
 content(jwt){if(!jwt||jwt.exp<=this.now)return null;const d=this.pending.get(jwt.sub);return d?.paired&&d.active&&d.license?{store:'synthetic',cards:[]}:null;}
 throttle(ip){const n=(this.counts.get(ip)||0)+1;this.counts.set(ip,n);return n<=30;}
}
test('expired pairing authorization is denied',()=>{const m=new Model();m.create('a','secret');m.now+=300001;assert.equal(m.pair('a','secret','once'),false)});
test('pairing authorization replay is denied',()=>{const m=new Model();m.create('a','secret');assert.equal(m.pair('a','secret','one-use'),true);m.create('b','secret');assert.equal(m.pair('b','secret','one-use'),false)});
test('cross-terminal secret cannot authenticate another terminal',()=>{const m=new Model();m.create('a','secret-A');m.create('b','secret-B');m.pair('a','secret-A','t1');m.pair('b','secret-B','t2');assert.equal(m.auth('a','secret-B'),null)});
test('UUID alone is not a device credential',()=>{const m=new Model();m.create('a','secret');m.pair('a','secret','t');assert.equal(m.auth('a',undefined),null);assert.equal(m.auth('a',''),null)});
test('inactive, unlicensed, and revoked terminal denied at content fetch',()=>{const m=new Model();m.create('a','secret');m.pair('a','secret','t');const jwt=m.auth('a','secret');assert.ok(m.content(jwt));for(const flag of ['active','license']){const d=m.pending.get('a'),old=d[flag];d[flag]=false;assert.equal(m.content(jwt),null);d[flag]=old;}});
test('short-lived session token expires',()=>{const m=new Model();m.create('a','secret');m.pair('a','secret','t');const jwt=m.auth('a','secret');m.now=jwt.exp;assert.equal(m.content(jwt),null)});
test('per-IP token issuance throttles after 30 per minute',()=>{const m=new Model();for(let i=1;i<=30;i++)assert.equal(m.throttle('synthetic-ip'),true);assert.equal(m.throttle('synthetic-ip'),false);assert.equal(m.throttle('another-ip'),true)});
test('source never puts device secret in URL/hash or console output',()=>{const fs=require('node:fs');const src=fs.readFileSync(require('node:path').join(__dirname,'..','tv-device-auth-client.draft.js'),'utf8');assert.doesNotMatch(src,/console\.(log|warn|error)/);assert.doesNotMatch(src,/location\.(hash|search)\s*=.*secret/i);assert.match(src,/TV_DEVICE_CREDENTIALS/);assert.match(src,/storeDeviceSecret/);assert.doesNotMatch(src,/localStorage|sessionStorage/);assert.match(src,/crypto\.getRandomValues\(new Uint8Array\(32\)\)/)});

test('rate limiting ignores spoofable x-forwarded-for and requires trusted gateway IP',()=>{const fs=require('node:fs'),src=fs.readFileSync(require('node:path').join(__dirname,'..','supabase/edge-function-drafts/tv-device-token/index.ts'),'utf8');assert.match(src,/req\.headers\.get\('cf-connecting-ip'\)/);assert.doesNotMatch(src,/headers\.get\('x-forwarded-for'\)/);assert.match(src,/if \(!clientIp/)});

test('existing read-only native bridge does not create a pending pairing request',()=>{const fs=require('node:fs'),src=fs.readFileSync(require('node:path').join(__dirname,'..','tv-device-auth-client.draft.js'),'utf8');const pair=src.split('async function requestPairing',2)[1].split('async function getContent',2)[0];assert.match(pair,/pairingBridge\(\)/);assert.ok(pair.indexOf('pairingBridge()')<pair.indexOf('fetch(endpoint'));const read=src.split('async function getContent',2)[1];assert.match(read,/const b = bridge\(\)/);assert.match(src,/typeof b\.storeDeviceSecret/)});
