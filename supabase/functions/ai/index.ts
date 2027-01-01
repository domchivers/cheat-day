// Cheat Days AI relay: lets signed-in users call Claude (and, for older versions of the apps, Gemini) with keys that only live here as secrets.
// Deploy: Supabase dashboard -> Edge Functions -> Deploy a new function -> name it "ai", paste this, Deploy.
// Secrets: ANTHROPIC_API_KEY for Claude, GEMINI_API_KEY for Gemini. Optional: AI_MODELS, like {"recipes":"claude-sonnet-5-5"}, changes a job's model
// without a new build; AI_MONTHLY_USD and AI_DAILY_USD the spend per person over 30 days and in one day (defaults 3.00 and 1.00), AI_DAILY_CALLS a backstop on calls; AI_UNCAPPED (emails or user ids, commas) has no limit.
// Needs the table in supabase/ai_usage.sql.
import { createClient } from "npm:@supabase/supabase-js@2";
import Anthropic from "npm:@anthropic-ai/sdk@1.3.0";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

const HAIKU = "claude-haiku-5-5", SONNET = "claude-sonnet-5-5";
// from the tests in tools/ai-test and the owner's side-by-side picks
// plates: a fresh photo of a served, uneaten plate (the app decides), as well sized by Haiku as Sonnet (27 Nov)
// chat: Haiku since 1 Dec, the owner's pick after the side-by-side (design/haiku-chat-test.html): the same recipes and
// changes at about a twentieth of the price (0.15 US cents a message against 2 to 5)
const MODELS: Record<string, string> = { lookup: HAIKU, menu: HAIKU, recipes: HAIKU, plans: HAIKU, labels: HAIKU, logs: HAIKU, quick: HAIKU, plates: HAIKU, chat: HAIKU, photos: SONNET, careful: SONNET };
// $ per million tokens in and out, and what a cache read costs of the input price (Sonnet 5.5's is a twentieth)
const PRICES: Record<string, [number, number, number]> = { [HAIKU]: [0.10, 0.50, 0.1], [SONNET]: [2, 10, 0.05] };

function chosenModel(job: string): string | null {
  let extra: Record<string, string> = {};
  try { extra = JSON.parse(Deno.env.get("AI_MODELS") || "{}"); } catch { /* a bad setting falls back to the defaults */ }
  const model = extra[job] || MODELS[job];
  return model && PRICES[model] ? model : null;
}

// the app's schemas are written Gemini's way: Claude wants nullable as anyOf, and every object closed
function claudeSchema(s: any): any {
  if (Array.isArray(s)) return s.map(claudeSchema);
  if (!s || typeof s !== "object") return s;
  const { nullable, ...rest } = s, out: any = {};
  for (const [k, v] of Object.entries(rest)) out[k] = k === "properties" ? Object.fromEntries(Object.entries(v as any).map(([p, q]) => [p, claudeSchema(q)])) : k === "enum" ? v : claudeSchema(v);
  if (out.type === "object") out.additionalProperties = false;
  return nullable ? { anyOf: [out, { type: "null" }] } : out;
}

// the app's parts are a list of {text} and {inline_data}. A text part marked cache (the assistant's rules, the same for
// everyone, sent first) is cached for an hour (1 Dec: at 5 minutes it had gone cold between most messages, and a
// cold Sonnet message cost 6 US cents against 2.4 warm): written at twice the price, read at a tenth or less
function claudeContent(parts: any[]): any[] {
  return parts.map((p) => p.inline_data
    ? { type: "image", source: { type: "base64", media_type: p.inline_data.mime_type, data: p.inline_data.data } }
    : { type: "text", text: String(p.text ?? ""), ...(p.cache ? { cache_control: { type: "ephemeral", ttl: "1h" } } : {}) });
}

async function askClaude(req: Request, user: { id: string; email?: string }, job: string) {
  const key = Deno.env.get("ANTHROPIC_API_KEY");
  if (!key) return json({ error: "ANTHROPIC_API_KEY secret not set" }, 503);
  let model = chosenModel(job);
  if (!model) return json({ error: "Unknown job" }, 400);
  // the app sends up to 8 photos a message (Assistant.maxPhotos) with the rules and the question; the ceiling here is
  // 20 photos so the app can go higher without another deploy, and still stops a runaway request
  const { parts, schema, maxTokens, country, search } = await req.json();
  if (!Array.isArray(parts) || !parts.length || parts.length > 24) return json({ error: "Bad request" }, 400);

  // nobody can run up the bill: a limit per person per day, counted in the service-only table
  const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  // (1 Dec) by what it costs, not how many calls: 29 quick checks cost under a cent and filled most of a 50-call day,
  // while 6 chat messages cost 37 US cents. A month's allowance with a generous day in it (the owner: 5 chat messages
  // a day "is basically nothing and not a pro thing"): AI_MONTHLY_USD per person over 30 days (default 3.00, about
  // 50 chat messages or photos), AI_DAILY_USD the most of it in one day (default 1.00, about 16). AI_DAILY_CALLS
  // stays as a backstop against a runaway loop.
  const limit = Number(Deno.env.get("AI_DAILY_CALLS")) || 300;
  const budget = Number(Deno.env.get("AI_DAILY_USD")) || 1.00;
  const monthly = Number(Deno.env.get("AI_MONTHLY_USD")) || 3.00;
  const since = new Date(Date.now() - 86400000).toISOString();
  const { data: spent, error: countError } = await admin.from("ai_usage").select("cost").eq("user_id", user.id).gte("at", since).limit(1000);
  if (countError) return json({ error: "Usage table not ready" }, 503);
  const count = spent?.length ?? 0;
  const dollars = (spent ?? []).reduce((t: number, r: any) => t + (Number(r.cost) || 0), 0);
  // the month counts only the calls that cost something (from a fifth of a cent): the quick ones barely add to it, and
  // a month of them would pass the 1,000 rows one read returns
  const month = new Date(Date.now() - 30 * 86400000).toISOString();
  const { data: dear } = await admin.from("ai_usage").select("cost").eq("user_id", user.id).gte("at", month).gte("cost", 0.002).limit(1000);
  const monthDollars = (dear ?? []).reduce((t: number, r: any) => t + (Number(r.cost) || 0), 0);
  // (1 Dec) the owner's own accounts aren't capped: secret AI_UNCAPPED, their sign-in emails or user ids separated by
  // commas, kept out of this public file (as TRUSTED_POSTERS in moderate). Their calls are still counted and costed.
  const uncapped = (Deno.env.get("AI_UNCAPPED") || "").toLowerCase().split(",").map((s) => s.trim()).filter(Boolean);
  const free = uncapped.includes(user.id.toLowerCase()) || (!!user.email && uncapped.includes(user.email.toLowerCase()));
  // past the day's or the month's spend, the quick model (logs, label reads, about a tenth of a cent each) still works,
  // up to twice either
  const over = (m: string): boolean => { const k: number = m === HAIKU ? 2 : 1; return dollars >= budget * k || monthDollars >= monthly * k; };
  // (1 Dec, the owner: people will use it every day) past the allowance a careful job carries on with the quick model
  // rather than stopping; it stops only past the quick model's own (twice the allowance) or the backstop
  if (!free && over(model) && model !== HAIKU) model = HAIKU;
  if (!free && (count >= limit || over(model))) return json({ error: "daily limit" }, 429);

  const started = Date.now();
  const client = new Anthropic({ apiKey: key, maxRetries: 1 });
  try {
    // Haiku thinks at length over every ingredient's sums: a butter chicken took 31 s and most of 8,000 tokens by default,
    // 18 s and half that at low effort, and the database corrects the numbers afterwards anyway
    const config: any = { ...(model === HAIKU ? { effort: "low" } : {}), ...(schema ? { format: { type: "json_schema", schema: claudeSchema(schema) } } : {}) };
    const r = await client.messages.create({
      // (1 Dec) Haiku at least 8,000: its thinking counts too, and a protein pizza ran out at 4,000 with the recipe half
      // written (1 run in 4 of the chat test); at its price a full 8,000 is 0.4 US cents
      model, max_tokens: Math.min(Math.max(Number(maxTokens) || 4000, model === HAIKU ? 8000 : 0), 12000),
      messages: [{ role: "user", content: claudeContent(parts) }],
      ...(Object.keys(config).length ? { output_config: config } : {}),
      // a packaged food's label looked up on the web: two searches at most, about a cent each
      ...(job === "lookup" ? { tools: [{ type: "web_search_20250305", name: "web_search", max_uses: 2,
        user_location: { type: "approximate", country: ["AU", "GB", "US"].includes(country) ? country : "AU" } }] } : {}),
      // a restaurant's menu: three searches and up to three pages opened, so the kJ is read off its DoorDash or Uber Eats
      // store page rather than a search snippet (an old PDF's 6,888 kJ burger is 2,280 kJ on DoorDash)
      ...(job === "menu" ? { tools: [{ type: "web_search_20250305", name: "web_search", max_uses: 3,
        user_location: { type: "approximate", country: ["AU", "GB", "US"].includes(country) ? country : "AU" } },
        { type: "web_fetch_20250910", name: "web_fetch", max_uses: 3 }] } : {}),
      // (5 Dec) the chat, when they ask it to find or check something ("find the official source"): two searches and two
      // pages at most, about a cent a search. The app sends search only for those messages
      ...((job === "chat" || job === "photos") && search === true ? { tools: [{ type: "web_search_20250305", name: "web_search", max_uses: 2,
        user_location: { type: "approximate", country: ["AU", "GB", "US"].includes(country) ? country : "AU" } },
        { type: "web_fetch_20250910", name: "web_fetch", max_uses: 2 }] } : {}),
    } as any);
    const [pIn, pOut, pRead] = PRICES[model], input = r.usage.input_tokens, output = r.usage.output_tokens;
    const searches = (r.usage as any).server_tool_use?.web_search_requests ?? 0;
    // cached input: written at twice the price (the hour's cache), read at pRead (input_tokens counts only the rest)
    const wrote = (r.usage as any).cache_creation_input_tokens ?? 0, read = (r.usage as any).cache_read_input_tokens ?? 0;
    const cost = ((input + wrote * 2 + read * pRead) * pIn + output * pOut) / 1e6 + searches * 0.01;
    await admin.from("ai_usage").insert({ user_id: user.id, job, model, input_tokens: input + wrote + read, output_tokens: output, cost, ms: Date.now() - started, stop: r.stop_reason });
    const text = r.content.filter((b: any) => b.type === "text").map((b: any) => b.text).join("");
    if (r.stop_reason === "refusal") return json({ error: "refused" }, 422);
    if (r.stop_reason === "max_tokens") return json({ error: "too long" }, 502);
    return json({ text, model });
  } catch (e: any) {
    // (6 Dec) a failed call is written down too, at no cost, with its status: a chat that fell to the backup left no row
    // and no way to say why. stop reads "error 529" (overloaded), "error 400" (the request refused), "error 0" (no reply)
    try { await admin.from("ai_usage").insert({ user_id: user.id, job, model, input_tokens: 0, output_tokens: 0, cost: 0, ms: Date.now() - started, stop: `error ${e?.status ?? 0}` }); } catch { /* the answer matters more than the note */ }
    // never the error's own text, which could quote the request
    return json({ error: "Claude failed", status: e?.status ?? 0 }, e?.status === 429 || e?.status === 529 ? 503 : 502);
  }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return new Response("POST only", { status: 405, headers: cors });

  // Only people signed in to the app may use the shared keys.
  const supabase = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: req.headers.get("Authorization") || "" } },
  });
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return json({ error: "Sign in to use this" }, 401);

  const job = new URL(req.url).searchParams.get("job");
  if (job) return askClaude(req, user, job);

  const key = Deno.env.get("GEMINI_API_KEY");
  if (!key) return json({ error: "GEMINI_API_KEY secret not set" }, 500);

  const body = await req.text();   // the app sends a ready-made Gemini generateContent request
  const wanted = new URL(req.url).searchParams.get("model") || "gemini-3.8-flash";
  const model = /^[a-z0-9.-]+$/.test(wanted) ? wanted : "gemini-3.8-flash";
  const r = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`, {
    method: "POST",
    headers: { "Content-Type": "application/json", "X-goog-api-key": key },
    body,
  });
  return new Response(await r.text(), { status: r.status, headers: { ...cors, "Content-Type": "application/json" } });
});
