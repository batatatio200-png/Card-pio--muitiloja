import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info, x-signature, x-request-id",
  "Access-Control-Allow-Methods": "POST, GET, OPTIONS",
  "Content-Type": "application/json",
  "Cache-Control": "no-store",
};

function respond(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: corsHeaders });
}

function localStatus(providerStatus: string) {
  if (providerStatus === "approved") return "paid";
  if (providerStatus === "refunded" || providerStatus === "charged_back") return "refunded";
  if (providerStatus === "rejected" || providerStatus === "cancelled") return "failed";
  return "pending";
}

const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST" && req.method !== "GET") return respond({ received: true });

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!supabaseUrl || !serviceRoleKey) return respond({ received: false }, 500);

    const url = new URL(req.url);
    let body: Record<string, unknown> = {};
    if (req.method === "POST") body = await req.json().catch(() => ({}));

    const paymentId = String(
      (body.data as Record<string, unknown> | undefined)?.id ??
      body.id ??
      url.searchParams.get("data.id") ??
      url.searchParams.get("id") ??
      "",
    );
    const storeId = String(url.searchParams.get("store_id") || "");
    if (!/^\d{1,30}$/.test(paymentId) || !uuidPattern.test(storeId)) {
      return respond({ received: true });
    }

    const admin = createClient(supabaseUrl, serviceRoleKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: credentials, error: credentialError } = await admin
      .from("store_payment_credentials")
      .select("access_token,verified_at")
      .eq("store_id", storeId)
      .eq("provider", "mercado_pago")
      .maybeSingle();

    if (credentialError || !credentials?.access_token || !credentials.verified_at) {
      return respond({ received: false }, 500);
    }

    // O corpo do webhook é apenas um aviso; o status real vem da API autenticada do Mercado Pago.
    const mpResponse = await fetch(
      `https://api.mercadopago.com/v1/payments/${encodeURIComponent(paymentId)}`,
      {
        method: "GET",
        headers: { Authorization: `Bearer ${credentials.access_token}` },
      },
    );
    if (!mpResponse.ok) return respond({ received: false }, 502);

    const payment = await mpResponse.json().catch(() => ({}));
    if (String(payment.id) !== paymentId) return respond({ received: true });

    const externalReference = String(payment.external_reference || "");
    if (payment.payment_method_id !== "pix" || payment.currency_id !== "BRL") return respond({ received: true });
    const tableBillMatch = externalReference.match(/^table-bill:([0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12})$/i);
    if (tableBillMatch) {
      const tx = payment.point_of_interaction?.transaction_data || {};
      const providerStatus = String(payment.status || "pending");
      const { data: billResult, error: billApplyError } = await admin.rpc("apply_table_bill_pix_webhook", {
        p_bill_id: tableBillMatch[1], p_store_id: storeId, p_provider_payment_id: paymentId,
        p_provider_status: providerStatus, p_amount: Number(payment.transaction_amount),
        p_qr_code: tx.qr_code || null, p_qr_code_base64: tx.qr_code_base64 || null,
        p_ticket_url: tx.ticket_url || null,
        p_expires_at: payment.date_of_expiration ? new Date(payment.date_of_expiration).toISOString() : null,
      });
      if (billApplyError) return respond({ received: false }, 500);
      return respond({ received: true, accepted: !!billResult?.accepted });
    }
    const orderId = externalReference;
    if (!uuidPattern.test(orderId)) return respond({ received: true });

    const { data: order, error: orderError } = await admin
      .from("orders")
      .select("id,store_id,total,payment_method,payment_status")
      .eq("id", orderId)
      .eq("store_id", storeId)
      .maybeSingle();
    if (orderError || !order || order.payment_method !== "pix") {
      return respond({ received: true });
    }

    const { data: intent, error: intentError } = await admin
      .from("order_pix_payments")
      .select("amount,provider_payment_id")
      .eq("order_id", order.id)
      .eq("store_id", storeId)
      .maybeSingle();
    if (intentError || !intent) return respond({ received: true });

    if (
      Math.abs(Number(payment.transaction_amount) - Number(order.total)) > 0.001 ||
      Math.abs(Number(intent.amount) - Number(order.total)) > 0.001
    ) {
      return respond({ received: true });
    }
    if (intent.provider_payment_id && String(intent.provider_payment_id) !== paymentId) {
      return respond({ received: true });
    }

    const providerStatus = String(payment.status || "pending");
    const paymentStatus = localStatus(providerStatus);
    const pixStatus =
      providerStatus === "approved" ? "approved" :
      providerStatus === "refunded" || providerStatus === "charged_back" ? "refunded" :
      providerStatus === "rejected" ? "failed" :
      providerStatus === "cancelled" ? "cancelled" : "pending";

    const updatedAt = new Date().toISOString();
    const { error: paymentSaveError } = await admin
      .from("order_pix_payments")
      .update({
        provider_payment_id: paymentId,
        provider_status: providerStatus.slice(0, 100),
        status: pixStatus,
        updated_at: updatedAt,
      })
      .eq("order_id", order.id)
      .eq("store_id", storeId);
    if (paymentSaveError) return respond({ received: false }, 500);

    // Uma notificação pendente não rebaixa um pagamento já confirmado.
    if (paymentStatus !== "pending" && order.payment_status !== paymentStatus) {
      const { error: orderSaveError } = await admin
        .from("orders")
        .update({ payment_status: paymentStatus, updated_at: updatedAt })
        .eq("id", order.id)
        .eq("store_id", storeId);
      if (orderSaveError) return respond({ received: false }, 500);
    }

    return respond({ received: true });
  } catch {
    return respond({ received: false }, 500);
  }
});
  
