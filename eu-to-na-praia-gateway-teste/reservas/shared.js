/* Shared, browser-only Supabase client. Never expose a service-role key here. */
(() => {
  const cfg = window.TOUR_UI_CONFIG || {};
  let urlOk = false;
  try {
    const url = new URL(cfg.supabaseUrl || "");
    urlOk = (url.protocol === "https:" && /^[a-z0-9-]+\.supabase\.co$/i.test(url.hostname)) ||
      (url.protocol === "http:" && ["localhost", "127.0.0.1", "[::1]"].includes(url.hostname));
  } catch (_) {}
  const valid = urlOk && typeof cfg.supabaseAnonKey === "string" && cfg.supabaseAnonKey.length > 20 && !/service_role/i.test(cfg.supabaseAnonKey);
  window.TourUI = {
    configured: valid,
    client: valid && window.supabase ? window.supabase.createClient(cfg.supabaseUrl, cfg.supabaseAnonKey) : null,
    escape(value) {
      return String(value ?? "").replace(/[&<>\"']/g, ch => ({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[ch]));
    },
    uuid() {
      if (crypto.randomUUID) return crypto.randomUUID();
      const bytes = crypto.getRandomValues(new Uint8Array(16));
      bytes[6] = (bytes[6] & 15) | 64; bytes[8] = (bytes[8] & 63) | 128;
      const h = [...bytes].map(x => x.toString(16).padStart(2, "0")).join("");
      return `${h.slice(0,8)}-${h.slice(8,12)}-${h.slice(12,16)}-${h.slice(16,20)}-${h.slice(20)}`;
    },
    money(cents) { return new Intl.NumberFormat("pt-BR", {style:"currency",currency:"BRL"}).format((Number(cents)||0)/100); },
    dateTime(value) { return new Intl.DateTimeFormat("pt-BR", {dateStyle:"medium",timeStyle:"short"}).format(new Date(value)); },
    statusText(status) {
      return ({pending_payment:"Aguardando pagamento — não confirmado", pending_confirmation:"Aguardando confirmação do operador", confirmed:"Confirmada pelo servidor", cancelled:"Cancelada", expired:"Expirada", completed:"Concluída", no_show:"Não compareceu"})[status] || status || "Status desconhecido";
    },
    show(el, message, kind="info") {
      el.className = `notice ${kind}`; el.textContent = message; el.hidden = false;
    },
    async rpc(name, args) {
      if (!this.client) throw new Error("Supabase não configurado. Copie config.example.js para config.js e configure o projeto de teste.");
      const {data,error} = await this.client.rpc(name,args);
      if (error) throw error;
      return data;
    },
    async requestReservation(args) {
      const response = await fetch("/.netlify/functions/tour-reservation", {
        method: "POST",
        headers: {"Content-Type":"application/json"},
        credentials: "omit",
        cache: "no-store",
        body: JSON.stringify(args)
      });
      let data = null;
      try { data = await response.json(); } catch (_) {}
      if (!response.ok) throw new Error(data?.error || "Gateway de reservas indisponível.");
      return data;
    }
  };
})();
