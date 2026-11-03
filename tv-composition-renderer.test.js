'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const R = require('./tv-composition-renderer.js');
const hosts=['media.example.test'];
const videoHosts=['media.example.test','youtu.be','youtube.com','www.youtube.com','m.youtube.com','vimeo.com','www.vimeo.com'];
const box=(id,type,other={})=>({id,type,x:0,y:0,w:50,h:50,...other});
const allModuleFixture={version:1,background:'#101827',textColor:'#f5f7fa',queueEnabled:false,modules:[box('cat','catalog'),box('img','image',{src:'https://media.example.test/a.jpg',fit:'cover',alt:'Oferta'}),box('vid','video',{src:'https://youtu.be/abcdefghijk',muted:true,controls:true}),box('clk','clock'),box('txt','text',{title:'Aviso',text:'Olá'}),box('queue','queue',{title:'Pedidos prontos'})]};
test('normalizes all six server-supported module types and defaults queue opt-in off',()=>{
 const n=R.normalizedLayout(allModuleFixture);assert.deepEqual(new Set(n.modules.map(m=>m.type)),new Set(['catalog','image','video','clock','text','queue']));assert.equal(n.queueEnabled,false);assert.equal(n.modules[1].fit,'cover');assert.equal(n.modules[2].muted,true);assert.equal(n.modules[2].controls,true);
});
test('queue requires opt-in both in layout and trusted server option',()=>{
 assert.equal(R.normalizedLayout({modules:allModuleFixture.modules}).queueEnabled,false);
});
test('accepts bounded non-overlapping-independent layout modules and rejects invalid bounds',()=>{
  assert.equal(R.normalizedLayout({modules:[box('a','text'),box('b','clock',{x:50,y:50})]}).modules.length,2);
  for(const invalid of [box('a','text',{x:-1}),box('a','text',{x:90,w:20}),box('a','text',{y:101}),box('a','text',{w:0}),box('bad id','text'),box('a','script'),box('a','clock')]){
    const layout={modules:[invalid]}; if(invalid.id==='a'&&invalid.type==='clock') layout.modules=[box('a','text'),invalid];
    assert.equal(R.normalizedLayout(layout),null);
  }
});
test('allowlists HTTPS media URLs; denies javascript, http, credentials, ports and unlisted hosts',()=>{
 assert.equal(R.safeAssetUrl('https://media.example.test/banner.webp',hosts),'https://media.example.test/banner.webp');
 for(const u of ['javascript:alert(1)','http://media.example.test/a.jpg','https://evil.test/a.jpg','https://user:pw@media.example.test/a.jpg','https://media.example.test:444/a.jpg']) assert.equal(R.safeAssetUrl(u,hosts),null);
});
test('video provider allowlist maps known providers to privacy-preserving embed URLs; denies arbitrary pages',()=>{
 assert.deepEqual(R.videoSource('https://youtu.be/abcdefghijk',videoHosts),{kind:'youtube',src:'https://www.youtube-nocookie.com/embed/abcdefghijk'});
 assert.equal(R.videoSource('https://youtube.com/watch?v=abcdefghijk',videoHosts).kind,'youtube');
 assert.equal(R.videoSource('https://vimeo.com/12345678',videoHosts).src,'https://player.vimeo.com/video/12345678');
 assert.equal(R.videoSource('https://evil.test/video.mp4',videoHosts),null);
 assert.equal(R.videoSource('https://media.example.test/page',videoHosts),null);
 assert.equal(R.videoSource('javascript:alert(1)',videoHosts),null);
});
test('text caps and duplicate IDs and excessive modules fail closed',()=>{
 assert.equal(R.normalizedLayout({modules:[box('one','text',{text:'x'.repeat(1000)})]}).modules[0].text.length,500);
 assert.equal(R.normalizedLayout({modules:[box('same','text'),box('same','clock')]}),null);
 assert.equal(R.normalizedLayout({modules:Array.from({length:41},(_,i)=>box('id'+i,'text'))}),null);
});
test('source module exposes renderer and test fixture remains fictional/safe',()=>{
 assert.equal(typeof R.render,'function');
 const fs=require('node:fs'),html=fs.readFileSync(require('node:path').join(__dirname,'tv-composition-renderer-fixture.html'),'utf8');
 assert.match(html,/Fixtures only/); assert.match(html,/never connected to production/i); assert.match(html,/TVCompositionRenderer/);
 assert.doesNotMatch(html,/supabase\.co|\.from\(['"]orders/);
});
