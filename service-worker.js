self.addEventListener('install',event=>{event.waitUntil(self.skipWaiting())});
self.addEventListener('activate',event=>{event.waitUntil(self.clients.claim())});
self.addEventListener('push',event=>{
 let data={};try{data=event.data?event.data.json():{}}catch{data={body:event.data?.text()||'Há uma atualização no seu painel.'}}
 const title=String(data.title||'Tio Batata').slice(0,100);
 const options={body:String(data.body||'Toque para abrir o painel.').slice(0,240),icon:data.icon||'/pwa-icon-192.png',badge:'/pwa-icon-192.png',tag:String(data.tag||'zapia-push').slice(0,100),data:{url:data.url||'/'},renotify:false,requireInteraction:false};
 event.waitUntil(self.registration.showNotification(title,options));
});
self.addEventListener('notificationclick',event=>{event.notification.close();event.waitUntil((async()=>{let target='/';try{const u=new URL(event.notification.data?.url||'/',self.location.origin);if(u.origin===self.location.origin)target=u.href}catch{}const clientsList=await self.clients.matchAll({type:'window',includeUncontrolled:true});for(const client of clientsList){if(new URL(client.url).origin===self.location.origin){await client.navigate(target);return client.focus()}}return self.clients.openWindow(target)})())});
