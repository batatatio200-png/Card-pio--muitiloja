(() => {
  const $ = s => document.querySelector(s), api = window.TourUI;
  const status = $("#system-status"), form = $("#lookup-form"), departuresList = $("#departures-list");
  const experienceSection=$("#experiences-section"), experienceList=$("#experiences-list"), departureSection=$("#departures-section");
  const reservationPanel = $("#reservation-panel"), result = $("#reservation-result");
  let selected = null, selectedExperience=null, pendingKey = null, pendingSignature = null;
  const today = new Date(); today.setMinutes(today.getMinutes()-today.getTimezoneOffset());
  $("#date-from").value = today.toISOString().slice(0,10);
  $("#date-from").min = today.toISOString().slice(0,10);
  if (!api.configured) api.show(status,"Conexão não configurada. O catálogo e as reservas ficam indisponíveis até configurar a chave pública do Supabase.","warning");
  else api.show(status,"Catálogo conectado. As atividades e vagas aparecem somente quando publicadas pelo operador.","info");

  const params = new URLSearchParams(location.search);
  if(params.get("slug")) $("#store-slug").value=params.get("slug");
  if(params.get("date")) $("#date-from").value=params.get("date");

  function dateRange(){
    const value=$("#date-from").value;
    const from=new Date(`${value}T00:00:00`);
    if(!value||Number.isNaN(from.getTime()))throw new Error("Informe uma data válida.");
    const to=new Date(from);to.setDate(to.getDate()+30);
    return {from:from.toISOString(),to:to.toISOString()};
  }

  function renderExperiences(rows){
    experienceList.replaceChildren();experienceSection.hidden=false;departureSection.hidden=true;reservationPanel.hidden=true;
    if(!Array.isArray(rows)||rows.length===0){$("#experiences-state").textContent="Ainda não há atividades publicadas nesta loja.";return;}
    $("#experiences-state").textContent=`${rows.length} experiência(s) disponível(is). Escolha uma para consultar as datas.`;
    rows.forEach(exp=>{
      const card=document.createElement("article");card.className="experience-card";
      const content=document.createElement("div");content.className="experience-copy";
      const title=document.createElement("h3");title.textContent=exp.title;
      const description=document.createElement("p");description.textContent=exp.description||"Consulte os detalhes com o operador.";
      const price=document.createElement("strong");price.textContent=`${api.money(exp.price_per_person_cents)} por participante`;
      content.append(title,description,price);
      const button=document.createElement("button");button.type="button";button.className="button secondary";button.textContent="Ver datas";
      button.addEventListener("click",()=>loadDepartures(exp));
      card.append(content,button);experienceList.append(card);
    });
  }

  function renderDepartures(rows){
    departuresList.replaceChildren();
    if(!Array.isArray(rows)||rows.length===0){$("#departures-state").textContent="Nenhuma data com vagas nos próximos 30 dias.";return;}
    $("#departures-state").textContent=`${rows.length} horário(s) encontrado(s). Selecione uma opção para solicitar.`;
    rows.forEach(row=>{
      const card=document.createElement("article");card.className="departure-card";
      const time=document.createElement("div");
      const starts=document.createElement("strong");starts.textContent=api.dateTime(row.starts_at);
      const ends=document.createElement("span");ends.textContent=`Término: ${api.dateTime(row.ends_at)}`;
      time.append(starts,ends);
      const info=document.createElement("div");info.className="departure-info";
      const seats=document.createElement("strong");seats.textContent=`${Number(row.available_seats)||0} vagas`;
      const price=document.createElement("span");price.textContent=`${api.money(row.price_per_person_cents)} por participante`;
      const deposit=document.createElement("span");deposit.textContent=Number(row.deposit_per_person_cents)>0?`Sinal: ${api.money(row.deposit_per_person_cents)} por participante · pagamento online não disponível`:"Sem sinal online nesta versão";
      info.append(seats,price,deposit);
      const button=document.createElement("button");button.type="button";button.className="button secondary";button.textContent="Escolher";
      button.disabled=Number(row.available_seats)<1;button.addEventListener("click",()=>choose(row));
      card.append(time,info,button);departuresList.append(card);
    });
  }

  async function loadCatalog(){
    const slug=$("#store-slug").value.trim();
    if(!/^[a-z0-9-]{1,120}$/i.test(slug))throw new Error("Confira o código da loja.");
    dateRange();$("#experiences-state").textContent="Carregando atividades…";experienceSection.hidden=false;
    const rows=await api.rpc("tour_public_list_experiences",{p_store_slug:slug});
    api.show(status,"Catálogo carregado do servidor.","success");renderExperiences(rows);
  }

  async function loadDepartures(exp){
    selectedExperience=exp;selected=null;reservationPanel.hidden=true;departureSection.hidden=false;departuresList.replaceChildren();
    $("#selected-experience").textContent=`${exp.title} · ${api.money(exp.price_per_person_cents)} por participante`;
    $("#departures-state").textContent="Consultando datas e vagas…";
    departureSection.scrollIntoView({behavior:"smooth",block:"start"});
    try{
      const range=dateRange();
      const rows=await api.rpc("tour_public_list_departures",{
        p_store_slug:$("#store-slug").value.trim(),p_experience_id:exp.experience_id,p_from:range.from,p_to:range.to
      });
      renderDepartures(rows);
    }catch(error){$("#departures-state").textContent="Não foi possível carregar as datas.";api.show(status,`Consulta indisponível: ${error.message||"erro do servidor"}.`,"error");}
  }

  function choose(row){
    selected=row;result.hidden=true;reservationPanel.hidden=false;updatePriceNote();
    $("#selected-departure").textContent=`${selectedExperience?.title||"Experiência"} · ${api.dateTime(row.starts_at)} · ${Number(row.available_seats)} vagas disponíveis`;
    reservationPanel.scrollIntoView({behavior:"smooth",block:"start"});
  }
  function updatePriceNote(){
    if(!selected)return;
    const count=Math.max(1,Math.min(50,Number($("#party-size").value)||1));
    const perPerson=Number(selected.price_per_person_cents)||0,deposit=Number(selected.deposit_per_person_cents)||0;
    $("#price-note").textContent=`${selectedExperience?.title||"Experiência"}: ${api.money(perPerson)} por participante · ${count} participante(s): ${api.money(perPerson*count)}. ${deposit>0?`Sinal exigido: ${api.money(deposit*count)} no total; esta solicitação fica bloqueada até integrar o pagamento.`:"A solicitação ficará pendente de confirmação pelo operador."}`;
  }
  $("#party-size").addEventListener("input",updatePriceNote);
  form.addEventListener("submit",async event=>{
    event.preventDefault();experienceList.replaceChildren();departureSection.hidden=true;reservationPanel.hidden=true;
    $("#experiences-state").textContent="Carregando atividades…";
    try{await loadCatalog();experienceSection.scrollIntoView({behavior:"smooth",block:"start"});}
    catch(error){experienceSection.hidden=false;$("#experiences-state").textContent="Não foi possível carregar o catálogo.";api.show(status,`Catálogo indisponível: ${error.message||"erro do servidor"}.`,"error");}
  });

  $("#reservation-form").addEventListener("submit",async event=>{
    event.preventDefault();if(!selected)return;
    const reservationForm=event.currentTarget,button=$("#submit-reservation");
    const partySize=Number(reservationForm.elements.party_size.value),digits=reservationForm.elements.contact_phone.value.replace(/\D/g,"");
    if(!Number.isInteger(partySize)||partySize<1||partySize>50||digits.length<8||digits.length>15){api.show(result,"Confira a quantidade de participantes e o telefone (8 a 15 dígitos).","error");return;}
    if(Number(selected.deposit_per_person_cents)>0){api.show(result,"Não é possível enviar: esta experiência exige sinal, mas o pagamento ainda não está integrado. Nenhuma reserva foi criada.","warning");return;}
    const request={p_store_slug:$("#store-slug").value.trim(),p_departure_id:selected.departure_id,p_party_size:partySize,p_contact_name:reservationForm.elements.contact_name.value.trim(),p_contact_phone:digits};
    const signature=JSON.stringify(request);if(!pendingKey||signature!==pendingSignature){pendingKey=api.uuid();pendingSignature=signature;}
    button.disabled=true;button.textContent="Enviando…";
    try{
      const rows=await api.requestReservation({...request,p_idempotency_key:pendingKey});
      const booking=Array.isArray(rows)?rows[0]:rows;
      if(!booking?.reservation_id||!booking?.booking_status)throw new Error("O servidor não retornou uma solicitação identificável; não considere a vaga reservada.");
      const message=`Solicitação registrada pelo servidor · código ${booking.reservation_id} · ${api.statusText(booking.booking_status)}. ${booking.expires_at?`Prazo: ${api.dateTime(booking.expires_at)}. `:""}Aguarde a confirmação do operador; não há cobrança online nesta página.`;
      api.show(result,message,booking.booking_status==="confirmed"?"success":"warning");pendingKey=null;pendingSignature=null;reservationForm.reset();$("#party-size").value="1";updatePriceNote();
    }catch(error){api.show(result,`O servidor não confirmou a solicitação: ${error.message||"erro desconhecido"}. Não considere a vaga reservada.`,"error");}
    finally{button.disabled=false;button.textContent="Enviar solicitação";}
  });
  if(params.get("slug"))form.requestSubmit();
})();
