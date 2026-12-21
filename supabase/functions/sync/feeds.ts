// Flux de remplacement depuis la pause API-Sports : TheSportsDB (direct et fiches),
// calendriers SportsDataverse NBA/NHL et nflverse. Aucun score inventé.
import { mapStatus, parseCsv, scorePair, type Observation, type Raw } from "./sync.ts";

const SPORT: Record<string, string> = {
  Soccer: "football", Football: "football", Basketball: "basketball", "Ice Hockey": "hockey", Ice_Hockey: "hockey",
  "American Football": "nfl", American_Football: "nfl", Handball: "handball", Rugby: "rugby", Volleyball: "volleyball",
};
export const LIVE_FEEDS = [
  { sport: "football", query: "Soccer" },
  { sport: "basketball", query: "Basketball" },
  { sport: "hockey", query: "Ice_Hockey" },
  { sport: "nfl", query: "American_Football" },
  { sport: "handball", query: "Handball" },
  { sport: "rugby", query: "Rugby" },
  { sport: "volleyball", query: "Volleyball" },
] as const;

const int = (v: unknown) => (typeof v === "number" && Number.isInteger(v) ? v : typeof v === "string" && /^\d{1,3}$/.test(v) ? Number(v) : null);
const text = (v: unknown) => (typeof v === "string" ? v.trim() : "");

export function fromSportsDbLive(e: Raw, sport: string): Observation | null {
  if (!e.idEvent || !e.strHomeTeam || !e.strAwayTeam || !e.strTimestamp) return null;
  const kickoff = new Date(/Z|[+-]\d\d:\d\d$/.test(e.strTimestamp) ? e.strTimestamp : e.strTimestamp + "Z");
  if (Number.isNaN(kickoff.getTime())) return null;
  const status = mapStatus(e, sport);
  const progress = (e.strProgress ?? "").trim();
  return {
    id: e.idEvent, kickoff: kickoff.toISOString(), home: e.strHomeTeam, away: e.strAwayTeam, status, sport,
    league: e.idLeague ?? undefined, minute: status === "live" ? (progress ? `${e.strStatus ?? ""} ${progress}`.trim() : e.strStatus) : null,
    home_logo: e.strHomeTeamBadge || null, away_logo: e.strAwayTeamBadge || null,
    ...scorePair(int(e.intHomeScore), int(e.intAwayScore)),
  };
}

export function fromSportsDbEvent(e: Raw): Observation | null {
  const sport = SPORT[e.strSport ?? ""] ?? null;
  if (!sport) return null;
  return fromSportsDbLive(e, sport);
}

function table(csv: string, required: string[], limit: number) {
  const rows = parseCsv(csv, required, limit);
  return rows;
}

const ESPN_STATUS: Record<string, string> = {
  STATUS_SCHEDULED: "scheduled", STATUS_IN_PROGRESS: "live", STATUS_HALFTIME: "live", STATUS_END_PERIOD: "live",
  STATUS_FINAL: "finished", STATUS_FULL_TIME: "finished", STATUS_POSTPONED: "postponed", STATUS_CANCELED: "cancelled",
  STATUS_CANCELLED: "cancelled", STATUS_SUSPENDED: "interrupted", STATUS_DELAYED: "scheduled",
};

export function fromEspnSchedule(row: Record<string, string>, league: string, sport: string): Observation | null {
  const id = text(row.game_id) || text(row.id);
  const home = text(row.home_display_name).replace(/^LA /, "Los Angeles "), away = text(row.away_display_name).replace(/^LA /, "Los Angeles ");
  const kickoff = new Date(text(row.start_date) || text(row.date));
  if (!/^\d+$/.test(id) || !home || !away || Number.isNaN(kickoff.getTime())) return null;
  const state = text(row.status_type_name).toUpperCase();
  const done = text(row.status_type_completed).toLowerCase() === "true" || state === "STATUS_FINAL";
  let status = ESPN_STATUS[state] ?? (done ? "finished" : "scheduled");
  const hs = int(row.home_score), as = int(row.away_score);
  if (status === "finished" && (hs === null || as === null)) status = "live";
  const scored = status === "live" || status === "finished";
  return {
    id: `${league}-${id}`, kickoff: kickoff.toISOString(), home, away, status, sport, league,
    minute: status === "live" ? text(row.status_type_short_detail) || text(row.status_display_clock) || null : null,
    ...scorePair(scored ? hs : null, scored ? as : null),
  };
}

const NHL_TEAMS: Record<string, string> = {
  ANA: "Anaheim Ducks", BOS: "Boston Bruins", BUF: "Buffalo Sabres", CAR: "Carolina Hurricanes", CBJ: "Columbus Blue Jackets",
  CGY: "Calgary Flames", CHI: "Chicago Blackhawks", COL: "Colorado Avalanche", DAL: "Dallas Stars", DET: "Detroit Red Wings",
  EDM: "Edmonton Oilers", FLA: "Florida Panthers", LAK: "Los Angeles Kings", MIN: "Minnesota Wild", MTL: "Montréal Canadiens",
  NJD: "New Jersey Devils", NSH: "Nashville Predators", NYI: "New York Islanders", NYR: "New York Rangers", OTT: "Ottawa Senators",
  PHI: "Philadelphia Flyers", PIT: "Pittsburgh Penguins", SEA: "Seattle Kraken", SJS: "San Jose Sharks", STL: "St. Louis Blues",
  TBL: "Tampa Bay Lightning", TOR: "Toronto Maple Leafs", UTA: "Utah Mammoth", VAN: "Vancouver Canucks", VGK: "Vegas Golden Knights",
  WPG: "Winnipeg Jets", WSH: "Washington Capitals",
};

export function fromNhlSchedule(row: Record<string, string>): Observation | null {
  const id = text(row.game_id), home = NHL_TEAMS[text(row.home_team_abbr)], away = NHL_TEAMS[text(row.away_team_abbr)];
  const kickoff = new Date(text(row.game_time));
  if (!/^\d+$/.test(id) || !home || !away || Number.isNaN(kickoff.getTime())) return null;
  const state = text(row.game_state).toUpperCase();
  const status = ["OFF", "FINAL"].includes(state) ? "finished" : ["LIVE", "CRIT"].includes(state) ? "live" : state === "PPD" ? "postponed" : "scheduled";
  const scored = status === "live" || status === "finished";
  return {
    id: `nhl-${id}`, kickoff: kickoff.toISOString(), home, away, status, sport: "hockey", league: "nhl", minute: null,
    ...scorePair(scored ? int(row.home_score) : null, scored ? int(row.away_score) : null),
  };
}

const NFL_TEAMS: Record<string, string> = {
  ARI: "Arizona Cardinals", ATL: "Atlanta Falcons", BAL: "Baltimore Ravens", BUF: "Buffalo Bills", CAR: "Carolina Panthers",
  CHI: "Chicago Bears", CIN: "Cincinnati Bengals", CLE: "Cleveland Browns", DAL: "Dallas Cowboys", DEN: "Denver Broncos",
  DET: "Detroit Lions", GB: "Green Bay Packers", HOU: "Houston Texans", IND: "Indianapolis Colts", JAX: "Jacksonville Jaguars",
  KC: "Kansas City Chiefs", LA: "Los Angeles Rams", LAC: "Los Angeles Chargers", LV: "Las Vegas Raiders", MIA: "Miami Dolphins",
  MIN: "Minnesota Vikings", NE: "New England Patriots", NO: "New Orleans Saints", NYG: "New York Giants", NYJ: "New York Jets",
  PHI: "Philadelphia Eagles", PIT: "Pittsburgh Steelers", SEA: "Seattle Seahawks", SF: "San Francisco 49ers", TB: "Tampa Bay Buccaneers",
  TEN: "Tennessee Titans", WAS: "Washington Commanders",
};

function nthSunday(year: number, month: number, n: number) {
  const first = new Date(Date.UTC(year, month - 1, 1));
  const day = 1 + ((7 - first.getUTCDay()) % 7) + (n - 1) * 7;
  return Date.UTC(year, month - 1, day, 7); // 2 h locales, début ou fin de l'heure d'été
}

/** nflverse publie l'heure de coup d'envoi en heure de l'Est. */
export function easternKickoff(day: string, time: string) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(day) || !/^\d{1,2}:\d{2}$/.test(time)) return null;
  const [year, month, date] = day.split("-").map(Number);
  const stamp = Date.UTC(year, month - 1, date, 12);
  const offset = stamp >= nthSunday(year, 3, 2) && stamp < nthSunday(year, 11, 1) ? "-04:00" : "-05:00";
  const kickoff = new Date(`${day}T${time.padStart(5, "0")}:00${offset}`);
  return Number.isNaN(kickoff.getTime()) ? null : kickoff.toISOString();
}

export function fromNflverse(row: Record<string, string>): Observation | null {
  if (text(row.season) !== "2026") return null;
  const id = text(row.game_id), home = NFL_TEAMS[text(row.home_team)], away = NFL_TEAMS[text(row.away_team)];
  const kickoff = easternKickoff(text(row.gameday), text(row.gametime));
  if (!id || !home || !away || !kickoff) return null;
  const hs = int(row.home_score), as = int(row.away_score);
  const status = hs !== null && as !== null ? "finished" : "scheduled";
  return { id: `nfl-${id}`, kickoff, home, away, status, sport: "nfl", league: "nfl", minute: null, ...scorePair(status === "finished" ? hs : null, status === "finished" ? as : null) };
}

export function espnRows(csv: string) {
  return table(csv, ["game_id", "start_date", "home_display_name", "away_display_name", "home_score", "away_score", "status_type_name", "status_type_completed"], 5000);
}
export function nhlRows(csv: string) {
  return table(csv, ["game_id", "game_time", "home_team_abbr", "away_team_abbr", "home_score", "away_score", "game_state"], 4000);
}
export function nflRows(csv: string) {
  return table(csv, ["game_id", "season", "gameday", "gametime", "home_team", "away_team", "home_score", "away_score"], 10000);
}

export function inWindow(kickoff: string, from: number, to: number) {
  const t = Date.parse(kickoff);
  return Number.isFinite(t) && t >= from && t <= to;
}
