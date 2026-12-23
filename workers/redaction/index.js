// IA de la rédaction : Workers AI n'est accessible que d'ici, vibe-desk appelle avec une clé partagée.
const MODEL = "@cf/openai/gpt-oss-120b";
const digest = (s) => crypto.subtle.digest("SHA-256", new TextEncoder().encode(s));
export default {
  async fetch(req, env) {
    const given = req.headers.get("authorization") ?? "";
    if (req.method !== "POST" || !env.DESK_KEY || !crypto.subtle.timingSafeEqual(await digest(given), await digest("Bearer " + env.DESK_KEY))) return new Response("Forbidden", { status: 403 });
    if (Number(req.headers.get("content-length") ?? 1e9) > 200_000) return new Response("Too large", { status: 413 });
    const { system, data, maxTokens } = await req.json();
    // En flux : une réponse longue rendue d'un bloc dépasse le délai d'attente.
    const stream = await env.AI.run(MODEL, {
      messages: [{ role: "system", content: String(system) }, { role: "user", content: JSON.stringify(data) }],
      max_tokens: Math.min(Number(maxTokens) || 1000, 9000), temperature: 0.3, reasoning_effort: "low", stream: true,
    });
    return new Response(stream, { headers: { "content-type": "text/event-stream" } });
  },
};
