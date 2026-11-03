/* Opt-in secure TV composition path; returns false for untouched legacy fallback. */
(function(root){'use strict';
  const api={
    enabled:()=>root.APP_CONFIG?.tv_composition_enabled===true,
    async run(){
      if(!this.enabled())return false;
      const failClosed=(message)=>{const stage=document.getElementById('stage');if(stage){stage.replaceChildren();const note=document.createElement('div');note.textContent=message;note.style.cssText='display:grid;place-items:center;width:100%;height:100%;min-height:60vh;padding:2rem;box-sizing:border-box;text-align:center;background:#101827;color:#f5f7fa;font:600 clamp(1rem,3vw,2rem) system-ui,sans-serif;';stage.append(note);}const status=document.getElementById('storeMessage');if(status)status.textContent='Composição segura indisponível';return true;};
      const params=new URLSearchParams(location.search),terminalId=params.get('terminal');
      const endpoint=String(root.APP_CONFIG.SUPABASE_URL||'').replace(/\/$/,'')+'/functions/v1/';
      const bridge=root.TV_DEVICE_CREDENTIALS;
      // Android/native bridge is intentionally an explicit contract, not a URL UUID substitute.
      if(!terminalId||!bridge||typeof bridge.getDeviceSecret!=='function')return failClosed('A TV não possui credencial segura. O modo de composição está bloqueado.');
      let secret;
      try{secret=await bridge.getDeviceSecret(terminalId)}catch{return failClosed('Não foi possível acessar a credencial segura da TV.');}
      if(typeof secret!=='string'||secret.length<32)return failClosed('Credencial segura inválida. Faça o pareamento seguro antes de ativar a composição.');
      try{
        if(!/^https:\/\//i.test(endpoint)){return failClosed('Endpoint seguro indisponível.');}
        const auth=await fetch(endpoint+'tv-device-token',{method:'POST',headers:{'Content-Type':'application/json','apikey':root.APP_CONFIG.SUPABASE_PUBLISHABLE_KEY},body:JSON.stringify({terminal_id:terminalId,device_secret:secret}),cache:'no-store',credentials:'omit'});
        secret='';
        if(!auth.ok)return failClosed('Sessão da TV expirada ou revogada. Verifique o vínculo com o ADM.');
        const session=await auth.json();if(typeof session.access_token!=='string'||session.access_token.length<20)return failClosed('A API de autenticação retornou uma sessão inválida.');
        const headers={'Content-Type':'application/json','apikey':root.APP_CONFIG.SUPABASE_PUBLISHABLE_KEY,'Authorization':'Bearer '+session.access_token};
        const response=await fetch(endpoint+'tv-device-content',{method:'POST',headers,body:JSON.stringify({terminal_id:terminalId}),cache:'no-store',credentials:'omit'});
        if(!response.ok)return failClosed('A TV foi desativada, perdeu a licença ou não pôde validar o acesso.');
        const content=await response.json();
        if(content.terminal_id!==terminalId||typeof content.store_id!=='string'||typeof session.store_id!=='string'||content.store_id!==session.store_id)return failClosed('Resposta da API não corresponde a este terminal.');
        if(content.enabled!==true||!content.layout||!Number.isInteger(content.version)||content.version<1)return failClosed('Ainda não há composição aprovada para este terminal.');
        if(!Array.isArray(content.products)||content.queue_enabled!==false)return failClosed('Contrato de conteúdo inesperado; exibição bloqueada.');
        const host=new URL(root.APP_CONFIG.SUPABASE_URL).hostname;
        const renderContent=(value)=>root.TVCompositionRenderer.render(document.getElementById('stage'),{layout:value.layout,enabled:true,assetHosts:[host],videoHosts:['youtube.com','youtu.be','vimeo.com',host],data:{products:value.products,queue:[]},queueEnabled:false,locale:'pt-BR'});
        let activeContent=content, result=renderContent(content);
        if(!result.ok)return failClosed('Composição inválida; nenhuma programação de composição foi exibida.');
        const status=document.getElementById('storeMessage');if(status)status.textContent='Composição segura • versão '+String(content.version||'—');
        let version=content.version;
        setInterval(async()=>{try{const secretNow=await bridge.getDeviceSecret(terminalId);if(typeof secretNow!=='string'||secretNow.length<32){failClosed('Credencial segura indisponível; acesso bloqueado.');return;}const renewed=await fetch(endpoint+'tv-device-token',{method:'POST',headers:{'Content-Type':'application/json','apikey':root.APP_CONFIG.SUPABASE_PUBLISHABLE_KEY},body:JSON.stringify({terminal_id:terminalId,device_secret:secretNow}),cache:'no-store',credentials:'omit'});if(!renewed.ok){failClosed('Sessão expirada ou acesso revogado.');return;}const renewedSession=await renewed.json();if(typeof renewedSession.access_token!=='string'||renewedSession.store_id!==content.store_id||renewedSession.terminal_id!==terminalId){failClosed('Renovação de sessão inválida.');return;}const r=await fetch(endpoint+'tv-device-content',{method:'POST',headers:{'Content-Type':'application/json','apikey':root.APP_CONFIG.SUPABASE_PUBLISHABLE_KEY,'Authorization':'Bearer '+renewedSession.access_token},body:JSON.stringify({terminal_id:terminalId}),cache:'no-store',credentials:'omit'});if(!r.ok){failClosed('Composição indisponível ou acesso revogado.');return;}const next=await r.json();if(next.terminal_id!==terminalId||next.store_id!==content.store_id||next.enabled!==true||!next.layout||!Array.isArray(next.products)||next.queue_enabled!==false){failClosed('Contrato de composição inválido ou terminal revogado.');return;}if(next.version!==version){location.reload();return;}if(JSON.stringify(next)!==JSON.stringify(activeContent)){result.destroy();result=renderContent(next);if(!result.ok){failClosed('Atualização de conteúdo inválida.');return;}activeContent=next;}}catch{failClosed('Falha ao atualizar a composição segura.');}},60000);
        return true;
      }catch{return failClosed('Falha na autenticação segura. O modo de composição permanece bloqueado.');}
    }
  };
  root.TVDeviceComposition=api;
})(typeof globalThis!=='undefined'?globalThis:this);
