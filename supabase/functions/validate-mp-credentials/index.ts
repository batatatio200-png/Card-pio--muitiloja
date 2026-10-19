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

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return respond({ error: "Método não permitido." }, 405);

  try {
    const authorization = req.headers.get("authorization") || "";
    if (!authorization.startsWith("Bearer ")) {
      return respond({ error: "Entre novamente no painel da loja." }, 401);
    }

    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    const publicKey = Deno.env.get("SUPABASE_ANON_KEY") || Deno.env.get("SUPABASE_PUBLISHABLE_KEY");
    if (!supabaseUrl || !serviceRoleKey || !publicKey) {
      return respond({ error: "Serviço temporariamente indisponível." }, 500);
    }

    const body = await req.json();
    const storeId = String(body?.store_id || "");
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(storeId)) {
      return respond({ error: "Loja inválida." }, 400);
    }

    const userClient = createClient(supabaseUrl, publicKey, {
      global: { headers: { Authorization: authorization } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: connection, error: accessError } = await userClient
      .rpc("get_mercadopago_connection_status", { p_store_id: storeId });
    const connectionInfo = typeof connection === "string" ? JSON.parse(connection) : connection;
    if (accessError || !connectionInfo?.configured) {
      return respond({ error: "Sem permissão para validar a conta desta loja." }, 403);
    }

    const admin = createClient(supabaseUrl, serviceRoleKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: credentials, error: credentialError } = await admin
      .from("store_payment_credentials")
      .select("access_token")
      .eq("store_id", storeId)
      .eq("provider", "mercado_pago")
      .maybeSingle();
    if (credentialError || !credentials?.access_token) {
      return respond({ error: "Credenciais não encontradas para esta loja." }, 404);
    }

    const mpResponse = await fetch("https://api.mercadopago.com/users/me", {
      method: "GET",
      headers: { Authorization: `Bearer ${credentials.access_token}` },
    });
    if (!mpResponse.ok) {
      await admin.from("store_payment_credentials")
        .update({ verified_at: null })
        .eq("store_id", storeId);
      return respond({
        error: "O Mercado Pago não aceitou as credenciais. Confira os dados no painel da própria loja e tente novamente.",
      }, 422);
    }

    const verifiedAt = new Date().toISOString();
    const { error: saveError } = await admin.from("store_payment_credentials")
      .update({ verified_at: verifiedAt, updated_at: verifiedAt })
      .eq("store_id", storeId);
    if (saveError) {
      return respond({ error: "A conta foi validada, mas não foi possível salvar a confirmação." }, 500);
    }

    return respond({ verified: true, verified_at: verifiedAt });
  } catch {
    return respond({ error: "Não foi possível validar a conta Mercado Pago agora." }, 500);
  }
});
