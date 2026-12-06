// Edge Function: categorize one expense with Claude Haiku.
//
// The iPhone app never holds the Anthropic key. It calls this function with the user's JWT; the
// function reads the household's categories and 30 most recent labeled examples under that same
// JWT (so row-level security applies) and returns { category_id, confidence }.
//
// Secrets: supabase secrets set ANTHROPIC_API_KEY=...
// Deploy:  supabase functions deploy categorize

import { createClient } from "npm:@supabase/supabase-js@2";

const MODEL = "claude-haiku-5-5";
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "method not allowed" }, 405);

  const auth = req.headers.get("Authorization") ?? "";
  if (!auth) return json({ error: "missing authorization" }, 401);

  let payload: { item?: string; amount_fening?: number; occurred_at?: string };
  try {
    payload = await req.json();
  } catch {
    return json({ error: "invalid json" }, 400);
  }
  const item = (payload.item ?? "").trim().slice(0, 200);
  if (!item) return json({ error: "item is required" }, 400);
  const amountKm = ((payload.amount_fening ?? 0) / 100).toFixed(2);
  const when = payload.occurred_at ? new Date(payload.occurred_at) : new Date();
  const timeOfDay = new Intl.DateTimeFormat("en-GB", {
    weekday: "long",
    hour: "2-digit",
    minute: "2-digit",
    timeZone: "Europe/Sarajevo",
  }).format(isNaN(when.getTime()) ? new Date() : when);

  const supabase = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_ANON_KEY")!,
    { global: { headers: { Authorization: auth } } },
  );

  const { data: cats, error: catErr } = await supabase
    .from("categories")
    .select("id, name, grp")
    .eq("archived", false);
  if (catErr) return json({ error: catErr.message }, 401);
  if (!cats || cats.length === 0) return json({ category_id: null, confidence: 0 });

  const byId = new Map(cats.map((c) => [c.id, c.name]));
  const byName = new Map(cats.map((c) => [c.name, c.id]));

  const { data: recent } = await supabase
    .from("expenses")
    .select("item, amount_fening, category_id")
    .eq("deleted", false)
    .not("category_id", "is", null)
    .neq("item", "")
    .in("category_source", ["manual", "memory", "rule"])
    .order("occurred_at", { ascending: false })
    .limit(30);

  const examples = (recent ?? [])
    .filter((e) => byId.has(e.category_id))
    .map((e) => `- "${e.item}" (${(e.amount_fening / 100).toFixed(2)} KM) -> ${byId.get(e.category_id)}`)
    .join("\n");

  const names = cats.map((c) => c.name);
  const prompt =
    `A household in Bosnia and Herzegovina logs spending in KM (BAM). Pick the single best category for this expense.\n\n` +
    `Categories: ${names.join("; ")}\n\n` +
    (examples ? `Recent labeled examples from this household:\n${examples}\n\n` : "") +
    `Expense: "${item}", ${amountKm} KM, ${timeOfDay} (Sarajevo time).\n\n` +
    `Local shops and brands: Konzum, Bingo, Robot, Mercator, Amko are groceries; Hifa, Energopetrol, Holdina, Gazprom are fuel; ` +
    `BH Telecom, m:tel, HT Eronet are phone and internet. Answer with confidence between 0 and 1; use below 0.7 when unsure. Always answer by calling the set_category tool.`;

  const key = Deno.env.get("ANTHROPIC_API_KEY");
  if (!key) return json({ error: "server is missing ANTHROPIC_API_KEY" }, 500);

  const res = await fetch("https://api.anthropic.com/v1/messages", {
    method: "POST",
    headers: {
      "x-api-key": key,
      "anthropic-version": "2023-06-01",
      "content-type": "application/json",
    },
    body: JSON.stringify({
      model: MODEL,
      max_tokens: 200,
      tools: [{
        name: "set_category",
        description: "Record the category chosen for the expense.",
        input_schema: {
          type: "object",
          properties: {
            category: { type: "string", enum: names },
            confidence: { type: "number", description: "0 to 1" },
          },
          required: ["category", "confidence"],
        },
      }],
      tool_choice: { type: "auto" },
      messages: [{ role: "user", content: prompt }],
    }),
  });

  if (!res.ok) {
    const text = await res.text();
    return json({ error: `anthropic ${res.status}: ${text.slice(0, 300)}` }, 502);
  }

  const body = await res.json();
  const use = (body.content ?? []).find((b: { type: string }) => b.type === "tool_use");
  const categoryName: string | undefined = use?.input?.category;
  const categoryId = categoryName ? byName.get(categoryName) : undefined;
  if (!categoryId) return json({ category_id: null, confidence: 0 });

  const confidence = Math.max(0, Math.min(1, Number(use.input.confidence) || 0));
  return json({ category_id: categoryId, confidence });
});
