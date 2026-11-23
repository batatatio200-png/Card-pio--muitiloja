(()=>{
  const isStandalone=()=>window.matchMedia('(display-mode: standalone)').matches||window.navigator.standalone===true;
  const query=new URLSearchParams(location.search);
  const invite=query.get('acesso');
  const isWaiter=location.pathname.endsWith('/waiter.html');
  const isPublicMenu=location.pathname.endsWith('/web.html');
  const storeSlug=(query.get('loja')||'').trim().toLowerCase();
  const accessStorageKey='zapia_waiter_access:'+storeSlug;
  const eligibleIdentity=(!isWaiter&&!isPublicMenu)||(storeSlug==='tio-batata'&&(!isPublicMenu||(!query.has('mesa')&&!query.has('comanda'))));
  if(!eligibleIdentity){document.querySelector('link[rel=manifest]')?.remove();return}
  let installAllowed=!isPublicMenu;
  let promptEvent=null;
  const button=document.createElement('button');
  button.type='button';button.id='pwaInstallButton';button.textContent='⬇ Instalar no celular';
  button.setAttribute('aria-label','Instalar este painel na tela inicial do celular');
  button.style.cssText='position:fixed;z-index:9998;right:14px;bottom:14px;padding:10px 14px;border:1px solid #c7d8d1;border-radius:999px;background:#fff;color:#164d41;font:700 14px system-ui,-apple-system,Segoe UI,sans-serif;box-shadow:0 3px 14px #0002;cursor:pointer;';
  const style=document.createElement('style');style.textContent='@media print{#pwaInstallButton,#pwaInstallDialog{display:none!important}}';document.head.append(style);
  const dialog=document.createElement('dialog');dialog.id='pwaInstallDialog';dialog.style.cssText='width:min(390px,calc(100% - 40px));border:0;border-radius:16px;padding:20px;color:#18251f;box-shadow:0 16px 48px #0004;font:15px/1.5 system-ui,-apple-system,Segoe UI,sans-serif;';
  dialog.innerHTML='<h2 style="margin:0 0 8px;font-size:20px">Adicionar à tela inicial</h2><div id="pwaInstallHelp"></div><button id="pwaInstallClose" type="button" style="margin-top:14px;padding:10px 14px;border:0;border-radius:9px;background:#145f56;color:white;font-weight:700">Entendi</button>';
  document.body.append(button,dialog);
  dialog.querySelector('#pwaInstallClose').onclick=()=>dialog.close();
  const help=html=>{dialog.querySelector('#pwaInstallHelp').innerHTML=html;dialog.showModal()};
  const ios=/iphone|ipad|ipod/i.test(navigator.userAgent);
  const refresh=()=>{button.hidden=isStandalone()||!installAllowed};refresh();
  if(isPublicMenu){try{const db=window.supabase.createClient(window.APP_CONFIG.SUPABASE_URL,window.APP_CONFIG.SUPABASE_PUBLISHABLE_KEY);db.from('stores').select('delivery_enabled,pickup_enabled').eq('slug',storeSlug).eq('is_published',true).maybeSingle().then(({data,error})=>{installAllowed=!error&&!!data&&(!!data.delivery_enabled||!!data.pickup_enabled);if(!installAllowed)document.querySelector('link[rel=manifest]')?.remove();refresh()}).catch(()=>{document.querySelector('link[rel=manifest]')?.remove()})}catch{document.querySelector('link[rel=manifest]')?.remove()}}
  window.addEventListener('beforeinstallprompt',event=>{event.preventDefault();promptEvent=event;refresh()});
  window.addEventListener('appinstalled',()=>{promptEvent=null;button.hidden=true});
  button.addEventListener('click',async()=>{
    if(isWaiter&&invite){try{localStorage.setItem(accessStorageKey,invite)}catch{}}
    if(isStandalone()){button.hidden=true;return}
    if(promptEvent){promptEvent.prompt();try{await promptEvent.userChoice}catch{}promptEvent=null;refresh();return}
    if(ios){help('<p>No iPhone/iPad, toque em <b>Compartilhar</b> no Safari e escolha <b>Adicionar à Tela de Início</b>. Depois abra pelo ícone criado para permitir notificações quando essa opção estiver disponível.</p>');return}
    help('<p>No navegador, abra o menu <b>⋮</b> e escolha <b>Instalar app</b> ou <b>Adicionar à tela inicial</b>. O nome deste painel aparecerá como um ícone separado.</p>');
  });
  if('serviceWorker' in navigator){window.addEventListener('load',()=>navigator.serviceWorker.register('/service-worker.js',{scope:'/'}).catch(error=>console.warn('Não foi possível registrar o app da tela inicial:',error)))}
})();
