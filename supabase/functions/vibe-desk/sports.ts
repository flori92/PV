// Supplementary information only. No wallet, market or settlement writes.
export const leagues = {
  boxing: [4445], athletics: [5282], cycling: [4465], golf: [4425],
  motorsport: [4370, 4407], cricket: [4460], ufc: [4443],
};
export const feeds = ["tennis", "esports", "formula1", "mma", "boxing", "athletics", "cycling", "golf", "motorsport", "cricket", "ufc"] as const;
type Feed = typeof feeds[number];
type Person = { name?: string };
type Row = {
  id?: string | number; idEvent?: string; strEvent?: string; strLeague?: string;
  strTimestamp?: string; dateEvent?: string; strTime?: string; strStatus?: string; tournament?: string; start_time?: string; event_date?: string;
  players?: { p1?: Person; p2?: Person }; player1_name?: string; player2_name?: string;
  score?: { sets?: number[]; games?: number[][] }; sets?: number[]; games?: number[][];
  opponents?: { opponent?: Person }[]; league?: Person; videogame?: Person; begin_at?: string;
  competition?: Person; circuit?: Person; date?: string; category?: string; status?: string | {short:string};
  fighters?: { first?: Person; second?: Person; red?: Person; blue?: Person };
};
const label = (x?: string) => typeof x === "string" ? x.replace(/[<>\u0000-\u001f]/g,"").trim().slice(0,100) : "";
const versus = (x?: string, y?: string) => label(x) && label(y) ? label(x) + " – " + label(y) : "";
export function normalize(feed: Feed, r: Row, live = false) {
  if (!r?.id && !r?.idEvent) return null;
  let title = "", league = "", start = "", score = "";
  switch (feed) {
    case "tennis": {
      if (!live && r.status && r.status !== "scheduled" && r.status !== "upcoming") return null;
      title = versus(r.players?.p1?.name ?? r.player1_name, r.players?.p2?.name ?? r.player2_name);
      league = label(r.tournament);
      start = r.start_time || r.event_date || "";
      const sets = r.score?.sets ?? r.sets;
      if (live && sets?.length === 2 && sets.every(x => Number.isInteger(x) && x >= 0)) {
        score = sets.join("–") + " sets";
        const games = r.score?.games ?? r.games;
        if (games?.length === 2 && Array.isArray(games[0]) && Array.isArray(games[1]) &&
          games[0].length === games[1].length && games[0].length <= 5 && games.flat().every(Number.isInteger)) {
          score += "  " + games[0].map((x,i) => x + "–" + games[1][i]).join(" / ");
        }
      }
      break;
    }
    case "esports":
      title = versus(r.opponents?.[0]?.opponent?.name, r.opponents?.[1]?.opponent?.name);
      league = [label(r.videogame?.name), label(r.league?.name)].filter(Boolean).join(" · ");
      start = r.begin_at ?? "";
      break;
    case "formula1":
      title = label(r.competition?.name);
      league = label(r.circuit?.name);
      start = r.date ?? "";
      break;
    case "mma":
      title = versus((r.fighters?.first ?? r.fighters?.red)?.name, (r.fighters?.second ?? r.fighters?.blue)?.name);
      league = label(r.category);
      start = r.date ?? "";
      break;
    default:
      if (/cancel|postpon|abandon|finished/i.test(r.strStatus ?? "")) return null;
      title = label(r.strEvent);
      league = label(r.strLeague);
      start = r.strTimestamp || (r.dateEvent ?? "") + (r.strTime ? "T" + r.strTime + "Z" : "");
      break;
  }
  if (!title || (!live && !Number.isFinite(Date.parse(start)))) return null;
  if (!live && start.length !== 10) start = new Date(start).toISOString();
  if (live) start = "";
  return { id: feed + ":" + (live ? "live:" : "") + (r.id ?? r.idEvent), title, league, start, live, score };
}
async function request(url: string, headers: Record<string,string>): Promise<Row[]> {
  const response = await fetch(url, { headers, signal: AbortSignal.timeout(9000), redirect: "error" });
  if (!response.ok) throw new Error("upstream_" + response.status);
  const json = await response.json();
  const rows = Array.isArray(json) ? json : json.data ?? json.response ?? json.schedule ?? json.events ?? (json.schedule === null || json.events === null ? [] : undefined);
  if (Object.keys(json.errors ?? {}).length || !Array.isArray(rows)) throw new Error("schema");
  return rows;
}
export function due(feed: Feed, now: Date) {
  const m = now.getUTCMinutes();
  return feed === "tennis" || (feed === "esports" ? m % 30 === 0 : m === 0 && now.getUTCHours() % 6 === 0);
}
export async function collect(feed: Feed, now: Date, key: string) {
  const api = { "x-apisports-key": key };
  const day = (i: number) => new Date(+now + i*86400000).toISOString().slice(0,10);
  let rows: Row[] = [], active: Row[] = [];
  if (feed === "tennis") {
    const tennis = (path: string) => request("https://api.livetennisapi.com/api/public/v1/" + path, { "X-API-Key": key });
    [active, rows] = await Promise.all([tennis("matches?status=live&limit=100"), tennis("fixtures?limit=100")]);
  } else if (feed === "esports") {
    rows = await request("https://api.pandascore.co/matches/upcoming?per_page=50", { Authorization: "Bearer " + key });
  } else if (feed === "formula1") {
    const year = now.getUTCFullYear();
    rows = await request("https://v1.formula-1.api-sports.io/races?season=" + year + "&type=race", api);
    if (now.getUTCMonth() >= 10) {
      rows.push(...await request("https://v1.formula-1.api-sports.io/races?season=" + (year+1) + "&type=race", api).catch(() => []));
    }
  } else if (feed in leagues) {
    for (const id of leagues[feed as keyof typeof leagues]) {
      rows.push(...await request("https://www.thesportsdb.com/api/v2/json/schedule/next/league/" + id, { "X-API-KEY": key }));
    }
  } else {
    for (let i=0; i<7; i++) rows.push(...await request("https://v1.mma.api-sports.io/fights?date=" + day(i), api));
  }
  const normalized = [...active.map(x => normalize(feed,x,true)), ...rows.map(x => normalize(feed,x))]
    .filter(x => x !== null);
  if (!normalized.length && rows.length + active.length > 0) throw new Error("no_usable_records");
  const events = normalized.filter(x => x.live || (x.start.length === 10 ? x.start >= day(0) : Date.parse(x.start) >= +now))
    .sort((a,b) => Number(b.live)-Number(a.live) || a.start.localeCompare(b.start));
  return { feed, updatedAt: now.toISOString(), events: Array.from(new Map(events.map(x => [x.id,x])).values()).slice(0,100) };
}
