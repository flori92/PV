import pg from "pg";

export const pool = new pg.Pool({
  connectionString: process.env.DATABASE_URL ?? "postgres://postgres@127.0.0.1:55432/pv_dev",
  max: 10,
});
// bigint et numeric restent des nombres, comme dans les réponses PostgREST.
pg.types.setTypeParser(20, Number);

/** Appelle public.<fn> comme le ferait PostgREST : rôle et claims posés pour la transaction. */
export async function call(fn: string, args: Record<string, unknown> = {}, claims: Record<string, unknown> | "service" | null = null) {
  if (!/^[a-z_]+$/.test(fn)) throw new Error("bad function name");
  const names = Object.keys(args);
  if (!names.every((n) => /^[a-z_]+$/.test(n))) throw new Error("bad argument name");
  const c = await pool.connect();
  try {
    await c.query("begin");
    const role = claims === "service" ? "service_role" : claims ? "authenticated" : "anon";
    await c.query(`set local role ${role}`);
    await c.query("select set_config('request.jwt.claims', $1, true)", [claims && claims !== "service" ? JSON.stringify(claims) : ""]);
    const sig = await c.query(
      `select a.name, format_type(a.t, null) type from pg_proc p, unnest(p.proargnames, p.proargtypes::oid[]) a(name, t)
       where p.pronamespace = 'public'::regnamespace and p.proname = $1 and a.t is not null`, [fn]);
    const types = Object.fromEntries(sig.rows.map((r) => [r.name, r.type]));
    const values = names.map((n) => (types[n]?.startsWith("json") ? JSON.stringify(args[n]) : args[n]));
    const r = await c.query(`select public.${fn}(${names.map((n, i) => `${n} => $${i + 1}::${types[n] ?? "text"}`).join(", ")}) v`, values);
    await c.query("commit");
    return r.rows[0].v;
  } catch (e) {
    await c.query("rollback");
    throw e;
  } finally {
    c.release();
  }
}
