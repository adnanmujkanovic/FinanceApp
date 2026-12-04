// Edge Function: turn one spoken or typed sentence into family actions.
//
// "bought chicken 30 marks with Intesa" -> an expense on the Intesa account
// "add chore for Zoe: tidy her room" / "remind Danai to call the school tomorrow" -> a task
// "we need milk and eggs" -> shopping items
//
// The app sends the sentence plus the names it knows (accounts, people, categories); nothing else leaves the phone.
// It shows the result for confirmation before saving, so a wrong guess costs one tap.
//
// Secrets: ANTHROPIC_API_KEY (shared with the other functions).

const MODEL = "claude-haiku-5-5";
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
  if (!(req.headers.get("Authorization") ?? "")) return json({ error: "missing authorization" }, 401);

  let p: { text?: string; accounts?: string[]; people?: string[]; categories?: string[]; today?: string };
  try {
    p = await req.json();
  } catch {
    return json({ error: "invalid json" }, 400);
  }
  const text = (p.text ?? "").trim().slice(0, 600);
  if (!text) return json({ error: "text is required" }, 400);
  const list = (a?: string[]) => (a ?? []).slice(0, 40).map((s) => String(s).slice(0, 60));
  const accounts = list(p.accounts), people = list(p.people), categories = list(p.categories);

  const key = (Deno.env.get("ANTHROPIC_API_KEY") ?? "").trim().replace(/^["']|["']$/g, "");
  if (!key) return json({ error: "server is missing ANTHROPIC_API_KEY" }, 500);

  const prompt =
    `A family in Bosnia (money in KM, "marks" means KM; the person may also say "maraka" or "konvertibilnih") dictates short notes. ` +
    `Turn the note into actions by calling the report tool. Today is ${p.today ?? new Date().toISOString().slice(0, 10)}.\n\n` +
    `Accounts: ${accounts.join("; ") || "(none)"}\nPeople: ${people.join("; ") || "(none)"}\nCategories: ${categories.join("; ") || "(none)"}\n\n` +
    `Rules:\n` +
    `- expense: something already paid. amount_km is a number. account must be copied exactly from the accounts list when the note says how it was paid (card name, bank, "cash"); otherwise leave it empty. item is a short name of what was bought.\n` +
    `- task: a to-do for someone. person must be copied exactly from the people list, or empty. due is "today", "tomorrow" or a date YYYY-MM-DD, or empty. Set chore true for a child's household chore.\n` +
    `- shopping: something to buy later.\n` +
    `- One note can hold several actions. If nothing fits, return no actions and put a short question in "unclear".\n\n` +
    `Note: "${text}"`;

  const res = await fetch("https://api.anthropic.com/v1/messages", {
    method: "POST",
    headers: { "x-api-key": key, "anthropic-version": "2023-06-01", "content-type": "application/json" },
    body: JSON.stringify({
      model: MODEL,
      max_tokens: 800,
      tools: [{
        name: "report",
        description: "The actions found in the note.",
        input_schema: {
          type: "object",
          properties: {
            actions: {
              type: "array",
              items: {
                type: "object",
                properties: {
                  kind: { type: "string", enum: ["expense", "task", "shopping"] },
                  item: { type: "string" },
                  amount_km: { type: "number" },
                  account: { type: "string" },
                  category: { type: "string" },
                  title: { type: "string" },
                  person: { type: "string" },
                  due: { type: "string" },
                  chore: { type: "boolean" },
                  name: { type: "string" },
                },
                required: ["kind"],
              },
            },
            unclear: { type: "string" },
          },
          required: ["actions"],
        },
      }],
      tool_choice: { type: "auto" },
      messages: [{ role: "user", content: prompt }],
    }),
  });

  if (!res.ok) {
    const t = await res.text();
    return json({ error: `anthropic ${res.status}: ${t.slice(0, 300)}` }, 502);
  }
  const body = await res.json();
  const use = (body.content ?? []).find((b: { type: string }) => b.type === "tool_use");
  if (!use?.input) return json({ actions: [], unclear: "I did not understand that." });
  return json({ actions: use.input.actions ?? [], unclear: use.input.unclear ?? "" });
});
