'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const C = require('./tv-composition-core.js');
const storage = () => { const map = new Map(); return { getItem: k => map.get(k) ?? null, setItem: (k,v) => map.set(k,v), removeItem: k => map.delete(k), map }; };
const close = (a,b,msg='') => assert.ok(Math.abs(a-b)<1e-9, `${msg}: ${a} != ${b}`);

test('portrait selection and a larger default media module stay within portrait canvas', () => {
  const portraitAspect=9/16;
  const m=C.normalizeModule({id:'portrait',type:'media',x:8,y:9,w:90,h:30,ratio:16/9},0,portraitAspect);
  assert.equal(m.w,90); close(m.h, portraitAspect/(16/9)*90);
  assert.ok(m.x+m.w<=100 && m.y+m.h<=100);
  close(m.h/m.w,portraitAspect/(16/9));
});

test('width/height percentage controls synchronously retain bounded decimals', () => {
  let m=C.normalizeModule({id:'text',type:'text',w:30,h:25},0,9/16);
  m=C.resizeDimension(m,'w',50,9/16); close(m.w,50); close(m.h,25);
  m=C.resizeDimension(m,'h',55,9/16); close(m.w,50); close(m.h,55);
  m=C.resizeDimension(m,'w',50.5,9/16); close(m.w,50.5);
  m=C.resizeDimension(m,'h',1000,9/16); close(m.h,100); assert.ok(m.w+m.x<=100 && m.h+m.y<=100);
  m=C.resizeDimension(m,'w',-100,9/16); close(m.w,C.MIN);
});

test('locked aspect ratio remains correct when either dimension is edited, portrait and landscape', () => {
  for (const aspect of [16/9,9/16]) {
    let m=C.normalizeModule({id:'image',type:'media',x:5,y:7,w:40,h:10,ratio:16/9,lockRatio:true},0,aspect);
    m=C.resizeDimension(m,'w',50,aspect); close(m.h/m.w,aspect/(16/9));
    m=C.resizeDimension(m,'h',40,aspect); close(m.h/m.w,aspect/(16/9));
    assert.ok(m.w>=C.MIN && m.h>=C.MIN && m.x+m.w<=100+1e-9 && m.y+m.h<=100+1e-9);
  }
});

test('edge clamping keeps every resized/moved module on canvas', () => {
  let m=C.normalizeModule({id:'edge',type:'text',x:95,y:96,w:15,h:20});
  m=C.resizeDimension(m,'w',65); close(m.x,35); close(m.w,65);
  m=C.moveModule(m,99,99); close(m.x,35); close(m.y,80);
  assert.ok(m.x+m.w<=100 && m.y+m.h<=100);
});

test('store and screen switches load independent compositions; local saves persist independently', () => {
  const s=storage();
  C.saveLayout(s,'demo-store-alpha','demo-screen-landscape',{modules:[{id:'a',type:'text',w:20,h:15}]});
  C.saveLayout(s,'demo-store-alpha','demo-screen-portrait',{modules:[{id:'p',type:'clock',w:10,h:10}]},9/16);
  C.saveLayout(s,'demo-store-beta','demo-screen-landscape',{modules:[{id:'b',type:'catalog',w:25,h:30}]});
  assert.equal(C.loadLayout(s,'demo-store-alpha','demo-screen-landscape').modules[0].id,'a');
  assert.equal(C.loadLayout(s,'demo-store-alpha','demo-screen-portrait',9/16).modules[0].id,'p');
  assert.equal(C.loadLayout(s,'demo-store-beta','demo-screen-landscape').modules[0].id,'b');
  assert.equal(C.loadLayout(s,'demo-store-beta','demo-screen-portrait',9/16).modules.length,0);
});

test('video URL allowlist rejects unsafe schemes, hosts and unsupported paths', () => {
  assert.equal(C.safeVideoUrl('javascript:alert(1)'), null);
  assert.equal(C.safeVideoUrl('http://cdn.example/video.mp4'), null);
  assert.equal(C.safeVideoUrl('https://evil.example/video.mp4?redirect=youtube.com'), null);
  assert.equal(C.safeVideoUrl('https://youtube.com/watch?v=short'), null);
  assert.equal(C.safeVideoUrl('https://cdn.example/page'), null);
  assert.equal(C.safeVideoUrl('https://youtu.be/abcdefghijk'), 'https://www.youtube-nocookie.com/embed/abcdefghijk');
  assert.equal(C.safeVideoUrl('https://cdn.example/demo.webm'), 'https://cdn.example/demo.webm');
});

test('video module sound preference and validated URL persist only in local fictional layout', () => {
  const s=storage();
  const saved=C.saveLayout(s,'demo-store-alpha','demo-screen-portrait',{modules:[{id:'v',type:'video',videoUrl:'https://youtu.be/abcdefghijk',videoMuted:false,w:80,h:35}]},9/16);
  assert.equal(saved.modules[0].videoMuted,false);
  assert.equal(C.loadLayout(s,'demo-store-alpha','demo-screen-portrait',9/16).modules[0].videoUrl,'https://www.youtube-nocookie.com/embed/abcdefghijk');
  assert.equal(C.loadLayout(s,'demo-store-alpha','demo-screen-portrait',9/16).modules[0].videoMuted,false);
  const rejected=C.normalizeModule({id:'unsafe',type:'video',videoUrl:'javascript:alert(1)'},0,16/9);
  assert.equal(rejected.videoUrl,'');
});

test('normalization rejects duplicate IDs and storage is restricted to fictional IDs', () => {
  assert.throws(()=>C.storageKey('live-store-id','demo-screen-landscape'),/fictícios/);
  assert.throws(()=>C.normalizeLayout({modules:[{id:'dup'},{id:'dup'}]}),/duplicados/);
});
