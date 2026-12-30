// notify-group-message: sends an iPhone push for a new message in a private group.
//
// Called by the trg_notify_group_message trigger (migration 0010) with { message_id }. Nothing in
// the request is trusted beyond that id: the message, group and members are read here with the
// service role, only messages from the last two minutes are sent, and push_sent makes sure each
// message is pushed at most once. So the endpoint can stay open (JWT verification off).
//
// Skipped: system messages, the open community group, the sender, anyone who muted the group,
// and anyone who blocked the sender.
//
// Secrets (Edge Functions → Secrets): APNS_KEY_ID and APNS_PRIVATE_KEY (the whole push .p8 file,
// including the BEGIN/END lines), plus APPLE_TEAM_ID (already set for revoke-apple).
// SUPABASE_URL and the service key are provided by Supabase.

import { createClient } from "npm:@supabase/supabase-js@2";
import { importPKCS8, SignJWT } from "npm:jose@5";

const TOPIC = "com.uncoverydevotional.app";

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
}

async function apnsToken(teamId: string, keyId: string, pem: string) {
  // Rebuild a clean PEM from whatever was pasted (lost line breaks, literal \n, stray spaces or
  // quotes, missing BEGIN/END lines): keep only the base64 body and re-wrap it.
  const body = pem
    .replace(/\\n/g, "\n")
    .replace(/-----[A-Z ]+-----/g, "")
    .replace(/[^A-Za-z0-9+/=]/g, "");
  const lines = body.match(/.{1,64}/g) ?? [];
  const clean = `-----BEGIN PRIVATE KEY-----\n${lines.join("\n")}\n-----END PRIVATE KEY-----`;
  const key = await importPKCS8(clean, "ES256");
  return await new SignJWT({})
    .setProtectedHeader({ alg: "ES256", kid: keyId })
    .setIssuer(teamId)
    .setIssuedAt()
    .sign(key);
}

/// A reply starts with "> Name: quoted line" and a blank line; the push shows only the new words.
function messageText(content: string) {
  let text = content;
  if (text.startsWith("> ")) {
    const i = text.indexOf("\n\n");
    if (i >= 0) text = text.slice(i + 2);
  }
  text = text.replace(/\s+/g, " ").trim();
  return text.length > 178 ? text.slice(0, 177) + "…" : text;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "method" }, 405);

  const teamId = Deno.env.get("APPLE_TEAM_ID");
  const keyId = Deno.env.get("APNS_KEY_ID");
  const pem = Deno.env.get("APNS_PRIVATE_KEY");
  if (!teamId || !keyId || !pem) return json({ error: "not_configured" }, 500);

  let messageId: unknown;
  try {
    ({ message_id: messageId } = await req.json());
  } catch {
    return json({ error: "bad_request" }, 400);
  }
  if (typeof messageId !== "string" || !/^[0-9a-f-]{36}$/i.test(messageId)) return json({ error: "bad_request" }, 400);

  // Legacy service-role key, or the first of the newer secret keys.
  let serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!serviceKey) {
    try { serviceKey = Object.values(JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}"))[0] as string; } catch { /* none */ }
  }
  if (!serviceKey) return json({ error: "no_service_key" }, 500);
  const db = createClient(Deno.env.get("SUPABASE_URL")!, serviceKey, {
    auth: { persistSession: false },
  });

  const { data: msg } = await db.from("group_messages")
    .select("id, group_id, user_id, content, is_system, created_at")
    .eq("id", messageId).maybeSingle();
  if (!msg || msg.is_system || !msg.user_id) return json({ skipped: "message" });
  if (Date.now() - new Date(msg.created_at).getTime() > 2 * 60 * 1000) return json({ skipped: "old" });

  // Claim the message; a second call for the same id stops here.
  const { error: claimError } = await db.from("push_sent").insert({ message_id: msg.id });
  if (claimError) return json({ skipped: "already_sent" });

  const { data: group } = await db.from("groups").select("id, name, is_public").eq("id", msg.group_id).maybeSingle();
  if (!group || group.is_public) return json({ skipped: "group" });

  const [{ data: members }, { data: mutes }, { data: blockers }, { data: sender }] = await Promise.all([
    db.from("group_members").select("user_id").eq("group_id", group.id).neq("user_id", msg.user_id),
    db.from("group_mutes").select("user_id").eq("group_id", group.id),
    db.from("blocked_users").select("user_id").eq("blocked_id", msg.user_id),
    db.from("profiles").select("display_name").eq("id", msg.user_id).maybeSingle(),
  ]);
  const skip = new Set([...(mutes ?? []), ...(blockers ?? [])].map((r) => r.user_id));
  const recipients = (members ?? []).map((m) => m.user_id).filter((id) => !skip.has(id));
  if (recipients.length === 0) return json({ sent: 0 });

  const { data: tokens } = await db.from("device_tokens").select("token, env").in("user_id", recipients);
  if (!tokens || tokens.length === 0) return json({ sent: 0 });

  const first = (sender?.display_name ?? "").trim().split(/\s+/)[0] || "Someone";
  const payload = JSON.stringify({
    aps: {
      alert: { title: group.name, body: `${first}: ${messageText(msg.content)}` },
      sound: "default",
      "thread-id": group.id,
    },
    groupId: group.id,
  });

  const jwt = await apnsToken(teamId, keyId, pem);
  const gone: string[] = [];
  const failed: string[] = [];
  let sent = 0;
  await Promise.all(tokens.map(async ({ token, env }) => {
    const host = env === "sandbox" ? "api.sandbox.push.apple.com" : "api.push.apple.com";
    try {
      const res = await fetch(`https://${host}/3/device/${token}`, {
        method: "POST",
        headers: {
          authorization: `bearer ${jwt}`,
          "apns-topic": TOPIC,
          "apns-push-type": "alert",
          "apns-priority": "10",
          "content-type": "application/json",
        },
        body: payload,
      });
      if (res.ok) { sent++; return; }
      const reason = (await res.json().catch(() => ({}))).reason ?? "";
      failed.push(`${env}:${res.status}:${reason}`);
      if (res.status === 410 || ["BadDeviceToken", "Unregistered", "DeviceTokenNotForTopic"].includes(reason)) gone.push(token);
    } catch {
      // One phone failing never stops the rest.
    }
  }));
  if (gone.length) await db.from("device_tokens").delete().in("token", gone);
  if (failed.length) console.log("apns failures", failed.join(", "));
  return json({ sent, removed: gone.length, failed });
});
