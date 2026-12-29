// revoke-apple: when someone who signed in with Apple deletes their account, revoke the app's
// Sign in with Apple grant (App Review guideline 5.1.1(v)).
//
// The iPhone app asks Apple for a fresh authorization code just before deleting and posts it
// here as { code }. This exchanges it for a refresh token, then revokes that token, which ends
// the app's access to the Apple ID. Called with the user's own session (JWT verification on).
//
// Secrets (Edge Functions → Secrets): APPLE_TEAM_ID, APPLE_KEY_ID, APPLE_CLIENT_ID (the app's
// bundle id) and APPLE_PRIVATE_KEY (the whole .p8 file, including the BEGIN/END lines).

import { importPKCS8, SignJWT } from "npm:jose@5";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });
}

async function clientSecret(teamId: string, keyId: string, clientId: string, pem: string) {
  const key = await importPKCS8(pem.replace(/\\n/g, "\n").trim(), "ES256");
  const now = Math.floor(Date.now() / 1000);
  return await new SignJWT({})
    .setProtectedHeader({ alg: "ES256", kid: keyId })
    .setIssuer(teamId)
    .setIssuedAt(now)
    .setExpirationTime(now + 300)
    .setAudience("https://appleid.apple.com")
    .setSubject(clientId)
    .sign(key);
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "method" }, 405);

  const teamId = Deno.env.get("APPLE_TEAM_ID");
  const keyId = Deno.env.get("APPLE_KEY_ID");
  const clientId = Deno.env.get("APPLE_CLIENT_ID");
  const pem = Deno.env.get("APPLE_PRIVATE_KEY");
  if (!teamId || !keyId || !clientId || !pem) return json({ error: "not_configured" }, 500);

  let code: unknown;
  try {
    ({ code } = await req.json());
  } catch {
    return json({ error: "bad_request" }, 400);
  }
  if (typeof code !== "string" || code.length < 10 || code.length > 2000) return json({ error: "bad_request" }, 400);

  try {
    const secret = await clientSecret(teamId, keyId, clientId, pem);

    const tokenRes = await fetch("https://appleid.apple.com/auth/token", {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({ client_id: clientId, client_secret: secret, code, grant_type: "authorization_code" }),
    });
    const tokens = await tokenRes.json().catch(() => ({}));
    const token = tokens.refresh_token ?? tokens.access_token;
    if (!tokenRes.ok || !token) return json({ error: "exchange_failed", apple: tokens.error ?? tokenRes.status }, 502);

    const revokeRes = await fetch("https://appleid.apple.com/auth/revoke", {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({
        client_id: clientId,
        client_secret: secret,
        token,
        token_type_hint: tokens.refresh_token ? "refresh_token" : "access_token",
      }),
    });
    if (!revokeRes.ok) return json({ error: "revoke_failed", apple: revokeRes.status }, 502);
    return json({ revoked: true });
  } catch (e) {
    return json({ error: "server", detail: String(e).slice(0, 200) }, 500);
  }
});
