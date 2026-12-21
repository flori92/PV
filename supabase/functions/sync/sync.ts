// Calendriers et résultats : TheSportsDB, football-data.org et SportsDataverse.
// Sans dépendance : tourne sous Deno (Edge Function) et Node (tools/dev_server.ts).

export type Rpc = (fn: string, args: Record<string, unknown>) => Promise<unknown>;
export type Keys = { proFeeds?: string[]; sportsdb?: string; footballData?: string; apiFootball?: string; sportmonks?: string };
type Round = { competition: number; source: string; source_id: string; season: string; round: number; sport: string; day: string | null };
export type Raw = Record<string, string | null>;
export type Observation = { id: string; kickoff: string; home: string; away: string; status: string; home_score: number | null; away_score: number | null; minute: string | null; league?: string; sport?: string; home_logo?: string | null; away_logo?: string | null };
type CfbRow = Record<string, string>;
type SyncEvent = {
  id: string;
  home: { id: string; name: string; logo: null };
  away: { id: string; name: string; logo: null };
  venue: string | null;
  kickoff: string;
  status: string;
  home_score: number | null;
  away_score: number | null;
  season?: string;
  round?: number;
};

export const wait = (ms: number) => new Promise((f) => setTimeout(f, ms));
export const get = (url: string, headers: Record<string, string> = {}) => fetch(url, { headers, signal: AbortSignal.timeout(15000) });

// --------------------------------------------------------------- SportsDataverse (CFB)
export function parseCsv(text: string, required = ["game_id", "season", "week", "season_type", "start_date", "home_id", "home_team", "away_id", "away_team", "completed", "home_points", "away_points", "fbs_game", "status"], limit = 10000): CfbRow[] {
  const rows: string[][] = [];
  let row: string[] = [];
  let field = "";
  let quoted = false;
  for (let i = 0; i < text.length; i++) {
    const ch = text[i];
    if (quoted) {
      if (ch === '"' && text[i + 1] === '"') {
        field += '"';
        i++;
      } else if (ch === '"') quoted = false;
      else field += ch;
    } else if (ch === '"' && field === "") quoted = true;
    else if (ch === ",") {
      row.push(field);
      field = "";
    } else if (ch === "\r" || ch === "\n") {
      // Un champ cité peut contenir un saut de ligne (JSON SportsDataverse NBA).
      if (quoted) {
        field += ch;
        if (ch === "\r" && text[i + 1] === "\n") {
          field += "\n";
          i++;
        }
      } else {
        if (ch === "\r" && text[i + 1] === "\n") i++;
        row.push(field);
        if (row.some((cell) => cell !== "")) rows.push(row);
        row = [];
        field = "";
      }
    } else field += ch;
  }
  if (quoted) throw new Error("CSV SportsDataverse incomplet");
  if (field !== "" || row.length) {
    row.push(field);
    if (row.some((cell) => cell !== "")) rows.push(row);
  }
  const headers = rows.shift()?.map((header, i) => i === 0 ? header.replace(/^\uFEFF/, "") : header) ?? [];
  if (!required.every((header) => headers.includes(header)) || rows.length > limit) {
    throw new Error("Format CSV SportsDataverse invalide");
  }
  return rows.map((cells) => {
    if (cells.length !== headers.length) throw new Error("Ligne CSV SportsDataverse invalide");
    return Object.fromEntries(headers.map((header, i) => [header, cells[i]]));
  });
}

function cfbRound(row: CfbRow): number | null {
  const week = Number(row.week);
  if (!Number.isInteger(week) || week < 0 || week > 20) return null;
  return row.season_type === "postseason" ? 30 + week : week + 1;
}

export function fromSportsDataverseCfb(row: CfbRow, history = false): SyncEvent | null {
  if (row.fbs_game?.trim().toLowerCase() !== "true" || !/^\d+$/.test(row.game_id) || !/^\d+$/.test(row.home_id) || !/^\d+$/.test(row.away_id)
      || !row.home_team?.trim() || !row.away_team?.trim() || !row.season || !row.start_date) return null;
  const kickoff = new Date(row.start_date);
  if (Number.isNaN(kickoff.getTime())) return null;
  const homeScore = score(row.home_points ?? null), awayScore = score(row.away_points ?? null);
  const hasScore = homeScore !== null && awayScore !== null;
  const completed = row.completed?.trim().toLowerCase() === "true";
  const sourceStatus = row.status?.trim().toUpperCase() ?? "";
  const status = completed ? (hasScore ? "finished" : "interrupted")
    : /IN_PROGRESS|LIVE/.test(sourceStatus) ? "live"
    : /POSTPONED/.test(sourceStatus) ? "postponed"
    : /CANCEL|CANCELED/.test(sourceStatus) ? "cancelled"
    : "scheduled";
  const round = history ? cfbRound(row) : null;
  if (history && round === null) return null;
  return {
    id: `cfb-${row.game_id}`,
    home: { id: `cfb-${row.home_id}`, name: row.home_team.trim(), logo: null },
    away: { id: `cfb-${row.away_id}`, name: row.away_team.trim(), logo: null },
    venue: row.venue?.trim() || null,
    kickoff: kickoff.toISOString(),
    status,
    ...scorePair(status === "finished" || status === "live" ? homeScore : null, status === "finished" || status === "live" ? awayScore : null),
    ...(history ? { season: row.season, round: round! } : {}),
  };
}

async function sportsDataverseCfbCsv(season: string): Promise<CfbRow[]> {
  if (!/^\d{4}$/.test(season)) throw new Error("Saison SportsDataverse invalide");
  const url = `https://github.com/sportsdataverse/sportsdataverse-data/releases/download/cfb_schedules/cfb_schedules_${season}.csv.gz`;
  const res = await get(url);
  if (!res.ok) throw new Error(`SportsDataverse CFB HTTP ${res.status}`);
  const compressed = new Uint8Array(await res.arrayBuffer());
  if (!compressed.length || compressed.length > 5_000_000) throw new Error("Fichier SportsDataverse trop volumineux");
  const stream = new Blob([compressed]).stream().pipeThrough(new DecompressionStream("gzip"));
  const csv = await new Response(stream).text();
  if (csv.length > 20_000_000) throw new Error("CSV SportsDataverse trop volumineux");
  return parseCsv(csv);
}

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
  const cfbFiles = new Map<string, Promise<CfbRow[]>>();
  const cfbState: { loaded: boolean; history: Record<string, string> } = { loaded: false, history: {} };
  const loadCfb = (season: string) => {
    let rows = cfbFiles.get(season);
    if (!rows) {
      rows = (async () => {
        if (!(await rpc("worker_quota", { p_provider: "sportsdataverse", p_use: "calendar" }))) {
          throw new Error("Quota SportsDataverse épuisé");
        }
        return sportsDataverseCfbCsv(season);
      })();
      cfbFiles.set(season, rows);
    }
    return rows;
  };
  const importCfbHistory = async (round: Round) => {
    if (!cfbState.loaded) {
      const plan = (await rpc("worker_live_plan", {})) as { state?: Record<string, Record<string, string>> };
      cfbState.history = plan.state?.sportsdataverse ?? {};
      cfbState.loaded = true;
    }
    const season = String(Number(round.season) - 1);
    const marker = `cfb_history_${season}`;
    if (cfbState.history[marker]) return;
    const rows = await loadCfb(season);
    const events = rows
      .filter((row) => row.season === season && row.completed?.trim().toLowerCase() === "true")
      .map((row) => fromSportsDataverseCfb(row, true))
      .filter((event): event is SyncEvent => event !== null && event.status === "finished");
    if (!events.length) throw new Error(`Aucun résultat FBS exploitable pour la saison ${season}`);
    await rpc("worker_ingest_history", {
      p_competition: round.competition,
      p_season: season,
      p_events: events,
    });
    cfbState.history[marker] = new Date().toISOString();
  };
  for (const [index, r] of todo.entries()) {
    let pause = 3000;
    if ((failures[r.source] ?? 0) >= 3) continue; // coupe-circuit par source
    if (r.source === "sportsdataverse") {
      pause = 250;
      try {
        if (r.source_id !== "cfb_schedules" || !r.day) throw new Error("Configuration SportsDataverse CFB invalide");
        await importCfbHistory(r);
        const rows = await loadCfb(r.season);
        const events = rows
          .filter((row) => row.season === r.season && row.start_date?.slice(0, 10) === r.day)
          .map((row) => fromSportsDataverseCfb(row))
          .filter((event): event is SyncEvent => event !== null);
        await rpc("worker_ingest", { p: { competition: r.competition, season: r.season, round: r.round, events } });
        ok++;
        failures[r.source] = 0;
      } catch (err) {
        const msg = err instanceof Error ? err.message : String(err);
        await rpc("worker_error", { p_competition: r.competition, p_season: r.season, p_round: r.round, p_error: msg });
        await rpc("worker_provider_error", { p_provider: r.source, p_error: msg });
        failures[r.source] = 3;
      }
      if (index + 1 < todo.length) await wait(pause);
      continue;
    }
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
