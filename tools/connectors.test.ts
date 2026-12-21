import assert from "node:assert/strict";
import { test } from "node:test";
import { easternKickoff, fromEspnSchedule, fromNhlSchedule, fromNflverse, fromSportsDbLive } from "../supabase/functions/sync/feeds.ts";
import { fromApiFootball, fromApiSports, fromOpenLiga, fromSportmonks, runLive } from "../supabase/functions/sync/live.ts";
import { clubName, fdPause, fromSportsDataverseCfb, mapStatus, normalize, normalizeFd, parseCsv, runSync, scorePair } from "../supabase/functions/sync/sync.ts";

const cfbHeaders = ["game_id","season","week","season_type","start_date","home_id","home_team","away_id","away_team","completed","home_points","away_points","fbs_game","status","venue","notes"];
const cfbRow = (overrides: Record<string, string> = {}) => ({
  game_id: "401900001", season: "2026", week: "1", season_type: "regular", start_date: "2026-12-19T17:00:00.000Z",
  home_id: "1", home_team: "Alabama", away_id: "2", away_team: "Georgia", completed: "true",
  home_points: "35", away_points: "24", fbs_game: "true", status: "STATUS_FINAL", venue: "Stadium", notes: "",
  ...overrides,
});
const cfbCsv = (rows: Record<string, string>[]) => [cfbHeaders.join(","), ...rows.map((r) =>
  cfbHeaders.map((h) => `"${(r[h] ?? "").replaceAll('"', '""')}"`).join(","))].join("\n");
const gzip = async (text: string) => {
  const stream = new Blob([text]).stream().pipeThrough(new CompressionStream("gzip"));
  return await new Response(stream).arrayBuffer();
};

test("TheSportsDB : score absent et prolongations par sport", () => {
  for (const sport of ["football", "rugby", "handball"]) {
    for (const strStatus of ["AET", "PEN", "FT/OT"]) assert.equal(mapStatus({ strStatus }, sport), "live");
  }
  const e = { idEvent: "1", idHomeTeam: "2", idAwayTeam: "3", strHomeTeam: "A", strAwayTeam: "B", strTimestamp: "2026-12-19T12:30:00", strStatus: "NS", strPostponed: "no", intHomeScore: null, intAwayScore: "", strVenue: "" };
  assert.deepEqual([normalize(e)!.home_score, normalize(e)!.away_score, normalize(e)!.kickoff], [null, null, "2026-12-19T12:30:00.000Z"]);
  assert.equal(normalize({ ...e, strTimestamp: null }), null);
  assert.equal(mapStatus({ ...e, strStatus: "AET" }), "live");
  assert.equal(mapStatus({ ...e, strStatus: "AOT" }, "hockey"), "finished");
  assert.equal(mapStatus({ ...e, strPostponed: "yes", strStatus: "FT" }), "postponed");
});

test("connecteurs gratuits : prolongation, score inconnu, affiche incomplète", () => {
  const fd = { id: 1, utcDate: "2026-12-19T15:00:00Z", status: "FINISHED", homeTeam: { id: 1, name: "A" }, awayTeam: { id: 2, name: "B" }, score: { duration: "EXTRA_TIME", fullTime: { home: 3, away: 2 }, regularTime: { home: 2, away: 2 } } };
  assert.deepEqual([normalizeFd(fd)!.home_score, normalizeFd(fd)!.away_score], [2, 2]);
  assert.equal(normalizeFd({ ...fd, score: { duration: "PENALTY_SHOOTOUT", fullTime: { home: 5, away: 4 } } })!.home_score, null);
  assert.equal(normalizeFd({ ...fd, homeTeam: { id: null, name: null } }), null);
  assert.deepEqual([["9", "40"], ["1", "40"], ["0", "900"]].map(([l, r]) => fdPause(new Headers({ "X-Requests-Available-Minute": l, "X-RequestCounter-Reset": r }))), [300, 41000, 61000]);
  assert.equal(fdPause(new Headers()), 6500);
  assert.deepEqual(["Manchester City FC", "FC Barcelona", "Paris FC", "Paris Saint-Germain FC"].map(clubName), ["Manchester City", "Barcelona", "Paris FC", "Paris Saint-Germain"]);
  const ol = { matchID: 1, matchDateTimeUTC: "2020-12-12T14:30:00Z", matchIsFinished: false, team1: { teamName: "A" }, team2: { teamName: "B" }, matchResults: [], goals: [] };
  assert.deepEqual([fromOpenLiga(ol).status, fromOpenLiga(ol).home_score], ["live", null]); // jamais 0-0 par défaut
  assert.equal(fromOpenLiga({ ...ol, goals: [{ scoreTeam1: 0, scoreTeam2: 1 }] }).away_score, 1);
  assert.equal(fromOpenLiga({ ...ol, matchIsFinished: true }).status, "live"); // terminé sans score final : en attente
  const af = { fixture: { id: 1, date: "2026-12-19T15:00:00+00:00", status: { short: "PEN", elapsed: 120 } }, teams: { home: { name: "A" }, away: { name: "B" } }, goals: { home: 3, away: 3 }, score: { fulltime: { home: 1, away: 1 } } };
  assert.deepEqual([fromApiFootball(af).status, fromApiFootball(af).home_score], ["finished", 1]);
  const hb = { id: 1, timestamp: 1797609600, league: { id: 39 }, teams: { home: { name: "A" }, away: { name: "B" } }, scores: { home: 35, away: 34 }, status: { short: "AET" }, periods: { first: { home: 15, away: 14 }, second: { home: 14, away: 15 } } };
  assert.deepEqual([fromApiSports(hb, "handball")!.home_score, fromApiSports(hb, "handball")!.away_score, fromApiSports(hb, "hockey")!.home_score], [29, 29, 35]);
  assert.equal(fromApiSports({ ...hb, periods: undefined }, "rugby")!.status, "live");
  const nfl = { game: { id: 7, date: { timestamp: 1797556500 }, status: { short: "Q2", timer: "04:10" } }, league: { id: 1 }, teams: hb.teams, scores: { home: { total: 14 }, away: { total: 3 } } };
  assert.deepEqual([fromApiSports(nfl, "nfl")!.status, fromApiSports(nfl, "nfl")!.home_score, fromApiSports(nfl, "nfl")!.minute], ["live", 14, "Q2 04:10"]);
  const sm = { id: 1, starting_at: "2026-12-19 15:00:00", state: { developer_name: "INPLAY_2ND_HALF" }, participants: [{ id: 1, name: "A", meta: { location: "home" } }, { id: 2, name: "B", meta: { location: "away" } }], scores: [{ description: "CURRENT", score: { goals: 2, participant: "home" } }] };
  assert.deepEqual([fromSportmonks(sm)!.status, fromSportmonks(sm)!.home_score, fromSportmonks(sm)!.away_score], ["live", null, null]);
});

test("les deux scores sont acceptés ensemble, un vrai zéro est conservé", () => {
  assert.deepEqual(scorePair(0, 0), { home_score: 0, away_score: 0 });
  for (const bad of [null, undefined, "", "1", -1, 3.5, 301, NaN]) {
    assert.deepEqual(scorePair(1, bad), { home_score: null, away_score: null });
    assert.deepEqual(scorePair(bad, 1), { home_score: null, away_score: null });
  }
});

test("SportsDataverse : CSV cité, résultats FBS, métadonnées historiques", () => {
  const csv = cfbCsv([cfbRow({ venue: "Stadium, Field", notes: 'He said "go"' })]);
  const [row] = parseCsv(csv);
  assert.equal(row.venue, "Stadium, Field");
  assert.equal(row.notes, 'He said "go"');
  const broken = parseCsv(cfbCsv([cfbRow({ notes: "ligne 1\nligne 2" })]));
  assert.equal(broken[0].notes, "ligne 1\nligne 2");
  const current = fromSportsDataverseCfb(row)!;
  assert.deepEqual([current.id, current.status, current.home_score, current.away_score], ["cfb-401900001", "finished", 35, 24]);
  const historical = fromSportsDataverseCfb(cfbRow({ season_type: "postseason" }), true)!;
  assert.deepEqual([historical.season, historical.round], ["2026", 31]);
  assert.equal(fromSportsDataverseCfb(cfbRow({ fbs_game: "false" })), null);
  assert.deepEqual(
    Object.values(fromSportsDataverseCfb(cfbRow({ completed: "false", home_points: "", away_points: "", status: "STATUS_SCHEDULED" }))!)
      .filter((v) => v === null),
    [null, null],
  );
  assert.throws(() => parseCsv("game_id,start_date\n1,2026-12-19"), /Format CSV/);
});

test("SportsDataverse : charge une fois par saison et importe l'historique une fois", async (t) => {
  const history = cfbCsv([cfbRow({ season: "2025", start_date: "2025-12-19T17:00:00.000Z" })]);
  const current = cfbCsv([
    cfbRow(),
    cfbRow({ game_id: "401900002", start_date: "2026-12-20T17:00:00.000Z" }),
    cfbRow({ game_id: "401900003", fbs_game: "false" }),
  ]);
  const downloads: string[] = [];
  t.mock.method(globalThis, "fetch", async (url: string) => {
    downloads.push(url);
    return new Response(await gzip(url.includes("_2025.") ? history : current));
  });
  const ingests: { fn: string; args: Record<string, unknown> }[] = [];
  const result = await runSync(async (fn, args) => {
    if (fn === "worker_next") return [{ source: "sportsdataverse", source_id: "cfb_schedules", competition: 50, season: "2026", round: 115, sport: "nfl", day: "2026-12-19" }];
    if (fn === "worker_live_plan") return { state: { sportsdataverse: {} } };
    if (fn === "worker_quota") return true;
    if (fn === "worker_ingest_history" || fn === "worker_ingest") ingests.push({ fn, args });
    if (fn === "worker_provider_error") assert.fail(String(args.p_error));
    return 1;
  }, {});
  assert.deepEqual(result, { asked: 1, ok: 1 });
  assert.equal(downloads.length, 2);
  assert.deepEqual(ingests.map((x) => x.fn), ["worker_ingest_history", "worker_ingest"]);
  assert.equal((ingests[0].args.p_events as unknown[]).length, 1);
  assert.equal(((ingests[1].args.p as { events: unknown[] }).events).length, 1);
});

test("flux de remplacement : pas de faux 0-0, équipes reconnues, coup d'envoi NFL", () => {
  const live = fromSportsDbLive({
    idEvent: "1", idLeague: "4387", strHomeTeam: "Boston Celtics", strAwayTeam: "Miami Heat",
    strTimestamp: "2026-12-21T00:00:00", strStatus: "Q2", strProgress: "04:12", intHomeScore: "54", intAwayScore: "49",
    strPostponed: "no", strHomeTeamBadge: null, strAwayTeamBadge: null,
  }, "basketball")!;
  assert.deepEqual([live.status, live.home_score, live.minute, live.sport], ["live", 54, "Q2 04:12", "basketball"]);
  const nba = fromEspnSchedule({
    game_id: "401", start_date: "2026-12-21T00:00Z", home_display_name: "Boston Celtics", away_display_name: "Miami Heat",
    home_score: "0", away_score: "0", status_type_name: "STATUS_SCHEDULED", status_type_completed: "false", status_type_short_detail: "", status_display_clock: "",
  }, "nba", "basketball")!;
  assert.deepEqual([nba.status, nba.home_score, nba.away_score], ["scheduled", null, null]);
  const nhl = fromNhlSchedule({ game_id: "9", game_time: "2026-12-21T00:00:00Z", home_team_abbr: "BOS", away_team_abbr: "NYR", home_score: "3", away_score: "2", game_state: "OFF" })!;
  assert.deepEqual([nhl.home, nhl.away, nhl.status, nhl.home_score], ["Boston Bruins", "New York Rangers", "finished", 3]);
  assert.equal(fromNhlSchedule({ game_id: "9", game_time: "2026-12-21T00:00:00Z", home_team_abbr: "XXX", away_team_abbr: "NYR", home_score: "", away_score: "", game_state: "FUT" }), null);
  assert.equal(easternKickoff("2026-12-21", "20:15"), "2026-12-22T01:15:00.000Z");
  const nfl = fromNflverse({ game_id: "2026_15_NE_KC", season: "2026", gameday: "2026-12-21", gametime: "20:15", home_team: "KC", away_team: "NE", home_score: "", away_score: "" })!;
  assert.deepEqual([nfl.home, nfl.away, nfl.status, nfl.kickoff], ["Kansas City Chiefs", "New England Patriots", "scheduled", "2026-12-22T01:15:00.000Z"]);
});

test("un calendrier en erreur ne rafraîchit pas les marchés", async (t) => {
  const calls: string[] = [];
  t.mock.method(globalThis, "fetch", async () => Response.json({ error: "indisponible" }));
  const result = await runSync(async (fn) => {
    calls.push(fn);
    if (fn === "worker_next") return [{ source: "thesportsdb", competition: 1, season: "2026", round: 1, sport: "football" }];
    if (fn === "worker_quota") return true;
  }, {});
  assert.equal(result.ok, 0);
  assert.deepEqual(calls, ["worker_next", "worker_quota", "worker_error", "worker_provider_error", "worker_tick"]);
});

test("les résultats de la veille restent suivis après minuit, à quota constant", async (t) => {
  const dates = ["2026-12-17", "2026-12-18"];
  const requests: string[] = [];
  const state: Record<string, string> = { calendar: new Date().toISOString(), results_day: dates[1] };
  t.mock.method(globalThis, "fetch", async (url: string) => {
    requests.push(new URL(url).searchParams.get("date")!);
    return Response.json({ response: [] });
  });
  const rpc = async (fn: string, args: Record<string, unknown>) => {
    if (fn === "worker_live_plan") return { openligadb: [], live: false, results: dates, state: { "api-football": state } };
    if (fn === "worker_quota") return args.p_use === "result";
    if (fn === "worker_observe") Object.assign(state, args.p_state);
    if (fn === "worker_provider_error") assert.fail(String(args.p_error));
    return 0;
  };
  await runLive(rpc, { apiFootball: "test" });
  await runLive(rpc, { apiFootball: "test" });
  assert.deepEqual(requests, [dates[0]]);
  state.results = new Date(Date.now() - 31 * 60000).toISOString();
  await runLive(rpc, { apiFootball: "test" });
  assert.deepEqual(requests, dates);
});

test("un refus de quota au second essai empêche une nouvelle requête HTTP", async (t) => {
  let attempts = 0;
  const request = t.mock.method(globalThis, "fetch", async () => new Response(null, { status: 429 }));
  t.mock.method(globalThis, "setTimeout", (fn: () => void) => { fn(); return 0; });
  const result = await runSync(async (fn) => {
    if (fn === "worker_next") return [{ source: "thesportsdb", competition: 1, season: "2026", round: 1, sport: "football" }];
    if (fn === "worker_quota") return ++attempts === 1;
    if (fn === "worker_ingest") assert.fail("aucun calendrier attendu");
  }, {});
  assert.equal(attempts, 2);
  assert.equal(request.mock.callCount(), 1);
  assert.equal(result.ok, 0);
});
