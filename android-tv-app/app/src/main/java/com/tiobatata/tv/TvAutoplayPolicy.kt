package com.tiobatata.tv

/** Requests silent HTML5 playback; rejected promises produce a visible explicit retry control. */
internal object TvAutoplayPolicy {
    val INSTALL_SCRIPT: String = """
        (function(){
          if(window.__tbMutedAutoplayInstalled)return;
          window.__tbMutedAutoplayInstalled=true;
          function retry(v){
            if(v.dataset.tvAutoplayPrepared)return; v.dataset.tvAutoplayPrepared='true';
            v.muted=true; v.defaultMuted=true; v.autoplay=true;
            var sound=document.createElement('button'); sound.type='button'; sound.textContent='Ativar som';
            sound.setAttribute('aria-label','Ativar ou desativar o som do vídeo');
            sound.style.cssText='position:absolute;z-index:10000;right:16px;bottom:16px;padding:12px 18px;font-size:18px;background:#15110de8;color:#fff;border:1px solid #ffffff44;border-radius:999px';
            sound.onclick=function(){v.muted=!v.muted;sound.textContent=v.muted?'Ativar som':'Silenciar';};
            if(v.parentElement){var vp=v.parentElement;if(getComputedStyle(vp).position==='static')vp.style.position='relative';vp.appendChild(sound);}
            var p=v.play();
            if(p&&p.catch)p.catch(function(){
              window.setTimeout(function(){
                v.muted=true;
                var second=v.play();
                if(second&&second.catch)second.catch(function(){
                  if(!v.parentElement||v.parentElement.querySelector('[data-tv-play-retry]'))return;
                  var b=document.createElement('button'); b.type='button'; b.dataset.tvPlayRetry='true';
                  b.textContent='Toque/OK para iniciar vídeo (mudo)';
                  b.setAttribute('aria-label','Tentar reproduzir o vídeo sem som');
                  b.style.cssText='position:absolute;z-index:9999;left:50%;top:50%;transform:translate(-50%,-50%);padding:16px 24px;font-size:20px;background:#f5a623;color:#111;border:0;border-radius:8px';
                  b.onclick=function(){v.muted=true;var r=v.play();if(r&&r.then)r.then(function(){b.remove()}).catch(function(){});};
                  var parent=v.parentElement;if(getComputedStyle(parent).position==='static')parent.style.position='relative';parent.appendChild(b);
                });
              },500);
            });
          }
          document.querySelectorAll('video').forEach(retry);
          document.addEventListener('click',function(e){if(e.target&&e.target.closest&&e.target.closest('[data-tv-play-retry]')){
            document.querySelectorAll('video').forEach(function(v){v.muted=true;var p=v.play();if(p&&p.catch)p.catch(function(){});});
          }});
          new MutationObserver(function(ms){ms.forEach(function(m){m.addedNodes.forEach(function(n){
            if(n.nodeType!==1)return;if(n.matches&&n.matches('video'))retry(n);if(n.querySelectorAll)n.querySelectorAll('video').forEach(retry);
          });});}).observe(document.documentElement,{childList:true,subtree:true});
        })();
    """.trimIndent()
}
