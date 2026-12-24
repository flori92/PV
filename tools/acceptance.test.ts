// Recette serveur AC01 à AC12 (hors AC09 et AC11, testés côté Flutter), sur une base jetable.
import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { after, before, test } from "node:test";
import { localDatabase } from "./local_db.ts";
import { localBackend } from "./db.ts";
const { call, pool } = localBackend("pv_test");
const q = (sql: string, p: unknown[] = []) => pool.query(sql, p).then((r) => r.rows);
const as = (id: string, aal = "aal1") => ({ sub: id, aal, session_id: id });
const fails = (p: Promise<unknown>, code: string) => assert.rejects(p, (e: Error) => (assert.equal(e.message, code), true));
let seq = 0;

async function player(name = `joueur${++seq}`, extra: Record<string, unknown> = {}) {
  const [{ id }] = await q("insert into auth.users (email) values ($1) returning id", [`${name}@example.test`]);
  // Identifiant de session déterministe et fictif pour cette base jetable.
  await q("insert into auth.sessions (token, user_id, id, aal) values ($1, $2, $2, 'aal2')", [randomUUID(), id]);
  await call("register", { p_pseudo: name, p_birthdate: "1990-01-01", p_locale: "fr", p_country: "CM", p_rules_version: "1", ...extra }, as(id));
  return id as string;
}
/** Match fictif ouvert, coefficients fixés. */
async function fixture(factors: Record<string, number> = { "1N2:1": 2.1, "1N2:N": 3.4, "1N2:2": 3.65 }, ranked = false, kickoff = "2 hours") {
  const n = ++seq;
  const [f] = await q(
    `with t as (insert into app.teams (source_id, name) values ('h${n}', 'Lions ${n}'), ('a${n}', 'Aigles ${n}') returning id)
     insert into app.fixtures (competition_id, season, round, provider_id, home_id, away_id, kickoff)
     select 1, '2026-2027', 1, 'p${n}', min(id), max(id), now() + $1::interval from t returning id`, [kickoff]);
  const [o] = await q("insert into app.odds (fixture_id, model, lambda_home, lambda_away, factors) values ($1, 'test', 1, 1, $2) returning id", [f.id, JSON.stringify(factors)]);
  await q("update app.fixtures set odds_id = $2 where id = $1", [f.id, o.id]);
  if (ranked) await q("insert into app.ranked_fixtures select $1, id, 1 from app.seasons order by id limit 1", [f.id]);
  return { id: f.id as string, odds_id: Number(o.id), provider: `p${n}` };
}
const sel = (f: { id: string; odds_id: number }, key = "1N2:1") => ({ fixture: f.id, key, odds_id: f.odds_id });
const bet = (u: string, stake: number, s: unknown[], key = randomUUID()) => call("place_ticket", { p_stake: stake, p_selections: s, p_idempotency_key: key }, as(u));
const finish = async (id: string, h: number, a: number) => {
  await q("update app.fixtures set status = 'finished', home_score = $2, away_score = $3, kickoff = least(kickoff, now() - interval '2 hours'), result_version = result_version + 1 where id = $1", [id, h, a]);
  await q("select app.tick()");
};
const balance = async (u: string) => (await call("me", {}, as(u))).balance;

before(async () => {
  await q("select app.tick()"); // premier démarrage, aucune journée encore lue
  assert.deepEqual(await q("select key from app.jobs where key like 'error:%'"), []);
  // Les matchs fictifs portent la source par défaut : le championnat 1 doit l'utiliser aussi.
  await q("update app.competitions set source = 'thesportsdb', source_id = '4328' where id = 1");
  await q("update app.rounds set synced_at = now(), tried_at = now()");
  await q("select app.tick()");
});
after(async () => {
  assert.deepEqual(await q("select key from app.jobs where key like 'error:%'"), []);
  // Invariant global : solde = somme du registre, XP = somme du registre XP.
  assert.deepEqual(await q("select id from app.profiles p where balance <> (select coalesce(sum(delta),0) from app.ledger where user_id = p.id) or xp <> (select coalesce(sum(delta),0) from app.xp_ledger where user_id = p.id)"), []);
  await pool.end();
});

test("AC01 inscription : 10 000 VC une seule fois, mineur refusé", async () => {
  const u = await player("VibeFan");
  const again = await call("register", { p_pseudo: "VibeFan2", p_birthdate: "1990-01-01", p_locale: "fr", p_country: "CM", p_rules_version: "1" }, as(u));
  assert.equal(again.pseudo, "VibeFan");
  assert.equal(again.balance, 10000);
  assert.equal(again.xp, 50);
  const [{ id }] = await q("insert into auth.users (email) values ('mineur@example.test') returning id");
  await q("insert into auth.sessions (token,user_id,id) values ($1,$2,$2)", [randomUUID(), id]);
  const reg = (p: string, b: string) => call("register", { p_pseudo: p, p_birthdate: b, p_locale: "fr", p_country: "CM", p_rules_version: "1" }, as(id));
  await fails(reg("Mineur", "2015-01-01"), "UNDERAGE");
  await fails(reg("vibefan", "1990-01-01"), "PSEUDO_TAKEN");
});

test("AC02 ticket simple : 500 à 2,10 donne 10 550", async () => {
  const u = await player(); const f = await fixture();
  const t = await bet(u, 500, [sel(f)]);
  assert.equal(t.potential, 1050);
  assert.equal(await balance(u), 9500);
  await finish(f.id, 2, 1);
  assert.equal(await balance(u), 10550);
});

test("calculs du cahier : combinés réussi, annulé partiel, échec", async () => {
  for (const [r2, expected] of [["won", 1080], ["void", 540], ["lost", 50]] as const) {
    const u = await player();
    const a = await fixture({ "1N2:1": 1.8 }), b = await fixture({ "1N2:1": 2.0 }), c = await fixture({ "1N2:1": 1.5 });
    await bet(u, 200, [sel(a), sel(b), sel(c)]);
    await finish(a.id, 1, 0); await finish(c.id, 1, 0);
    assert.equal((await call("my_tickets", {}, as(u)))[0].status, "pending");
    if (r2 === "void") { await q("update app.fixtures set status = 'cancelled', result_version = 1 where id = $1", [b.id]); await q("select app.tick()"); }
    else await finish(b.id, r2 === "won" ? 1 : 0, r2 === "won" ? 0 : 1);
    assert.equal(await balance(u), 9800 + expected);
  }
});

test("AC03 concurrence : un seul ticket de 800 avec 1 000 VC", async () => {
  const u = await player(); const f = await fixture();
  await q("select app.credit($1, -9000, 'manual', null, $2)", [u, "test:" + u]);
  const r = await Promise.allSettled([bet(u, 800, [sel(f)]), bet(u, 800, [sel(f)])]);
  assert.equal(r.filter((x) => x.status === "fulfilled").length, 1);
  assert.equal(await balance(u), 200);
});

test("AC04 clôture, match suspendu et données périmées : aucun débit", async () => {
  const u = await player(); const f = await fixture(undefined, false, "-1 second");
  await fails(bet(u, 500, [sel(f)]), "MARKET_CLOSED");
  const g = await fixture();
  await q("update app.fixtures set suspended = true where id = $1", [g.id]);
  await fails(bet(u, 500, [sel(g)]), "MARKET_CLOSED");
  const s = await fixture();
  await q("update app.rounds set synced_at = now() - interval '14 hours' where competition_id = 1 and round = 1");
  await fails(bet(u, 500, [sel(s)]), "DATA_STALE");
  await q("update app.rounds set synced_at = now()");
  assert.equal(await balance(u), 10000);
});

test("rappel avant un match favori : délai, préférence et rejeu idempotent", async () => {
  const u = await player(), f = await fixture(undefined, false, "30 minutes");
  await q("update app.profiles set fav_fixtures = array_append(fav_fixtures, $2::uuid) where id = $1", [u, f.id]);
  await q("select app.tick()");
  const [reminder] = await q("select payload from app.notifications where user_id = $1 and kind = 'kickoff'", [u]);
  assert.equal(reminder.payload.fixture, f.id);
  assert.match(reminder.payload.home, /Lions/);
  await q("select app.tick()");
  assert.equal((await q("select id from app.notifications where user_id = $1 and kind = 'kickoff'", [u])).length, 1);

  const competitionFan = await player(), competitionFixture = await fixture(undefined, false, "20 minutes");
  await q("update app.profiles set fav_competitions = array_append(fav_competitions, 1) where id = $1", [competitionFan]);
  await q("select app.tick()");
  const kickoffs = (u: string, f: string) => q("select id from app.notifications where user_id = $1 and kind = 'kickoff' and payload ->> 'fixture' = $2", [u, f]);
  assert.equal((await kickoffs(competitionFan, competitionFixture.id)).length, 0);
  await bet(competitionFan, 500, [sel(competitionFixture)]);
  await q("select app.tick()");
  assert.equal((await kickoffs(competitionFan, competitionFixture.id)).length, 1);

  const optedOut = await player(), later = await fixture(undefined, false, "25 minutes");
  await q(
    "update app.profiles set fav_fixtures = array_append(fav_fixtures, $2::uuid), notif = notif || '{\"kickoff\":false}'::jsonb where id = $1",
    [optedOut, later.id],
  );
  await q("select app.tick()");
  assert.equal((await q("select id from app.notifications where user_id = $1 and kind = 'kickoff'", [optedOut])).length, 0);
});

test("historique NCAA inter-saisons : import idempotent et marchés générés", async () => {
  const [permissions] = await q(
    `select has_function_privilege('anon','public.worker_ingest_history(integer,text,jsonb)','execute') anon,
            has_function_privilege('authenticated','public.worker_ingest_history(integer,text,jsonb)','execute') authenticated,
            has_function_privilege('service_role','public.worker_ingest_history(integer,text,jsonb)','execute') service`,
  );
  assert.deepEqual(permissions, { anon: false, authenticated: false, service: true });
  const token = randomUUID().replaceAll("-", "");
  const [{ id: competition }] = await q("select id from app.competitions where source = 'sportsdataverse' and source_id = 'cfb_schedules'");
  const [{ id: home }] = await q("insert into app.teams (source,source_id,name) values ('sportsdataverse',$1,'Équipe historique A') returning id", [`cfb-${token}-home`]);
  const [{ id: away }] = await q("insert into app.teams (source,source_id,name) values ('sportsdataverse',$1,'Équipe historique B') returning id", [`cfb-${token}-away`]);
  await q(
    `insert into app.fixtures (competition_id,season,round,source,provider_id,home_id,away_id,kickoff,status,home_score,away_score,result_version,settled_version)
     select $1,'2025',g,'sportsdataverse',$2 || g,$3,$4,now() - interval '180 days' + g * interval '1 day','finished',28 + g,14 + g,1,1
     from generate_series(1,4) g`, [`${competition}`, `cfb-${token}-old-`, home, away],
  );
  const historyEvent = {
    id: `cfb-${token}-history`, season: "2025", round: 5,
    home: { id: `cfb-${token}-home`, name: "Équipe historique A", logo: null },
    away: { id: `cfb-${token}-away`, name: "Équipe historique B", logo: null },
    venue: null, kickoff: new Date(Date.now() - 90 * 86400000).toISOString(),
    status: "finished", home_score: 35, away_score: 17,
  };
  assert.equal(await call("worker_ingest_history", {
    p_competition: competition, p_season: "2025", p_events: [historyEvent],
  }, "service"), 1);
  assert.equal(await call("worker_ingest_history", {
    p_competition: competition, p_season: "2025", p_events: [{ ...historyEvent, id: `cfb-${token}-duplicate` }],
  }, "service"), 0);
  assert.equal((await q("select id from app.fixtures where source = 'sportsdataverse' and provider_id = $1", [`cfb-${token}-duplicate`])).length, 0);

  const [{ id: upcoming }] = await q(
    `insert into app.fixtures (competition_id,season,round,source,provider_id,home_id,away_id,kickoff,status)
     select c.id,c.season,((now() + interval '5 days') at time zone 'utc')::date - c.starts_on + 1,
       'sportsdataverse',$1,$2,$3,now() + interval '5 days','scheduled'
     from app.competitions c where c.id = $4 returning id`,
    [`cfb-${token}-upcoming`, home, away, competition],
  );
  await q("select app.compute_odds($1)", [upcoming]);
  const [market] = await q("select o.id from app.fixtures f join app.odds o on o.id = f.odds_id where f.id = $1", [upcoming]);
  assert.ok(market);
});

test("AC05 retry : reçu identique, payload différent refusé", async () => {
  const u = await player(); const f = await fixture(); const key = randomUUID();
  const a = await bet(u, 300, [sel(f)], key), b = await bet(u, 300, [sel(f)], key);
  assert.deepEqual(a, b);
  assert.equal(await balance(u), 9700);
  await fails(bet(u, 400, [sel(f)], key), "IDEMPOTENCY_CONFLICT");
});

test("limites : mise, journée, match, coefficient, pause", async () => {
  const u = await player(); const f = await fixture(); const g = await fixture();
  await q("select app.credit($1, 2000, 'manual', null, $2)", [u, "limits:" + u]);
  await fails(bet(u, 99, [sel(f)]), "INVALID_STAKE");
  await fails(bet(u, 1001, [sel(f)]), "INVALID_STAKE");
  await fails(bet(u, 100, [sel(f), sel(f, "1N2:N")]), "INVALID_SELECTIONS");
  await fails(bet(u, 100, [{ ...sel(f), odds_id: f.odds_id + 999 }]), "COEFFICIENT_CHANGED");
  await fails(bet(u, 100, [sel(f, "1N2:9")]), "MARKET_CLOSED");
  const big = await fixture({ "1N2:1": 8 }), big2 = await fixture({ "1N2:1": 8 });
  await fails(bet(u, 100, [sel(big), sel(big2)]), "LIMIT_REACHED");
  for (let i = 0; i < 3; i++) await bet(u, 100, [sel(f)]);
  await fails(bet(u, 100, [sel(f)]), "LIMIT_REACHED");
  await bet(u, 1000, [sel(g)]);
  await fails(bet(u, 800, [sel(g)]), "LIMIT_REACHED");
  await call("update_settings", { p: { pause_days: 7 } }, as(u));
  await call("update_settings", { p: { pause_days: 1 } }, as(u));
  assert.ok(new Date((await call("me", {}, as(u))).paused_until) > new Date(Date.now() + 6 * 864e5));
  await fails(bet(u, 100, [sel(g)]), "PAUSED");
});

test("AC06 correction : quatre yeux, écriture compensatoire, rejeu sans doublon", async () => {
  const u = await player(); const f = await fixture(undefined, true);
  await bet(u, 500, [sel(f)]);
  await call("put_pick", { p_fixture: f.id, p_home: 2, p_away: 1 }, as(u));
  await finish(f.id, 2, 1);
  assert.equal(await balance(u), 10550);
  assert.equal((await call("me", {}, as(u))).xp, 80);
  const op = await player(), val = await player();
  await q("insert into app.staff values ($1, 'operator'), ($2, 'validator')", [op, val]);
  const ask = (c: object) => call("admin_request", { p_kind: "result", p_payload: { fixture: f.id, home: 0, away: 1 }, p_reason: "Feuille de match rectifiée" }, c as never);
  await fails(ask(as(op)), "MFA_REQUIRED");
  await fails(ask(as(u, "aal2")), "FORBIDDEN");
  const id = await ask(as(op, "aal2"));
  await fails(call("admin_decide", { p_id: id, p_approve: true }, as(op, "aal2")), "FORBIDDEN");
  await call("admin_decide", { p_id: id, p_approve: true }, as(val, "aal2"));
  await q("select app.tick()"); await q("select app.settle_fixture($1)", [f.id]);
  assert.equal(await balance(u), 9500);
  assert.equal((await call("me", {}, as(u))).xp, 50);
  assert.deepEqual((await q("select delta from app.ledger where user_id = $1 order by id", [u])).map((x) => x.delta), [10000, -500, 1050, -1050]);
  assert.equal((await call("my_tickets", {}, as(u)))[0].corrected, true);
  await assert.rejects(q("update app.ledger set delta = 1 where user_id = $1", [u]), /immuable/);
});

test("AC07 classement : 5, 3, 0 points, sans effet des VC", async () => {
  const f = await fixture(undefined, true); const pts: number[] = [];
  const us = [await player(), await player(), await player()];
  const p = [[2, 1], [1, 0], [0, 0]];
  for (const [i, u] of us.entries()) await call("put_pick", { p_fixture: f.id, p_home: p[i][0], p_away: p[i][1] }, as(u));
  await fails(call("put_pick", { p_fixture: f.id, p_home: 3, p_away: 3, p_version: 9 }, as(us[0])), "VERSION_CONFLICT");
  await finish(f.id, 2, 1);
  for (const u of us) pts.push((await q("select points from app.picks where user_id = $1", [u]))[0].points);
  assert.deepEqual(pts, [5, 3, 0]);
  const lb = await call("leaderboard", {}, as(us[2]));
  assert.ok(lb.rows.find((r: { me: boolean }) => r.me).rank > 1);
  await fails(call("put_pick", { p_fixture: f.id, p_home: 1, p_away: 1, p_version: 1 }, as(us[0])), "MARKET_CLOSED");
});

test("AC08 ligue : code expiré, révoqué, pleine, privée", async () => {
  const [a, b, c, d] = [await player(), await player(), await player(), await player()];
  const s = await call("create_squad", { p_kind: "squad", p_name: "Les amis", p_description: "", p_visibility: "private", p_capacity: 2, p_weeks: 4, p_start_now: true }, as(a));
  await fails(call("get_squad", { p_squad: s.id }, as(b)), "NOT_FOUND");
  await fails(call("join_public", { p_squad: s.id }, as(b)), "NOT_FOUND");
  await fails(call("squad_messages", { p_squad: s.id }, as(b)), "FORBIDDEN");
  assert.equal((await call("redeem_invite", { p_code: ` ${s.code.toLowerCase()} ` }, as(b))).members, 2);
  await fails(call("redeem_invite", { p_code: s.code }, as(c)), "SQUAD_FULL");
  await call("manage_member", { p_squad: s.id, p_user: b, p_action: "exclude", p_reason: "Insultes répétées" }, as(a));
  await fails(call("redeem_invite", { p_code: s.code }, as(b)), "FORBIDDEN");
  await q("update app.invites set expires_at = now() where squad_id = $1", [s.id]);
  await fails(call("redeem_invite", { p_code: s.code }, as(d)), "INVITE_INVALID");
  const code = await call("create_invite", { p_squad: s.id }, as(a));
  await call("revoke_invites", { p_squad: s.id }, as(a));
  await fails(call("redeem_invite", { p_code: code }, as(d)), "INVITE_INVALID");
});

test("pas de points rétroactifs dans une ligue", async () => {
  const [a, b] = [await player(), await player()]; const f = await fixture(undefined, true);
  const s = await call("create_squad", { p_kind: "squad", p_name: "Retard", p_description: "", p_visibility: "public", p_capacity: 10, p_weeks: 1, p_start_now: true }, as(a));
  await q("update app.squads set starts_at = now() - interval '1 day' where id = $1", [s.id]);
  await q("update app.members set joined_at = now() - interval '1 day' where squad_id = $1", [s.id]);
  for (const u of [a, b]) await call("put_pick", { p_fixture: f.id, p_home: 1, p_away: 0 }, as(u));
  await finish(f.id, 1, 0);
  await call("join_public", { p_squad: s.id }, as(b));
  const g = await call("get_squad", { p_squad: s.id }, as(b));
  assert.deepEqual(g.board.map((x: { points: number }) => x.points), [5, 0]);
});

test("AC10 confidentialité : blocage, profil privé, accès direct, suppression", async () => {
  const [a, b] = [await player("Alice10"), await player("Bob10")];
  await fails(call("public_profile", { p_user: b }, as(a)), "FORBIDDEN");
  await call("request_friend", { p_pseudo: "bob10" }, as(a));
  await fails(call("public_profile", { p_user: b }, as(a)), "FORBIDDEN");
  await call("respond_friend", { p_user: a, p_accept: true }, as(b));
  assert.equal((await call("public_profile", { p_user: b }, as(a))).pseudo, "Bob10");
  await call("block_user", { p_user: a }, as(b));
  await fails(call("public_profile", { p_user: b }, as(a)), "FORBIDDEN");
  await fails(call("request_friend", { p_pseudo: "Bob10" }, as(a)), "NOT_FOUND");
  await assert.rejects(call("me"), /permission denied/); // anonyme
  await assert.rejects(call("worker_tick", {}, as(a)), /permission denied/);
  const c = await pool.connect();
  await c.query("begin; set local role authenticated");
  await assert.rejects(c.query("select * from app.profiles"), /permission denied/);
  await c.query("rollback"); c.release();
  assert.equal((await call("export_me", {}, as(a))).profile.pseudo, "Alice10");
  await fails(call("delete_me", { p_confirm: "non" }, as(a)), "INVALID_CONFIRMATION");
  await call("delete_me", { p_confirm: "Alice10" }, as(a));
  assert.equal((await q("select 1 from app.profiles where id = $1", [a])).length, 0);
});

test("AC12 fournisseur : rien d'inventé, score changé en revue, report remboursé", async () => {
  const u = await player(); const f = await fixture(); await bet(u, 500, [sel(f)]);
  const base = { competition: 1, season: "2026-2027", round: 1 };
  const [{ kickoff, h, a }] = await q("select kickoff, h.source_id h, a.source_id a from app.fixtures f join app.teams h on h.id = home_id join app.teams a on a.id = away_id where f.id = $1", [f.id]);
  const ev = (o: object) => ({ p: { ...base, events: [{ id: f.provider, home: { id: h, name: "L" }, away: { id: a, name: "A" }, kickoff, status: "finished", home_score: null, away_score: null, ...o }] } });
  await call("worker_ingest", ev({}), "service"); await call("worker_tick", {}, "service");
  assert.equal((await call("my_tickets", {}, as(u)))[0].status, "pending");
  await call("worker_ingest", ev({ home_score: 2, away_score: 0 }), "service"); await call("worker_tick", {}, "service");
  assert.equal(await balance(u), 10550);
  for (let i = 0; i < 2; i++) await call("worker_ingest", ev({ home_score: 0, away_score: 0 }), "service");
  await call("worker_tick", {}, "service");
  assert.equal(await balance(u), 10550);
  assert.equal((await q("select 1 from app.change_requests where payload ->> 'fixture' = $1", [f.id])).length, 1);

  const g = await fixture(); await bet(u, 400, [sel(g)]);
  const [t] = await q("select h.source_id h, a.source_id a from app.fixtures f join app.teams h on h.id = home_id join app.teams a on a.id = away_id where f.id = $1", [g.id]);
  const later = new Date(Date.now() + 5 * 864e5).toISOString();
  const mv = { p: { ...base, events: [{ id: g.provider, home: { id: t.h, name: "L" }, away: { id: t.a, name: "A" }, kickoff: later, status: "scheduled", home_score: null, away_score: null }] } };
  await call("worker_ingest", mv, "service"); await call("worker_ingest", mv, "service"); await call("worker_tick", {}, "service");
  assert.equal(await balance(u), 10550);
  assert.equal((await call("my_tickets", {}, as(u)))[0].status, "void");
  assert.equal((await q("select status from app.fixtures where id = $1", [g.id]))[0].status, "scheduled");
});

test("recharge hebdomadaire : 1 000 VC le lundi, une fois, plafonnée à 20 000", async () => {
  const [a, b, fresh] = [await player(), await player(), await player()];
  await q("update app.profiles set created_at = now() - interval '8 days' where id in ($1, $2)", [a, b]);
  await q("select app.credit($1, 9600, 'manual', null, $2)", [b, "t2:" + b]);
  await q("delete from app.jobs"); await q("select app.tick()"); await q("select app.tick()");
  assert.equal(await balance(a), 11000);
  assert.equal(await balance(b), 20000);
  assert.equal(await balance(fresh), 10000);
});

test("XP : niveau, grade, plafond quotidien", async () => {
  const u = await player();
  await q("select app.give_xp($1, 950, 'trophy', 'x', $2)", [u, "x:" + u]); // 50 -> 1000 : niveaux 2 à 5, Bronze
  assert.equal(await balance(u), 10000 + 400 + 250);
  for (let i = 0; i < 6; i++) { const f = await fixture(undefined, true); await call("put_pick", { p_fixture: f.id, p_home: 1, p_away: 0 }, as(u)); await finish(f.id, 3, 0); }
  assert.equal((await call("me", {}, as(u))).xp, 1100);
});

test("coupe à 5 : exemptions, tours, vainqueur, dotation unique", async () => {
  const us = []; for (let i = 0; i < 5; i++) us.push(await player());
  const s = await call("create_squad", { p_kind: "cup", p_name: "Coupe test", p_description: "", p_visibility: "public", p_capacity: 8, p_weeks: 1 }, as(us[0]));
  for (const u of us.slice(1)) await call("join_public", { p_squad: s.id }, as(u));
  for (let i = 0; i < 5; i++) {
    await q("update app.squads set starts_at = starts_at - interval '10 days', ends_at = ends_at - interval '10 days' where id = $1", [s.id]);
    await q("select app.tick()");
  }
  const g = await call("get_squad", { p_squad: s.id }, as(us[0]));
  assert.equal(g.state, "archived");
  assert.deepEqual([1, 2, 3].map((r) => g.ties.filter((t: { round: number }) => t.round === r).length), [4, 2, 1]);
  assert.ok(g.winner);
  assert.equal((await q("select count(*)::int n from app.ledger where kind = 'squad_win' and source_id = $1", [s.id]))[0].n, 1);
});

test("duel, fil social, discussion et signalement", async () => {
  const [a, b] = [await player("Duel1"), await player("Duel2")];
  await call("request_friend", { p_pseudo: "Duel2" }, as(a)); await call("request_friend", { p_pseudo: "Duel1" }, as(b));
  const f = await fixture(undefined, true, "3 hours");
  const d = await call("create_duel", { p_friend: b, p_matches: 1 }, as(a));
  const n = (await call("my_notifications", {}, as(b))).find((x: { kind: string }) => x.kind === "invite");
  await call("redeem_invite", { p_code: n.payload.code }, as(b));
  await call("post_message", { p_squad: d.id, p_body: "Bonne chance" }, as(a));
  const [m] = await call("squad_messages", { p_squad: d.id }, as(b));
  await call("report", { p_type: "message", p_target: String(m.id), p_reason: "test de signalement" }, as(b));
  await fails(call("report", { p_type: "message", p_target: "999999", p_reason: "inexistant" }, as(b)), "NOT_FOUND");
  await call("update_settings", { p: { share_activity: true } }, as(a));
  await call("put_pick", { p_fixture: f.id, p_home: 2, p_away: 2 }, as(a));
  await finish(f.id, 2, 2);
  const [item] = await call("feed", {}, as(b));
  assert.equal(item.kind, "exact");
  await call("clap", { p_item: item.key }, as(b));
  assert.equal((await call("feed", {}, as(a)))[0].claps, 1);
  const st = await call("my_stats", {}, as(a));
  assert.equal(st.picks.exacts, 1);
  assert.deepEqual(st.all.map((s: { played: number; won: number }) => [s.played, s.won]), [[1, 1]]); // score classé compté, sans aucun ticket
});

test("fin de saison : archivage et nouvelle saison", async () => {
  await q("update app.seasons set starts_at = starts_at - interval '70 days', ends_at = ends_at - interval '70 days'");
  await q("select app.tick()");
  const s = await q("select closed_at is not null closed from app.seasons order by id");
  assert.deepEqual(s.map((x) => x.closed), [true, false]);
});

test("catalogue : 20 sports sélectionnables avec au moins un championnat actif", async () => {
  const u = await player();
  const sports = await call("list_sports", {}, as(u));
  assert.equal(sports.length, 20);
  assert.equal(new Set(sports.map((s: { code: string }) => s.code)).size, 20);
  assert.ok(sports.every((s: { code: string; fr: string; en: string }) => s.code && s.fr && s.en));
  const admin = as(await player(), "aal2");
  await q("insert into app.staff values ($1, 'operator')", [admin.sub]);
  const catalog = await call("admin_competitions", {}, admin);
  assert.ok((catalog.sports as { code: string }[]).length >= 20);
});

test("multisport : marchés selon le sport, probabilités cohérentes, trophée Explorateur", async () => {
  const u = await player();
  for (const [sport, has, not] of [["basketball", "ML:1", "1N2:N"], ["rugby", "1N2:N", "ML:1"]] as const) {
    const [{ id }] = await q("select id from app.competitions where sport = $1 order by id limit 1", [sport]);
    const [{ season, by_day }] = await q("select season, by_day from app.competitions where id = $1", [id]);
    const ev = (n: number, h: string, a: string, o: object) => ({ id: `${sport}${n}`, home: { id: sport + h, name: h }, away: { id: sport + a, name: a }, kickoff: new Date(Date.now() - n * 864e5).toISOString(), status: "finished", home_score: 103, away_score: 100 + (n % 2), ...o });
    const events = Array.from({ length: 6 }, (_, i) => ev(i + 1, "Aa", "Bb", {}));
    const next = ev(99, "Aa", "Bb", { status: "scheduled", home_score: null, away_score: null, kickoff: new Date(Date.now() + 36e5).toISOString() });
    await call("worker_ingest", { p: { competition: id, season, round: 1, events: [...events, next] } }, "service");
    const [f] = await call("list_fixtures", { p_from: new Date().toISOString(), p_to: new Date(Date.now() + 864e5).toISOString(), p_sport: sport }, as(u));
    assert.equal(f.sport, sport);
    assert.equal(f.round, by_day ? null : 1);
    const full = await call("get_fixture", { p_id: f.id }, as(u));
    assert.ok(full.factors[has] && !full.factors[not], JSON.stringify(full.factors));
    assert.ok(!Object.keys(full.factors).some((k) => k.startsWith("CS:") || k.startsWith("BTTS")));
    const over = Object.keys(full.factors).filter((k) => k.startsWith("OU") && k.endsWith(":O"));
    assert.equal(over.length, 3);
    for (const k of over) assert.ok(Math.abs(1 / full.factors[k] + 1 / full.factors[k.replace(":O", ":U")] - 1) < 0.02, k);
    assert.ok(full.factors["ML:1"] === undefined || full.factors["ML:1"] < full.factors["ML:2"]);
    await bet(u, 100, [{ fixture: f.id, key: over[1], odds_id: f.odds_id }]);
    await finish(f.id, 120, 90);
  }
  const g = await fixture(); await bet(u, 100, [sel(g)]); await finish(g.id, 1, 0);
  assert.ok((await call("me", {}, as(u))).trophies.includes("explorer"));
  const st = await call("my_stats", {}, as(u));
  assert.equal(st.sports.length, 3);
  assert.equal(st.all.reduce((n: number, s: { played: number }) => n + s.played, 0), 3);
});

test("back-office : championnats, équipes, matchs classés", async () => {
  const op = as(await player(), "aal2"), boss = as(await player(), "aal2"), u = await player();
  await q("insert into app.staff values ($1, 'operator'), ($2, 'superadmin')", [op.sub, boss.sub]);
  const save = (o: object, who = op) => call("admin_save_competition", { p_id: null, p_sport: "football", p_source: "thesportsdb", p_source_id: "4329", p_name: "Championship", p_country: "Angleterre", p_season: "2026-2027", p_rounds: 46, p_priority: 5, p_enabled: true, p_starts_on: "2026-08-08", p_ends_on: "2027-05-02", p_by_day: false, ...o }, who);
  await fails(save({}, as(u, "aal2")), "FORBIDDEN");
  await fails(save({ p_source_id: "abc" }), "INVALID_INPUT");
  await fails(save({ p_ends_on: "2020-01-01" }), "INVALID_INPUT");
  const id = await save({});
  await fails(save({}), "COMPETITION_EXISTS");
  assert.equal((await q("select count(*)::int n from app.rounds where competition_id = $1", [id]))[0].n, 46);
  await save({ p_id: id, p_name: "EFL Championship", p_rounds: 44, p_enabled: false });
  assert.ok(!(await call("list_competitions", {}, as(u))).some((c: { id: number }) => c.id === id));
  const row = (await call("admin_competitions", {}, op)).competitions.find((c: { id: number }) => c.id === id);
  assert.deepEqual([row.name, row.rounds, row.enabled], ["EFL Championship", 44, false]);
  const nba = await save({ p_source_id: "4388", p_name: "G League", p_sport: "basketball", p_by_day: true, p_starts_on: "2026-11-01", p_ends_on: "2026-11-30" });
  assert.equal((await q("select rounds from app.competitions where id = $1", [nba]))[0].rounds, 30);
  await fails(call("admin_delete_competition", { p_id: id }, op), "FORBIDDEN");
  await call("admin_delete_competition", { p_id: id }, boss);
  await fails(call("admin_delete_competition", { p_id: 1 }, boss), "COMPETITION_IN_USE");
  await call("admin_resync", { p_id: 1 }, op);
  await q("update app.rounds set tried_at = now() where tried_at is null");

  const f = await fixture();
  const [t] = await q("select home_id from app.fixtures where id = $1", [f.id]);
  await call("admin_rename_team", { p_id: t.home_id, p_label: "Nom corrigé" }, op);
  assert.equal((await call("get_fixture", { p_id: f.id }, as(u))).home, "Nom corrigé");
  assert.ok((await call("admin_teams", { p_competition: 1, p_search: "corrig" }, op)).length === 1);
  await q("delete from app.ranked_fixtures where fixture_id not in (select fixture_id from app.picks) and fixture_id not in (select fixture_id from app.squad_fixtures)");
  await q("update app.ranked_fixtures set matchday = 8");
  await call("admin_rank_fixture", { p_fixture: f.id, p_on: true }, op);
  await call("put_pick", { p_fixture: f.id, p_home: 1, p_away: 0 }, as(u));
  await fails(call("admin_rank_fixture", { p_fixture: f.id, p_on: false }, op), "FIXTURE_IN_USE");
});

test("direct : rapprochement, affichage, contradiction suspendue, quotas et droits", async () => {
  const u = await player(); const f = await fixture();
  await bet(u, 500, [sel(f)]);
  const [{ k, h }] = await q("select kickoff k, home_id h from app.fixtures where id = $1", [f.id]);
  await q("update app.teams set name = 'Borussia Mönchengladbach' where id = $1", [h]);
  await q("update app.fixtures set kickoff = now() - interval '50 minutes' where id = $1", [f.id]);
  const at = new Date(Date.now() - 50 * 6e4).toISOString();
  const [{ a }] = await q("select t.name a from app.fixtures f join app.teams t on t.id = away_id where f.id = $1", [f.id]);
  const obs = (o: object, p = "openligadb") => call("worker_observe", { p_provider: p, p_events: [{ id: "x1", kickoff: at, home: "Bor. Moenchengladbach Mönchengladbach", away: a, status: "live", home_score: 1, away_score: 0, minute: "50", ...o }] }, "service");
  assert.equal(await obs({ home: "Inconnu FC" }), 0); // aucun lien hasardeux
  assert.equal(await obs({ home: "Borussia Mönchengladbach U19" }), 0); // ni équipe de jeunes
  assert.equal(await obs({}), 1);
  const g = await call("get_fixture", { p_id: f.id }, as(u));
  assert.deepEqual([g.status, g.home_score, g.live.minute, g.live.fresh, g.live.source], ["live", 1, "50", true, "OpenLigaDB"]);
  await q("update app.scores set observed_at = now() - interval '10 minutes' where fixture_id = $1", [f.id]);
  assert.equal((await call("get_fixture", { p_id: f.id }, as(u))).live.fresh, false);
  await q("select app.tick()");
  assert.equal(await balance(u), 9500); // un score en direct ne règle rien
  // Deux finales différentes : règlement suspendu, demande ouverte.
  await q("insert into app.scores values ($1, 'thesportsdb', 'finished', 2, 2, null, now())", [f.id]);
  await obs({ status: "finished", home_score: 1, away_score: 0 });
  await q("select app.tick()");
  assert.equal(await balance(u), 9500);
  assert.equal((await q("select review from app.fixtures where id = $1", [f.id]))[0].review, "Sources contradictoires");
  // Accord entre sources : règlement unique.
  await q("update app.scores set home = 1, away = 0 where fixture_id = $1 and provider = 'thesportsdb'", [f.id]);
  await obs({ status: "finished", home_score: 1, away_score: 0 }); await obs({ status: "finished", home_score: 1, away_score: 0 });
  await q("select app.tick()");
  assert.equal(await balance(u), 10550);

  const use = (kind: string) => call("worker_quota", { p_provider: "api-football", p_use: kind }, "service");
  assert.equal(await use("live"), true);
  await q("update app.providers set used = 90 where code = 'api-football'");
  assert.deepEqual([await use("calendar"), await use("result")], [false, true]);
  await q("update app.providers set used = 100 where code = 'api-football'");
  assert.equal(await use("result"), false);
  await q("update app.providers set used_on = current_date - 1 where code = 'api-football'");
  assert.equal(await use("result"), true); // remise à zéro quotidienne
  const boss = as(await player(), "aal2"); await q("insert into app.staff values ($1, 'superadmin')", [boss.sub]);
  await call("admin_set_source", { p_code: "api-football", p_status: "BLOCKED", p_daily_quota: 100, p_reason: "Droits refusés" }, boss);
  assert.equal(await use("result"), false);
  await call("admin_allow_test_sources", { p_on: false }, boss);
  assert.equal((await call("worker_next", { p_limit: 5 }, "service")).length, 0); // TheSportsDB est en TEST
  await call("admin_allow_test_sources", { p_on: true }, boss);
  assert.ok(k);
});

test("sources combinées : lien, ajout des matchs manquants, adoption sans doublon, homonymes", async () => {
  const [{ id, season, starts_on }] = await q("select id, season, starts_on::text from app.competitions where source_id = '4387'");
  const day = (ms: number) => Math.round((Date.parse(new Date(ms).toISOString().slice(0, 10)) - Date.parse(starts_on)) / 864e5) + 1;
  const names = ["Los Angeles Lakers", "Los Angeles Clippers", "Boston Celtics", "Miami Heat"];
  const ev = (i: string, h: number, a: number, at: number, o: object = {}) => ({ id: i, home: { id: "nba" + h, name: names[h] }, away: { id: "nba" + a, name: names[a] }, kickoff: new Date(at).toISOString(), status: "finished", home_score: 100 + h, away_score: 98 + a, ...o });
  const past = Date.now() - 5 * 864e5, soon = Date.now() + 6 * 36e5;
  const hist = []; for (let i = 0; i < 6; i++) { hist.push(ev("h" + i, 0, 2, past - i * 1e6)); hist.push(ev("g" + i, 1, 3, past - i * 1e6)); }
  const load = (at: number, events: object[]) => call("worker_ingest", { p: { competition: id, season, round: day(at), events } }, "service");
  await load(past, hist);
  await load(soon, [ev("n1", 0, 2, soon, { status: "scheduled", home_score: null, away_score: null })]);
  const obs = (i: string, h: string, a: string, o: object = {}) => ({ id: i, league: "12", kickoff: new Date(soon).toISOString(), home: h, away: a, status: "scheduled", home_score: null, away_score: null, minute: null, ...o });
  const count = async () => (await q("select count(*)::int n from app.fixtures where competition_id = $1 and kickoff > now()", [id]))[0].n;
  const send = (e: object[]) => call("worker_observe", { p_provider: "api-basketball", p_events: e }, "service");
  assert.equal(await count(), 1);
  assert.equal(await send([obs("a1", "Los Angeles Lakers", "Boston Celtics"), obs("a2", "Los Angeles Clippers", "Miami Heat"), obs("a3", "Duke Blue Devils", "Kansas Jayhawks"), obs("a4", "Boston Celtics", "Miami Heat", { league: "116" })]), 2);
  assert.equal(await count(), 2); // relié, ajouté, équipes inconnues ignorées, autre ligue ignorée
  const [f] = await q("select f.id, f.source, f.round, odds_id is not null odds, h.name from app.fixtures f join app.teams h on h.id = home_id where f.source = 'api-basketball'");
  assert.deepEqual([f.name, f.round, f.odds], ["Los Angeles Clippers", day(soon), true]);
  await load(soon, [ev("n1", 0, 2, soon, { status: "scheduled", home_score: null, away_score: null }), ev("n2", 1, 3, soon, { status: "scheduled", home_score: null, away_score: null })]);
  assert.equal(await count(), 2); // la source principale adopte le match, sans doublon
  assert.equal((await q("select source from app.fixtures where id = $1", [f.id]))[0].source, "thesportsdb");
  assert.ok((await call("worker_live_plan", {}, "service")).sports.some((s: { code: string }) => s.code === "api-basketball"));
});

test("logos : sources connues seulement, interrupteur, coupure en mode public", async () => {
  const u = await player(); const boss = as(await player(), "aal2"); await q("insert into app.staff values ($1, 'superadmin')", [boss.sub]);
  await call("admin_show_logos", { p_on: true }, boss); // un test précédent est passé par le mode public, qui les coupe
  const ko = new Date(Date.now() + 36e5).toISOString();
  await call("worker_ingest", { p: { competition: 1, season: "2026-2027", round: 2, events: [{ id: "lg1", home: { id: "lgh", name: "Logo A", logo: "https://crests.football-data.org/57.png" }, away: { id: "lga", name: "Logo B", logo: "https://exemple.test/x.png" }, kickoff: ko, status: "scheduled", home_score: null, away_score: null }] } }, "service");
  const [{ id }] = await q("select id from app.fixtures where provider_id = 'lg1'");
  const logos = async () => { const f = await call("get_fixture", { p_id: id }, as(u)); return [f.home_logo, f.away_logo]; };
  assert.deepEqual(await logos(), ["https://crests.football-data.org/57.png", null]);
  await fails(call("admin_show_logos", { p_on: false }, as(u, "aal2")), "FORBIDDEN");
  await call("admin_show_logos", { p_on: false }, boss);
  assert.deepEqual(await logos(), [null, null]);
  await call("admin_show_logos", { p_on: true }, boss);
  await call("admin_allow_test_sources", { p_on: false }, boss);
  assert.deepEqual(await logos(), [null, null]);
  await call("admin_allow_test_sources", { p_on: true }, boss);
});

test("carrousel : éligibilité, diversité, épinglage, retrait, carte de repli", async () => {
  const u = await player(); const boss = as(await player(), "aal2"); await q("insert into app.staff values ($1, 'operator')", [boss.sub]);
  const all = []; for (let i = 0; i < 4; i++) all.push(await fixture(undefined, false, `${i + 2} hours`));
  let { cards } = await call("home_hero", {}, as(u));
  assert.ok(cards.length <= 5);
  assert.ok(cards.filter((c: { fixture?: { competition_id: number } }) => c.fixture?.competition_id === 1).length <= 2);
  const last = all[3];
  await fails(call("admin_hero_override", { p_kind: "pin", p_fixture: last.id, p_hours: 0, p_reason: "test" }, boss), "INVALID_INPUT");
  await call("admin_hero_override", { p_kind: "pin", p_fixture: last.id, p_hours: 24, p_reason: "Affiche du soir" }, boss);
  cards = (await call("home_hero", {}, as(u))).cards;
  assert.equal(cards[0].fixture.id, last.id);
  await call("admin_hero_override", { p_kind: "hide", p_fixture: last.id, p_hours: 24, p_reason: "Doute sur l'horaire" }, boss);
  cards = (await call("home_hero", {}, as(u))).cards;
  assert.ok(!cards.some((c: { fixture?: { id: string } }) => c.fixture?.id === last.id));
  await fails(call("admin_hero_override", { p_kind: "custom", p_fixture: null, p_hours: 24, p_reason: "Annonce", p_custom: { title_fr: "Bonjour", title_en: "Hello", route: "https://exemple.test" } }, boss), "INVALID_INPUT");
  await call("admin_hero_override", { p_kind: "custom", p_fixture: null, p_hours: 24, p_reason: "Annonce", p_custom: { title_fr: "Bonjour", title_en: "Hello", route: "/rank" } }, boss);
  cards = (await call("home_hero", {}, as(u))).cards;
  assert.equal(cards[0].title_fr, "Bonjour");
  await q("update app.rounds set synced_at = now() - interval '14 hours'"); await q("delete from app.hero_overrides");
  cards = (await call("home_hero", {}, as(u))).cards;
  assert.ok(!cards.some((c: { kind: string }) => c.kind === "match"));
  assert.ok(cards.some((c: { kind: string }) => c.kind === "brand"));
  await q("update app.rounds set synced_at = now()");
});

test("back-office : joueurs et ligues", async () => {
  const mod = as(await player(), "aal2"), boss = as(await player(), "aal2"), u = await player("Vulgaire1"), w = await player();
  await q("insert into app.staff values ($1, 'moderator'), ($2, 'superadmin')", [mod.sub, boss.sub]);
  const l = await call("admin_players", { p_search: "vulg" }, mod);
  assert.deepEqual([l.total, l.rows[0].pseudo], [1, "Vulgaire1"]);
  const n = await call("admin_reset_pseudo", { p_user: u, p_reason: "Pseudo injurieux" }, mod);
  assert.equal((await call("me", {}, as(u))).pseudo, n);
  await call("admin_set_user_status", { p_user: u, p_status: "suspended", p_reason: "Récidive" }, mod);
  await fails(call("toggle_favorite", { p_fixture: randomUUID() }, as(u)), "SUSPENDED");
  assert.equal((await call("admin_players", { p_filter: "suspended" }, mod)).rows.some((x: { id: string }) => x.id === u), true);
  await fails(call("admin_set_user_status", { p_user: boss.sub, p_status: "suspended", p_reason: "test" }, mod), "FORBIDDEN");
  assert.equal((await call("admin_player", { p_user: u }, mod)).ledger[0].delta, 10000);
  await fails(call("admin_delete_player", { p_user: u, p_pseudo: n, p_reason: "Demande écrite" }, mod), "FORBIDDEN");
  await fails(call("admin_delete_player", { p_user: u, p_pseudo: "autre", p_reason: "Demande écrite" }, boss), "INVALID_CONFIRMATION");
  await call("admin_delete_player", { p_user: u, p_pseudo: n, p_reason: "Demande écrite" }, boss);
  const s = await call("create_squad", { p_kind: "squad", p_name: "Nom douteux", p_description: "", p_visibility: "public", p_capacity: 5, p_weeks: 1, p_start_now: true }, as(w));
  assert.ok((await call("admin_squads", { p_search: "douteux" }, mod)).length === 1);
  await call("admin_squad_action", { p_squad: s.id, p_action: "rename", p_reason: "Nom douteux" }, mod);
  await call("admin_squad_action", { p_squad: s.id, p_action: "close", p_reason: "Abus" }, mod);
  assert.equal((await call("get_squad", { p_squad: s.id }, as(w))).state, "cancelled");
});

test("résidence : pays ISO, classements, délai, coupes de zone, calendrier identique", async () => {
  const [{ id: bad }] = await q("insert into auth.users (email) values ('zz@example.test') returning id");
  await q("insert into auth.sessions (token,user_id,id) values ($1,$2,$2)", [randomUUID(), bad]);
  await fails(call("register", { p_pseudo: "SansPays", p_birthdate: "1990-01-01", p_locale: "fr", p_country: "ZZ", p_rules_version: "1" }, as(bad)), "INVALID_COUNTRY");
  await fails(call("register", { p_pseudo: "PaysFaux", p_birthdate: "1990-01-01", p_locale: "fr", p_country: "XX", p_rules_version: "1" }, as(bad)), "INVALID_COUNTRY");

  const cm = await player("VilleCM", { p_city: "  Douala  " });
  const cm2 = await player("VilleCM2", { p_city: "douala" });
  const fr = await player("ParisFR", { p_country: "FR", p_city: "Paris" });
  const us = await player("BostonUS", { p_country: "US", p_city: "Boston" });
  const bare = await player("SansVille");
  assert.equal((await call("me", {}, as(cm))).city, "Douala");
  assert.equal((await call("me", {}, as(cm))).continent, "AF");
  assert.equal((await call("public_profile", { p_user: cm }, as(cm))).city, undefined);
  assert.equal((await call("public_profile", { p_user: cm }, as(cm))).country, undefined);

  const f = await fixture(undefined, true);
  for (const [u, h, a] of [[cm, 2, 1], [cm2, 1, 0], [fr, 0, 0], [us, 3, 0], [bare, 1, 1]] as const) {
    await call("put_pick", { p_fixture: f.id, p_home: h, p_away: a }, as(u));
  }
  await finish(f.id, 2, 1);

  const country = await call("leaderboard", { p_scope: "country" }, as(cm));
  assert.equal(country.rows.some((r: { user: { id: string } }) => r.user.id === cm), true);
  assert.equal(country.rows.some((r: { user: { id: string } }) => r.user.id === cm2), true);
  assert.equal(country.rows.some((r: { user: { id: string } }) => r.user.id === fr), false);
  assert.equal(country.rows.some((r: { user: { id: string } }) => r.user.id === us), false);
  const city = await call("leaderboard", { p_scope: "city" }, as(cm));
  assert.deepEqual(city.rows.map((r: { user: { id: string } }) => r.user.id).sort(), [cm, cm2].sort());
  assert.equal(city.rows.find((r: { me: boolean }) => r.me).city, "Douala");
  assert.equal(city.rows.find((r: { me: boolean }) => !r.me).city, null);
  const emptyCity = await call("leaderboard", { p_scope: "city" }, as(bare));
  assert.deepEqual([emptyCity.need_city, emptyCity.rows.length], [true, 0]);
  const continent = await call("leaderboard", { p_scope: "continent" }, as(cm));
  assert.equal(continent.rows.some((r: { user: { id: string } }) => r.user.id === fr), false);
  assert.equal(continent.rows.some((r: { user: { id: string } }) => r.user.id === us), false);
  assert.equal(continent.rows.some((r: { user: { id: string } }) => r.user.id === cm2), true);
  // Portée inconnue : refus explicite. L'ancien repli silencieux vers le classement mondial n'est plus appliqué.
  await fails(call("leaderboard", { p_scope: "world" }, as(cm)), "INVALID_INPUT");

  assert.equal((await call("me", {}, as(bare))).residence_locked, true);
  await fails(call("update_settings", { p: { country: "FR" } }, as(bare)), "RESIDENCE_COOLDOWN");
  await q("update app.profiles set residence_changed_at = now() - interval '31 days' where id = $1", [bare]);
  const moved = await call("update_settings", { p: { country: "FR" } }, as(bare));
  assert.equal(moved.country, "FR");
  await fails(call("update_settings", { p: { country: "CM" } }, as(bare)), "RESIDENCE_COOLDOWN");
  const filled = await call("update_settings", { p: { city: "Lyon" } }, as(bare));
  assert.equal(filled.city, "Lyon");
  await fails(call("update_settings", { p: { city: "Nantes" } }, as(bare)), "RESIDENCE_COOLDOWN");
  await fails(call("update_settings", { p: { country: "ZZ" } }, as(cm)), "INVALID_COUNTRY");

  await fails(call("create_squad", { p_kind: "cup", p_name: "Coupe ville", p_description: "", p_visibility: "public", p_capacity: 8, p_weeks: 1, p_zone: "city" }, as(await player("NoCityCup"))), "CITY_REQUIRED");
  const cup = await call("create_squad", { p_kind: "cup", p_name: "Coupe Douala", p_description: "", p_visibility: "public", p_capacity: 8, p_weeks: 1, p_zone: "city" }, as(cm));
  assert.equal(cup.zone_kind, "city");
  await fails(call("join_public", { p_squad: cup.id }, as(fr)), "ZONE_MISMATCH");
  assert.equal((await call("join_public", { p_squad: cup.id }, as(cm2))).members, 2);
  const open = await call("create_squad", { p_kind: "cup", p_name: "Coupe ouverte", p_description: "", p_visibility: "public", p_capacity: 8, p_weeks: 1 }, as(cm));
  assert.equal((await call("join_public", { p_squad: open.id }, as(us))).members, 2);

  const compsCM = await call("list_competitions", {}, as(cm));
  const compsUS = await call("list_competitions", {}, as(us));
  assert.deepEqual(compsCM, compsUS);
  const from = new Date(Date.now() - 864e5).toISOString(), to = new Date(Date.now() + 3 * 864e5).toISOString();
  const ids = (rows: { id: string }[]) => rows.map((f) => f.id);
  assert.deepEqual(ids(await call("list_fixtures", { p_from: from, p_to: to }, as(cm))), ids(await call("list_fixtures", { p_from: from, p_to: to }, as(us))));

  const wallet = await player("CoinsStay");
  const g = await fixture();
  await bet(wallet, 100, [sel(g)]);
  assert.equal(await balance(wallet), 9900);
  await q("select app.credit($1, -9900, 'manual', null, $2)", [wallet, "drain:" + wallet]);
  assert.equal(await balance(wallet), 0);
  await fails(bet(wallet, 100, [sel(g)]), "INSUFFICIENT_COINS");
  assert.equal((await call("me", {}, as(wallet))).balance, 0);
});

test("classement multisport et bulletin multiple", async () => {
  const [comp] = await q("select id from app.competitions where sport = 'basketball' and enabled order by id limit 1");
  assert.ok(comp, "un championnat de basket doit exister");
  const n = ++seq;
  const [hoops] = await q(
    `with t as (insert into app.teams (source_id, name) values ('bh${n}', 'Hoops ${n}'), ('ba${n}', 'Dunk ${n}') returning id)
     insert into app.fixtures (competition_id, season, round, provider_id, home_id, away_id, kickoff)
     select $1, '2026-2027', 1, 'bp${n}', min(id), max(id), now() + interval '3 hours' from t returning id`, [comp.id]);
  const [odds] = await q(`insert into app.odds (fixture_id, model, lambda_home, lambda_away, factors) values ($1, 'test', 1, 1, '{"ML:1":1.8,"ML:2":2.0}') returning id`, [hoops.id]);
  await q("update app.fixtures set odds_id = $2 where id = $1", [hoops.id, odds.id]);
  await q("insert into app.ranked_fixtures select $1, id, 1 from app.seasons order by id limit 1", [hoops.id]);
  const u = await player("ScoreHaut");
  const pick = await call("put_pick", { p_fixture: hoops.id, p_home: 108, p_away: 101 }, as(u));
  assert.deepEqual([pick.home, pick.away], [108, 101]);
  await fails(call("put_pick", { p_fixture: hoops.id, p_home: 301, p_away: 90, p_version: pick.version }, as(u)), "INVALID_INPUT");

  const a = await fixture();
  const b = await fixture({ "1N2:1": 1.7, "1N2:N": 3.2, "1N2:2": 4.1 });
  const before = await balance(u);
  const key = randomUUID();
  const slip = await call("place_slip", { p_mode: "multiple", p_stake: 100, p_selections: [sel(a), sel(b)], p_idempotency_key: key }, as(u));
  assert.equal(slip.mode, "multiple");
  assert.equal(slip.stake, 200);
  assert.equal(slip.tickets.length, 2);
  assert.equal(await balance(u), before - 200);
  const again = await call("place_slip", { p_mode: "multiple", p_stake: 100, p_selections: [sel(a), sel(b)], p_idempotency_key: key }, as(u));
  assert.equal(again.tickets[0].id, slip.tickets[0].id);
  assert.equal(await balance(u), before - 200);
  const combo = await call("place_slip", { p_mode: "combo", p_stake: 100, p_selections: [sel(await fixture()), sel(await fixture())], p_idempotency_key: randomUUID() }, as(u));
  assert.equal(combo.tickets.length, 1);
  assert.equal(combo.tickets[0].selections.length, 2);
  await fails(call("place_slip", { p_mode: "combo", p_stake: 100, p_selections: [sel(a)], p_idempotency_key: randomUUID() }, as(u)), "INVALID_SELECTIONS");
});

test("résolution des marchés", async () => {
  const cases: [string, number, number, boolean][] = [["1N2:N", 1, 1, true], ["DC:1N", 0, 1, false], ["DC:12", 2, 1, true], ["OU2.5:O", 2, 1, true],
    ["OU2.5:U", 2, 1, false], ["BTTS:Y", 1, 0, false], ["BTTS:N", 0, 0, true], ["CS:2-1", 2, 1, true], ["CS:2-1", 1, 2, false],
    ["ML:2", 99, 101, true], ["HC-4.5:1", 104, 100, false], ["HC-4.5:1", 105, 100, true], ["HC-4.5:2", 104, 100, true], ["HC4.5:1", 100, 104, true], ["OU215.5:O", 110, 106, true]];
  for (const [k, h, a, ok] of cases) assert.equal((await q("select app.resolve_key($1, $2, $3) v", [k, h, a]))[0].v, ok, k);
});

test("résidence : accents ignorés, coupe qui ne révèle que sa zone, ville effaçable", async () => {
  const a = await player("YaoundeA", { p_city: "Yaoundé" });
  const b = await player("YaoundeB", { p_city: "YAOUNDE" });
  const c = await player("SaintLouisC", { p_city: "Saint-Louis" });
  const cup = await call("create_squad", { p_kind: "cup", p_name: "Coupe Yaoundé", p_description: "", p_visibility: "public", p_capacity: 8, p_weeks: 1, p_zone: "city" }, as(a));
  assert.equal((await call("join_public", { p_squad: cup.id }, as(b))).members, 2);
  await fails(call("join_public", { p_squad: cup.id }, as(c)), "ZONE_MISMATCH");
  const national = await call("create_squad", { p_kind: "cup", p_name: "Coupe pays", p_description: "", p_visibility: "public", p_capacity: 8, p_weeks: 1, p_zone: "country" }, as(a));
  assert.deepEqual([national.zone_value, national.zone_city], ["CM", null]);
  const regional = await call("create_squad", { p_kind: "cup", p_name: "Coupe continent", p_description: "", p_visibility: "public", p_capacity: 8, p_weeks: 1, p_zone: "continent" }, as(a));
  assert.deepEqual([regional.zone_value, regional.zone_country, regional.zone_city], ["AF", null, null]);
  await fails(call("update_settings", { p: { city: "Douala" } }, as(c)), "RESIDENCE_COOLDOWN");
  await q("update app.profiles set residence_changed_at = now() - interval '31 days' where id = $1", [c]);
  await call("update_settings", { p: { city: "Douala" } }, as(c));
  assert.equal((await call("update_settings", { p: { city: "" } }, as(c))).city, null);
  await fails(call("update_settings", { p: { city: "Kribi" } }, as(c)), "RESIDENCE_COOLDOWN");
});

test("jetons : le superadmin ajuste seul, l'opérateur passe par un validateur", async () => {
  const boss = as(await player(), "aal2"), op = as(await player(), "aal2"), u = await player();
  await q("insert into app.staff values ($1, 'superadmin'), ($2, 'operator')", [boss.sub, op.sub]);
  const before = await balance(u);
  const give = (c: object, delta: number) => call("admin_request", { p_kind: "ledger", p_payload: { user: u, delta }, p_reason: "Geste commercial" }, c as never);
  const direct = await give(boss, 5000);
  assert.equal(await balance(u), before + 5000);
  assert.equal((await q("select status from app.change_requests where id = $1", [direct]))[0].status, "approved");
  assert.equal((await q("select count(*)::int n from app.audit where action = 'request.apply' and target = $1", [String(direct)]))[0].n, 1);
  const pending = await give(op, -500);
  assert.equal(await balance(u), before + 5000);
  await fails(call("admin_decide", { p_id: pending, p_approve: true }, op), "FORBIDDEN");
  await call("admin_decide", { p_id: pending, p_approve: true }, boss);
  assert.equal(await balance(u), before + 4500);
});

test("bulletin : 20 simples comptent pour un ticket, combiné limité à 5", async () => {
  const u = await player();
  const fs = await Promise.all(Array.from({ length: 21 }, () => fixture()));
  const slip = (mode: string, list: typeof fs, stake = 100) =>
    call("place_slip", { p_mode: mode, p_stake: stake, p_selections: list.map((f) => sel(f)), p_idempotency_key: randomUUID() }, as(u));
  await fails(slip("multiple", fs), "INVALID_SELECTIONS");
  await fails(slip("combo", fs.slice(0, 6)), "INVALID_SELECTIONS");
  const twenty = await slip("multiple", fs.slice(0, 20));
  assert.equal(twenty.tickets.length, 20);
  assert.equal(await balance(u), 10000 - 2000);

  const v = await player();
  const gs = await Promise.all(Array.from({ length: 12 }, () => fixture()));
  for (let i = 0; i < 9; i++) await bet(v, 100, [sel(gs[i])]);
  const three = await call("place_slip", { p_mode: "multiple", p_stake: 100, p_selections: gs.slice(9, 12).map((f) => sel(f)), p_idempotency_key: randomUUID() }, as(v));
  assert.equal(three.tickets.length, 3);
  await fails(bet(v, 100, [sel(fs[20])]), "LIMIT_REACHED");
});

test("prochain match : trouvé même au-delà d'un mois", async () => {
  const u = await player();
  const far = await fixture(undefined, false, "40 days");
  const next = await call("next_fixtures", { p_from: new Date(Date.now() + 39 * 864e5).toISOString(), p_competition: 1 }, as(u));
  assert.equal(next.some((f: { id: string }) => f.id === far.id), true);
  assert.deepEqual(await call("next_fixtures", { p_from: new Date(Date.now() + 400 * 864e5).toISOString(), p_competition: 1 }, as(u)), []);
});

test("équipe : invitation appliquée à la confirmation, réservée au superadmin", async () => {
  const boss = as(await player(), "aal2"), op = as(await player(), "aal2");
  await q("insert into app.staff values ($1, 'superadmin'), ($2, 'operator')", [boss.sub, op.sub]);
  await fails(call("admin_invite_staff", { p_email: "x@example.test", p_role: "support" }, op), "FORBIDDEN");
  const mail = `nouveau${++seq}@example.test`;
  assert.equal(await call("admin_invite_staff", { p_email: ` ${mail.toUpperCase()} `, p_role: "validator" }, boss), "invited");
  assert.equal((await call("admin_staff", {}, boss)).invites.some((i: { email: string }) => i.email === mail), true);
  const [{ id }] = await q("insert into auth.users (email, email_confirmed_at) values ($1, null) returning id", [mail]);
  assert.equal((await q("select role from app.staff where user_id = $1", [id])).length, 0);
  await q("update auth.users set email_confirmed_at = now() where id = $1", [id]);
  assert.equal((await q("select role from app.staff where user_id = $1", [id]))[0].role, "validator");
  assert.equal((await call("admin_staff", {}, boss)).invites.some((i: { email: string }) => i.email === mail), false);
  const known = await player();
  const [{ email }] = await q("select email from auth.users where id = $1", [known]);
  assert.equal(await call("admin_invite_staff", { p_email: email, p_role: "support" }, boss), "granted");
  await fails(call("admin_invite_staff", { p_email: "pas-une-adresse", p_role: "support" }, boss), "INVALID_INPUT");
});

test("bandeaux : programmés par un opérateur, visibles pendant leur période seulement", async () => {
  const op = as(await player(), "aal2"), u = await player();
  await q("insert into app.staff values ($1, 'operator')", [op.sub]);
  const soon = new Date(Date.now() + 864e5).toISOString();
  const id = await call("admin_save_announcement", { p: { text_fr: "Finale ce soir", text_en: "Final tonight", tone: "event", route: "/matches", ends_at: soon } }, op);
  await call("admin_save_announcement", { p: { text_fr: "Plus tard", text_en: "Later", starts_at: soon, ends_at: new Date(Date.now() + 2 * 864e5).toISOString() } }, op);
  const live = await call("list_announcements", {}, as(u));
  assert.deepEqual(live.map((a: { text_fr: string }) => a.text_fr), ["Finale ce soir"]);
  await fails(call("admin_save_announcement", { p: { text_fr: "x", text_en: "x", route: "/ailleurs", ends_at: soon } }, op), "INVALID_INPUT");
  await fails(call("admin_save_announcement", { p: { text_fr: "x", text_en: "x", ends_at: soon } }, as(u, "aal2")), "FORBIDDEN");
  await call("admin_delete_announcement", { p_id: id }, op);
  assert.deepEqual(await call("list_announcements", {}, as(u)), []);
});

test("VibeQuiz : réponses cachées, score serveur, classement et tentative unique", async () => {
  const u = await player("QuizFan");
  const quiz = await call("vibe_quiz", {}, as(u));
  assert.equal(quiz.submitted, false);
  assert.equal(quiz.questions.length, 5);
  assert.ok(quiz.questions.every((question: Record<string, unknown>) =>
    !("correct_index" in question) && !("selected_index" in question) && !("explanation" in question)));

  await fails(call("submit_vibe_quiz", { p_answers: [0, 1] }, as(u)), "INVALID_INPUT");
  const ids = quiz.questions.map((question: { id: number }) => question.id);
  const [{ answers }] = await q(
    "select array_agg(answer order by array_position($1::int[], id)) answers from app.quiz_questions where id = any($1::int[])",
    [ids],
  );
  const result = await call("submit_vibe_quiz", { p_answers: answers }, as(u));
  assert.deepEqual([result.score, result.submitted], [5, true]);

  const after = await call("vibe_quiz", {}, as(u));
  assert.equal(after.submitted, true);
  assert.equal(after.score, 5);
  assert.ok(after.questions.every((question: Record<string, unknown>) =>
    "correct_index" in question && "selected_index" in question && "explanation" in question));
  assert.equal(after.leaderboard[0].user.pseudo, "QuizFan");
  await fails(call("submit_vibe_quiz", { p_answers: answers }, as(u)), "QUIZ_ALREADY_SUBMITTED");

  const hidden = await player("HiddenQuiz");
  await q("update app.profiles set visibility = 'private' where id = $1", [hidden]);
  const hiddenQuiz = await call("vibe_quiz", {}, as(hidden));
  const hiddenIds = hiddenQuiz.questions.map((question: { id: number }) => question.id);
  const [{ answers: hiddenAnswers }] = await q(
    "select array_agg(answer order by array_position($1::int[], id)) answers from app.quiz_questions where id = any($1::int[])",
    [hiddenIds],
  );
  await call("submit_vibe_quiz", { p_answers: hiddenAnswers }, as(hidden));
  const board = await call("vibe_quiz", {}, as(u));
  const hiddenRow = board.leaderboard.find((row: { user: { pseudo: string | null } }) => row.user.pseudo === null);
  assert.ok(hiddenRow);
  assert.equal(JSON.stringify(hiddenRow).includes(hidden), false);
});

test("boutique cosmétique : déverrouillage XP, équipement persistant et avatar public", async () => {
  const u = await player("StyleFan");
  const shop = await call("cosmetic_shop", {}, as(u));
  assert.equal(shop.xp, 50);
  assert.equal(shop.equipped, "classic");
  assert.ok(shop.items.every((item: { unlocked: boolean }, index: number) => index === 0 ? item.unlocked : !item.unlocked));
  await fails(call("equip_cosmetic", { p_code: "violet" }, as(u)), "COSMETIC_LOCKED");
  await fails(call("equip_cosmetic", { p_code: "unknown" }, as(u)), "NOT_FOUND");

  await q("select app.give_xp($1, 200, 'pick', 'cosmetic', $2)", [u, `cosmetic-unlock:${u}`]);
  const equipped = await call("equip_cosmetic", { p_code: "violet" }, as(u));
  assert.equal(equipped.equipped, "violet");
  assert.equal((await call("me", {}, as(u))).cosmetic, "violet");
  assert.equal((await q("select app.user_json($1, $1) as user", [u]))[0].user.cosmetic, "violet");
});

test("palmarès VibeRank : les résultats clôturés ne révèlent que le joueur connecté", async () => {
  const u = await player("HallFan");
  const [{ id: seasonId }] = await q("select id from app.seasons where now() >= starts_at and now() < ends_at limit 1");
  await q("insert into app.season_ranks (season_id, user_id, rank, points, exacts, tier) values ($1,$2,2,41,3,'Gold')", [seasonId, u]);
  const season = await call("season", {}, as(u));
  assert.deepEqual(season.past, [{ season: seasonId, rank: 2, points: 41, tier: "Gold" }]);
});

test("divisions : classement par tier, projection prudente et respect des identifiants", async () => {
  const [active] = await q("select id from app.seasons where now() >= starts_at and now() < ends_at limit 1");
  const [closed] = await q("select id from app.seasons where closed_at is not null order by closed_at desc limit 1");
  const users = await Promise.all([player("DivFan"), player("DivPeer"), player("DivOther")]);
  await q("update app.profiles set visibility = 'public', share_activity = true where id = any($1::uuid[])", [users]);
  await q(
    "insert into app.season_ranks (season_id,user_id,rank,points,exacts,tier) values ($1,$2,1,80,5,'Silver'),($1,$3,2,70,4,'Silver'),($1,$4,3,60,3,'Gold')",
    [closed.id, ...users],
  );
  const f = await fixture();
  await q("insert into app.ranked_fixtures (fixture_id,season_id,matchday) values ($1,$2,1)", [f.id, active.id]);
  for (const [index, points] of [10, 5, 3].entries()) {
    await q("insert into app.picks (user_id,fixture_id,home,away,points,hit,exact) values ($1,$2,1,0,$3,$4,$5)", [
      users[index], f.id, points, points > 0, points === 10,
    ]);
  }
  const division = await call("my_division", {}, as(users[0]));
  assert.equal(division.tier, "Silver");
  assert.equal(division.rank, 1);
  assert.equal(division.players, 2);
  assert.equal(division.projected_tier, null);
  assert.deepEqual(division.board.map((row: { user: { pseudo: string } }) => row.user.pseudo).sort(), ["DivFan", "DivPeer"]);
  for (const user of users) assert.equal(JSON.stringify(division).includes(user), false);
  const idle = await player("DivIdle");
  const idleDivision = await call("my_division", {}, as(idle));
  assert.equal(idleDivision.rank, null);
  assert.equal(idleDivision.tier, "Rookie");

  const hall = await call("hall_of_fame", {}, as(users[2]));
  assert.ok(hall.some((row: { pseudo: string }) => row.pseudo === "DivFan"));
  assert.ok(!hall.some((row: { pseudo: string }) => row.pseudo === "DivOther"));
  assert.equal(JSON.stringify(hall).includes(users[0]), false);
  assert.equal(JSON.stringify(hall).includes(users[2]), false);
});

test("VibeAI : comparaison déterministe, sources approuvées et spécialités à partir de 10 scores", async () => {
  const u = await player("AIAnalyst");
  const [{ id: seasonId }] = await q("select id from app.seasons where now() >= starts_at and now() < ends_at limit 1");
  const [{ id: home }] = await q(
    "insert into app.teams (source,source_id,name) values ('openligadb',$1,'VibeAI Home') returning id",
    [`vibeai-home-${seq}`],
  );
  const [{ id: away }] = await q(
    "insert into app.teams (source,source_id,name) values ('openligadb',$1,'VibeAI Away') returning id",
    [`vibeai-away-${seq}`],
  );
  const results = [[2, 0], [1, 1], [0, 2]];
  for (const [index, [homeScore, awayScore]] of results.entries()) {
    const [{ id }] = await q(
      `insert into app.fixtures
         (competition_id,season,round,provider_id,source,home_id,away_id,kickoff,status,home_score,away_score,result_version,settled_version)
       values (1,'2026-27',$1,$2,'openligadb',$3,$4,now()-$5::interval,'finished',$6,$7,1,1) returning id`,
      [index + 1, `vibeai-test-${seq}-${index}`, home, away, `${10 * (index + 1)} days`, homeScore, awayScore],
    );
    await q("insert into app.ranked_fixtures (fixture_id,season_id,matchday) values ($1,$2,$3)", [id, seasonId, index + 1]);
    const points = [5, 3, 0][index];
    await q(
      "insert into app.picks (user_id,fixture_id,home,away,points,hit,exact) values ($1,$2,1,0,$3,$4,$5)",
      [u, id, points, points > 0, points === 5],
    );
  }

  const teams = await call("vibeai_teams", {}, as(u));
  assert.deepEqual(teams.map((team: { id: number }) => team.id).sort(), [home, away].sort());
  const comparison = await call("vibeai_compare", { p_home: home, p_away: away }, as(u));
  assert.deepEqual(
    [comparison.home.played, comparison.home.wins, comparison.home.draws, comparison.home.losses],
    [3, 1, 1, 1],
  );
  assert.equal(comparison.head_to_head.length, 3);
  assert.deepEqual(comparison.sources, ["OpenLigaDB (ODbL 1.0)"]);
  const personal = await call("vibeai_player", {}, as(u));
  assert.deepEqual(
    [personal.picks.played, personal.picks.hits, personal.picks.exacts, personal.picks.points],
    [3, 2, 1, 8],
  );
  assert.equal(personal.sports[0].qualified, false);
  await fails(call("vibeai_compare", { p_home: home, p_away: home }, as(u)), "INVALID_INPUT");
});

test("tendances : consentement, seuil d’anonymat et agrégats sans identifiants", async () => {
  const f = await fixture();
  const [{ id: seasonId }] = await q("select id from app.seasons where now() >= starts_at and now() < ends_at limit 1");
  await q("insert into app.ranked_fixtures (fixture_id, season_id, matchday) values ($1,$2,1)", [f.id, seasonId]);
  const participants: string[] = [];
  for (let i = 0; i < 12; i++) {
    const u = await player();
    participants.push(u);
    await q("update app.profiles set share_activity = $2 where id = $1", [u, i < 10]);
    await q(
      "insert into app.picks (user_id, fixture_id, home, away) values ($1,$2,$3,$4)",
      [u, f.id, i < 6 ? 1 : i < 8 ? 1 : 0, i < 6 ? 0 : i < 8 ? 1 : 1],
    );
  }
  const [trend] = await call("pick_trends", {}, as(participants[0]));
  assert.deepEqual(
    [trend.fixture, trend.sample_size, trend.home_pct, trend.draw_pct, trend.away_pct],
    [f.id, 10, 60, 20, 20],
  );
  assert.equal(JSON.stringify(trend).includes(participants[0]), false);
  await q("update app.profiles set share_activity = false where id = $1", [participants[0]]);
  assert.equal((await call("pick_trends", {}, as(participants[0]))).some((row: { fixture: string }) => row.fixture === f.id), false);
});

test("sécurité : PostgreSQL privé, chemins fixes, RPC séparées", async () => {
  assert.deepEqual(await q(`select proname from pg_proc where pronamespace = 'app'::regnamespace and
    (not coalesce(proconfig @> array['search_path=app, pg_temp'], false)
      or has_function_privilege('anon', oid, 'execute') or has_function_privilege('authenticated', oid, 'execute'))`), []);
  assert.deepEqual(await q(`select relname from pg_class where relnamespace = 'app'::regnamespace and relkind = 'r' and not relrowsecurity`), []);
  assert.deepEqual(await q(`select proname from pg_proc where pronamespace = 'public'::regnamespace
    and proconfig @> array['search_path=app, pg_temp'] and (has_function_privilege('anon', oid, 'execute')
      or (left(proname, 7) = 'worker_' and has_function_privilege('authenticated', oid, 'execute')))`), []);
});

test("équipe : MFA, expiration, retrait du rôle et conservation des droits attribués", async () => {
  const boss = as(await player(), "aal2"), other = as(await player(), "aal2");
  await q("insert into app.staff values ($1, 'superadmin'), ($2, 'superadmin')", [boss.sub, other.sub]);
  const invite = (email: string, actor = boss) => call("admin_invite_staff", { p_email: email, p_role: "operator" }, actor);
  await fails(invite("mfa@example.test", as(boss.sub)), "MFA_REQUIRED");
  for (const kind of ["expired", "assigned", "revoked"]) {
    const email = kind + "@example.test";
    assert.equal(await invite(email), "invited");
    const [{ id }] = await q("insert into auth.users (email,email_confirmed_at) values ($1,null) returning id", [email]);
    if (kind === "expired") await q("update app.staff_invites set created_at = now() - interval '8 days' where email = $1", [email]);
    if (kind === "assigned") await q("insert into app.staff values ($1,'support')", [id]);
    if (kind === "revoked") {
      await call("admin_set_role", { p_user: boss.sub, p_role: "support" }, other);
      assert.deepEqual(await q("select role from app.staff_invites where email = $1", [email]), []);
      await call("admin_set_role", { p_user: boss.sub, p_role: "superadmin" }, other);
    }
    await q("update auth.users set email_confirmed_at = now() where id = $1", [id]);
    assert.deepEqual(await q("select role from app.staff where user_id = $1", [id]), kind === "assigned" ? [{ role: "support" }] : []);
  }
});

test("ticket : version du coefficient et clé obligatoires, aucun débit partiel", async () => {
  const u = await player(), f = await fixture(), g = await fixture();
  await fails(bet(u, 100, [{ fixture: f.id, key: "1N2:1" }]), "COEFFICIENT_CHANGED");
  await fails(call("place_ticket", { p_stake: 100, p_selections: [sel(f)], p_idempotency_key: null }, as(u)), "INVALID_INPUT");
  await fails(call("place_slip", { p_mode: "multiple", p_stake: 100, p_selections: [sel(f), { ...sel(g), odds_id: null }], p_idempotency_key: randomUUID() }, as(u)), "COEFFICIENT_CHANGED");
  assert.equal(await balance(u), 10000);
  assert.deepEqual(await q("select id from app.tickets where user_id = $1", [u]), []);
});

test("zéro VC : VibeRank gratuit, nouveau niveau et reprise à 100 VC", async () => {
  const u = await player(), f = await fixture(undefined, true);
  await q("select app.credit($1, -10000, 'manual', null, $2)", [u, "empty:" + u]);
  await q("select app.give_xp($1, 180, 'trophy', 'test', $2)", [u, "progress:" + u]);
  await fails(bet(u, 100, [sel(f)]), "INSUFFICIENT_COINS");
  await call("put_pick", { p_fixture: f.id, p_home: 2, p_away: 0 }, as(u));
  assert.equal(await balance(u), 0);
  await finish(f.id, 1, 0);
  assert.equal(await balance(u), 100);
  const g = await fixture();
  await fails(bet(u, 99, [sel(g)]), "INVALID_STAKE");
  await bet(u, 100, [sel(g)]);
  assert.equal(await balance(u), 0);
});

test("recharge du lundi : une fois, plafond et exclusion des nouveaux inscrits", async () => {
  const u = await player(), capped = await player(), recent = await player();
  await q("update app.profiles set created_at = app.week_start() - interval '1 day' where id in ($1,$2)", [u, capped]);
  await q("select app.credit($1, -10000, 'manual', null, $2)", [u, "empty:" + u]);
  await q("select app.credit($1, 9800, 'manual', null, $2)", [capped, "cap:" + capped]);
  await q("delete from app.jobs where key = 'weekly:' || to_char(now() at time zone 'utc', 'IYYY-IW')");
  await q("select app.weekly()");
  await q("select app.weekly()");
  assert.deepEqual(await Promise.all([u, capped, recent].map(balance)), [1000, 20000, 10000]);
});

test("recette : seules les bases locales dédiées sont acceptées", () => {
  assert.equal(localDatabase("postgres://postgres@localhost:5432/pv_test", "pv_test"), "postgres://postgres@127.0.0.1:5432/pv_test");
  for (const target of ["db.example.test/pv_test", "127.0.0.1/pv_dev", "localhost/postgres", "localhost/pv_test?host=db.example.test"]) {
    assert.throws(() => localDatabase("postgres://postgres@" + target, "pv_test"), /Base locale/);
  }
});

test("back-office : session active du bon compte, MFA et révocation immédiate", async () => {
  const boss = as(await player(), "aal2"), other = as(await player(), "aal2");
  await q("insert into app.staff values ($1, 'superadmin')", [boss.sub]);
  const staff = (actor: Record<string, unknown>) => call("admin_staff", {}, actor);
  const banner = (actor: Record<string, unknown>) => call("can_edit_banners", {}, actor);
  assert.equal((await call("admin_me", {}, boss)).mfa, true);
  assert.equal((await call("admin_me", {}, as(boss.sub))).mfa, false);
  assert.equal(await banner(boss), true);
  await staff(boss);
  for (const session_id of [other.session_id, undefined, "invalid"]) {
    const actor = { ...boss, session_id };
    assert.equal(await call("admin_me", {}, actor), null);
    await fails(staff(actor), "MFA_REQUIRED");
    assert.equal(await banner(actor), false);
  }
  for (const sql of [
    "update auth.sessions set aal = 'aal1' where user_id = $1",
    "update auth.sessions set aal = 'aal2', not_after = now() - interval '1 minute' where user_id = $1",
    "delete from auth.sessions where user_id = $1",
  ]) {
    await q(sql, [boss.sub]);
    await fails(staff(boss), "MFA_REQUIRED");
    assert.equal(await banner(boss), false);
  }
  assert.equal(await call("admin_me", {}, boss), null);
});

test("back-office : suspension retire le pouvoir, un signalement n'atteint pas le superadmin", async () => {
  const mod = as(await player(), "aal2"), boss = as(await player(), "aal2"), op = as(await player(), "aal2");
  await q("insert into app.staff values ($1, 'moderator'), ($2, 'superadmin'), ($3, 'operator')", [mod.sub, boss.sub, op.sub]);
  const [rep] = await q(
    "insert into app.reports (reporter_id, target_type, target_id, reason) values ($1, 'user', $2, 'abus signale') returning id",
    [mod.sub, boss.sub]);
  await fails(call("admin_resolve_report", { p_id: rep.id, p_action: "suspend", p_reason: "Via signalement" }, mod), "FORBIDDEN");
  assert.equal((await call("me", {}, boss)).status, "active");
  await call("admin_set_user_status", { p_user: op.sub, p_status: "suspended", p_reason: "Compte staff" }, mod);
  await fails(call("admin_hero", {}, op), "SUSPENDED");
  assert.equal(await call("admin_me", {}, op), null);
  assert.equal(await call("can_edit_banners", {}, op), false);
  await call("admin_set_user_status", { p_user: op.sub, p_status: "active", p_reason: "Leve" }, mod);
  assert.equal(await call("can_edit_banners", {}, op), true);
});

test("surface RPC : signatures préservées, schéma interne inaccessible aux clients", async () => {
  const [{ n }] = await q(`select count(*)::int n from pg_proc where pronamespace='public'::regnamespace
    and not prosecdef and prosqlbody is not null and has_function_privilege('authenticated',oid,'EXECUTE')
    and not has_function_privilege('anon',oid,'EXECUTE')`);
  assert.equal(n, 150);
  assert.deepEqual(await q(`select proname from pg_proc where pronamespace='public'::regnamespace and prosecdef
    and (has_function_privilege('authenticated',oid,'EXECUTE') or has_function_privilege('anon',oid,'EXECUTE'))`), []);
  const c = await pool.connect();
  try {
    await c.query("begin");
    await c.query("set local role authenticated");
    await assert.rejects(c.query("select predvibe_rpc.me()"), /permission denied for schema/);
  } finally {
    await c.query("rollback");
    c.release();
  }
});

test("anti-abus : quota atomique, isolation par joueur, reprise et session révoquée", async () => {
  const id = await player(), second = await player();
  const run = (u: string) => call("export_me", {}, as(u));
  const replies = await Promise.allSettled(Array.from({length: 5}, () => run(id)));
  assert.equal(replies.filter(r => r.status === "fulfilled").length, 3);
  for (const r of replies) if (r.status === "rejected") assert.equal(r.reason.message, "RATE_LIMIT");
  await run(second);
  await q("update app.rpc_limits set since=now()-interval '61 seconds' where user_id=$1", [id]);
  await run(id);
  await q("delete from auth.sessions where user_id=$1", [id]);
  await fails(run(id), "UNAUTHENTICATED");
  await fails(call("list_sports", {}, as(id)), "UNAUTHENTICATED");
  await fails(call("me", {}, {...as(id),session_id:second}), "UNAUTHENTICATED");
  await call("list_sports", {}, as(second));
});

// ---------------------------------------------------------------- V2 : défis, salon de match, clubs
const code = async (id: string) => (await q("select code from app.challenges where id = $1", [id]))[0].code as string;

test("Perfect Score et événement : points au score exact, règlement automatique", async () => {
  const a = await player(), b = await player();
  const c = await call("create_challenge", { p_kind: "perfect", p_name: "Scores parfaits", p_description: "", p_visibility: "private", p_sports: [], p_competitions: [], p_weeks: 2 }, as(a));
  await call("join_challenge", { p_code: await code(c.id) }, as(b));
  const f = await fixture(undefined, false, "2 days");
  await call("challenge_pick", { p_challenge: c.id, p_fixture: f.id, p_home: 2, p_away: 1 }, as(a));
  await call("challenge_pick", { p_challenge: c.id, p_fixture: f.id, p_home: 1, p_away: 0 }, as(b));
  await fails(call("challenge_pick", { p_challenge: c.id, p_fixture: f.id, p_home: -1, p_away: 0 }, as(b)), "INVALID_INPUT");
  await finish(f.id, 2, 1);
  const got = await call("get_challenge", { p_id: c.id }, as(a));
  assert.deepEqual(got.board.map((r: { points: number; me: boolean }) => [r.me, r.points]), [[true, 1], [false, 0]]);
  assert.equal(got.my_picks[0].outcome, "win");
});

test("Last Man Standing : une équipe une seule fois, l'erreur élimine, journée future fermée", async () => {
  const a = await player(), b = await player();
  const c = await call("create_challenge", { p_kind: "lms", p_name: "Dernier debout", p_description: "", p_visibility: "public", p_sports: [], p_competitions: [], p_weeks: 3 }, as(a));
  await call("join_challenge", { p_id: c.id }, as(b));
  const f = await fixture(undefined, false, "2 days"), later = await fixture(undefined, false, "9 days");
  // Le défi commence demain ; on l'avance pour jouer la première journée tout de suite.
  await q("update app.challenges set starts_at = now() - interval '1 hour' where id = $1", [c.id]);
  await call("challenge_pick", { p_challenge: c.id, p_fixture: f.id, p_side: "home" }, as(a));
  await call("challenge_pick", { p_challenge: c.id, p_fixture: f.id, p_side: "away" }, as(b));
  await fails(call("challenge_pick", { p_challenge: c.id, p_fixture: f.id, p_side: "draw" }, as(a)), "INVALID_INPUT");
  await fails(call("challenge_pick", { p_challenge: c.id, p_fixture: later.id, p_side: "home" }, as(a)), "ROUND_LOCKED");
  await finish(f.id, 3, 0);
  const got = await call("get_challenge", { p_id: c.id }, as(a));
  assert.equal(got.board.find((r: { me: boolean }) => !r.me).eliminated_round, 1);
  assert.equal(got.me.eliminated_round, null);
  assert.equal(got.me.used_teams.length, 1);
});

test("MultiSport et duel d'équipe : choix sans nul en basket, équipes limitées", async () => {
  const a = await player(), b = await player(), c3 = await player();
  const m = await call("create_challenge", { p_kind: "multisport", p_name: "Multi", p_description: "", p_visibility: "public", p_sports: ["football", "basketball"], p_competitions: [], p_weeks: 1 }, as(a));
  const f = await fixture(undefined, false, "2 days");
  await call("challenge_pick", { p_challenge: m.id, p_fixture: f.id, p_side: "draw" }, as(a));
  await finish(f.id, 1, 1);
  assert.equal((await call("get_challenge", { p_id: m.id }, as(a))).me.points, 3 + 5);
  const d = await call("create_challenge", { p_kind: "battle", p_name: "Un contre un", p_description: "", p_visibility: "public", p_sports: [], p_competitions: [], p_weeks: 1, p_rules: { team_size: 1 } }, as(a));
  await call("join_challenge", { p_id: d.id, p_team: 2 }, as(b));
  await fails(call("join_challenge", { p_id: d.id, p_team: 2 }, as(c3)), "SQUAD_FULL");
  const teams = (await call("get_challenge", { p_id: d.id }, as(a))).teams;
  assert.deepEqual(teams.map((t: { players: number }) => t.players), [1, 1]);
});

test("VibePredict : question officielle, réponse, résolution à la clôture", async () => {
  const op = await player(), u = await player();
  await q("insert into app.staff values ($1, 'operator')", [op]);
  const ch = await call("admin_create_challenge", { p_kind: "predict", p_name: "Champion d'Europe", p_description: "", p_sports: ["football"], p_competitions: [],
    p_starts: new Date().toISOString(), p_ends: new Date(Date.now() + 30 * 864e5).toISOString(), p_reason: "Saison européenne" }, as(op, "aal2"));
  const qid = await call("admin_add_question", { p_challenge: ch.id, p_fr: "Qui gagnera la finale ?", p_en: "Who wins the final?", p_options: ["Real", "City", "Bayern"],
    p_closes: new Date(Date.now() + 3600e3).toISOString(), p_points: 10 }, as(op, "aal2"));
  await call("join_challenge", { p_id: ch.id }, as(u));
  await call("predict_answer", { p_question: qid, p_choice: 1 }, as(u));
  await fails(call("predict_answer", { p_question: qid, p_choice: 7 }, as(u)), "INVALID_INPUT");
  await fails(call("admin_resolve_question", { p_question: qid, p_answer: 1, p_reason: "Résultat officiel" }, as(op, "aal2")), "MARKET_CLOSED");
  await q("update app.predict_questions set closes_at = now() - interval '1 minute' where id = $1", [qid]);
  await call("admin_resolve_question", { p_question: qid, p_answer: 1, p_reason: "Résultat officiel" }, as(op, "aal2"));
  await q("select app.settle_challenges()");
  const got = await call("get_challenge", { p_id: ch.id }, as(u));
  assert.equal(got.me.points, 10);
  assert.equal(got.questions[0].earned, 10);
});

test("VibeLive : salon de match, réactions, suppression de son message", async () => {
  const a = await player(), b = await player();
  const f = await fixture(undefined, false, "3 hours");
  await call("post_match_message", { p_fixture: f.id, p_body: "Allez les Lions !" }, as(a));
  await call("react_match", { p_fixture: f.id, p_emoji: "fire" }, as(a));
  await call("react_match", { p_fixture: f.id, p_emoji: "fire" }, as(b));
  await fails(call("react_match", { p_fixture: f.id, p_emoji: "poop" }, as(b)), "INVALID_INPUT");
  const room = await call("match_room", { p_fixture: f.id }, as(b));
  assert.equal(room.messages.length, 1);
  assert.equal(room.reactions.fire, 2);
  await fails(call("delete_match_message", { p_id: room.messages[0].id }, as(b)), "FORBIDDEN");
  await call("delete_match_message", { p_id: room.messages[0].id }, as(a));
  assert.equal((await call("match_room", { p_fixture: f.id }, as(b))).messages.length, 0);
});

test("VibeClubs : identité, admission sur demande, palmarès", async () => {
  const owner = await player(), fan = await player();
  const s = await call("create_squad", { p_kind: "squad", p_name: "Les Lions du Vibe", p_description: "", p_visibility: "public", p_capacity: 20, p_weeks: 4, p_start_now: true }, as(owner));
  await call("update_squad_identity", { p_squad: s.id, p_emblem: "lion", p_color: "#c2ff38", p_join_policy: "approval" }, as(owner));
  await fails(call("update_squad_identity", { p_squad: s.id, p_emblem: "lion", p_color: "rouge", p_join_policy: "approval" }, as(owner)), "INVALID_INPUT");
  const r = await call("join_public", { p_squad: s.id }, as(fan));
  assert.equal(r.requested, true);
  assert.equal((await q("select count(*)::int n from app.members where squad_id = $1 and user_id = $2", [s.id, fan]))[0].n, 0);
  await fails(call("squad_requests", { p_squad: s.id }, as(fan)), "FORBIDDEN");
  assert.equal((await call("squad_requests", { p_squad: s.id }, as(owner))).length, 1);
  await call("decide_join", { p_squad: s.id, p_user: fan, p_accept: true }, as(owner));
  assert.equal((await q("select count(*)::int n from app.members where squad_id = $1 and user_id = $2", [s.id, fan]))[0].n, 1);
  assert.equal((await call("squad_honours", { p_squad: s.id }, as(fan))).titles, 0);
  assert.ok(Array.isArray(await call("nation_leaderboard", {}, as(fan))));
  assert.equal((await call("vibe_awards", {}, as(fan))).awards.length, 5);
});

test("portrait privé, validation atomique et conservation de l’XP",async()=>{
  const a=as(await player()),b=as(await player());
  assert.equal(await call("my_portrait",{},a),"initial");
  const xp=(await call("me",{},a)).xp;
  await call("set_look",{p_portrait:"4",p_frame:"classic"},a);
  await fails(call("set_look",{p_portrait:"7",p_frame:"diamond"},a),"COSMETIC_LOCKED");
  await fails(call("set_look",{p_portrait:"png:AAAA",p_frame:"classic"},a),"INVALID_INPUT");
  assert.equal(await call("my_portrait",{},a),"4");
  assert.equal(await call("my_portrait",{},b),"initial");
  assert.equal((await call("me",{},a)).xp,xp);
  await call("set_look",{p_portrait:"initial",p_frame:"classic"},a);
  assert.equal(await call("my_portrait",{},a),"initial");
});

test("abonnement équipe, rappels et direct, sans doublons ni fuite de session",async()=>{
  const a=as(await player()), b=as(await player()), f=await fixture({},false,"25 minutes");
  const [teams]=await q("select home_id,away_id from app.fixtures where id=$1",[f.id]);
  for(const id of [teams.home_id,teams.home_id,teams.away_id])await call("follow_team",{p_team:id,p_follow:true},a);
  assert.equal((await call("me",{},a)).fav_teams.length,2);
  assert.ok((await call("team_directory",{},a)).some((x:{id:number})=>x.id===teams.home_id));
  const list=await call("list_fixtures",{p_from:new Date().toISOString(),p_to:new Date(Date.now()+3600000).toISOString(),p_favorites:true},a);
  assert.ok(list.some((x:{id:string})=>x.id===f.id));
  const sub={endpoint:"https://fcm.googleapis.com/fake-predvibe",keys:{p256dh:"A".repeat(87),auth:"A".repeat(22)}};
  await fails(call("set_fan_push",{p_subscription:{...sub,endpoint:"https://example.org/fake"}},a),"INVALID_INPUT");
  await call("set_fan_push",{p_subscription:sub},a);
  assert.equal((await call("fan_push",{},b)).enabled,false);
  await q("update app.providers set status='APPROVED',used=0 where code='api-football'");
  await q("insert into app.fixture_links values ('api-football','98761234',$1)",[f.id]);
  assert.deepEqual(await call("worker_fan_plan",{},"service"),["98761234"]);
  assert.deepEqual(await call("worker_fan_plan",{},"service"),[]);
  const row={id:"98761234",lineups:[{team:"A"},{team:"B"}],events:[],elapsed:null};
  await call("worker_fan_feed",{p_rows:[row]},"service");
  const poll=()=>q("select app.favorite_match_reminders()");
  await poll();await poll();
  assert.equal((await call("get_fixture",{p_id:f.id},a)).lineups.length,2);
  const batch=await call("worker_fan_outbox",{},"service");
  assert.equal(batch.length,2);
  assert.equal((await call("worker_fan_outbox",{},"service")).length,0);
  await call("worker_fan_ack",{p_rows:batch.map((x:object)=>({...x,status:201}))},"service");
  await q("update app.fixtures set status='live',kickoff=now()-interval '1 minute',home_score=1,away_score=0,updated_at=now() where id=$1",[f.id]);
  const live={...row,elapsed:1,events:[{kind:"card",red:true,key:"red-7",minute:1}]};
  await call("worker_fan_feed",{p_rows:[live]},"service");
  await call("worker_fan_feed",{p_rows:[live]},"service");
  await poll();await poll();
  await call("update_settings",{p:{notif:{score:false}}},a);
  await q("update app.fixtures set home_score=2 where id=$1",[f.id]);
  await poll();
  await q("update app.fixtures set status='finished',updated_at=now() where id=$1",[f.id]);
  await poll();await poll();
  const notes=await q("select kind from app.notifications where user_id=$1 and payload->>'fixture'=$2 order by kind",[a.sub,f.id]);
  assert.deepEqual(notes.map(n=>n.kind),["final","incident","kickoff","lineups","score"]);
  assert.equal((await q("select id from app.notifications where user_id=$1 and payload->>'fixture'=$2",[b.sub,f.id])).length,0);
  for(const id of [teams.home_id,teams.away_id])await call("follow_team",{p_team:id,p_follow:false},a);
  assert.equal((await call("worker_fan_outbox",{},"service")).length,0);
  await q("delete from auth.sessions where id=$1",[a.sub]);
  await call("worker_fan_outbox",{},"service");
  assert.equal((await q("select id from app.fan_devices where user_id=$1",[a.sub])).length,0);
});

test("direct gratuit : buts déduits du score, actions, domination et alertes du ticket",async()=>{
  const u=await player(), f=await fixture(undefined,false,"25 minutes");
  await bet(u,500,[sel(f)]);
  await q("update app.providers set status='BLOCKED' where code='api-football'");
  await q("update app.providers set status='APPROVED',used=0 where code='thesportsdb'");
  await q("insert into app.fixture_links values ('thesportsdb','7654321',$1)",[f.id]);
  await q("update app.fixtures set status='live',kickoff=now()-interval '20 minutes',home_score=1,away_score=0,updated_at=now() where id=$1",[f.id]);
  await q("insert into app.scores(fixture_id,provider,status,home,away,minute,observed_at) values ($1,'thesportsdb','live',1,0,'20',now())",[f.id]);
  await q("select app.favorite_match_reminders()");
  const feed=()=>call("get_fixture",{p_id:f.id},as(u));
  let j=await feed();
  assert.deepEqual(j.events.map((e:{minute:number,home:boolean})=>[e.minute,e.home]),[[20,true]]);
  await fails(call("worker_feed_plan",{},as(u)),"permission denied for function worker_feed_plan");
  const plan=await call("worker_feed_plan",{},"service");
  assert.ok(plan.some((x:{id:string,fixture:string})=>x.id==="7654321"&&x.fixture===f.id));
  assert.ok(!(await call("worker_feed_plan",{},"service")).some((x:{fixture:string})=>x.fixture===f.id));
  const goal={key:"g",kind:"goal",home:true,minute:19,player:"Abel"}, red={key:"r",kind:"card",red:true,home:false,minute:20,player:"Eric"};
  const store=()=>call("worker_feed_store",{p_fixture:f.id,p_source:"7654321",p_events:[goal,red],p_stats:{rows:[{key:"passes",home:60,away:40}],home:64}},"service");
  await store();await store();
  j=await feed();
  assert.deepEqual(j.events.map((e:{player:string})=>e.player),["Abel","Eric"]);
  assert.equal(j.stats.home,64);
  // Deux buts d'un coup, puis un but annulé : pas de minute inventée, pas de but fantôme.
  await q("update app.fixtures set home_score=3,updated_at=now() where id=$1",[f.id]);
  await q("select app.live_goals()");
  assert.deepEqual((await feed()).events.filter((e:{kind:string})=>e.kind==="goal").map((e:{minute:number|null})=>e.minute),[19,null,null]);
  await q("update app.fixtures set home_score=2,updated_at=now() where id=$1",[f.id]);
  await q("select app.favorite_match_reminders()");
  assert.equal((await feed()).events.filter((e:{kind:string})=>e.kind==="goal").length,2);
  const notes=await q("select kind,payload from app.notifications where user_id=$1 and payload->>'fixture'=$2 order by kind,created_at",[u,f.id]);
  assert.deepEqual(notes.map(n=>n.kind),["incident","score","score"]);
  assert.equal(notes[2].payload.domination,64);
});

test("journal : une alerte par édition, désactivable et envoyée à l'appareil",async()=>{
  const a=as(await player()), off=await player();
  await call("update_settings",{p:{notif:{journal:false}}},as(off));
  await call("set_fan_push",{p_subscription:{endpoint:"https://fcm.googleapis.com/fake-journal",keys:{p256dh:"B".repeat(87),auth:"B".repeat(22)}}},a);
  const args={p_slug:"2026-12-24-soir",p_title:"Le débrief du soir",p_lead:"Un titre",p_stories:5,p_briefs:7};
  await fails(call("worker_desk_notice",args,a),"permission denied for function worker_desk_notice");
  assert.ok(await call("worker_desk_notice",args,"service")>0);
  assert.equal(await call("worker_desk_notice",args,"service"),0);
  const n=(u:string)=>q("select id from app.notifications where user_id=$1 and kind='journal'",[u]);
  assert.equal((await n(a.sub as string)).length,1);
  assert.equal((await n(off)).length,0);
  assert.ok((await call("worker_fan_outbox",{},"service")).some((x:{kind:string,payload:{slug:string}})=>x.kind==="journal"&&x.payload.slug===args.p_slug));
});

test("suivi des 17 sports, quotas, temporisation et arrêt administratif",async()=>{
  assert.equal((await q("select count(*)::int as n from app.sports_coverage"))[0].n,17);
  await q("update app.providers set status='APPROVED' where code='thesportsdb'");
  const take=(p_mode:string)=>call("worker_agenda",{p_feed:"boxing",p_mode,p_events:null,p_horizon:null},"service");
  assert.equal(await take("reserve"),true);
  assert.equal(await take("reserve"),false);
  assert.equal(await take("failed"),true);
  assert.equal((await q("select failures from app.agenda_health where feed='boxing'"))[0].failures,1);
  await q("update app.providers set status='BLOCKED' where code='thesportsdb'");
  assert.equal(await take("read"),false);
  await q("select app.sample_coverage()");
  assert.equal((await q("select jsonb_array_length(report) as n from app.coverage_history order by sample desc limit 1"))[0].n,17);
});

test("photos des cartes : duel prioritaire dans les deux sens, droits attestés, audit", async () => {
  const op = await player(), u = await player();
  await q("insert into app.staff values ($1, 'operator')", [op]);
  const f = await fixture(undefined, false, "2 days");
  const [{ home_id: h, away_id: a }] = await q("select home_id, away_id from app.fixtures where id = $1", [f.id]);
  const photo = async () => (await call("get_fixture", { p_id: f.id }, as(u))).photo;
  assert.equal(await photo(), null);
  await q("insert into app.card_photos (team_id, kind, url, caption, credit) values ($1, 'stadium', '/stades/q1.webp', 'Stade', 'Auteur · CC BY 4.0')", [h]);
  assert.equal((await photo()).kind, "stadium");
  const base = "https://abc.supabase.co/storage/v1/object/public/banners/hero/";
  const add = (x: object, who = as(op, "aal2")) => call("admin_save_card_photo", { p_team: a, p_versus: h, p_kind: "match", p_url: base + "1.jpg", p_caption: "", p_credit: "Agence X", p_rights: true, ...x }, who);
  await fails(add({}, as(u, "aal2")), "FORBIDDEN");
  await fails(add({ p_rights: false }), "INVALID_INPUT");
  await fails(add({ p_credit: "" }), "INVALID_INPUT");
  await fails(add({ p_url: "https://ailleurs.example/x.jpg" }), "INVALID_INPUT");
  const id = await add({});
  assert.equal((await photo()).kind, "match"); // enregistré depuis l'autre club, valable aussi ici
  assert.equal((await call("admin_card_photos", { p_team: h, p_versus: a }, as(op, "aal2"))).length, 1);
  await call("admin_delete_card_photo", { p_id: id }, as(op, "aal2"));
  assert.equal((await photo()).kind, "stadium");
  assert.equal((await q("select count(*)::int n from app.audit where action like 'card_photo.%' and actor = $1", [op]))[0].n, 2);
  assert.equal((await call("photo_credits", {}, as(u))).length, 1);
});

test("médias automatiques : plan, photos remplacées, vidéos, joueurs jamais prioritaires sur le stade", async () => {
  const u = await player(), op = await player();
  await q("insert into app.staff values ($1, 'operator')", [op]);
  const f = await fixture(undefined, false, "1 day");
  const [{ home_id: h }] = await q("select home_id from app.fixtures where id = $1", [f.id]);
  await fails(call("worker_media_plan", {}, as(u)), "permission denied for function worker_media_plan");
  await q("select public.worker_media_plan(5, 1)");
  assert.ok((await q("select claimed_at from app.team_media where team_id = $1", [h])).length === 1);
  const img = (n: string) => `https://abc.supabase.co/storage/v1/object/public/banners/auto/${n}.jpg`;
  const send = (photos: object[], x: object = {}) => q("select public.worker_media_team($1::jsonb) gone", [JSON.stringify({ id: h, sport: "football", outcome: "ok", photos, ...x })]);
  const star = (n: string) => ({ kind: "player", url: img(n), caption: n, credit: "Auteur · CC BY 4.0", page: "https://commons.wikimedia.org/x" });
  await send([star("a"), star("b")], { channel: "UCabcdefghijklmnopqrstuv", channel_name: "Club" });
  const media = () => call("match_media", { p_id: f.id }, as(u));
  assert.match((await media()).home_star.url, /auto\/[ab]\.jpg$/);
  assert.deepEqual((await media()).photos, []);
  assert.equal((await call("get_fixture", { p_id: f.id }, as(u))).photo.kind, "player");
  await q("insert into app.card_photos (team_id, kind, url, caption, credit, created_by) values ($1, 'player', $2, 'main', 'Agence', $3)", [h, img("main"), op]);
  await q("insert into app.card_photos (team_id, kind, url, caption, credit) values ($1, 'stadium', '/stades/q2.webp', 'Stade', 'Auteur')", [h]);
  assert.equal((await send([star("b"), star("c")]))[0].gone[0], img("a"));
  assert.equal((await media()).home_star.url, img("main")); // la photo envoyée à la main reste et passe devant
  await q("select public.worker_media_videos($1::jsonb)", [JSON.stringify([{ id: "abcdefghijk", channel: "UCabcdefghijklmnopqrstuv", title: "Résumé", at: new Date().toISOString(), kind: "resume", fixture: f.id }, { id: "abcdefghijl", channel: "UCinconnue000000000000000", title: "x", at: new Date().toISOString() }])]);
  assert.equal((await media()).videos.length, 1);
  assert.equal((await media()).videos[0].embed, true);
  const feed = await call("video_feed", {}, as(u));
  assert.deepEqual([feed.resume[0].id, feed.resume[0].fixture, feed.buts, feed.emission], ["abcdefghijk", f.id, [], []]);
  assert.deepEqual((await call("video_feed", { p_sport: "tennis" }, as(u))).resume, []);
  assert.ok((await call("list_videos", {}, as(u))).some((v: { id: string }) => v.id === "abcdefghijk"));
  await call("admin_set_channel", { p_id: "UCabcdefghijklmnopqrstuv", p_active: false }, as(op, "aal2"));
  assert.equal((await media()).videos.length, 0);
  assert.ok((await call("admin_robot", {}, as(op, "aal2"))).players >= 3);
});

test("publicité : interrupteur, paris encadrés, compteurs anonymes", async () => {
  const u = await player(), op = await player(), boss = await player();
  await q("insert into app.staff values ($1, 'operator'), ($2, 'superadmin')", [op, boss]);
  const ad = { advertiser: "Café Mbanga", title_fr: "Un café ?", title_en: "Coffee?", link: "https://exemple.cm/", placement: "home", starts_at: new Date(Date.now() - 1000).toISOString(), ends_at: new Date(Date.now() + 864e5).toISOString(), max_views: 1 };
  await fails(call("admin_save_ad", { p: { ...ad, gambling: true, licensed: true } }, as(op, "aal2")), "INVALID_INPUT"); // paris : pays obligatoires
  await fails(call("admin_save_ad", { p: { ...ad, gambling: true, target: { countries: ["CM"] } } }, as(op, "aal2")), "INVALID_INPUT"); // et licence déclarée
  await fails(call("admin_save_ad", { p: { ...ad, link: "http://exemple.cm/" } }, as(op, "aal2")), "INVALID_INPUT");
  await fails(call("admin_save_ad", { p: ad }, as(u, "aal2")), "FORBIDDEN");
  const id = await call("admin_save_ad", { p: ad }, as(op, "aal2"));
  await call("admin_switch_ads", { p_on: false }, as(boss, "aal2"));
  assert.equal(await call("pick_ad", { p_placement: "home" }, as(u)), null); // interrupteur coupé : rien
  assert.equal(await call("pick_ad", { p_placement: "sidebar" }, as(u)), null);
  await fails(call("admin_switch_ads", { p_on: true }, as(op, "aal2")), "FORBIDDEN");
  await call("admin_switch_ads", { p_on: true }, as(boss, "aal2"));
  assert.equal((await call("pick_ad", { p_placement: "home" }, as(u))).id, id);
  await q("update app.profiles set paused_until = now() + interval '1 day' where id = $1", [u]);
  assert.equal((await call("pick_ad", { p_placement: "home" }, as(u))).id, id); // annonce ordinaire : visible même en pause
  await q("update app.profiles set paused_until = null where id = $1", [u]);
  await call("ad_event", { p_id: id, p_click: false }, as(u));
  assert.equal(await call("pick_ad", { p_placement: "home" }, as(u)), null); // plafond de vues atteint
  assert.equal((await call("admin_ads", {}, as(op, "aal2"))).ads.find((x: { id: number }) => x.id === id).views, 1);
  assert.equal((await call("pick_ad", { p_placement: "sidebar" }, as(u))).advertiser, "PredVibe"); // annonce maison
});

test("émissions : annoncées 24 h avant, retirées à la fin, liens contrôlés, droits déclarés", async () => {
  const u = await player(), op = await player();
  await q("insert into app.staff values ($1, 'operator')", [op]);
  const at = (h: number) => new Date(Date.now() + h * 36e5).toISOString();
  const show = { title_fr: "Le débrief", title_en: "The debrief", platform: "youtube", video: "abcdefghijk", link: "https://www.youtube.com/watch?v=abcdefghijk", starts_at: at(-1), ends_at: at(1), rights: true };
  const save = (x: object, who = as(op, "aal2")) => call("admin_save_show", { p: { ...show, ...x } }, who);
  await fails(save({}, as(u, "aal2")), "FORBIDDEN");
  for (const x of [{ rights: false }, { link: "https://ailleurs.example/" }, { platform: "tiktok" }, { ends_at: at(20) }]) await fails(save(x), "INVALID_INPUT");
  const live = await save({});
  const soon = await save({ platform: "tiktok", video: null, link: "https://www.tiktok.com/@predvibe/live", starts_at: at(5), ends_at: at(6) });
  await save({ starts_at: at(48), ends_at: at(49) });
  assert.deepEqual((await call("live_shows", {}, as(u))).map((s: { id: number }) => s.id), [live, soon]);
  await call("admin_end_show", { p_id: live }, as(op, "aal2"));
  await call("admin_end_show", { p_id: soon }, as(op, "aal2"));
  assert.deepEqual(await call("live_shows", {}, as(u)), []);
  assert.equal((await call("admin_live_shows", {}, as(op, "aal2"))).length, 2); // terminée gardée, annulée supprimée
});

test("combiné, une seule erreur : 50, 40, 25 ou 0 % rendus ; deux erreurs, match annulé, ancien ticket, correction", async () => {
  // Résultat de chaque match : 1 gagné, 0 perdu, x annulé. Mise de 150 VC.
  const run = async (plan: string, old = false) => {
    const u = await player(), list = [];
    for (const _ of plan) list.push(await fixture({ "1N2:1": 1.5 }));
    const t = await bet(u, 150, list.map((f) => sel(f)));
    if (old) await q("update app.tickets set rescue = false where id = $1", [t.id]);
    for (const [i, f] of list.entries()) {
      if (plan[i] === "x") { await q("update app.fixtures set status = 'cancelled', result_version = 1 where id = $1", [f.id]); await q("select app.tick()"); }
      else await finish(f.id, plan[i] === "1" ? 1 : 0, plan[i] === "1" ? 0 : 1);
    }
    const [k] = await call("my_tickets", {}, as(u));
    assert.equal(await balance(u), 9850 + k.payout);
    return { u, list, t, k };
  };
  for (const [plan, back] of [["11110", 75], ["1110", 60], ["110", 37], ["10", 0], ["0", 0], ["11100", 0], ["1110x", 60], ["10xx", 0]] as const) {
    const { k, t } = await run(plan);
    assert.deepEqual([k.status, k.payout], ["lost", back], plan);
    if (plan === "11110") assert.equal(t.rescue, 75); // annoncé dès la validation
  }
  assert.equal((await run("11110", true)).k.payout, 0);
  const { u, list } = await run("11110");
  const note = (await call("my_notifications", {}, as(u))).find((x: { kind: string }) => x.kind === "result");
  assert.deepEqual([note.payload.status, note.payload.payout], ["lost", 75]);
  await finish(list[4].id, 1, 0); // le résultat est rectifié : le combiné devient gagnant, sans double versement
  const [k] = await call("my_tickets", {}, as(u));
  assert.deepEqual([k.status, k.payout], ["won", Math.floor(150 * 1.5 ** 5)]);
  assert.equal(await balance(u), 9850 + k.payout);
});

test("annonces ciblées : contexte et lieu sans accord, habitudes seulement avec accord", async () => {
  const u = await player(), op = await player(), boss = await player();
  await q("insert into app.staff values ($1, 'operator'), ($2, 'superadmin')", [op, boss]);
  await call("admin_switch_ads", { p_on: true }, as(boss, "aal2"));
  await q("update app.profiles set country = 'CM', city = 'Douala' where id = $1", [u]);
  const f = await fixture();
  const [{ home_id: h, away_id: a, name }] = await q("select f.home_id, f.away_id, t.name from app.fixtures f join app.teams t on t.id = f.home_id where f.id = $1", [f.id]);
  const base = { advertiser: "Marque", title_fr: "Titre", title_en: "Title", link: "https://exemple.cm/", placement: "match", starts_at: new Date(Date.now() - 1000).toISOString(), ends_at: new Date(Date.now() + 864e5).toISOString() };
  const save = (target: object, x = {}) => call("admin_save_ad", { p: { ...base, ...x, target } }, as(op, "aal2"));
  await fails(save({ teams: ["Équipe qui n'existe pas"] }), "INVALID_INPUT");
  await fails(save({ countries: ["ZZ"] }), "INVALID_INPUT");
  const yaounde = await save({ cities: ["Yaoundé"] }, { weight: 10 });
  const douala = await save({ countries: ["cm"], cities: [" douala "] });
  const club = await save({ teams: [name], countries: ["CM"] }, { placement: "home" });
  const pick = (placement: string, ctx = {}, who = u) => call("pick_ad", { p_placement: placement, p_context: ctx }, as(who));
  for (let i = 0; i < 5; i++) assert.equal((await pick("match")).id, douala); // Douala, jamais l'annonce de Yaoundé
  assert.equal(await pick("home"), null); // équipe ciblée, ni affichée ni suivie
  assert.deepEqual((await pick("home", { teams: [h, a] })).why, ["country", "team"]); // match de cette équipe : contexte, sans accord
  await q("insert into app.team_follows (user_id, team_id) values ($1, $2)", [u, h]);
  assert.equal(await pick("home"), null); // suivie, mais pas d'accord
  assert.equal((await call("ad_consent", {}, as(u))), null);
  await call("set_ad_consent", { p_personal: true }, as(u));
  const r = await pick("home");
  assert.deepEqual([r.id, r.personal, r.why], [club, true, ["country", "habit_team"]]);
  await call("set_ad_consent", { p_personal: false }, as(u));
  assert.equal(await pick("home"), null);
  assert.equal((await call("admin_ads", {}, as(op, "aal2"))).ads.find((x: { id: number }) => x.id === club).team_names[0], name);
  assert.ok(yaounde);
});

test("paris : 18+, pays agréés, jamais pendant une pause, masquables par le joueur", async () => {
  const u = await player(), op = await player(), boss = await player();
  await q("insert into app.staff values ($1, 'operator'), ($2, 'superadmin')", [op, boss]);
  await call("admin_switch_ads", { p_on: true }, as(boss, "aal2"));
  const ad = { advertiser: "Bookmaker", title_fr: "Pariez", title_en: "Bet", link: "https://exemple.cm/", placement: "trends", starts_at: new Date(Date.now() - 1000).toISOString(), ends_at: new Date(Date.now() + 864e5).toISOString(), gambling: true, licensed: true };
  const id = await call("admin_save_ad", { p: { ...ad, target: { countries: ["CM"] } } }, as(op, "aal2"));
  const pick = () => call("pick_ad", { p_placement: "trends" }, as(u));
  assert.deepEqual([(await pick()).id, (await pick()).gambling], [id, true]);
  await q("update app.profiles set country = 'SN' where id = $1", [u]);
  assert.equal(await pick(), null); // hors des pays ciblés
  await q("update app.profiles set country = 'CM', paused_until = now() + interval '1 day' where id = $1", [u]);
  assert.equal(await pick(), null); // pause en cours
  await q("update app.profiles set paused_until = null where id = $1", [u]);
  await call("set_hide_gambling", { p_hide: true }, as(u));
  assert.equal(await pick(), null);
  assert.equal((await call("ad_consent", {}, as(u))).hide_gambling, true);
  await call("set_hide_gambling", { p_hide: false }, as(u));
  assert.equal((await pick()).id, id);
  assert.equal((await call("ad_consent", {}, as(u))).personal, false); // masquer les paris ne vaut pas accord pour le ciblage
});

test("VibeQuiz en échelle : réponses cachées, paliers, jokers, minuteur du serveur, une partie par jour", async () => {
  const play = (u: string, a: string, c: number | null = null) => call("quiz_play", { p_action: a, p_choice: c }, as(u));
  const right = async (u: string) => (await q("select (questions -> step ->> 'answer')::int a from app.quiz_games where user_id = $1", [u]))[0].a as number;
  const climb = async (u: string, n: number) => { let s; for (let i = 0; i < n; i++) { await play(u, "next"); s = await play(u, "answer", await right(u)); } return s; };

  const u = await player("Grimpeur");
  assert.equal((await play(u, "state")).game, null);
  await fails(play(u, "next"), "QUIZ_CLOSED");
  await play(u, "start");
  const s = await play(u, "next");
  assert.deepEqual([s.game.status, s.game.seconds, s.game.question.choices.length], ["asking", 20, 4]);
  assert.ok(s.game.question.ms_left > 18000);
  assert.ok(!/"answer"|"xfr"|"cfr"/.test(JSON.stringify(s))); // la réponse ne sort jamais avant la fin
  const first = await play(u, "answer", await right(u));
  assert.deepEqual([first.game.last.correct, first.game.step, typeof first.game.last.explanation], [true, 1, "string"]);
  const won = await climb(u, 14);
  assert.deepEqual([won.game.status, won.game.points, won.leaderboard[0].points, won.leaderboard[0].me], ["won", 1000000, 1000000, true]);
  assert.equal((await q("select sum(delta)::int x from app.xp_ledger where user_id = $1 and kind = 'quiz'", [u]))[0].x, 100);
  await fails(play(u, "start"), "QUIZ_ALREADY_SUBMITTED");
  await fails(play(u, "next"), "QUIZ_CLOSED");
  const [{ d, n }] = await q("select count(distinct x ->> 'id')::int d, count(*)::int n from app.quiz_games g, jsonb_array_elements(g.questions || g.spares) x where user_id = $1", [u]);
  assert.deepEqual([d, n], [18, 18]); // aucune question en double

  // Une erreur après la question 7 ramène au palier de la 5e ; avant la 5e, rien.
  for (const [steps, points] of [[7, 1000], [3, 0], [12, 32000]]) {
    const v = await player(); await play(v, "start"); await climb(v, steps); await play(v, "next");
    const lost = await play(v, "answer", (await right(v) + 1) % 4);
    assert.deepEqual([lost.game.status, lost.game.points, lost.game.last.correct], ["lost", points, false]);
  }
  // Partir garde tout, même face à une question.
  const w = await player(); await play(w, "start"); await climb(w, 7); await play(w, "next");
  assert.deepEqual([(await play(w, "leave")).game.points], [4000]);

  // Jokers : une fois chacun. La deuxième chance absorbe une seule erreur.
  const j = await player(); await play(j, "start"); await play(j, "next");
  const fifty = await play(j, "fifty");
  assert.equal(fifty.game.question.hidden.length, 2);
  assert.ok(!fifty.game.question.hidden.includes(await right(j)));
  await fails(play(j, "fifty"), "INVALID_INPUT");
  await fails(play(j, "answer", fifty.game.question.hidden[0]), "INVALID_INPUT");
  const swapped = await play(j, "swap");
  assert.notEqual(swapped.game.question.text, fifty.game.question.text);
  assert.deepEqual(swapped.game.question.hidden, []);
  await play(j, "twice");
  const saved = await play(j, "answer", (await right(j) + 1) % 4);
  assert.deepEqual([saved.game.status, saved.game.question.hidden.length, saved.game.question.twice], ["asking", 1, false]);
  assert.equal((await play(j, "answer", await right(j))).game.step, 1);

  // Temps dépassé : perdu, même avec la bonne réponse, et même en rouvrant l'app plus tard.
  const slow = await player(); await play(slow, "start"); await play(slow, "next");
  await q("update app.quiz_games set deadline = now() - interval '10 seconds' where user_id = $1", [slow]);
  assert.equal((await play(slow, "answer", await right(slow))).game.status, "lost");
  const gone = await player(); await play(gone, "start"); await climb(gone, 5); await play(gone, "next");
  await q("update app.quiz_games set deadline = now() - interval '1 hour' where user_id = $1", [gone]);
  const back = await play(gone, "state");
  assert.deepEqual([back.game.status, back.game.points, back.game.last.picked], ["lost", 1000, null]);

  // Questions tirées des résultats : le vrai score est la bonne réponse, les trois autres sont différents.
  const [{ id: comp }] = await q("select id from app.competitions where name = 'Premier League' and sport = 'football' limit 1");
  const f = await fixture(); await finish(f.id, 0, 0);
  await q("update app.fixtures set competition_id = $2, kickoff = now() - interval '1 day' where id = $1", [f.id, comp]);
  const [{ r }] = await q("select app.quiz_results(50, '12 days', '3 hours') r");
  const mine = r.find((x: { id: string }) => x.id === "r:" + f.id);
  assert.deepEqual([mine.cfr[mine.answer], new Set(mine.cfr).size], ["0-0", 4]);
});
