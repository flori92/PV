import { createClient } from "npm:@supabase/supabase-js@2.120.1";
import { type Match, research, type Shot, type Team, videos } from "./lib.ts";

const env = (k: string) => Deno.env.get(k) ?? "";
const db = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"), { auth: { persistSession: false, autoRefreshToken: false } });
const bucket = db.storage.from("banners");
const headers = { "User-Agent": "sports-photo-tool/1.0 (scheduled, low rate)" };
const load = async (url: string) => {
  const r = await fetch(url, { headers, signal: AbortSignal.timeout(25_000) });
  if (!r.ok) throw Error(`${new URL(url).hostname} ${r.status}`);
  return r;
};
const get = async (url: string) => { const r = await load(url); await new Promise((d) => setTimeout(d, 1_000)); return r.json(); };
async function rpc(name: string, args: Record<string, unknown>) {
  const { data, error } = await db.rpc(name, args);
  if (error) throw Error(name + " " + error.message);
  return data;
}

async function store(s: Shot) {
  const hash = [...new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s.page)))].slice(0, 10).map((b) => b.toString(16).padStart(2, "0")).join("");
  const r = await load(s.thumb), type = r.headers.get("content-type")?.split(";")[0] ?? "", bytes = await r.arrayBuffer();
  if (!["image/jpeg", "image/png", "image/webp"].includes(type) || bytes.byteLength > 2_000_000) return null;
  const path = `auto/${hash}.${type.slice(6).replace("jpeg", "jpg")}`;
  const { error } = await bucket.upload(path, bytes, { contentType: type, cacheControl: "31536000", upsert: true });
  if (error) throw error;
  return { kind: s.kind, caption: s.caption, credit: s.credit, page: s.page, url: bucket.getPublicUrl(path).data.publicUrl };
}

async function team(t: Team) {
  try {
    const r = await research(get, t), photos = [];
    for (const s of r.shots) { const p = await store(s); if (p) photos.push(p); }
    const gone = await rpc("worker_media_team", { p: { id: t.id, sport: t.sport, wikidata: r.wikidata, channel: r.channel, channel_name: t.label ?? t.name, outcome: r.outcome, photos } }) as string[];
    if (gone.length) await bucket.remove(gone.map((u) => u.split("/banners/")[1]));
    return r.outcome;
  } catch (e) {
    const outcome = "nouvel essai : " + String(e instanceof Error ? e.message : e).slice(0, 80);
    await rpc("worker_media_team", { p: { id: t.id, retry: true, outcome } });
    return outcome;
  }
}

Deno.serve(async (req) => {
  const token = req.headers.get("x-sync-secret") ?? "";
  if (req.method !== "POST" || token.length < 32 || await rpc("worker_authorize", { p_secret: token }).catch(() => false) !== true) return new Response("Forbidden", { status: 403 });
  const plan = await rpc("worker_media_plan", { p_teams: 2 }) as { teams: Team[]; channels: { id: string; sport: string }[]; matches: Match[] };
  // Un flux ne donne que 15 titres : la liste « UULF » écarte les Shorts, qui sinon chassent les résumés.
  const read = async (c: { id: string; sport: string }) => {
    for (const q of ["playlist_id=UULF" + c.id.slice(2), "channel_id=" + c.id]) {
      const list = await load("https://www.youtube.com/feeds/videos.xml?" + q).then((r) => r.text()).then((x) => videos(x, c.id, c.sport, plan.matches)).catch(() => []);
      if (list.length) return list;
    }
    return [];
  };
  const feeds = await Promise.all(plan.channels.map(read));
  const seen = feeds.flat().length ? await rpc("worker_media_videos", { p: feeds.flat() }) : 0;
  const teams: Record<string, string> = {};
  for (const t of plan.teams) teams[t.name] = await team(t); // une à la fois : Wikimedia limite les appels groupés
  return Response.json({ videos: seen, teams });
});
