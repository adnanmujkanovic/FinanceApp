// Edge Function: push notifications to the family's phones.
//
// A database trigger (public.notify_push) calls this when a task is assigned, an item is added to the shopping list,
// or an event is created. The caller proves itself with the x-notify-secret header, not a user JWT.
// The function reads the row itself (it does not trust the payload), works out who should hear about it
// (never the person who made the change) and sends the push through Apple's APNs.
//
// The caller's secret is checked against private.push_config through public.check_notify_secret().
// Secrets: APNS_KEY_P8 (contents of the .p8 file),
//          APNS_KEY_ID, APNS_TEAM_ID, APNS_BUNDLE_ID (for example com.example.financeapp).
// Without the APNS_* secrets the function answers { skipped } and nothing is sent.

import { createClient } from "npm:@supabase/supabase-js@2";

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
}

function b64url(data: ArrayBuffer | string): string {
  const bytes = typeof data === "string" ? new TextEncoder().encode(data) : new Uint8Array(data);
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

async function apnsJwt(keyP8: string, keyId: string, teamId: string): Promise<string> {
  const pem = keyP8.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const header = b64url(JSON.stringify({ alg: "ES256", kid: keyId }));
  const claims = b64url(JSON.stringify({ iss: teamId, iat: Math.floor(Date.now() / 1000) }));
  const sig = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(`${header}.${claims}`));
  return `${header}.${claims}.${b64url(sig)}`;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "method not allowed" }, 405);
  const supplied = req.headers.get("x-notify-secret") ?? "";
  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  const { data: allowed } = await db.rpc("check_notify_secret", { p_secret: supplied });
  if (allowed !== true) return json({ error: "forbidden" }, 403);

  let p: { table?: string; id?: string; household_id?: string; actor?: string | null };
  try {
    p = await req.json();
  } catch {
    return json({ error: "invalid json" }, 400);
  }
  if (!p.table || !p.id || !p.household_id) return json({ error: "bad payload" }, 400);

  const { data: members } = await db.from("members").select("name, user_id").eq("household_id", p.household_id);
  const everyone = (members ?? []).filter((m) => m.user_id && m.user_id !== p.actor);

  let recipients: string[] = [];
  let title = "";
  let body = "";

  if (p.table === "family_tasks") {
    const { data: t } = await db.from("family_tasks").select("title, assignee, due_at").eq("id", p.id).maybeSingle();
    if (!t || !t.assignee) return json({ skipped: "no task" });
    recipients = everyone.filter((m) => m.name.trim().toLowerCase() === t.assignee.trim().toLowerCase()).map((m) => m.user_id);
    title = "A task for you";
    body = t.due_at ? `${t.title} · due ${new Date(t.due_at).toISOString().slice(0, 10)}` : t.title;
  } else if (p.table === "shopping_items") {
    const { data: s } = await db.from("shopping_items").select("name, added_by").eq("id", p.id).maybeSingle();
    if (!s) return json({ skipped: "no item" });
    recipients = everyone.map((m) => m.user_id);
    title = "Shopping list";
    body = `${s.added_by || "Someone"} added ${s.name}`;
  } else if (p.table === "family_events") {
    const { data: e } = await db.from("family_events").select("title, starts_at, location").eq("id", p.id).maybeSingle();
    if (!e) return json({ skipped: "no event" });
    recipients = everyone.map((m) => m.user_id);
    title = "New in the family calendar";
    body = `${e.title} · ${new Date(e.starts_at).toISOString().slice(0, 16).replace("T", " ")}${e.location ? " · " + e.location : ""}`;
  } else {
    return json({ skipped: "unknown table" });
  }
  if (recipients.length === 0) return json({ skipped: "nobody to tell" });

  const keyP8 = Deno.env.get("APNS_KEY_P8");
  const keyId = Deno.env.get("APNS_KEY_ID");
  const teamId = Deno.env.get("APNS_TEAM_ID");
  const topic = Deno.env.get("APNS_BUNDLE_ID");
  if (!keyP8 || !keyId || !teamId || !topic) return json({ skipped: "apns is not configured" });

  const { data: tokens } = await db.from("device_tokens").select("token, env").in("user_id", recipients);
  if (!tokens || tokens.length === 0) return json({ skipped: "no devices" });

  const jwt = await apnsJwt(keyP8, keyId, teamId);
  let sent = 0;
  for (const t of tokens) {
    const host = t.env === "sandbox" ? "api.sandbox.push.apple.com" : "api.push.apple.com";
    const res = await fetch(`https://${host}/3/device/${t.token}`, {
      method: "POST",
      headers: {
        authorization: `bearer ${jwt}`,
        "apns-topic": topic,
        "apns-push-type": "alert",
        "apns-priority": "10",
      },
      body: JSON.stringify({ aps: { alert: { title, body }, sound: "default" } }),
    });
    if (res.ok) sent++;
    else if (res.status === 410 || res.status === 400) await db.from("device_tokens").delete().eq("token", t.token);
  }
  return json({ sent });
});
