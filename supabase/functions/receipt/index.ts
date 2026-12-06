// Edge Function: read one photographed receipt.
//
// The app sends a downscaled JPEG (base64). The function returns the shop, the total, the currency and the date,
// so the add-expense screen can be filled in. Nothing is stored here; the app shows the result for confirmation.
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

  let p: { image_base64?: string; media_type?: string; today?: string };
  try {
    p = await req.json();
  } catch {
    return json({ error: "invalid json" }, 400);
  }
  const image = (p.image_base64 ?? "").trim();
  if (!image) return json({ error: "image_base64 is required" }, 400);
  if (image.length > 6_000_000) return json({ error: "image is too large" }, 413);
  const mediaType = ["image/jpeg", "image/png", "image/webp"].includes(p.media_type ?? "") ? p.media_type! : "image/jpeg";

  const key = (Deno.env.get("ANTHROPIC_API_KEY") ?? "").trim().replace(/^["']|["']$/g, "");
  if (!key) return json({ error: "server is missing ANTHROPIC_API_KEY" }, 500);

  const prompt =
    `This is a photo of a shop receipt from Bosnia or nearby (amounts usually in KM, "BAM" or "KM"; sometimes EUR). ` +
    `Read it and call the report tool. total is the final amount paid (the line often called UKUPNO, ZA PLATITI or TOTAL), as a number. ` +
    `merchant is the shop name, short. date is YYYY-MM-DD if printed, otherwise empty (today is ${p.today ?? new Date().toISOString().slice(0, 10)}). ` +
    `summary is a few words on what was bought. If it is not a receipt or unreadable, set readable to false.`;

  const res = await fetch("https://api.anthropic.com/v1/messages", {
    method: "POST",
    headers: { "x-api-key": key, "anthropic-version": "2023-06-01", "content-type": "application/json" },
    body: JSON.stringify({
      model: MODEL,
      max_tokens: 400,
      tools: [{
        name: "report",
        description: "What the receipt says.",
        input_schema: {
          type: "object",
          properties: {
            readable: { type: "boolean" },
            merchant: { type: "string" },
            total: { type: "number" },
            currency: { type: "string", description: "BAM, EUR, or another ISO code" },
            date: { type: "string" },
            summary: { type: "string" },
          },
          required: ["readable"],
        },
      }],
      tool_choice: { type: "auto" },
      messages: [{
        role: "user",
        content: [
          { type: "image", source: { type: "base64", media_type: mediaType, data: image } },
          { type: "text", text: prompt },
        ],
      }],
    }),
  });

  if (!res.ok) {
    const t = await res.text();
    return json({ error: `anthropic ${res.status}: ${t.slice(0, 300)}` }, 502);
  }
  const body = await res.json();
  const use = (body.content ?? []).find((b: { type: string }) => b.type === "tool_use");
  if (!use?.input || use.input.readable === false) return json({ readable: false });
  const i = use.input;
  return json({
    readable: true,
    merchant: String(i.merchant ?? "").slice(0, 80),
    total: typeof i.total === "number" ? i.total : null,
    currency: String(i.currency ?? "BAM").toUpperCase().slice(0, 3),
    date: String(i.date ?? ""),
    summary: String(i.summary ?? "").slice(0, 120),
  });
});
