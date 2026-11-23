/* Public Tio Batata advertising application. Applications are pending-only; this module never publishes ads. */
(function(root){
'use strict';
function el(tag,attrs={},text=''){const n=document.createElement(tag);for(const [k,v] of Object.entries(attrs)){if(k==='class')n.className=v;else if(k==='type'||k==='required'||k==='maxLength'||k==='placeholder'||k==='min'||k==='step'||k==='autocomplete'||k==='inputMode')n[k]=v;else n.setAttribute(k,v)}if(text)n.textContent=text;return n}
function init({db,slug,anchor}){
 if(slug!=='tio-batata'||!db||!anchor)return null;
 const cta=el('button',{type:'button',class:'secondary-cta','aria-haspopup':'dialog'},'Anuncie aqui');
 cta.style.cssText='margin:12px 0;width:100%;'; anchor.insertAdjacentElement('afterend',cta);
 cta.addEventListener('click',open);let modal;
 async function open(){
  if(modal){modal.remove();modal=null}
  modal=el('dialog',{'aria-labelledby':'adApplyTitle'});modal.style.cssText='border:0;border-radius:18px;width:min(620px,calc(100% - 28px));max-height:90vh;overflow:auto;padding:24px;box-shadow:0 20px 70px #0005;color:#241b14';
  const close=el('button',{type:'button','aria-label':'Fechar'},'Fechar');close.style.cssText='float:right';close.onclick=()=>modal.close();
  const h=el('h2',{id:'adApplyTitle'},'Anuncie aqui');const intro=el('p',{},'Consulte as posições abertas e envie sua proposta. O envio não ativa anúncio nem confirma pagamento; a equipe analisa e confirma o pagamento manualmente.');
  const msg=el('p',{'aria-live':'polite'});const form=el('form');const slotLabel=el('label',{},'Posição desejada');const slots=el('select',{required:true});slots.append(el('option',{value:'',disabled:true,selected:true},'Carregando opções…'));slotLabel.append(slots);
  const choices=await db.rpc('get_public_partner_ad_slots',{p_store_slug:'tio-batata'});slots.replaceChildren(el('option',{value:'',disabled:true,selected:true},'Selecione uma posição'));
  if(choices.error||!Array.isArray(choices.data)||!choices.data.length){slots.disabled=true;slots.replaceChildren(el('option',{value:''},'No momento, não há posições configuradas para solicitação.'));msg.textContent='O Painel Mestre ainda precisa configurar posições disponíveis.'}
  (choices.data||[]).forEach(x=>{const name=x.slot_type==='featured'?'Carrossel — posição '+x.position:'Parceiros próximos — exibição vinculada à origem do QR';const price=x.asking_price==null?'':` — valor informado pelo Mestre: R$ ${Number(x.asking_price).toFixed(2).replace('.',',')}`;slots.append(el('option',{value:x.slot_key},name+price))});
  const field=(label,id,type,required,max,placeholder)=>{const l=el('label',{},label);const i=el('input',{type,required,maxLength:max,placeholder,autocomplete:type==='email'?'email':'on'});i.name=id;l.append(i);return l};
  const area=(label,id,required,max)=>{const l=el('label',{},label);const i=el('textarea',{required,maxLength:max});i.name=id;l.append(i);return l};
  form.append(slotLabel,field('E-mail para contato','email','email',true,254,''),field('Nome do negócio / nome a exibir','business_name','text',true,100,''),field('Segmento ou categoria','category','text',true,80,''),field('Cidade','city','text',true,100,''),field('Bairro ou área de atendimento (opcional)','area','text',false,100,''),field('Título curto do anúncio','ad_title','text',true,100,''),area('Descrição do anúncio','description',true,500),area('Texto promocional (opcional)','promo_text',false,180),field('Link HTTPS da arte/imagem','creative_url','url',true,500,'https://…'));
  const caution=el('p',{},'A arte deve estar hospedada em HTTPS. Não informe endereço residencial nem dados de pagamento. O link e os demais dados de contato ficam privados; esta proposta não será exibida publicamente.');
  const submit=el('button',{type:'submit'},'Enviar proposta para análise');submit.style.cssText='margin-top:16px';form.append(caution,submit);form.onsubmit=async e=>{e.preventDefault();submit.disabled=true;msg.textContent='Enviando proposta…';const d=Object.fromEntries(new FormData(form).entries());try{const {data,error}=await db.rpc('submit_partner_ad_application',{p_store_slug:'tio-batata',p_slot_key:slots.value,p_email:d.email,p_business_name:d.business_name,p_category:d.category,p_city:d.city,p_area:d.area||null,p_ad_title:d.ad_title,p_description:d.description,p_promo_text:d.promo_text||null,p_creative_url:d.creative_url});if(error)throw error;msg.textContent='Proposta recebida para análise. Status: aguardando análise e confirmação manual de pagamento. Nenhum anúncio foi ativado.';form.reset();submit.disabled=true}catch(err){msg.textContent='Não foi possível enviar: '+(err.message||'tente novamente mais tarde.');submit.disabled=false}};
  modal.append(close,h,intro,msg,form);document.body.append(modal);modal.addEventListener('click',e=>{if(e.target===modal)modal.close()});modal.addEventListener('close',()=>{modal.remove();modal=null});modal.showModal();return modal;
 }
 return cta;
}
const api={init};if(typeof module!=='undefined'&&module.exports)module.exports=api;root.PartnerAdApplication=api;
})(typeof globalThis!=='undefined'?globalThis:this);
