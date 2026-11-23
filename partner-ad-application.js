/* Tio Batata partner applications: per-placement, pending-only submission. */
(function(root){
'use strict';
function el(tag,attrs={},text=''){const n=document.createElement(tag);for(const [k,v] of Object.entries(attrs)){if(k==='class')n.className=v;else if(['type','required','maxLength','placeholder','min','step','autocomplete','inputMode','accept','disabled'].includes(k))n[k]=v;else n.setAttribute(k,v)}if(text)n.textContent=text;return n}
function parseRows(value){if(Array.isArray(value))return value;if(typeof value==='string'){try{const parsed=JSON.parse(value||'[]');return Array.isArray(parsed)?parsed:[]}catch(_){return []}}return []}
function init({db,slug}){
 if(slug!=='tio-batata'||!db)return null;
 async function open(slotKey,category,placementLabel,forceUnavailable=false){
  const key=String(slotKey||'');
  if(!/^home-featured-[1-5]$/.test(key)&&key!=='nearby-highlight')return null;
  const modal=el('dialog',{'aria-labelledby':'adApplyTitle'});modal.style.cssText='border:0;border-radius:18px;width:min(620px,calc(100% - 28px));max-height:90vh;overflow:auto;padding:24px;box-shadow:0 20px 70px #0005;color:#241b14';
  const close=el('button',{type:'button','aria-label':'Fechar'},'Fechar');close.style.cssText='float:right';close.onclick=()=>modal.close();
  const h=el('h2',{id:'adApplyTitle'},'Anuncie aqui');
  const intro=el('p',{},key==='nearby-highlight'?`Posição solicitada: ${placementLabel||key}. Todos os convites de parceiros próximos usam esta mesma posição única; se estiver ocupada ou indisponível, nenhuma proposta será enviada.`:`Posição solicitada: ${placementLabel||key}. A proposta fica privada; a publicação depende de disponibilidade, confirmação manual do pagamento e aprovação do Painel Mestre.`);
  const msg=el('p',{'aria-live':'polite'});
  modal.append(close,h,intro,msg);document.body.append(modal);modal.addEventListener('click',e=>{if(e.target===modal)modal.close()});modal.addEventListener('close',()=>modal.remove());modal.showModal();
  if(forceUnavailable){msg.textContent='A consulta de disponibilidade falhou. Esta posição está indisponível no momento; nenhuma proposta foi enviada.';return modal}
  let choices;
  try{choices=await db.rpc('get_public_partner_ad_slots',{p_store_slug:'tio-batata'})}catch(error){choices={error}}
  const match=!choices.error?parseRows(choices.data).find(x=>x.slot_key===key&&Number.isFinite(Number(x.asking_price))&&Number(x.asking_price)>=0):null;
  if(!match){msg.textContent='Esta posição está fechada ou indisponível no momento. O Painel Mestre precisa abri-la e configurar o preço; nenhuma proposta foi enviada.';return modal}
  msg.textContent=`Posição disponível para solicitação: R$ ${Number(match.asking_price).toFixed(2).replace('.',',')}. O valor final ficará registrado na proposta.`;
  const form=el('form');
  const field=(label,id,type,required,max,placeholder)=>{const l=el('label',{},label),i=el('input',{type,required,maxLength:max,placeholder,autocomplete:type==='email'?'email':'on'});i.name=id;if(id==='category'&&category)i.value=category;l.append(i);return l};
  const area=(label,id,required,max)=>{const l=el('label',{},label),i=el('textarea',{required,maxLength:max});i.name=id;l.append(i);return l};
  const fileLabel=el('label',{},'Arte do anúncio (JPG, PNG ou WebP; até 5 MB)');const file=el('input',{type:'file',accept:'image/jpeg,image/png,image/webp',required:true});file.name='creative_file';fileLabel.append(file);
  const preview=el('img',{alt:'Prévia da arte enviada'});preview.hidden=true;preview.style.cssText='display:block;max-width:100%;max-height:220px;object-fit:contain;margin:8px 0;border-radius:12px';let objectUrl=null;
  file.onchange=()=>{const f=file.files?.[0];preview.hidden=true;if(objectUrl)URL.revokeObjectURL(objectUrl);objectUrl=null;if(!f)return;if(!['image/jpeg','image/png','image/webp'].includes(f.type)||f.size<1||f.size>5242880){file.value='';msg.textContent='Arquivo inválido. Envie JPG, PNG ou WebP de até 5 MB; SVG não é aceito.';return}objectUrl=URL.createObjectURL(f);preview.src=objectUrl;preview.hidden=false;msg.textContent=`Posição disponível para solicitação: R$ ${Number(match.asking_price).toFixed(2).replace('.',',')}. A prévia ainda não foi enviada.`;preview.decode().catch(()=>{file.value='';preview.hidden=true;msg.textContent='A imagem não pôde ser decodificada. Envie um arquivo de imagem válido.'})};
  form.append(field('E-mail para contato (privado)','email','email',true,254,''),field('Nome do negócio / nome a exibir','business_name','text',true,100,''),field('Segmento ou categoria','category','text',true,80,''),field('Cidade','city','text',true,100,''),field('Bairro ou área de atendimento (opcional)','area','text',false,100,''),field('Título curto do anúncio','ad_title','text',true,100,''),area('Descrição do anúncio','description',true,500),area('Texto promocional (opcional)','promo_text',false,180),fileLabel,preview);
  const caution=el('p',{},'A arte é guardada de forma privada durante a análise. Não informe endereço residencial nem dados de pagamento. O e-mail nunca aparece no anúncio público.');
  const submit=el('button',{type:'submit'},'Enviar proposta para análise');submit.style.cssText='margin-top:16px';form.append(caution,submit);modal.append(form);
  form.onsubmit=async e=>{e.preventDefault();submit.disabled=true;msg.textContent='Enviando proposta…';let path=null;try{const d=Object.fromEntries(new FormData(form).entries()),f=file.files?.[0];if(!f||!['image/jpeg','image/png','image/webp'].includes(f.type)||f.size<1||f.size>5242880)throw new Error('Selecione JPG, PNG ou WebP de até 5 MB; SVG não é aceito.');const bitmap=await createImageBitmap(f);if(bitmap.width*bitmap.height>20000000){bitmap.close();throw new Error('A imagem excede 20 megapixels.')}const canvas=document.createElement('canvas');canvas.width=bitmap.width;canvas.height=bitmap.height;canvas.getContext('2d').drawImage(bitmap,0,0);bitmap.close();const safeBlob=await new Promise((resolve,reject)=>canvas.toBlob(b=>b?resolve(b):reject(new Error('Falha ao validar a imagem.')),'image/webp',0.9));if(safeBlob.size<1||safeBlob.size>5242880)throw new Error('A imagem convertida excede 5 MB.');path='tio-batata/'+crypto.randomUUID()+'.webp';const uploaded=await db.storage.from('partner-ad-pending').upload(path,safeBlob,{contentType:'image/webp',upsert:false});if(uploaded.error)throw uploaded.error;const {error}=await db.rpc('submit_partner_ad_application',{p_store_slug:'tio-batata',p_slot_key:key,p_email:d.email,p_business_name:d.business_name,p_category:d.category,p_city:d.city,p_area:d.area||null,p_ad_title:d.ad_title,p_description:d.description,p_promo_text:d.promo_text||null,p_creative_url:null,p_creative_path:path});if(error)throw error;msg.textContent='Proposta recebida para análise. Nenhum anúncio ficará público até confirmação manual do pagamento e aprovação.';form.reset();preview.hidden=true;submit.disabled=true}catch(err){msg.textContent='Não foi possível enviar: '+(err.message||'tente novamente mais tarde.');submit.disabled=false}};
  modal.addEventListener('close',()=>{if(objectUrl)URL.revokeObjectURL(objectUrl)});return modal;
 }
 if(!root.__partnerAdClickBinding){root.__partnerAdClickBinding=true;document.addEventListener('click',event=>{const cta=event.target&&event.target.closest?event.target.closest('[data-ad-slot-key]'):null;if(cta){event.preventDefault();open(cta.dataset.adSlotKey,cta.dataset.adCategory,cta.dataset.adPlacementLabel,cta.dataset.adUnavailable==='true')}})}
 const api={open};root.PartnerAdApplication=api;return api;
}
const api={init};if(typeof module!=='undefined'&&module.exports)module.exports=api;root.PartnerAdApplication=api;
})(typeof globalThis!=='undefined'?globalThis:this);
