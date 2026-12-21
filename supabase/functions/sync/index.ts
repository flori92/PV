import { checkKeys, runLive } from "./live.ts";
import { runSync } from "./sync.ts";

const env = (k: string) => Deno.env.get(k) ?? "";
const keys = () => ({ proFeeds: env("PV_PRO_FEEDS").split(",").map(x => x.trim()), sportsdb: env("SPORTSDB_KEY"), footballData: env("FOOTBALL_DATA_KEY"), apiFootball: env("API_FOOTBALL_KEY"), sportmonks: env("SPORTMONKS_KEY") });

async function rpc(fn: string, args: Record<string, unknown>) {
  const key = env("SUPABASE_SERVICE_ROLE_KEY");
  const r = await fetch(`${env("SUPABASE_URL")}/rest/v1/rpc/${fn}`, {
    method: "POST",
    headers: { apikey: key, authorization: `Bearer ${key}`, "content-type": "application/json" },
    body: JSON.stringify(args),
  });
  if (!r.ok) throw new Error(`${fn}: ${r.status} ${await r.text()}`);
  return r.status === 204 ? null : r.json();
}

Deno.serve(async (req) => {
  // Le secret partagé avec pg_cron est vérifié en base : aucune copie à maintenir ici.
  const ok = await rpc("worker_authorize", { p_secret: req.headers.get("x-sync-secret") ?? "" }).catch(() => false);
  if (ok !== true) return new Response("forbidden", { status: 403 });
  const { mode } = await req.json().catch(() => ({ mode: "sync" }));
  if (mode === "check") return Response.json(await checkKeys(keys()));
  return Response.json(mode === "live" ? await runLive(rpc, keys()) : await runSync(rpc, keys()));
});
