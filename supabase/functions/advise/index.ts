// Edge Function: the household money advisor.
//
// The app calls this with the user's JWT. It reads one JSON snapshot of the household's money through
// public.advisor_snapshot() (row-level security applies, so only the caller's own household is visible),
// asks Claude for a plain-language review, and stores the report in public.advice.
//
// Secrets: ANTHROPIC_API_KEY (the same one `categorize` uses).
// Deploy:  supabase functions deploy advise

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

  let household = "";
  try {
    household = String((await req.json()).household_id ?? "");
  } catch {
    return json({ error: "invalid json" }, 400);
  }
  if (!/^[0-9a-f-]{36}$/i.test(household)) return json({ error: "household_id is required" }, 400);

  const supabase = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_ANON_KEY")!,
    { global: { headers: { Authorization: auth } } },
  );

  const { data: snapshot, error } = await supabase.rpc("advisor_snapshot", { p_household: household });
  if (error || !snapshot) return json({ error: error?.message ?? "no data" }, 401);

  const key = (Deno.env.get("ANTHROPIC_API_KEY") ?? "").trim().replace(/^["']|["']$/g, "");
  if (!key) return json({ error: "server is missing ANTHROPIC_API_KEY" }, 500);

  const prompt =
    `You are the money advisor for a two-adult household in Bosnia and Herzegovina with children. Amounts are in KM (BAM, pegged to the euro). ` +
    `Below is a JSON snapshot of their accounts, 3 months of spending by category (with the monthly budget, 0 = none set), income, loans, ` +
    `recurring payments, savings goals, unpaid bills and upcoming family events.\n\n` +
    `Write a short, concrete review in plain language. Rules:\n` +
    `- Use only numbers in the data. Do not invent balances, rates or income. If something is missing, say what is missing.\n` +
    `- Loans flagged paid_from_salary_before_it_arrives are deducted by the employer before the salary reaches the account. The salary in the data is already net of them: never subtract those instalments from income again, and never list them as money the household still has to find. Still use their balance and rate when judging early repayment.\n` +
    `- Income marked one_off (bonus, profit share, gift) is not regular income. Base the monthly split only on regular_income_km and expected_income. For recent one-off money, say what to do with it: first any high-interest card debt, then the emergency fund and savings goals, and only a small part for spending.\n` +
    `- Credit cards and loans: say which to repay first and why (highest interest first; if the rate is unknown say so and ask for it), and how much per month is realistic.\n` +
    `- Large one-off bank movements (loan inflows, transfers to family, business money) may distort the totals; mention the doubt rather than treating them as normal spending.\n` +
    `- Warn about categories over budget or rising month on month, and bills due soon.\n` +
    `- Suggest a monthly split of regular income (needs / goals and debt repayment / fun) with KM amounts that add up to the regular monthly income.\n` +
    `- Check the savings goals: are they on track for their deadline, and what monthly amount is needed.\n` +
    `- You are not a licensed financial adviser; keep suggestions practical and say these are suggestions to decide on.\n\n` +
    `Deliver the review only by calling the report tool; do not write anything else.\n\n` +
    `Snapshot:\n${JSON.stringify(snapshot)}`;

  const res = await fetch("https://api.anthropic.com/v1/messages", {
    method: "POST",
    headers: { "x-api-key": key, "anthropic-version": "2023-06-01", "content-type": "application/json" },
    body: JSON.stringify({
      model: MODEL,
      max_tokens: 4000,
      tools: [{
        name: "report",
        description: "The finished money review.",
        input_schema: {
          type: "object",
          properties: {
            summary: { type: "string", description: "Two or three sentences: where the household stands this month." },
            items: {
              type: "array",
              description: "4 to 8 suggestions, most important first.",
              items: {
                type: "object",
                properties: {
                  kind: { type: "string", enum: ["warning", "debt", "saving", "spending", "bill", "goal", "info"] },
                  title: { type: "string" },
                  detail: { type: "string", description: "One to three sentences with concrete KM amounts." },
                },
                required: ["kind", "title", "detail"],
              },
            },
            split: {
              type: "array",
              description: "Suggested split of regular monthly income.",
              items: {
                type: "object",
                properties: {
                  label: { type: "string" },
                  amount_km: { type: "number" },
                  note: { type: "string" },
                },
                required: ["label", "amount_km"],
              },
            },
          },
          required: ["summary", "items", "split"],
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
  if (!use?.input) return json({ error: "no report returned" }, 502);

  const { summary, items, split } = use.input;
  const { data: row, error: insErr } = await supabase
    .from("advice")
    .insert({ household_id: household, summary: summary ?? "", items: items ?? [], split: split ?? [], model: MODEL })
    .select("id, created_at")
    .single();
  if (insErr) return json({ error: insErr.message }, 500);

  return json({ id: row.id, created_at: row.created_at });
});
