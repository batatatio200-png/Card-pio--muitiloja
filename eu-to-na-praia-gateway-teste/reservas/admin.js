(() => {
  const $=s=>document.querySelector(s), api=window.TourUI;
  const message=$("#admin-message"), login=$("#login-form"), workspace=$("#workspace");
  let storeId="", experiences=[], departures=[], reservations=[];
  if(!api.configured) api.show(message,"Supabase não configurado. Copie config.example.js para config.js com credenciais públicas de um ambiente de teste.","warning");
  else if(!api.client) api.show(message,"O SDK do Supabase não carregou. Verifique a conexão com a CDN.","error");
  const sayError=(prefix,error)=>api.show(message,`${prefix}: ${error?.message||"erro desconhecido"}`,"error");
  const cents=value=>Math.round(Number(value)*100);
  const localValue=value=>{const d=new Date(value);d.setMinutes(d.getMinutes()-d.getTimezoneOffset());return d.toISOString().slice(0,16)};
  const selectedStore=()=>storeId;

  async function updateSession(){
    if(!api.client)return;
    const {data:{session},error}=await api.client.auth.getSession();
    if(error){sayError("Falha ao verificar sessão",error);return;}
    const signed=!!session;
    $("#auth-panel").classList.toggle("signed-in",signed);
    $("#login-form").hidden=signed; $("#logout-button").hidden=!signed;
    workspace.hidden=!signed;
    if(signed){$("#session-indicator").textContent=`Sessão ativa · ${session.user.email||"usuário autenticado"}`;api.show(message,"Sessão autenticada. Ainda informe o UUID da loja; servidor e RLS fazem a validação de autorização.","success");}
  }
  if(api.client){api.client.auth.onAuthStateChange(()=>{setTimeout(updateSession,0)});updateSession();}

  login.addEventListener("submit",async event=>{
    event.preventDefault(); if(!api.client)return;
    const button=login.querySelector("button[type=submit]");button.disabled=true;
    try{
      const {error}=await api.client.auth.signInWithPassword({email:$("#login-email").value.trim(),password:$("#login-password").value});
      if(error)throw error;
      login.reset();await updateSession();
    }catch(error){sayError("Não foi possível entrar",error)}finally{button.disabled=false;}
  });
  $("#logout-button").addEventListener("click",async()=>{if(api.client){const {error}=await api.client.auth.signOut();if(error)sayError("Não foi possível sair",error);else{storeId="";workspace.hidden=true;await updateSession();api.show(message,"Sessão encerrada.","info");}}});

  function renderExperiences(){
    const box=$("#experience-list");box.replaceChildren();const select=$("#departure-experience");select.replaceChildren();
    if(!experiences.length)box.innerHTML='<p class="quiet-state">Nenhuma experiência cadastrada nesta loja.</p>';
    experiences.forEach(exp=>{
      const row=document.createElement("article");row.className="admin-item";
      const details=document.createElement("div");details.innerHTML=`<strong>${api.escape(exp.title)}</strong><span>${api.escape(exp.description||"Sem descrição")}</span><small>${api.money(exp.price_per_person_cents)} por pessoa · sinal ${api.money(exp.deposit_per_person_cents)} · ${exp.is_active?"publicada":"rascunho/pausada"}</small>`;
      const edit=document.createElement("button");edit.className="button small";edit.type="button";edit.textContent="Editar";edit.addEventListener("click",()=>editExperience(exp));row.append(details,edit);box.append(row);
      const opt=document.createElement("option");opt.value=exp.id;opt.textContent=exp.title;select.append(opt);
    });
    if(!experiences.length){const opt=document.createElement("option");opt.value="";opt.textContent="Cadastre uma experiência primeiro";select.append(opt);}
  }
  function renderDepartures(){
    const box=$("#departure-list");box.replaceChildren();
    if(!departures.length)box.innerHTML='<p class="quiet-state">Nenhuma saída cadastrada.</p>';
    departures.forEach(dep=>{
      const exp=experiences.find(item=>item.id===dep.experience_id);const row=document.createElement("article");row.className="admin-item";
      const details=document.createElement("div");details.innerHTML=`<strong>${api.escape(exp?.title||"Experiência indisponível")}</strong><span>${api.escape(api.dateTime(dep.starts_at))} – ${api.escape(api.dateTime(dep.ends_at))}</span><small>Capacidade: ${Number(dep.capacity)} pessoas · ${dep.is_open?"aberta":"fechada"} · fecha vendas ${api.escape(api.dateTime(dep.sales_close_at))}</small>`;
      const edit=document.createElement("button");edit.className="button small";edit.type="button";edit.textContent="Editar";edit.addEventListener("click",()=>editDeparture(dep));row.append(details,edit);box.append(row);
    });
  }
  function renderReservations(){
    const box=$("#reservation-list");box.replaceChildren();
    if(!reservations.length)box.innerHTML='<p class="quiet-state">Nenhuma reserva encontrada.</p>';
    reservations.forEach(res=>{
      const dep=departures.find(item=>item.id===res.departure_id), exp=experiences.find(item=>item.id===dep?.experience_id);
      const row=document.createElement("article");row.className="admin-item reservation-item";
      const details=document.createElement("div");details.innerHTML=`<strong>${api.escape(res.contact_name)} · ${Number(res.party_size)} pessoa(s)</strong><span>${api.escape(exp?.title||"Passeio")} · ${dep?api.escape(api.dateTime(dep.starts_at)):"saída indisponível"}</span><small>Telefone: ${api.escape(res.contact_phone_digits)} · Total: ${api.money(res.price_cents_snapshot)} · Sinal: ${api.money(res.deposit_cents_snapshot)}</small><small>${api.escape(api.statusText(res.status))} · Pagamento: ${api.escape(res.payment_status)} · código ${api.escape(res.id)}</small>`;
      row.append(details);
      if(res.status==="pending_confirmation"&&res.payment_status==="not_required"){
        const confirm=document.createElement("button");confirm.type="button";confirm.className="button small primary";confirm.textContent="Confirmar";confirm.addEventListener("click",()=>mutateReservation("tour_admin_confirm_reservation",res.id,"Confirmar esta reserva sem sinal?"));row.append(confirm);
      }
      if(["pending_confirmation","pending_payment","confirmed"].includes(res.status)&&res.payment_status!=="approved"){
        const cancel=document.createElement("button");cancel.type="button";cancel.className="button small danger";cancel.textContent="Cancelar";cancel.addEventListener("click",()=>mutateReservation("tour_admin_cancel_reservation",res.id,"Cancelar esta reserva?"));row.append(cancel);
      }
      box.append(row);
    });
  }
  async function loadStore(){
    if(!api.client)throw new Error("Configure o Supabase antes de carregar dados.");
    const id=$("#store-id").value.trim();if(!/^[0-9a-f-]{36}$/i.test(id))throw new Error("Informe um UUID de loja válido.");
    const {data:{session}}=await api.client.auth.getSession();if(!session)throw new Error("Entre com a conta de operador antes de carregar a loja.");
    storeId=id;
    const [settings,exps,deps,res]=await Promise.all([
      api.client.from("tour_booking_settings").select("store_id,enabled").eq("store_id",id).maybeSingle(),
      api.client.from("tour_experiences").select("id,store_id,title,description,price_per_person_cents,deposit_per_person_cents,is_active,created_at,updated_at").eq("store_id",id).order("created_at"),
      api.client.from("tour_departures").select("id,store_id,experience_id,starts_at,ends_at,sales_close_at,capacity,is_open").eq("store_id",id).order("starts_at"),
      api.client.from("tour_reservations").select("id,store_id,departure_id,contact_name,contact_phone_digits,party_size,price_cents_snapshot,deposit_cents_snapshot,status,payment_status,expires_at,created_at").eq("store_id",id).order("created_at",{ascending:false})
    ]);
    for(const item of [settings,exps,deps,res])if(item.error)throw item.error;
    experiences=exps.data||[];departures=deps.data||[];reservations=res.data||[];
    $("#module-enabled").checked=!!settings.data?.enabled;$("#module-enabled").disabled=false;$("#save-enabled").disabled=false;
    renderExperiences();renderDepartures();renderReservations();
    api.show(message,`Dados carregados via SELECT autenticado para loja ${id}. Ações de gravação usam somente RPCs.`,"success");
  }
  $("#store-form").addEventListener("submit",async event=>{event.preventDefault();try{await loadStore()}catch(error){sayError("Não foi possível carregar a loja",error)}});
  $("#save-enabled").addEventListener("click",async()=>{
    try{await api.rpc("tour_admin_set_enabled",{p_store_id:selectedStore(),p_enabled:$("#module-enabled").checked});api.show(message,"Configuração de reservas recebida e salva pelo servidor.","success");}
    catch(error){sayError("Servidor recusou salvar a configuração",error)}
  });

  function resetExperience(){const f=$("#experience-form");f.reset();f.elements.experience_id.value="";f.elements.deposit.value="0";$("#experience-form-title").textContent="Nova experiência";f.hidden=true;}
  function editExperience(exp){const f=$("#experience-form");f.hidden=false;f.elements.experience_id.value=exp.id;f.elements.title.value=exp.title;f.elements.description.value=exp.description||"";f.elements.price.value=(Number(exp.price_per_person_cents)/100).toFixed(2);f.elements.deposit.value=(Number(exp.deposit_per_person_cents)/100).toFixed(2);f.elements.is_active.checked=!!exp.is_active;$("#experience-form-title").textContent="Editar experiência";f.scrollIntoView({behavior:"smooth",block:"center"});}
  $("#new-experience").addEventListener("click",()=>{resetExperience();const f=$("#experience-form");f.hidden=false;f.scrollIntoView({behavior:"smooth",block:"center"})});$("#cancel-experience").addEventListener("click",resetExperience);
  $("#experience-form").addEventListener("submit",async event=>{
    event.preventDefault();const f=event.currentTarget,price=cents(f.elements.price.value),deposit=cents(f.elements.deposit.value);
    if(!Number.isSafeInteger(price)||!Number.isSafeInteger(deposit)||price<0||deposit<0||deposit>price){api.show(message,"Preço e sinal devem ser valores válidos; o sinal não pode superar o preço.","error");return;}
    try{await api.rpc("tour_admin_save_experience",{p_store_id:selectedStore(),p_experience_id:f.elements.experience_id.value||null,p_title:f.elements.title.value.trim(),p_description:f.elements.description.value.trim(),p_price_per_person_cents:price,p_deposit_per_person_cents:deposit,p_is_active:f.elements.is_active.checked});resetExperience();await loadStore();api.show(message,"Experiência gravada pelo servidor.","success");}
    catch(error){sayError("Servidor recusou salvar a experiência",error)}
  });
  function resetDeparture(){const f=$("#departure-form");f.reset();f.elements.departure_id.value="";$("#departure-form-title").textContent="Nova saída";f.hidden=true;}
  function editDeparture(dep){const f=$("#departure-form");f.hidden=false;f.elements.departure_id.value=dep.id;f.elements.experience_id.value=dep.experience_id;f.elements.starts_at.value=localValue(dep.starts_at);f.elements.ends_at.value=localValue(dep.ends_at);f.elements.sales_close_at.value=localValue(dep.sales_close_at);f.elements.capacity.value=dep.capacity;f.elements.is_open.checked=!!dep.is_open;$("#departure-form-title").textContent="Editar saída";f.scrollIntoView({behavior:"smooth",block:"center"});}
  $("#new-departure").addEventListener("click",()=>{if(!experiences.length){api.show(message,"Cadastre uma experiência antes de criar saídas.","warning");return;}resetDeparture();$("#departure-form").hidden=false;$("#departure-form").scrollIntoView({behavior:"smooth",block:"center"})});$("#cancel-departure").addEventListener("click",resetDeparture);
  $("#departure-form").addEventListener("submit",async event=>{
    event.preventDefault();const f=event.currentTarget;const starts=new Date(f.elements.starts_at.value),ends=new Date(f.elements.ends_at.value),close=new Date(f.elements.sales_close_at.value),capacity=Number(f.elements.capacity.value);
    if(!(starts>new Date())||!(ends>starts)||!(close<=starts)||!Number.isInteger(capacity)||capacity<1||capacity>5000){api.show(message,"Revise datas (término após início, fechamento até o início, saída futura) e capacidade de 1 a 5000.","error");return;}
    try{await api.rpc("tour_admin_save_departure",{p_store_id:selectedStore(),p_departure_id:f.elements.departure_id.value||null,p_experience_id:f.elements.experience_id.value,p_starts_at:starts.toISOString(),p_ends_at:ends.toISOString(),p_sales_close_at:close.toISOString(),p_capacity:capacity,p_is_open:f.elements.is_open.checked});resetDeparture();await loadStore();api.show(message,"Saída gravada pelo servidor.","success");}
    catch(error){sayError("Servidor recusou salvar a saída",error)}
  });
  async function mutateReservation(rpc,id,question){if(!confirm(question))return;try{await api.rpc(rpc,{p_store_id:selectedStore(),p_reservation_id:id});await loadStore();api.show(message,"Ação concluída pelo servidor.","success");}catch(error){sayError("Ação não confirmada pelo servidor",error)}}
  $("#refresh-reservations").addEventListener("click",async()=>{try{await loadStore()}catch(error){sayError("Falha ao atualizar reservas",error)}});
})();
