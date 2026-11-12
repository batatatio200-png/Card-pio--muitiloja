import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { jsonResponse, originPolicy, preflightResponse } from "./cors.ts";

Deno.test("permits only exact configured origin and echoes it", () => {
  const p = originPolicy("https://admin.example", "https://admin.example, https://lab.example");
  assertEquals(p.status, 200);
  assertEquals(p.headers["Access-Control-Allow-Origin"], "https://admin.example");
});

Deno.test("rejects an origin not in allowlist", () => {
  const p = originPolicy("https://evil.example", "https://admin.example");
  assertEquals(p.status, 403);
  assertEquals(p.headers["Access-Control-Allow-Origin"], undefined);
});

Deno.test("request without Origin is supported without CORS headers", () => {
  const p = originPolicy(null, "https://admin.example");
  assertEquals(p.status, 200);
  assertEquals(p.headers["Access-Control-Allow-Origin"], undefined);
});

Deno.test("allowed preflight responds 204; disallowed preflight is rejected", async () => {
  const allowed = preflightResponse("https://admin.example", originPolicy("https://admin.example", "https://admin.example"));
  assertEquals(allowed.status, 204);
  assertEquals(allowed.headers.get("access-control-allow-origin"), "https://admin.example");
  const denied = preflightResponse("https://evil.example", originPolicy("https://evil.example", "https://admin.example"));
  assertEquals(denied.status, 403);
});

Deno.test("missing/empty allowlist fails closed", () => {
  assertEquals(originPolicy("https://admin.example", null).status, 503);
  assertEquals(originPolicy("https://admin.example", " , ").status, 503);
});

Deno.test("legitimate action response preserves configured CORS headers", async () => {
  const policy = originPolicy("https://admin.example", "https://admin.example");
  const response = jsonResponse({ invite_id: "fixture" }, 200, policy);
  assertEquals(response.status, 200);
  assertEquals(response.headers.get("access-control-allow-origin"), "https://admin.example");
  assertEquals(await response.json(), { invite_id: "fixture" });
});
