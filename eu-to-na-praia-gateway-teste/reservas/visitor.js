(() => {
  const $ = s => document.querySelector(s), api = window.TourUI;
  const status = $("#system-status"), form = $("#lookup-form"), list = $("#departures-list");
  const reservationPanel = $("#reservation-panel"), result = $("#reservation-result");
  let selected = null, pendingKey = null, pendingSignature = null;
  const today = new Date(); today.setMinutes(today.getMinutes()-today.getTimezoneOffset());
  $("#date-from").value = today.toISOString().slice(0,10);
  $("#date-from").min = today.toISOString().slice(0,10);
  if (!api.configured) api.show(status,"Conexão não configurada. A consulta ao servidor ficará indisponível até configurar um ambiente de teste.","warning");
  else api.show(status,"Conexão configurada. Experiências e saídas reais dependem da ativação e publicação pelo operador.","info");

  const params = new URLSearchParams(location.search);
  for (const key of ["slug","experience_id","date"]) if (params.get(key)) {
    const field = form.elements.namedItem(key); if (field) field.value = params.get(key);
  }

  function renderDepartures(rows) {
    list.replaceChildren();
    if (!Array.isArray(rows) || rows.length === 0) {
      $("#departures-state").textContent = "Nenhuma saída disponível neste período."; return;
    }
    $("#departures-state").textContent = `${rows.length} saída(s) encontrada(s). Selecione uma para solicitar.`;
    rows.forEach(row => {
      const card = document.createElement("article"); card.className="departure-card";
      const time = document.createElement("div"); time.innerHTML = `<strong>${api.escape(api.dateTime(row.starts_at))}</strong><span>Até ${api.escape(api.dateTime(row.ends_at))}</span>`;
      const info = document.createElement("div"); info.className="departure-info";
      const seats=document.createElement("strong"); seats.textContent = `${Number(row.available_seats)||0} vagas`;
      const price=document.createElement("span"); price.textContent=`${api.money(row.price_per_person_cents)} por pessoa`;
      const deposit=document.createElement("span"); deposit.textContent=Number(row.deposit_per_person_cents)>0 ? `Sinal por pessoa: ${api.money(row.deposit_per_person_cents)} — pagamento ainda não disponível` : "Sem sinal online nesta versão";
      info.append(seats,price,deposit);
      const btn=document.createElement("button"); btn.type="button"; btn.className="button secondary"; btn.textContent="Escolher";
      btn.disabled=Number(row.available_seats)<1; btn.addEventListener("click",()=>choose(row));
      card.append(time,info,btn); list.append(card);
    });
  }
  function choose(row) {
    selected=row; result.hidden=true; reservationPanel.hidden=false;
    $("#selected-departure").textContent=`Saída em ${api.dateTime(row.starts_at)} · ${Number(row.available_seats)} vagas disponíveis`;
    updatePriceNote();
    reservationPanel.scrollIntoView({behavior:"smooth",block:"start"});
  }
  function updatePriceNote() {
    if (!selected) return;
    const count=Math.max(1,Math.min(50,Number($("#party-size").value)||1));
    const perPerson=Number(selected.price_per_person_cents)||0;
    const deposit=Number(selected.deposit_per_person_cents)||0;
    $("#price-note").textContent=`Passeio: ${api.money(perPerson)} por pessoa · ${count} pessoa(s): ${api.money(perPerson*count)}. ${deposit>0 ? `Sinal exigido: ${api.money(deposit*count)} no total; pagamento indisponível, então esta reserva não pode ser confirmada por esta interface.` : "A solicitação ficará pendente de confirmação pelo operador."}`;
  }
  $("#party-size").addEventListener("input",updatePriceNote);
  form.addEventListener("submit",async event=>{
    event.preventDefault(); list.replaceChildren(); reservationPanel.hidden=true; selected=null;
    const slug=form.elements.slug.value.trim(), experienceId=form.elements.experience_id.value.trim();
    if (!/^[a-z0-9-]{1,120}$/i.test(slug) || !/^[0-9a-f-]{36}$/i.test(experienceId)) {
      api.show(status,"Confira o slug da loja e o UUID da experiência.","error"); return;
    }
    const from=new Date(`${form.elements.date.value}T00:00:00`);
    if (Number.isNaN(from.getTime())) { api.show(status,"Informe uma data válida.","error"); return; }
    const to=new Date(from); to.setDate(to.getDate()+30);
    $("#departures-state").textContent="Consultando o servidor…";
    $("#departures-list").replaceChildren();
    try {
      const rows=await api.rpc("tour_public_list_departures",{
        p_store_slug:slug,p_experience_id:experienceId,p_from:from.toISOString(),p_to:to.toISOString()
      });
      api.show(status,"Consulta recebida do servidor. Revise a data e as condições com o operador.","success");
      renderDepartures(rows);
    } catch(error) {
      $("#departures-state").textContent="Não foi possível carregar as saídas.";
      api.show(status,`Consulta indisponível: ${error.message || "erro do servidor"}. Confira configuração, migração de teste e permissões.`,"error");
    }
  });
  $("#reservation-form").addEventListener("submit",async event=>{
    event.preventDefault();
    if (!selected) return;
    const form=event.currentTarget, button=$("#submit-reservation");
    const partySize=Number(form.elements.party_size.value), digits=form.elements.contact_phone.value.replace(/\D/g,"");
    if (!Number.isInteger(partySize)||partySize<1||partySize>50||digits.length<8||digits.length>15) {
      api.show(result,"Confira a quantidade de pessoas e o telefone (8 a 15 dígitos).","error"); return;
    }
    if (Number(selected.deposit_per_person_cents)>0) {
      api.show(result,"Não é possível enviar: esta saída exige sinal, mas o pagamento ainda não está integrado. Nenhuma reserva foi criada.","warning"); return;
    }
    const request={
      p_store_slug:$("#store-slug").value.trim(),
      p_departure_id:selected.departure_id,
      p_party_size:partySize,
      p_contact_name:form.elements.contact_name.value.trim(),
      p_contact_phone:digits
    };
    const signature=JSON.stringify(request);
    if(!pendingKey||signature!==pendingSignature){pendingKey=api.uuid();pendingSignature=signature;}
    button.disabled=true; button.textContent="Enviando…";
    try {
      const rows=await api.requestReservation({
        ...request,
        p_idempotency_key:pendingKey
      });
      const booking=Array.isArray(rows)?rows[0]:rows;
      if (!booking?.reservation_id || !booking?.booking_status) throw new Error("O servidor não retornou uma reserva identificável; não considere o pedido aceito.");
      const msg=`Solicitação registrada pelo servidor · código ${booking.reservation_id} · ${api.statusText(booking.booking_status)}. ${booking.expires_at?`Prazo: ${api.dateTime(booking.expires_at)}. `:""}Aguarde o operador; não há cobrança online nesta página.`;
      api.show(result,msg,booking.booking_status==="confirmed"?"success":"warning");
      pendingKey=null;pendingSignature=null;
      form.reset(); $("#party-size").value="1";updatePriceNote();
    } catch(error) {
      api.show(result,`O servidor não confirmou a solicitação: ${error.message || "erro desconhecido"}. Não considere sua vaga reservada.`,"error");
    } finally { button.disabled=false; button.textContent="Enviar solicitação"; }
  });
})();
