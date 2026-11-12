export type OriginPolicy = {
  status: 200 | 403 | 503;
  headers: Record<string, string>;
};

/** Exact origin allowlist; CORS is browser policy, not endpoint authorization. */
export function originPolicy(origin: string | null, rawAllowedOrigins: string | null): OriginPolicy {
  const entries = (rawAllowedOrigins ?? "").split(",").map((value) => value.trim());
  if (entries.length === 0 || entries.some((value) => !value)) return { status: 503, headers: {} };
  const allowed = entries.map((value) => {
    try {
      const parsed = new URL(value);
      if (!["http:", "https:"].includes(parsed.protocol) || parsed.origin !== value || parsed.username || parsed.password) return null;
      return parsed.origin;
    } catch {
      return null;
    }
  });
  if (allowed.length === 0 || allowed.some((value) => value === null)) return { status: 503, headers: {} };
  if (origin === null) return { status: 200, headers: {} };
  if (!allowed.includes(origin)) return { status: 403, headers: { Vary: "Origin" } };
  return {
    status: 200,
    headers: {
      "Access-Control-Allow-Origin": origin,
      "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
      "Access-Control-Allow-Methods": "POST, OPTIONS",
      Vary: "Origin",
    },
  };
}

export function preflightResponse(origin: string | null, policy: OriginPolicy): Response {
  if (policy.status !== 200 || origin === null) {
    const status = policy.status === 200 ? 403 : policy.status;
    return new Response(JSON.stringify({ error: status === 503 ? "server_not_configured" : "origin_not_allowed" }), {
      status,
      headers: { ...policy.headers, "content-type": "application/json" },
    });
  }
  return new Response(null, { status: 204, headers: policy.headers });
}

export function jsonResponse(body: unknown, status: number, policy: OriginPolicy): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...policy.headers, "content-type": "application/json" },
  });
}
