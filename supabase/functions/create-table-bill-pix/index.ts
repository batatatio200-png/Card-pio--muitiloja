import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
  "Cache-Control": "no-store",
};
function respond(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: corsHeaders });
}
function localStatus(status: string) {
  if (status === "approved") return "paid";
  if (status === "rejected") return "failed";
  if (status === "cancelled") return "cancelled";
  if (status === "refunded" || status === "charged_back") return "refunded";
  return "pending";
}
const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return respond({ error: "Método não permitido." }, 405);
  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL"), serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!supabaseUrl || !serviceRoleKey) return respond({ error: "Serviço temporariamente indisponível." }, 500);
    const admin = createClient(supabaseUrl, serviceRoleKey, { auth: { persistSession: false, autoRefreshToken: false } });
    const body = await req.json().catch(() => ({}));
    const billId = String(body?.bill_id || "");
    if (!uuidPattern.test(billId)) return respond({ error: "Comanda inválida." }, 400);
    const { data: bill, error: billError } = await admin.from("table_bill_payments")
      .select("id,store_id,table_id,amount,payment_method,status,payment_source,payer_email,idempotency_key,provider_payment_id,pix_status,qr_code,qr_code_base64,ticket_url,expires_at")
      .eq("id", billId).maybeSingle();
    if (billError || !bill) return respond({ error: "Comanda não encontrada." }, 404);
    if (bill.payment_method !== "pix" || bill.payment_source !== "mercado_pago") return respond({ error: "Esta comanda não foi configurada para QR Pix Mercado Pago." }, 409);
    if (bill.status === "paid") return respond({ status: "approved", payment_status: "paid" });
    if (bill.status !== "pending") return respond({ error: "Esta comanda não está aguardando pagamento." }, 409);
    if (!bill.payer_email) return respond({ error: "Falta o e-mail do pagador." }, 400);
    const { data: store } = await admin.from("stores").select("id,name,is_published,approval_status")
      .eq("id", bill.store_id).maybeSingle();
    if (!store || !store.is_published || store.approval_status !== "approved") return respond({ error: "A loja não está habilitada para cobrar Pix." }, 409);
    const { data: credentials } = await admin.from("store_payment_credentials").select("access_token,verified_at")
      .eq("store_id", store.id).eq("provider", "mercado_pago").maybeSingle();
    if (!credentials?.access_token || !credentials.verified_at) return respond({ error: "A conta Mercado Pago da loja ainda não foi validada." }, 409);
    const amount = Number(bill.amount);
    if (!Number.isFinite(amount) || amount <= 0) return respond({ error: "Valor da comanda inválido." }, 400);
    if (bill.pix_status === "approved") return respond({ status: "awaiting_admin_confirmation", payment_status: "pending", provider_payment_status: "approved" });
    if (bill.pix_status === "pending" && bill.qr_code) {
      if (bill.expires_at && Date.parse(bill.expires_at) <= Date.now()) return respond({ error: "Este QR Pix expirou. Peça ao ADM para reabrir a cobrança." }, 409);
      return respond({ status: "pending", qr_code: bill.qr_code, qr_code_base64: bill.qr_code_base64, ticket_url: bill.ticket_url, expires_at: bill.expires_at });
    }
    const baseUrl = supabaseUrl.replace(/\/$/, "");
    const mpResponse = await fetch("https://api.mercadopago.com/v1/payments", {
      method: "POST",
      headers: { "Authorization": `Bearer ${credentials.access_token}`, "Content-Type": "application/json", "X-Idempotency-Key": String(bill.idempotency_key) },
      body: JSON.stringify({
        transaction_amount: amount,
        description: `Comanda Mesa — ${String(store.name).slice(0, 150)}`,
        payment_method_id: "pix",
        external_reference: `table-bill:${bill.id}`,
        notification_url: `${baseUrl}/functions/v1/mercadopago-webhook?store_id=${encodeURIComponent(store.id)}`,
        payer: { email: bill.payer_email, first_name: "Cliente" },
      }),
    });
    const payment = await mpResponse.json().catch(() => ({}));
    if (!mpResponse.ok || !payment?.id) {
      await admin.from("table_bill_payments").update({ pix_status: `http_${mpResponse.status}`, updated_at: new Date().toISOString() }).eq("id", bill.id);
      return respond({ error: "O Mercado Pago não conseguiu gerar o QR. Use a maquininha e peça ao ADM para confirmar o recebimento." }, 502);
    }
    const tx = payment.point_of_interaction?.transaction_data || {};
    const providerStatus = String(payment.status || "pending");
    const status = localStatus(providerStatus);
    const expiresAt = payment.date_of_expiration ? new Date(payment.date_of_expiration).toISOString() : null;
    const { error: saveError } = await admin.from("table_bill_payments").update({
      provider_payment_id: String(payment.id), pix_status: providerStatus.slice(0, 100),
      status: status === "paid" || status === "refunded" ? "pending" : status, qr_code: tx.qr_code || null, qr_code_base64: tx.qr_code_base64 || null,
      ticket_url: tx.ticket_url || null, expires_at: expiresAt, updated_at: new Date().toISOString(),
    }).eq("id", bill.id).eq("status", "pending");
    if (saveError) return respond({ error: "Cobrança criada, mas não foi possível carregar o QR. Atualize a comanda." }, 502);
    if (status === "paid" || status === "refunded") {
      const { error } = await admin.rpc("apply_table_bill_pix_webhook", { p_bill_id: bill.id, p_store_id: store.id, p_provider_payment_id: String(payment.id), p_provider_status: providerStatus, p_amount: amount, p_qr_code: tx.qr_code || null, p_qr_code_base64: tx.qr_code_base64 || null, p_ticket_url: tx.ticket_url || null, p_expires_at: expiresAt });
      if (error) return respond({ error: "Pagamento recebido, mas a comanda precisa ser atualizada pelo ADM." }, 502);
    }
    return respond({ status: status === "paid" ? "awaiting_admin_confirmation" : status, payment_status: status === "paid" ? "pending" : undefined, provider_payment_status: providerStatus, qr_code: tx.qr_code || null, qr_code_base64: tx.qr_code_base64 || null, ticket_url: tx.ticket_url || null, expires_at: expiresAt });
  } catch {
    return respond({ error: "Não foi possível gerar o QR Pix da comanda. Tente novamente." }, 500);
  }
});
