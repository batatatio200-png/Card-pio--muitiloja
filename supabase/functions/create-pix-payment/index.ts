import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
};

function respond(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: corsHeaders });
}

function statusForOrder(providerStatus: string) {
  if (providerStatus === "approved") return "approved";
  if (providerStatus === "rejected") return "failed";
  if (providerStatus === "cancelled") return "cancelled";
  if (providerStatus === "refunded" || providerStatus === "charged_back") return "refunded";
  return "pending";
}

function publicPayment(intent: Record<string, unknown>) {
  return {
    status: intent.status,
    qr_code: intent.qr_code,
    qr_code_base64: intent.qr_code_base64,
    ticket_url: intent.ticket_url,
    expires_at: intent.expires_at,
  };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return respond({ error: "Método não permitido." }, 405);

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!supabaseUrl || !serviceRoleKey) {
      return respond({ error: "Serviço temporariamente indisponível." }, 500);
    }

    const admin = createClient(supabaseUrl, serviceRoleKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const body = await req.json();
    const orderId = String(body?.order_id || "");
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(orderId)) {
      return respond({ error: "Pedido inválido." }, 400);
    }

    const { data: order, error: orderError } = await admin
      .from("orders")
      .select("id,store_id,total,payment_method,payment_status,customer_email,customer_name,order_number")
      .eq("id", orderId)
      .maybeSingle();
    if (orderError || !order) return respond({ error: "Pedido não encontrado." }, 404);
    if (order.payment_method !== "pix") return respond({ error: "Este pedido não usa Pix." }, 400);
    if (order.payment_status === "paid") {
      return respond({ status: "approved", payment_status: "paid" });
    }
    if (order.payment_status !== "pending") {
      return respond({ error: "Este pedido não está pendente de pagamento." }, 409);
    }
    if (!order.customer_email) return respond({ error: "Falta o e-mail do pagador." }, 400);

    const { data: store, error: storeError } = await admin
      .from("stores")
      .select("id,name,is_published,approval_status")
      .eq("id", order.store_id)
      .maybeSingle();
    if (storeError || !store || !store.is_published || store.approval_status !== "approved") {
      return respond({ error: "A loja não está habilitada para cobrar Pix." }, 409);
    }

    const { data: credentials, error: credentialError } = await admin
      .from("store_payment_credentials")
      .select("access_token,verified_at")
      .eq("store_id", store.id)
      .eq("provider", "mercado_pago")
      .maybeSingle();
    if (credentialError || !credentials?.access_token || !credentials.verified_at) {
      return respond({ error: "A conta Mercado Pago da loja ainda não foi validada." }, 409);
    }

    const amount = Number(order.total);
    if (!Number.isFinite(amount) || amount <= 0) {
      return respond({ error: "Valor do pedido inválido." }, 400);
    }

    let { data: intent, error: intentError } = await admin
      .from("order_pix_payments")
      .select("order_id,idempotency_key,status,provider_payment_id,qr_code,qr_code_base64,ticket_url,expires_at")
      .eq("order_id", order.id)
      .maybeSingle();
    if (intentError) return respond({ error: "Não foi possível preparar o Pix." }, 500);

    if (intent?.status === "approved") {
      return respond({ status: "approved", payment_status: "paid" });
    }
    if (intent?.status === "pending" && intent.qr_code) {
      if (intent.expires_at && Date.parse(String(intent.expires_at)) <= Date.now()) {
        return respond({ error: "Este QR Pix expirou. Faça um novo pedido para gerar outra cobrança." }, 409);
      }
      return respond(publicPayment(intent));
    }
    if (intent && ["failed", "cancelled", "refunded"].includes(intent.status)) {
      return respond({ error: "Esta cobrança não está mais disponível. Crie um novo pedido." }, 409);
    }

    if (!intent) {
      const { data: created, error: insertError } = await admin
        .from("order_pix_payments")
        .insert({
          order_id: order.id,
          store_id: store.id,
          provider: "mercado_pago",
          amount,
          status: "creating",
        })
        .select("order_id,idempotency_key,status,provider_payment_id,qr_code,qr_code_base64,ticket_url,expires_at")
        .single();

      if (insertError) {
        const { data: racedIntent } = await admin
          .from("order_pix_payments")
          .select("order_id,idempotency_key,status,provider_payment_id,qr_code,qr_code_base64,ticket_url,expires_at")
          .eq("order_id", order.id)
          .maybeSingle();
        if (!racedIntent) {
          return respond({ error: "Não foi possível iniciar a cobrança Pix." }, 500);
        }
        intent = racedIntent;
      } else {
        intent = created;
      }
    }

    if (!intent?.idempotency_key) {
      return respond({ error: "Não foi possível iniciar a cobrança Pix." }, 500);
    }

    const baseUrl = supabaseUrl.replace(/\/$/, "");
    const payerName = String(order.customer_name || "Cliente").trim().split(/\s+/);
    const mpResponse = await fetch("https://api.mercadopago.com/v1/payments", {
      method: "POST",
      headers: {
        "Authorization": `Bearer ${credentials.access_token}`,
        "Content-Type": "application/json",
        "X-Idempotency-Key": String(intent.idempotency_key),
      },
      body: JSON.stringify({
        transaction_amount: amount,
        description: `Pedido #\({order.order_number} - \){String(store.name).slice(0, 180)}`,
        payment_method_id: "pix",
        external_reference: order.id,
        notification_url: `\({baseUrl}/functions/v1/mercadopago-webhook?store_id=\){encodeURIComponent(store.id)}`,
        payer: {
          email: order.customer_email,
          first_name: payerName[0] || "Cliente",
          ...(payerName.length > 1 ? { last_name: payerName.slice(1).join(" ").slice(0, 80) } : {}),
        },
      }),
    });

    const payment = await mpResponse.json().catch(() => ({}));
    if (!mpResponse.ok || !payment?.id) {
      await admin.from("order_pix_payments").update({
        status: "error",
        provider_status: `http_${mpResponse.status}`,
        updated_at: new Date().toISOString(),
      }).eq("order_id", order.id);
      return respond({
        error: "O Mercado Pago não conseguiu criar o Pix. Confira a conexão da loja e tente novamente.",
      }, 502);
    }

    const tx = payment.point_of_interaction?.transaction_data || {};
    const providerStatus = String(payment.status || "pending");
    const localStatus = statusForOrder(providerStatus);
    const expiresAt = payment.date_of_expiration
      ? new Date(payment.date_of_expiration).toISOString()
      : null;
    const saved = {
      provider_payment_id: String(payment.id),
      status: localStatus,
      provider_status: providerStatus.slice(0, 100),
      amount,
      qr_code: tx.qr_code || null,
      qr_code_base64: tx.qr_code_base64 || null,
      ticket_url: tx.ticket_url || null,
      expires_at: expiresAt,
      updated_at: new Date().toISOString(),
    };
    const { error: saveError } = await admin
      .from("order_pix_payments")
      .update(saved)
      .eq("order_id", order.id);
    if (saveError) {
      return respond({ error: "O Pix foi criado, mas não foi possível carregar os dados. Atualize o pedido." }, 502);
    }

    if (localStatus === "approved") {
      await admin.from("orders")
        .update({ payment_status: "paid", updated_at: new Date().toISOString() })
        .eq("id", order.id)
        .eq("store_id", store.id);
    } else if (localStatus === "failed" || localStatus === "cancelled") {
      await admin.from("orders")
        .update({ payment_status: "failed", updated_at: new Date().toISOString() })
        .eq("id", order.id)
        .eq("store_id", store.id);
    } else if (localStatus === "refunded") {
      await admin.from("orders")
        .update({ payment_status: "refunded", updated_at: new Date().toISOString() })
        .eq("id", order.id)
        .eq("store_id", store.id);
    }

    const { data: finalIntent } = await admin.from("order_pix_payments")
      .select("status,qr_code,qr_code_base64,ticket_url,expires_at")
      .eq("order_id", order.id)
      .maybeSingle();
    return respond(finalIntent ? publicPayment(finalIntent) : { error: "Pix criado; atualize a página do pedido." });
  } catch {
    return respond({ error: "Não foi possível preparar o Pix agora. Tente novamente." }, 500);
  }
});
             
