import { calendarLeagues, type Calendar, schedule } from "./agenda.ts";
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
    const [news, results, calendars] = await Promise.all([
      newsroom(now),
      Promise.all(feeds.filter(f=>enabled(f)&&!["mma","formula1"].includes(f)).map(async f => [f, await refresh(f, now)])),
      refreshCalendars(now),
    ]);
    return json({ news, calendars, sports: Object.fromEntries(results) });
  } catch {
    return json({ error: "desk_unavailable" }, 503);
  }
});
