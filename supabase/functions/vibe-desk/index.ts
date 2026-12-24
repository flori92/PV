import { calendarLeagues, type Calendar, schedule } from "./agenda.ts";
import { createClient } from "npm:@supabase/supabase-js@2.120.1";
import { compose, type Edition, feeds as press, parseFeed, parseReply, type Photo, publish, type Score, validSlug } from "./engine.ts";
import { ground, patient, portrait } from "./photos.ts";
import { collect, due, feeds, leagues } from "./sports.ts";

declare const EdgeRuntime: { waitUntil(p: Promise<unknown>): void };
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
async function basic(feed:Calendar,now:Date){
  const claim=await db.rpc("worker_agenda",{p_feed:feed,p_mode:"reserve"});
  if(claim.error || claim.data!==true)return "idle";
  try{
    const data=await schedule(feed,now,env("SPORTSDB_KEY")||"123");
    if(data.events.length){
      await write("calendar/"+feed,data,true);
    }
    const last=data.events.at(-1)?.start;
    const result=await db.rpc("worker_agenda",{p_feed:feed,p_mode:"ok",p_events:data.events.length,
      p_horizon:last?(last.length===10?last+"T23:59:59Z":last):null});
    if(result.error)throw Error("metrics");
    return data.events.length;
  }catch{
    await db.rpc("worker_agenda",{p_feed:feed,p_mode:"failed"});
    return "failed";
  }
}
async function refreshCalendars(now:Date){
  const result:Record<string,string|number>={};
  let used=0;
  for(const f of Object.keys(calendarLeagues) as Calendar[]){
    const status=await basic(f,now);
    if(status!=="idle") {
      result[f]=status;
      if(++used===2)break;
    }
  }
  return result;
}
async function readCalendar(feed: Calendar){
  const allow=await db.rpc("worker_agenda",{p_feed:feed,p_mode:"read"});
  if(allow.error||allow.data!==true)return undefined;
  const data=await read<Awaited<ReturnType<typeof schedule>>>("calendar/"+feed);
  if(!data||Date.now()-Date.parse(data.updatedAt)>48*3600000)return undefined;
  return data;
}

const agent = { "User-Agent": "PredVibe/1.0 (revue de presse, deux lectures par jour)" };
const get = patient((url) => fetch(url, { headers: agent, signal: AbortSignal.timeout(10000) }));
/** Un média en panne ne bloque pas les autres. */
const dispatches = async () => (await Promise.all(press.map(async ([publisher, url]) => {
  try {
    const r = await fetch(url, { headers: agent, signal: AbortSignal.timeout(12000) });
    if (r.ok) return parseFeed((await r.text()).slice(0, 600_000), publisher);
  } catch { /* média suivant */ }
  console.error("vibe-desk press feed failed", publisher);
  return [];
}))).flat();
async function ask(system: string, data: unknown, maxTokens: number) {
  const r = await fetch(env("PV_AI_URL"), { method: "POST", headers: { Authorization: "Bearer " + env("PV_AI_KEY"), "Content-Type": "application/json" },
    body: JSON.stringify({ system, data, maxTokens }), signal: AbortSignal.timeout(120000), redirect: "error" });
  if (!r.ok) throw Error("ai_" + r.status);
  return parseReply(await r.text());
}
async function photo(name: string, sport: string, find: typeof portrait): Promise<Photo | null> {
  if (!name) return null;
  try {
    const known = await db.rpc("worker_desk_photo", { p_name: name });
    if (known.data) return known.data as Photo;
    const s = await find(get, name, sport);
    if (!s) return null;
    // Copie chez nous : ni lien fragile, ni adresse des lecteurs transmise à un tiers.
    const r = await fetch(s.thumb, { headers: agent, signal: AbortSignal.timeout(15000) });
    const type = r.headers.get("content-type")?.split(";")[0] ?? "", bytes = await r.arrayBuffer();
    if (!r.ok || !["image/jpeg", "image/png", "image/webp"].includes(type) || bytes.byteLength > 2_000_000) return null;
    const hash = [...new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s.page)))].slice(0, 10).map((b) => b.toString(16).padStart(2, "0")).join("");
    const path = `journal/${hash}.${type.slice(6).replace("jpeg", "jpg")}`, banners = db.storage.from("banners");
    const { error } = await banners.upload(path, bytes, { contentType: type, cacheControl: "31536000", upsert: true });
    return error ? null : { url: banners.getPublicUrl(path).data.publicUrl, caption: s.caption, credit: s.credit, page: s.page };
  } catch (e) { console.log("vibe-desk photo", name, String(e).slice(0, 60)); return null; } // Sans photo, l'app affiche l'affiche du sport.
}
async function illustrate(e: Edition) {
  const used = new Set<string>(), end = Date.now() + 210_000; // la fonction s'arrête à 400 s : l'édition paraît même sans toutes ses photos
  for (const x of [...e.stories, ...e.briefs]) { // l'un après l'autre : Wikimedia limite les appels groupés
    for (const [name, find] of [[x.subject, portrait], [x.club || x.subject, ground]] as const) {
      if (Date.now() > end) break;
      const p = await photo(name, x.sport, find);
      if (p && !used.has(p.url)) { x.photo = p; used.add(p.url); break; }
    }
  }
  const scores = await db.rpc("worker_desk_scores");
  if (!scores.error) e.scores = scores.data as Score[];
  return e;
}

async function newsroom(now: Date) {
  if (!env("PV_AI_URL") || !env("PV_AI_KEY") || env("PV_NEWS") !== "on") return "off";
  try {
    let issue: Edition | undefined;
    const news = await publish(now, { read: read<Edition>, write }, async (s, recent) => illustrate(await compose(s, now, await dispatches(), ask, recent, (m) => console.log("vibe-desk refus", m))).then((e) => issue = e));
    if (news === "published" && issue) {
      const { error } = await db.rpc("worker_desk_notice", { p_slug: issue.slug, p_title: issue.title, p_lead: issue.stories[0]?.title ?? "", p_stories: issue.stories.length, p_briefs: issue.briefs.length });
      if (error) console.error("vibe-desk notice failed");
    }
    return news;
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
      // « 2026-12-23-soir » suit « -matin » dans l'ordre alphabétique inverse aussi : s > m.
      const editions = data.map(x => x.name.replace(/\.json$/, "")).filter(x => validSlug.test(x));
      return json({ editions, latest: editions.length ? await read<Edition>("published/" + editions[0]) : null });
    }
    if (args?.action === "article" && typeof args.slug === "string" && validSlug.test(args.slug)) {
      const article = await read<Edition>("published/" + args.slug);
      return article ? json(article) : json({}, 404);
    }
    if (args?.action === "sport" && feeds.includes(args.feed)) {
      const feed=args.feed as Feed;
      if(enabled(feed) && !["mma","formula1"].includes(feed)){
        const pro=await read<{updatedAt:string; events:unknown[]}>("sports/"+feed);
        if(pro?.events?.length && Date.now()-Date.parse(pro.updatedAt)<(feed==="tennis"?420000:86400000))return json(pro);
      }
      const basicData=Object.hasOwn(calendarLeagues,feed)?await readCalendar(feed as Calendar):undefined;
      return json(basicData ?? {events:[],disabled:!Object.hasOwn(calendarLeagues,feed)&&!enabled(feed)});
    }
    const token = req.headers.get("x-sync-secret") ?? "";
    if (!["tick", "init","calendars"].includes(args?.action) || token.length < 32) return json({}, 403);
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
    if(args.action==="calendars")return json({calendars:await refreshCalendars(now)});
    // Une édition demande deux minutes, plus que l'attente de pg_net : elle continue après la réponse.
    EdgeRuntime.waitUntil(newsroom(now).then((news) => console.log("vibe-desk journal", news)));
    const [results, calendars] = await Promise.all([
      Promise.all(feeds.filter(f=>enabled(f)&&!["mma","formula1"].includes(f)).map(async f => [f, await refresh(f, now)])),
      refreshCalendars(now),
    ]);
    return json({ calendars, sports: Object.fromEntries(results) });
  } catch {
    return json({ error: "desk_unavailable" }, 503);
  }
});
