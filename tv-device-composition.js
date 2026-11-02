/* Opt-in secure TV composition path; returns false for untouched legacy fallback. */
(function(root){'use strict';
  const api={
    enabled:()=>root.APP_CONFIG?.tv_composition_enabled===true,
    async run(){
      if(!this.enabled())return false;
      const params=new URLSearchParams(location.search),terminalId=params.get('terminal');
      const endpoint=String(root.APP_CONFIG.SUPABASE_URL||'').replace(/\/$/,'')+'/functions/v1/';
      const bridge=root.TV_DEVICE_CREDENTIALS;
      // Android/native bridge is intentionally an explicit contract, not a URL UUID substitute.
      if(!terminalId||!bridge||typeof bridge.getDeviceSecret!=='function')return false;
      let secret;
      try{secret=await bridge.getDeviceSecret(terminalId)}catch{return false;}
      if(typeof secret!=='string'||secret.length<32)return false;
      try{
        const auth=await fetch(endpoint+'tv-device-session',{method:'POST',headers:{'Content-Type':'application/json','apikey':root.APP_CONFIG.SUPABASE_PUBLISHABLE_KEY},body:JSON.stringify({terminal_id:terminalId,device_secret:secret}),cache:'no-store',credentials:'omit'});
        secret='';
        if(!auth.ok)return false;
        const session=await auth.json();if(typeof session.access_token!=='string'||session.access_token.length<20)return false;
        const headers={'Content-Type':'application/json','apikey':root.APP_CONFIG.SUPABASE_PUBLISHABLE_KEY,'Authorization':'Bearer '+session.access_token};
        const response=await fetch(endpoint+'tv-device-content',{method:'POST',headers,body:JSON.stringify({terminal_id:terminalId}),cache:'no-store',credentials:'omit'});
        if(!response.ok)return false;
        const content=await response.json();
        if(content.terminal_id&&content.terminal_id!==terminalId)return false;
        if(content.enabled!==true||!content.layout)return false;
        const host=new URL(root.APP_CONFIG.SUPABASE_URL).hostname;
        const result=root.TVCompositionRenderer.render(document.getElementById('stage'),{layout:content.layout,enabled:true,assetHosts:[host],videoHosts:['youtube.com','youtu.be','vimeo.com',host],data:{products:Array.isArray(content.products)?content.products:[],queue:Array.isArray(content.queue)?content.queue:[]},queueEnabled:content.queue_enabled===true,locale:'pt-BR'});
        if(!result.ok)return false;
        const status=document.getElementById('storeMessage');if(status)status.textContent='Composição segura • versão '+String(content.version||'—');
        const version=content.version;
        setInterval(async()=>{try{const r=await fetch(endpoint+'tv-device-content',{method:'POST',headers,body:JSON.stringify({terminal_id:terminalId}),cache:'no-store',credentials:'omit'});if(!r.ok)return;const next=await r.json();if(next.enabled!==true||next.terminal_id&&next.terminal_id!==terminalId)return;if(next.version!==version)location.reload()}catch{}},60000);
        return true;
      }catch{return false;}
    }
  };
  root.TVDeviceComposition=api;
})(typeof globalThis!=='undefined'?globalThis:this);
