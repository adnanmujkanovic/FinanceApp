// Edge Function: ask the money advisor a question.
//
// The app sends a question ("where did I mess up yesterday?"). The function reads the household snapshot plus the
// last 35 days of itemised spending through the caller's JWT (row-level security applies), asks Claude, and
// returns a short plain-language answer. Nothing is stored.
//
// Secrets: ANTHROPIC_API_KEY (shared). Deploy: supabase functions deploy ask

import { createClient } from "npm:@supabase/supabase-js@2";

const MODEL = "claude-sonnet-5-5";
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "method not allowed" }, 405);
  const auth = req.headers.get("Authorization") ?? "";
  if (!auth) return json({ error: "missing authorization" }, 401);

  let p: { household_id?: string; question?: string; today?: string; history?: { q: string; a: string }[] };
  try {
    p = await req.json();
  } catch {
    return json({ error: "invalid json" }, 400);
  }
  const household = String(p.household_id ?? "");
  const question = String(p.question ?? "").trim().slice(0, 600);
  if (!/^[0-9a-f-]{36}$/i.test(household)) return json({ error: "household_id is required" }, 400);
  if (!question) return json({ error: "question is required" }, 400);
  const today = /^\d{4}-\d{2}-\d{2}$/.test(p.today ?? "") ? p.today! : new Date().toISOString().slice(0, 10);

  const supabase = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: auth } },
  });

  const { data: snapshot, error } = await supabase.rpc("advisor_snapshot", { p_household: household });
  if (error || !snapshot) return json({ error: error?.message ?? "no data" }, 401);

  const since = new Date(Date.parse(today) - 35 * 86400_000).toISOString();
  const { data: rows } = await supabase
    .from("expenses")
    .select("occurred_at,item,amount_fening,currency,labels,note,category:categories(name),account:accounts(name)")
    .eq("household_id", household)
    .eq("deleted", false)
    .gte("occurred_at", since)
    .order("occurred_at", { ascending: false })
    .limit(500);
  // deno-lint-ignore no-explicit-any
  const spending = (rows ?? []).filter((r: any) => !(r.labels ?? []).includes("transfer")).map((r: any) => ({
    at: String(r.occurred_at).slice(0, 16).replace("T", " "),
    item: r.item,
    km: Math.round(Number(r.amount_fening)) / 100,
    category: r.category?.name ?? "uncategorized",
    account: r.account?.name ?? "none",
    labels: r.labels,
    note: r.note || undefined,
  }));

  const key = (Deno.env.get("ANTHROPIC_API_KEY") ?? "").trim().replace(/^["']|["']$/g, "");
  if (!key) return json({ error: "server is missing ANTHROPIC_API_KEY" }, 500);

  const history = (p.history ?? []).slice(-4).flatMap((h) => [
    { role: "user", content: String(h.q).slice(0, 600) },
    { role: "assistant", content: String(h.a).slice(0, 1500) },
  ]);

  const system =
    `You answer questions from the two adults of a household in Bosnia and Herzegovina about their own money. ` +
    `Amounts are KM (BAM). Today is ${today}; "yesterday" means the day before. Use only the data given: the snapshot ` +
    `(accounts, budgets, income, loans, goals) and the itemised spending list of the last 35 days (transfers excluded). ` +
    `Be direct, friendly and concrete: name the items, amounts and days. When asked where they went wrong or overspent, ` +
    `point to specific purchases or patterns (repeat small buys, eating out, a category over budget, daily allowance exceeded), ` +
    `say what a better choice would have been, and keep it kind and short: at most 120 words, finish every sentence, plain text only (no markdown, no asterisks, no tables), at most 4 short lines. ` +
    `If the data cannot answer the question, say what is missing. Never invent numbers. You are not a licensed adviser.\n\n` +
    `Snapshot:\n${JSON.stringify(snapshot)}\n\nSpending, newest first:\n${JSON.stringify(spending)}`;

  const res = await fetch("https://api.anthropic.com/v1/messages", {
    method: "POST",
    headers: { "x-api-key": key, "anthropic-version": "2023-06-01", "content-type": "application/json" },
    body: JSON.stringify({ model: MODEL, max_tokens: 1600, system, messages: [...history, { role: "user", content: question }] }),
  });
  if (!res.ok) return json({ error: `anthropic ${res.status}: ${(await res.text()).slice(0, 300)}` }, 502);
  const body = await res.json();
  const answer = (body.content ?? []).filter((b: { type: string }) => b.type === "text")
    .map((b: { text: string }) => b.text).join("\n").trim();
  if (!answer) return json({ error: "no answer returned" }, 502);
  const clean = body.stop_reason === "max_tokens" ? answer.replace(/[^.!?\n]*$/, "").trim() || answer : answer;
  return json({ answer: clean.replace(/\*\*/g, "") });
});
