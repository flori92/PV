// Pile locale sans Docker : imite l'API Supabase utilisée par l'app (auth mot de passe + rpc) devant un PostgreSQL.
// DÉVELOPPEMENT UNIQUEMENT : écoute sur 127.0.0.1, jamais à exposer. En production, c'est Supabase qui sert ces routes.
import { createHash, createHmac, randomBytes, randomUUID } from "node:crypto";
import { createServer, type ServerResponse } from "node:http";
import { runLive } from "../supabase/functions/sync/live.ts";
import { runSync } from "../supabase/functions/sync/sync.ts";
import { localBackend } from "./db.ts";
const { call, pool } = localBackend("pv_dev");

const secret = randomBytes(32);
const b64 = (v: object) => Buffer.from(JSON.stringify(v)).toString("base64url");
const sign = (s: string) => createHmac("sha256", secret).update(s).digest("base64url");
const hash = (s: string) => createHash("sha256").update("dev:" + s).digest("hex");

function claims(header?: string) {
  const [h, p, s] = (header ?? "").replace(/^Bearer /, "").split(".");
  if (!s || sign(`${h}.${p}`) !== s) return null;
  const c = JSON.parse(Buffer.from(p, "base64url").toString());
  return c.exp * 1000 > Date.now() ? c : null;
}
async function session(id: string, email: string) {
  const sessionId = randomUUID();
  const exp = Math.floor(Date.now() / 1000) + 3600;
  // aal2 simulé : le MFA réel dépend de Supabase Auth.
  const body = `${b64({ alg: "HS256", typ: "JWT" })}.${b64({ sub: id, session_id: sessionId, email, role: "authenticated", aud: "authenticated", aal: "aal2", exp })}`;
  const refresh = randomBytes(24).toString("hex");
  await pool.query("insert into auth.sessions (token, user_id, id, aal) values ($1, $2, $3, 'aal2')", [refresh, id, sessionId]);
  const user = { id, email, aud: "authenticated", role: "authenticated", app_metadata: {}, user_metadata: {}, created_at: new Date().toISOString() };
  return { access_token: `${body}.${sign(body)}`, token_type: "bearer", expires_in: 3600, expires_at: exp, refresh_token: refresh, user };
}
function send(res: ServerResponse, status: number, body: unknown) {
  res.writeHead(status, { "content-type": "application/json", "cache-control": "no-store",
    "access-control-allow-headers": "authorization, apikey, content-type, x-client-info, x-supabase-api-version, prefer, accept-profile, content-profile",
    "access-control-allow-methods": "POST, OPTIONS" });
  res.end(status === 204 ? undefined : JSON.stringify(body));
}

createServer(async (req, res) => {
  const origin = req.headers.origin;
  if (!/^(?:127\.0\.0\.1|localhost):54321$/.test(req.headers.host ?? "")
      || (origin !== undefined && !/^https?:\/\/(?:127\.0\.0\.1|localhost)(?::\d{1,5})?$/.test(origin))) {
    return send(res, 403, { message: "Local clients only" });
  }
  if (origin) res.setHeader("Access-Control-Allow-Origin", origin);
  res.setHeader("Vary", "Origin");
  if (req.method === "OPTIONS") return send(res, 204, null);
  if (req.method !== "POST") return send(res, 405, { message: "Method not allowed" });
  try {
    const url = new URL(req.url!, "http://localhost");
    let raw = "";
    req.setEncoding("utf8");
    for await (const c of req) {
      raw += c;
      if (raw.length > 256 * 1024) return send(res, 413, { message: "Request too large" });
    }
    const body = raw ? JSON.parse(raw) : {};
    const path = url.pathname;
    if (path === "/auth/v1/signup") {
      const r = await pool.query("insert into auth.users (email, password) values (lower($1), $2) on conflict do nothing returning id, email", [body.email, hash(body.password)]);
      if (!r.rowCount) return send(res, 422, { code: 422, error_code: "user_already_exists", msg: "User already registered" });
      return send(res, 200, await session(r.rows[0].id, r.rows[0].email));
    }
    if (path === "/auth/v1/token") {
      const r = url.searchParams.get("grant_type") === "password"
        ? await pool.query("select id, email from auth.users where email = lower($1) and password = $2", [body.email, hash(body.password)])
        : await pool.query("with d as (delete from auth.sessions where token = $1 returning user_id) select u.id, u.email from auth.users u join d on d.user_id = u.id", [body.refresh_token]);
      if (!r.rowCount) return send(res, 400, { code: 400, error_code: "invalid_credentials", msg: "Invalid login credentials" });
      return send(res, 200, await session(r.rows[0].id, r.rows[0].email));
    }
    if (path === "/auth/v1/logout") {
      const current = claims(req.headers.authorization);
      if (current) await pool.query("delete from auth.sessions where id = $1 and user_id = $2", [current.session_id, current.sub]);
      return send(res, 204, null);
    }
    if (path === "/auth/v1/recover") return send(res, 200, {});
    const fn = path.match(/^\/rest\/v1\/rpc\/([a-z_]+)$/);
    if (fn) return send(res, 200, await call(fn[1], body, claims(req.headers.authorization)));
    send(res, 404, { message: "not found" });
  } catch (e) {
    const err = e as Error & { code?: string; detail?: string };
    const http = err.code?.match(/^PT(\d{3})$/);
    send(res, http ? Number(http[1]) : err.code === "42501" ? 401 : 400, { code: err.code ?? "", message: err.message, details: err.detail ?? null, hint: null });
  }
}).listen(54321, "127.0.0.1", () => console.log("PredVibe dev : http://127.0.0.1:54321"));

const rpc = (fn: string, args: Record<string, unknown>) => call(fn, args, "service");
const loop = (ms: number, f: () => Promise<unknown>) => f().then((r) => r && console.log(new Date().toISOString(), r), (e) => console.error(String(e))).finally(() => setTimeout(() => loop(ms, f), ms));
loop(60_000, () => rpc("worker_tick", {}));
const keys = { sportsdb: process.env.SPORTSDB_KEY, footballData: process.env.FOOTBALL_DATA_KEY, apiFootball: process.env.API_FOOTBALL_KEY, sportmonks: process.env.SPORTMONKS_KEY };
if (process.env.SYNC !== "off") {
  loop(15_000, async () => { const r = await runSync(rpc, keys); return r.asked ? r : null; });
  loop(60_000, async () => { const r = await runLive(rpc, keys); return Object.keys(r).length ? r : null; });
}
