// Calendriers et résultats : TheSportsDB et football-data.org.
// Sans dépendance : tourne sous Deno (Edge Function) et Node (tools/dev_server.ts).

export type Rpc = (fn: string, args: Record<string, unknown>) => Promise<unknown>;
export type Keys = { sportsdb?: string; footballData?: string; apiFootball?: string; sportmonks?: string };
type Round = { competition: number; source: string; source_id: string; season: string; round: number; sport: string; day: string | null };
type Raw = Record<string, string | null>;

export const wait = (ms: number) => new Promise((f) => setTimeout(f, ms));
export const get = (url: string, headers: Record<string, string> = {}) => fetch(url, { headers, signal: AbortSignal.timeout(15000) });

// ---------------------------------------------------------------- TheSportsDB
export function mapStatus(e: Raw, sport = "football"): string {
  if (e.strPostponed === "yes") return "postponed";
  const s = (e.strStatus ?? "").trim().toUpperCase();
  if (["", "NS", "TBD", "NOT STARTED"].includes(s)) return "scheduled";
  if (["FT", "MATCH FINISHED"].includes(s)) return "finished";
  if (["PST", "POST", "POSTPONED"].includes(s)) return "postponed";
  if (["CANC", "CANCELLED", "AWD", "WO"].includes(s)) return "cancelled";
  if (["ABD", "INT", "SUSP", "ABANDONED", "INTERRUPTED", "SUSPENDED"].includes(s)) return "interrupted";
  // Seuls les sports avec marché vainqueur à deux issues incluent la prolongation.
  if (["basketball", "hockey", "volleyball", "nfl", "baseball", "cricket", "afl", "netball", "fighting", "esports", "snooker", "darts", "tennis", "table_tennis", "badminton"].includes(sport) &&
      ["AOT", "AP", "AET", "PEN", "FT/OT", "AFTER OVER TIME"].includes(s)) return "finished";
  // AET et PEN compris : le score inclut la prolongation, donc jamais de règlement automatique.
  return "live";
}
const score = (v: string | null) => (v !== null && /^\d{1,3}$/.test(v) ? Number(v) : null);

// Une paire indivisible évite de combiner le score d'une équipe avec une ancienne
// observation de l'autre. Les bornes sont celles de la table app.fixtures.
export function scorePair(home: unknown, away: unknown) {
  const valid = (x: unknown): x is number => typeof x === "number" && Number.isInteger(x) && x >= 0 && x <= 300;
  return valid(home) && valid(away)
    ? { home_score: home, away_score: away }
    : { home_score: null, away_score: null };
}

const badge = (u?: string | null) => (u ? `${u}/small` : null); // vignette de 250 px

export function normalize(e: Raw, sport = "football") {
  if (!e.idEvent || !e.idHomeTeam || !e.idAwayTeam || !e.strTimestamp) return null;
  const kickoff = new Date(/Z|[+-]\d\d:\d\d$/.test(e.strTimestamp) ? e.strTimestamp : e.strTimestamp + "Z");
  if (Number.isNaN(kickoff.getTime())) return null;
  return {
    id: e.idEvent,
    home: { id: e.idHomeTeam, name: e.strHomeTeam, logo: badge(e.strHomeTeamBadge) },
    away: { id: e.idAwayTeam, name: e.strAwayTeam, logo: badge(e.strAwayTeamBadge) },
    venue: e.strVenue || null,
    kickoff: kickoff.toISOString(),
    status: mapStatus(e, sport),
    ...scorePair(score(e.intHomeScore), score(e.intAwayScore)),
  };
}

// ---------------------------------------------------------------- football-data.org v4
const FD: Record<string, string> = {
  SCHEDULED: "scheduled", TIMED: "scheduled", IN_PLAY: "live", PAUSED: "live", EXTRA_TIME: "live", PENALTY_SHOOTOUT: "live",
  FINISHED: "finished", SUSPENDED: "interrupted", POSTPONED: "postponed", CANCELLED: "cancelled", AWARDED: "cancelled",
};
type Pair = { home: number | null; away: number | null } | null | undefined;
type FdMatch = {
  id: number; utcDate: string; status: string; venue?: string | null;
  homeTeam: { id: number | null; name: string | null; shortName?: string | null; crest?: string | null }; awayTeam: { id: number | null; name: string | null; shortName?: string | null; crest?: string | null };
  score: { duration?: string; fullTime?: Pair; regularTime?: Pair };
};
/** Nom complet sans sigle : les formes courtes (« Man City », « PSG ») ne se rapprochent pas des autres sources. */
export function clubName(n: string) {
  const s = n.replace(/^(FC|AFC|CF) |( (FC|AFC|CF))$/g, "").trim();
  return s === "Paris" ? n : s; // Paris FC n'est pas le PSG
}
export function normalizeFd(m: FdMatch) {
  if (!m.homeTeam?.id || !m.awayTeam?.id || !m.utcDate || !Number.isFinite(Date.parse(m.utcDate))) return null;
  // Après prolongation, seul le score du temps réglementaire compte ; absent, on ne règle pas.
  const regular = !m.score?.duration || m.score.duration === "REGULAR";
  const s = regular ? m.score?.fullTime : m.score?.regularTime;
  const status = FD[m.status] ?? "scheduled";
  return {
    id: String(m.id),
    home: { id: String(m.homeTeam.id), name: clubName(m.homeTeam.name ?? m.homeTeam.shortName ?? "?"), logo: m.homeTeam.crest ?? null },
    away: { id: String(m.awayTeam.id), name: clubName(m.awayTeam.name ?? m.awayTeam.shortName ?? "?"), logo: m.awayTeam.crest ?? null },
    venue: m.venue ?? null, kickoff: new Date(m.utcDate).toISOString(), status,
    ...scorePair(s?.home, s?.away),
  };
}

/** Attente dictée par football-data.org : compteur restant de la minute et secondes avant remise à zéro. */
export function fdPause(h: Headers): number {
  const left = Number(h.get("x-requests-available-minute") ?? NaN), reset = Number(h.get("x-requestcounter-reset") ?? NaN);
  if (Number.isNaN(left)) return 6500; // en-tête absent : 10 appels par minute
  return left > 1 ? 300 : (Math.min(60, Number.isNaN(reset) ? 60 : reset) + 1) * 1000;
}

export async function runSync(rpc: Rpc, keys: Keys, limit = 15) {
  const todo = (await rpc("worker_next", { p_limit: limit })) as Round[];
  let ok = 0;
  const failures: Record<string, number> = {};
  for (const [index, r] of todo.entries()) {
    let pause = 3000;
    if ((failures[r.source] ?? 0) >= 3) continue; // coupe-circuit par source
    const fd = r.source === "football-data";
    try {
      if (fd && !keys.footballData) throw new Error("Clé football-data.org absente");
      if (!(await rpc("worker_quota", { p_provider: r.source, p_use: "calendar" }))) { failures[r.source] = 3; continue; }
      const url = fd
        ? `https://api.football-data.org/v4/competitions/${r.source_id}/matches?season=${r.season.slice(0, 4)}&matchday=${r.round}`
        : `https://www.thesportsdb.com/api/v1/json/${keys.sportsdb || "123"}/` + (r.day
          ? `eventsday.php?d=${r.day.slice(0, 10)}&l=${r.source_id}`
          : `eventsround.php?id=${r.source_id}&r=${r.round}&s=${r.season}`);
      const headers = fd ? { "X-Auth-Token": keys.footballData! } : {};
      let res = await get(url, headers);
      if (res.status === 429) {
        await wait(Math.min(30, Math.max(10, Number(res.headers.get("retry-after")) || 0)) * 1000);
        if (!(await rpc("worker_quota", { p_provider: r.source, p_use: "calendar" }))) {
          failures[r.source] = 3;
          continue;
        }
        res = await get(url, headers);
        // Quota toujours dépassé : on laisse cette source, la file reprendra au prochain cycle.
        if (res.status === 429) failures[r.source] = 3;
      }
      if (fd) pause = fdPause(res.headers);
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const body = await res.json();
      const rows = fd ? body.matches : body.events;
      // TheSportsDB peut indiquer explicitement une journée vide par events: null.
      if (body.error || (!Array.isArray(rows) && (fd || rows !== null))) throw new Error("Calendrier invalide");
      const events = (fd ? rows.map(normalizeFd) : (rows ?? []).map((e: Raw) => normalize(e, r.sport))).filter((e: unknown) => e !== null);
      if (rows?.length && !events.length) throw new Error("Aucune rencontre exploitable");
      await rpc("worker_ingest", { p: { competition: r.competition, season: r.season, round: r.round, events } });
      ok++;
      failures[r.source] = 0;
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      await rpc("worker_error", { p_competition: r.competition, p_season: r.season, p_round: r.round, p_error: msg });
      await rpc("worker_provider_error", { p_provider: r.source, p_error: msg });
      failures[r.source] = (failures[r.source] ?? 0) + 1;
    }
    if (index + 1 < todo.length) await wait(pause);
  }
  await rpc("worker_tick", {});
  return { asked: todo.length, ok };
}
