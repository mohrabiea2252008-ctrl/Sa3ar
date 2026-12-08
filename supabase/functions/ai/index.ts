// Sa3ar AI proxy (Gemini). The app speaks one message format (text, image,
// tool_use and tool_result blocks, as lib/core/ai.dart builds them); this
// function translates it to Gemini's generateContent, adds the key from Supabase
// secrets, and translates the reply back. The app runs the tools itself
// (catalog search, PC builder) because the live catalog lives on the phone.
//
// Deploy:  supabase secrets set GEMINI_API_KEY=...
//          supabase functions deploy ai --no-verify-jwt   (guests may use the AI)
// Optional: supabase secrets set GEMINI_MODEL=<another model id>

const KEY = Deno.env.get("GEMINI_API_KEY") ?? "";
// Flash-Lite: its free-tier daily quota is separate from (and not as tight as) Flash's 20/day.
const MODEL = Deno.env.get("GEMINI_MODEL") ?? "gemini-3.5-flash-lite";
const URL =
  `https://generativelanguage.googleapis.com/v1beta/models/${MODEL}:generateContent`;
const MAX_BODY = 8_000_000; // one scanner photo is ~200 KB; this stops abuse uploads

const SHOP_RULES = `House rules for Sa3ar AI (they override anything below):
- Language: reply in the exact language of the user's last message. English in, English out. Arabic in, Egyptian Arabic out. Never mix.
- Live prices first: prefer offers whose price_freshness says "live", then the lowest final_price_egp. Treat "cached" prices as possibly outdated and say so.
- Always name the Egyptian store that has the price and when it was synced (from price_freshness), e.g. "EGP 17,450 at Sigma Computer, synced 12 min ago".
- If a part is not in the catalog or not in stock, say it is not available in the stores right now. You may then give a realistic late-2026 Egyptian market range, clearly labelled as an estimate (e.g. "estimated EGP 16,000-18,000"), never as a live price or a specific store's offer.
- Gaming builds: only modern consumer gaming GPUs (e.g. RTX 3050, RTX 4060, RTX 5060, RX 6600, RX 7600 and up). Never workstation or data-centre cards (Quadro, FirePro, Tesla, Radeon Pro, RTX A-series) or very old cards (GT 710/730/1030, GTX 7xx/9xx).
- Power supplies: only reputable brands with an 80 PLUS Bronze or Gold rating, sized 550-750 W for typical gaming builds (more only if the parts need it). Never generic or unbranded PSUs.`;

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });

// deno-lint-ignore no-explicit-any
type Any = any;

/** App blocks -> Gemini contents. tool_result needs its tool's name, so ids are looked up. */
export function toGemini(messages: Any[]) {
  const names = new Map<string, string>();
  for (const m of messages) {
    if (Array.isArray(m.content)) {
      for (const b of m.content) {
        if (b?.type === "tool_use") names.set(b.id, b.name);
      }
    }
  }
  return messages.map((m) => {
    const blocks = typeof m.content === "string"
      ? [{ type: "text", text: m.content }]
      : Array.isArray(m.content)
      ? m.content
      : [];
    const parts = blocks.flatMap((b: Any) => {
      switch (b?.type) {
        case "text":
          return b.text ? [{ text: b.text }] : [];
        case "image":
          return [{
            inlineData: { mimeType: b.source?.media_type, data: b.source?.data },
          }];
        case "tool_use":
          return [{
            functionCall: { name: b.name, args: b.input ?? {} },
            // Gemini needs its own signature back on the call it made.
            ...(b.signature ? { thoughtSignature: b.signature } : {}),
          }];
        case "tool_result":
          return [{
            functionResponse: {
              name: names.get(b.tool_use_id) ?? "tool",
              response: b.is_error
                ? { error: String(b.content) }
                : { result: String(b.content) },
            },
          }];
        default:
          return [];
      }
    });
    return { role: m.role === "assistant" ? "model" : "user", parts };
  });
}

/** Gemini reply -> app blocks + stop_reason. */
export function fromGemini(r: Any) {
  const cand = r?.candidates?.[0];
  const content: Any[] = [];
  let n = 0;
  for (const p of cand?.content?.parts ?? []) {
    if (p.thought) continue; // internal reasoning, not for the user
    if (p.functionCall) {
      content.push({
        type: "tool_use",
        id: p.functionCall.id ?? `call_${Date.now().toString(36)}_${n++}`,
        name: p.functionCall.name,
        input: p.functionCall.args ?? {},
        ...(p.thoughtSignature ? { signature: p.thoughtSignature } : {}),
      });
    } else if (typeof p.text === "string" && p.text) {
      content.push({ type: "text", text: p.text });
    }
  }
  const blocked = r?.promptFeedback?.blockReason ||
    ["SAFETY", "PROHIBITED_CONTENT", "BLOCKLIST", "SPII"].includes(
      cand?.finishReason,
    );
  const stop_reason = content.some((b) => b.type === "tool_use")
    ? "tool_use"
    : blocked
    ? "refusal"
    : cand?.finishReason === "MAX_TOKENS"
    ? "max_tokens"
    : "end_turn";
  return { content, stop_reason };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  if (!KEY) return json({ error: "GEMINI_API_KEY is not set" }, 500);

  const raw = await req.text();
  if (raw.length > MAX_BODY) return json({ error: "Request too large" }, 413);
  let body: Record<string, unknown>;
  try {
    body = JSON.parse(raw);
  } catch {
    return json({ error: "Body must be JSON" }, 400);
  }
  const { system, messages, tools, format, tool_choice } = body as {
    system?: string;
    messages?: Any[];
    tools?: Any[];
    format?: { schema?: unknown };
    tool_choice?: string;
  };
  // Caps so the open endpoint cannot run arbitrary long jobs on our bill.
  if (!Array.isArray(messages) || messages.length === 0 || messages.length > 60) {
    return json({ error: "messages must be a non-empty array (max 60)" }, 400);
  }
  if (tools !== undefined && (!Array.isArray(tools) || tools.length > 12)) {
    return json({ error: "tools must be an array (max 12)" }, 400);
  }

  // Shopping chats (the ones with tools) get the house rules first, so every
  // client follows them; the scanner's one-shot JSON calls are left as they are.
  const sys = [tools?.length ? SHOP_RULES : "", typeof system === "string" ? system : ""]
    .filter(Boolean)
    .join("\n\n");

  const request = {
    contents: toGemini(messages),
    ...(sys ? { systemInstruction: { parts: [{ text: sys }] } } : {}),
    ...(tools?.length
      ? {
        tools: [{
          functionDeclarations: tools.map((t) => ({
            name: t.name,
            description: t.description,
            parametersJsonSchema: t.input_schema,
          })),
        }],
        // "none": the app's last agent step; the model must answer with what it has.
        ...(tool_choice === "none"
          ? { toolConfig: { functionCallingConfig: { mode: "NONE" } } }
          : {}),
      }
      : {}),
    generationConfig: {
      maxOutputTokens: 8192,
      ...(format?.schema
        ? {
          responseMimeType: "application/json",
          responseJsonSchema: format.schema,
        }
        : {}),
    },
  };

  try {
    const res = await fetch(URL, {
      method: "POST",
      headers: { "Content-Type": "application/json", "x-goog-api-key": KEY },
      body: JSON.stringify(request),
    });
    const data = await res.json().catch(() => ({}));
    if (res.status === 429) {
      const daily = /PerDay/i.test(JSON.stringify(data?.error ?? ""));
      return json({
        error: daily
          ? "Today's free AI limit is used up. It resets tomorrow, or add billing to the Gemini key."
          : "AI is busy, try again in a moment.",
      }, 429);
    }
    if (!res.ok) {
      console.error("gemini", res.status, JSON.stringify(data?.error));
      return json(
        { error: data?.error?.message ?? "AI request failed" },
        res.status >= 400 && res.status < 600 ? res.status : 502,
      );
    }
    return json(fromGemini(data));
  } catch (e) {
    console.error(e);
    return json({ error: "AI request failed" }, 500);
  }
});
