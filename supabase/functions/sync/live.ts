// Scores en direct, cadence accélérée sur les abonnements activés. Affichage en lecture seule : aucun pronostic en cours de match.
// Chaque source est interrogée seulement pendant une fenêtre de match, dans la limite de son quota.
import { espnRows, fromEspnSchedule, fromNhlSchedule, fromNflverse, fromSportsDbEvent, fromSportsDbLive, inWindow, LIVE_FEEDS, nflRows, nhlRows } from "./feeds.ts";
import { get, type Keys, normalizeFd, type Observation, type Raw, type Rpc, scorePair, wait } from "./sync.ts";

export type { Observation };
type Plan = {
  openligadb: { league: string; season: string; group: number }[]; live: boolean; results: string[];
  sports: { code: string; host: string; sport: string; days: string[] }[];
  boards?: string[]; lookups?: { id: string; sport: string }[];
  searches?: { home: string; away: string; day: string; sport: string }[];
  catchup?: boolean; recent?: boolean;
  football?: boolean; state: Record<string, Record<string, string>>;
};

// ---- OpenLigaDB
type Olb = {
  matchID: number; matchDateTimeUTC: string; matchIsFinished: boolean; team1: { teamName: string }; team2: { teamName: string };
  matchResults: { resultTypeID: number; pointsTeam1: number; pointsTeam2: number }[]; goals: { scoreTeam1: number | null; scoreTeam2: number | null }[];
};
export function fromOpenLiga(m: Olb, now = Date.now()): Observation {
  const end = m.matchResults.find((r) => r.resultTypeID === 2);
  const goal = m.goals.at(-1);
  // Sans but ni résultat saisi, le score est inconnu : on ne suppose pas 0-0.
  const s = end ? [end.pointsTeam1, end.pointsTeam2] : goal ? [goal.scoreTeam1, goal.scoreTeam2] : [null, null];
  const started = Date.parse(m.matchDateTimeUTC) <= now;
  return {
    id: String(m.matchID), kickoff: m.matchDateTimeUTC, home: m.team1.teamName, away: m.team2.teamName,
    status: m.matchIsFinished && end ? "finished" : started ? "live" : "scheduled",
    ...scorePair(s[0], s[1]), minute: null,
  };
}

// ---- API-Football v3
type Af = {
  fixture: { id: number; date: string; status: { short: string; elapsed: number | null } }; teams: { home: { name: string; logo?: string | null }; away: { name: string; logo?: string | null } };
  goals: { home: number | null; away: number | null }; score: { fulltime: { home: number | null; away: number | null } };
};
export function fromApiFootball(f: Af): Observation {
  const s = f.fixture.status.short, done = ["FT", "AET", "PEN"].includes(s);
  const status = done ? "finished" : ["1H", "HT", "2H", "ET", "BT", "P", "LIVE"].includes(s) ? "live" : s === "PST" ? "postponed" : ["CANC", "AWD", "WO"].includes(s) ? "cancelled" : ["SUSP", "INT", "ABD"].includes(s) ? "interrupted" : "scheduled";
  const g = done ? f.score?.fulltime : f.goals; // fulltime : 90 minutes, même après prolongation
  return {
    id: String(f.fixture.id), kickoff: new Date(f.fixture.date).toISOString(), home: f.teams.home.name, away: f.teams.away.name, status,
    home_logo: f.teams.home.logo ?? null, away_logo: f.teams.away.logo ?? null,
    ...scorePair(g?.home, g?.away), minute: s === "HT" ? "MT" : f.fixture.status.elapsed == null ? null : String(f.fixture.status.elapsed),
  };
}

// ---- API-Sports v1 : basketball, handball, hockey, rugby, volley, football américain, baseball
type Side = number | null | { total?: number | null };
type As = {
  id?: number; date?: string; timestamp?: number; venue?: string | null; league: { id: number }; teams: { home: { name: string; logo?: string | null }; away: { name: string; logo?: string | null } }; scores: { home: Side; away: Side };
  status?: { short: string; timer?: string | null }; periods?: Record<string, { home: number | null; away: number | null } | string | null>;
  game?: { id: number; date: { timestamp: number }; status: { short: string; timer?: string | null }; venue?: { name?: string | null } };
};
export function fromApiSports(g: As, sport: string): Observation | null {
  const id = g.game?.id ?? g.id, ts = g.game?.date.timestamp ?? g.timestamp, st = g.game?.status ?? g.status, s = st?.short ?? "";
  if (!id || !ts || !g.teams?.home?.name || !g.teams?.away?.name) return null;
  const total = (x: Side) => (typeof x === "number" ? x : x?.total ?? null);
  let home = total(g.scores?.home), away = total(g.scores?.away);
  const extra = ["AOT", "AET", "AP", "APT", "AW"].includes(s) && s !== "AW";
  let status = s === "FT" || extra ? "finished" : ["NS", "TBD", ""].includes(s) ? "scheduled" : ["POST", "PST"].includes(s) ? "postponed" : ["CANC", "AW", "AWD", "WO"].includes(s) ? "cancelled" : ["SUSP", "INTR", "INT", "ABD"].includes(s) ? "interrupted" : "live";
  // Handball et rugby : le marché porte sur le temps réglementaire. Après prolongation, on additionne les deux mi-temps.
  if (extra && (sport === "handball" || sport === "rugby")) {
    const half = (k: string) => g.periods?.[k] as { home: number | null; away: number | null } | undefined;
    const sum = (x: "home" | "away") => { const a = half("first")?.[x], b = half("second")?.[x]; return a == null || b == null ? null : a + b; };
    home = sum("home"); away = sum("away");
    if (home === null || away === null) status = "live"; // sans détail, pas de règlement automatique
  }
  return {
    id: String(id), kickoff: new Date(ts * 1000).toISOString(), home: g.teams.home.name, away: g.teams.away.name, status, ...scorePair(home, away),
    minute: status === "live" ? (s === "HT" ? "MT" : st?.timer ? `${s} ${st.timer}` : s) : null, league: String(g.league.id),
    home_logo: g.teams.home.logo ?? null, away_logo: g.teams.away.logo ?? null,
  };
}

// ---- Sportmonks v3
type Sm = {
  id: number; starting_at: string; state?: { developer_name?: string }; participants?: { id: number; name: string; meta?: { location?: string } }[];
  scores?: { description: string; score: { goals: number; participant: string } }[];
};
export function fromSportmonks(f: Sm): Observation | null {
  const side = (l: string) => f.participants?.find((p) => p.meta?.location === l)?.name;
  const home = side("home"), away = side("away"), state = f.state?.developer_name ?? "";
  if (!home || !away || !f.starting_at) return null;
  const goals = (l: string) => f.scores?.find((s) => s.description === "CURRENT" && s.score.participant === l)?.score.goals ?? null;
  return {
    id: String(f.id), kickoff: new Date(f.starting_at.replace(" ", "T") + "Z").toISOString(), home, away,
    status: state === "FT" ? "finished" : state.startsWith("INPLAY") || state === "HT" ? "live" : "scheduled",
    ...scorePair(goals("home"), goals("away")), minute: state === "HT" ? "MT" : null,
  };
}

export async function runLive(rpc: Rpc, keys: Keys) {
  const plan = (await rpc("worker_live_plan", {})) as Plan;
  const out: Record<string, number> = {};
  const age = (p: string, k: string) => {
    const stamp = Date.parse(plan.state?.[p]?.[k] ?? "");
    return Number.isFinite(stamp) ? Date.now() - stamp : Infinity;
  };
  const quota = (p: string, use: string) => rpc("worker_quota", { p_provider: p, p_use: use }) as Promise<boolean>;
  const guard = async (p: string, f: () => Promise<void>) => {
    try { await f(); } catch (e) { await rpc("worker_provider_error", { p_provider: p, p_error: e instanceof Error ? e.message : String(e) }); }
  };
  const json = async (url: string, headers = {}) => {
    const r = await get(url, headers);
    if (!r.ok) throw new Error(`HTTP ${r.status}`);
    return r.json();
  };
  const send = async (p: string, events: (Observation | null)[], state: Record<string, string>) => {
    out[p] = (out[p] ?? 0) + ((await rpc("worker_observe", { p_provider: p, p_events: events.filter((e) => e), p_state: state })) as number);
  };

  for (const l of plan.openligadb) await guard("openligadb", async () => {
    // La DEL n'aligne pas toujours ses journées sur celles de TheSportsDB : on lit la saison.
    const seasonFeed = l.league === "del";
    const key = seasonFeed ? `${l.league}/${l.season}` : `${l.league}/${l.season}/${l.group}`;
    if (!(await quota("openligadb", "live"))) return;
    if (!seasonFeed) {
      const changed = String(await json(`https://api.openligadb.de/getlastchangedate/${key}`));
      if (plan.state.openligadb?.[key] === changed && age("openligadb", `full:${key}`) < 120_000) return;
      if (!(await quota("openligadb", "live"))) return;
      const m = (await json(`https://api.openligadb.de/getmatchdata/${key}`)) as Olb[];
      await send("openligadb", m.map((x) => fromOpenLiga(x)), { [key]: changed, [`full:${key}`]: new Date().toISOString() });
      return;
    }
    if (age("openligadb", `full:${key}`) < 120_000) return;
    const m = (await json(`https://api.openligadb.de/getmatchdata/${key}`)) as Olb[];
    await send("openligadb", m.map((x) => ({ ...fromOpenLiga(x), sport: "hockey", league: "del" })), { [`full:${key}`]: new Date().toISOString() });
  });

  if (keys.sportmonks && plan.live) await guard("sportmonks", async () => {
    if (!(await quota("sportmonks", "live"))) return;
    const d = await json(`https://api.sportmonks.com/v3/football/livescores/inplay?include=participants;scores;state`, { Authorization: keys.sportmonks! });
    await send("sportmonks", ((d.data ?? []) as Sm[]).map(fromSportmonks), {});
  });

  if (keys.apiFootball) await guard("api-football", async () => {
    const h = { "x-apisports-key": keys.apiFootball! };
    const read = async (q: string) => {
      const d = await json(`https://v3.football.api-sports.io/fixtures?${q}`, h);
      const err = Object.values(d.errors ?? {});
      if (err.length) throw new Error(String(err[0]));
      return (d.response as Af[]).map(fromApiFootball);
    };
    if (plan.live && age("api-football", "live") >= (keys.proFeeds?.includes("api-football") ? 55_000 : 295_000) && (await quota("api-football", "live"))) await send("api-football", await read("live=all"), { live: new Date().toISOString() });
    // La veille : relier les matchs du lendemain à froid, pour un direct sans surprise.
    if (age("api-football", "calendar") >= 72_000_000 && (await quota("api-football", "calendar"))) {
      const tomorrow = new Date(Date.now() + 86_400_000).toISOString();
      await send("api-football", await read(`date=${tomorrow.slice(0, 10)}`), { calendar: new Date().toISOString() });
    }
    // Les matchs finis quittent « live=all » : un relevé du jour au plus toutes les 30 minutes tant qu'un résultat manque.
    // À cheval sur minuit, alterner les deux dates sans augmenter la fréquence.
    const previous = plan.state["api-football"]?.results_day;
    const day = plan.results.find((date) => date !== previous) ?? plan.results[0];
    if (day && age("api-football", "results") >= 1_800_000 && (await quota("api-football", "result"))) {
      await send("api-football", await read(`date=${day}`), { results: new Date().toISOString(), results_day: day });
    }
  });

  // Un appel par jour et par sport renvoie tous les championnats. Veille (résultats), jour et lendemain une fois par jour ; en cours de match, toutes les 10 minutes.
  if (keys.apiFootball) for (const p of plan.sports ?? []) await guard(p.code, async () => {
    const read = async (day: string) => {
      const d = await json(`https://${p.host}/games?date=${day}`, { "x-apisports-key": keys.apiFootball! });
      const err = Object.values(d.errors ?? {});
      if (err.length) throw new Error(String(err[0]));
      return (d.response as As[]).map((g) => fromApiSports(g, p.sport));
    };
    const iso = (d: number) => new Date(Date.now() + d * 86_400_000).toISOString().slice(0, 10);
    const now = () => new Date().toISOString();
    if (age(p.code, "calendar") >= 43_200_000) {
      for (const d of [0, 1, -1]) if (await quota(p.code, "calendar")) await send(p.code, await read(iso(d)), d === -1 ? { calendar: now() } : {});
    } else if (p.days.length && age(p.code, "live") >= (keys.proFeeds?.includes(p.code) ? 55_000 : 590_000)) {
      for (const day of p.days.slice(-2)) if (await quota(p.code, "live")) await send(p.code, await read(day), { live: now() });
    }
  });

  const sdb = keys.sportsdb || "123";
  const boards = new Set(plan.boards ?? []);
  for (const feed of LIVE_FEEDS) {
    if (!boards.has(feed.sport)) continue;
    await guard("thesportsdb", async () => {
      if (!(await quota("thesportsdb", "live"))) return;
      const body = await json(`https://www.thesportsdb.com/api/v1/json/${sdb}/livescore.php?s=${feed.query}`) as { livescore?: Raw[] | null };
      const rows = body.livescore ?? [];
      await send("thesportsdb", rows.map((row) => fromSportsDbLive(row, feed.sport)), { [`live:${feed.sport}`]: new Date().toISOString() });
    });
    await wait(400);
  }

  let recovered = 0;
  for (const item of plan.lookups ?? []) {
    if (recovered >= 3) break;
    const tried = Date.parse(plan.state.thesportsdb?.[`lookup:${item.id}`] ?? "");
    if (Number.isFinite(tried) && Date.now() - tried < 6 * 3_600_000) continue;
    recovered++;
    await guard("thesportsdb", async () => {
      if (!(await quota("thesportsdb", "result"))) return;
      const body = await json(`https://www.thesportsdb.com/api/v1/json/${sdb}/lookupevent.php?id=${encodeURIComponent(item.id)}`) as { events?: Raw[] | null };
      const event = body.events?.[0] ? fromSportsDbEvent(body.events[0]) : null;
      await send("thesportsdb", event ? [event] : [], { [`lookup:${item.id}`]: new Date().toISOString() });
    });
    await wait(1200);
  }

  // Les matchs ajoutés par une autre source n'ont pas d'identifiant TheSportsDB : on les retrouve par affiche et date.
  for (const item of plan.searches ?? []) {
    if (recovered >= 4) break;
    const key = `search:${item.day}:${item.home}:${item.away}`;
    const tried = Date.parse(plan.state.thesportsdb?.[key] ?? "");
    if (Number.isFinite(tried) && Date.now() - tried < 6 * 3_600_000) continue;
    recovered++;
    await guard("thesportsdb", async () => {
      if (!(await quota("thesportsdb", "result"))) return;
      const q = encodeURIComponent(`${item.home} vs ${item.away}`.replaceAll(" ", "_"));
      const body = await json(`https://www.thesportsdb.com/api/v1/json/${sdb}/searchevents.php?e=${q}&d=${item.day}`) as { event?: Raw[] | null };
      const event = (body.event ?? []).map(fromSportsDbEvent).find((e) => e && e.kickoff.slice(0, 10) === item.day) ?? null;
      await send("thesportsdb", event ? [event] : [], { [key]: new Date().toISOString() });
    });
    await wait(1200);
  }

  if (keys.footballData && plan.football) await guard("football-data", async () => {
    if (age("football-data", "live") < 110_000 || !(await quota("football-data", "live"))) return;
    const day = new Date().toISOString().slice(0, 10);
    const yesterday = new Date(Date.now() - 86_400_000).toISOString().slice(0, 10);
    const body = await json(`https://api.football-data.org/v4/matches?dateFrom=${yesterday}&dateTo=${day}`, { "X-Auth-Token": keys.footballData! }) as { matches?: Parameters<typeof normalizeFd>[0][] };
    const events = (body.matches ?? []).map(normalizeFd).filter((e) => e !== null).map((e) => ({
      id: e!.id, kickoff: e!.kickoff, home: e!.home.name, away: e!.away.name, status: e!.status,
      home_score: e!.home_score, away_score: e!.away_score, minute: null, sport: "football",
      home_logo: e!.home.logo, away_logo: e!.away.logo,
    }));
    await send("football-data", events, { live: new Date().toISOString() });
  });

  const pull = async (provider: string, key: string, url: string, read: (csv: string) => Observation[], gap: number, use: string) => {
    if (age(provider, key) < gap) return;
    await guard(provider, async () => {
      if (!(await quota(provider, use))) return;
      const res = await get(url);
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const csv = await res.text();
      if (csv.length > 12_000_000) throw new Error("Fichier trop volumineux");
      await send(provider, read(csv), { [key]: new Date().toISOString() });
    });
  };
  const horizon = (daysBack: number, daysForward: number) => {
    const from = Date.now() - daysBack * 86_400_000, to = Date.now() + daysForward * 86_400_000;
    return (rows: Observation[]) => rows.filter((row) => inWindow(row.kickoff, from, to));
  };
  const files = [
    ["sportsdataverse", "nba", "https://github.com/sportsdataverse/sportsdataverse-data/releases/download/espn_nba_schedules/nba_schedule_2027.csv",
      (csv: string) => espnRows(csv).map((row) => fromEspnSchedule(row, "nba", "basketball")).filter((e): e is Observation => e !== null)],
    ["sportsdataverse", "nhl", "https://github.com/sportsdataverse/sportsdataverse-data/releases/download/nhl_schedules/nhl_schedule_2027.csv",
      (csv: string) => nhlRows(csv).map(fromNhlSchedule).filter((e): e is Observation => e !== null)],
    ["nflverse", "nfl", "https://github.com/nflverse/nflverse-data/releases/download/schedules/games.csv",
      (csv: string) => nflRows(csv).map(fromNflverse).filter((e): e is Observation => e !== null)],
  ] as const;
  if (plan.catchup) for (const [provider, key, url, read] of files) {
    await pull(provider, `${key}:catchup`, url, (csv) => horizon(12, 16)(read(csv)), 6 * 3_600_000, "calendar");
  }
  if (plan.recent) for (const [provider, key, url, read] of files) {
    await pull(provider, `${key}:recent`, url, (csv) => horizon(3, 2)(read(csv)), 15 * 60_000, "result");
  }

  await rpc("worker_tick", {});
  return out;
}

/** Essai des clés, sans rien écrire en base : statut HTTP, débit restant et un exemple normalisé par source configurée. */
export async function checkKeys(keys: Keys) {
  const out: Record<string, unknown> = {};
  const probe = async (name: string, url: string, headers: Record<string, string>, pick: (b: never) => unknown) => {
    try {
      const r = await get(url, headers);
      const b = await r.json().catch(() => null);
      out[name] = { http: r.status, left: r.headers.get("x-requests-available-minute") ?? r.headers.get("x-ratelimit-requests-remaining"), ...(r.ok ? { sample: pick(b as never) } : { message: b?.message }) };
    } catch (e) { out[name] = { error: e instanceof Error ? e.message : String(e) }; }
  };
  if (keys.footballData) await probe("football-data", "https://api.football-data.org/v4/competitions/PL/matches?season=2026&matchday=16", { "X-Auth-Token": keys.footballData },
    (b: { matches: Parameters<typeof normalizeFd>[0][] }) => ({ n: b.matches.length, first: normalizeFd(b.matches[0]) }));
  if (keys.apiFootball) await probe("api-football", "https://v3.football.api-sports.io/fixtures?live=all", { "x-apisports-key": keys.apiFootball },
    (b: { errors: unknown; response: Af[] }) => ({ errors: b.errors, n: b.response.length, first: b.response[0] && fromApiFootball(b.response[0]) }));
  if (keys.sportmonks) await probe("sportmonks", "https://api.sportmonks.com/v3/football/livescores/inplay?include=participants;scores;state", { Authorization: keys.sportmonks },
    (b: { data?: Sm[] }) => ({ n: b.data?.length ?? 0, first: b.data?.[0] && fromSportmonks(b.data[0]) }));
  return out;
}
