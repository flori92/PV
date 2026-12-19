import { createClient } from "npm:@supabase/supabase-js@2.120.1";
import { type Article, compose, publish, validSlug } from "./engine.ts";
import { collect, due, feeds, leagues } from "./sports.ts";

const env = (name: string) => Deno.env.get(name) ?? "";
const db = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"), {
  auth: { persistSession: false, autoRefreshToken: false },
});
const storage = db.storage.from("predvibe-desk");
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, x-client-info, content-type, x-supabase-client-platform, x-supabase-client-platform-version, x-supabase-client-runtime, x-supabase-client-runtime-version",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) => Response.json(body, { status, headers: cors });
async function read<T>(path: string): Promise<T | undefined> {
  const { data, error } = await storage.download(path + ".json");
  if (error) {
    if (/not found|does not exist|not_found/i.test(error.message)) return undefined;
    // Some Storage versions wrap a missing object in a generic error.
    const [folder, name] = path.split("/");
    const check = await storage.list(folder, { search: name + ".json" });
    if (!check.error && !check.data.some(row => row.name === name + ".json")) return undefined;
    throw error;
  }
  return JSON.parse(await data.text());
}
async function write(path: string, value: unknown, replace = false) {
  const { error } = await storage.upload(path + ".json", new TextEncoder().encode(JSON.stringify(value)),
    { upsert: replace, contentType: "application/json", cacheControl: "0" });
  if (error && !replace && /exists|duplicate/i.test(error.message)) return false;
  if (error) throw error;
  return true;
}
type Feed = typeof feeds[number];
const enabled = (feed: Feed) => env("PV_EXTRA_SPORTS").split(",").map(x => x.trim()).includes(feed);
function secret(feed: Feed) {
  return env(feed === "tennis" ? "LIVE_TENNIS_KEY" : feed === "esports" ? "PANDASCORE_TOKEN" :
    feed in leagues ? "SPORTSDB_KEY" : "API_FOOTBALL_KEY");
}
async function refresh(feed: Feed, now: Date) {
  const key = secret(feed);
  if (!key || key === "123") return "missing_key";
  if (!due(feed, now)) return "idle";
  try {
    const data = await collect(feed, now, key);
    await write("sports/" + feed, data, true);
    return data.events.length;
  } catch {
    // The old timestamp stays visible. Never convert provider errors to an empty schedule.
    console.error("vibe-desk feed failed", feed);
    return "failed";
  }
}
async function newsroom(now: Date) {
  const search = env("PERPLEXITY_API_KEY"), model = env("GEMINI_API_KEY");
  if (!search || !model || env("PV_NEWS") !== "on") return "off";
  try {
    return await publish(now, { read: read<Article>, write }, (s, morning) => compose(s, now, search, model, morning));
  } catch (e) {
    const reason = e instanceof Error && /^[a-z_0-9]{1,32}$/.test(e.message) ? e.message : "unavailable";
    console.error("vibe-desk publication stopped", reason);
    return reason;
  }
}
Deno.serve(async req => {
  if (req.method === "OPTIONS") return new Response(null, { headers: cors });
  if (req.method !== "POST") return json({}, 405);
  try {
    const args = await req.json();
    if (args?.action === "list") {
      const { data, error } = await storage.list("published", { limit: 28, sortBy: { column: "name", order: "desc" } });
      if (error) throw error;
      return json({ editions: data.map(x => x.name.replace(/\.json$/, "")).filter(x => validSlug.test(x)) });
    }
    if (args?.action === "article" && typeof args.slug === "string" && validSlug.test(args.slug)) {
      const article = await read<Article>("published/" + args.slug);
      return article ? json(article) : json({}, 404);
    }
    if (args?.action === "sport" && feeds.includes(args.feed)) {
      if (!enabled(args.feed)) return json({ events: [], disabled: true });
      const data = await read("sports/" + args.feed);
      return json(data ?? { events: [] });
    }
    const token = req.headers.get("x-sync-secret") ?? "";
    if (!["tick", "init"].includes(args?.action) || token.length < 32) return json({}, 403);
    const auth = await db.rpc("worker_authorize", { p_secret: token });
    if (auth.error || auth.data !== true) return json({}, 403);
    if (args.action === "init") {
      const bucket = await db.storage.getBucket("predvibe-desk");
      if (bucket.data) return json({ privateBucket: !bucket.data.public }, bucket.data.public ? 409 : 200);
      const created = await db.storage.createBucket("predvibe-desk", {
        public: false, allowedMimeTypes: ["application/json"], fileSizeLimit: 524288,
      });
      if (created.error) throw created.error;
      return json({ privateBucket: true });
    }
    const now = new Date();
    const [news, results] = await Promise.all([
      newsroom(now),
      Promise.all(feeds.filter(enabled).map(async f => [f, await refresh(f, now)])),
    ]);
    return json({ news, sports: Object.fromEntries(results) });
  } catch {
    return json({ error: "desk_unavailable" }, 503);
  }
});
