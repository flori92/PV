// Illustrations du journal : photo déjà en base, sinon Wikipédia puis Commons. Jamais une photo de presse.
import { core, fold, shot, type Get, type Shot } from "../media/lib.ts";

const TRADE: Record<string, RegExp> = {
  "Football": /football|soccer/, "Basketball": /basketball/, "Tennis": /tennis/, "Cricket": /cricket/, "Sports mécaniques": /racing|formula|motorcycle|rally|driver/,
  "MMA": /mixed martial|kickbox|fighter/, "Boxe": /box/, "Rugby": /rugby/, "NFL": /american football|quarterback|nfl/, "Baseball": /baseball/, "Athlétisme": /athlet|runner|sprinter|jumper|thrower|marathon/,
  "Cyclisme": /cycl/, "Handball": /handball/, "Volleyball": /volleyball/, "Hockey sur glace": /hockey/, "Golf": /golf/, "E-sport": /esports|e sports|gamer/,
};
/** L'homonyme est le principal risque : le titre doit être ce nom et la première phrase parler de ce sport. */
export function sameSubject(name: string, sport: string, page: { title: string; extract?: string }) {
  return fold(page.title.replace(/ \(.*\)$/, "")) === fold(name) && !!TRADE[sport]?.test(fold(page.extract ?? ""));
}

/** Wikimedia accepte environ 25 demandes par minute, puis répond 429 : une toutes les 2,5 s, et deux reprises après l'attente demandée. */
export function patient(load: (url: string) => Promise<Response>, pause = (ms: number) => new Promise<void>((r) => setTimeout(r, ms))): Get {
  return async (url) => {
    for (let left = 2;; left--) {
      await pause(2500);
      const r = await load(url);
      if (r.ok) return r.json();
      await r.body?.cancel();
      if (r.status !== 429 || !left) throw Error("wiki_" + r.status);
      await pause(Math.min(60, Number(r.headers.get("retry-after")) || 5) * 1000);
    }
  };
}

async function commons(get: Get, kind: Shot["kind"], caption: string, title: string) {
  const c = await get("https://commons.wikimedia.org/w/api.php?action=query&format=json&formatversion=2&prop=imageinfo&iiprop=url|size|extmetadata|mime&iiurlwidth=960&titles=" + encodeURIComponent("File:" + title)) as
    { query?: { pages: { imageinfo?: Parameters<typeof shot>[3][] }[] } };
  return shot(kind, caption, title, c.query?.pages[0]?.imageinfo?.[0]);
}

type Claims = { claims?: Record<string, { rank: string; mainsnak: { datavalue?: { value: string | { id: string } } }; qualifiers?: Record<string, unknown> }[]>; labels?: Record<string, { value: string }> };
/** Le stade actuel du club, quand la personne n'a pas de photo libre. */
export async function ground(get: Get, club: string, sport: string): Promise<Shot | null> {
  const d = await get("https://en.wikipedia.org/w/api.php?action=query&format=json&formatversion=2&redirects=1&prop=pageprops|extracts&ppprop=wikibase_item&exintro=1&explaintext=1&exsentences=1&titles=" + encodeURIComponent(club)) as
    { query?: { pages: { title: string; extract?: string; pageprops?: { wikibase_item?: string } }[] } };
  const p = d.query?.pages[0], title = core(p?.title ?? "");
  if (!p?.pageprops?.wikibase_item || !TRADE[sport]?.test(fold(p.extract ?? "")) || !/\b(club|team)\b/.test(fold(p.extract ?? "")) || !core(club).length || !core(club).every((w) => title.includes(w))) return null;
  const entity = async (id: string) => ((await get("https://www.wikidata.org/w/api.php?action=wbgetentities&format=json&props=claims|labels&languages=fr|en&ids=" + id)) as { entities: Record<string, Claims> }).entities[id];
  const first = (e: Claims, prop: string) => {
    const now = (e.claims?.[prop] ?? []).filter((c) => c.rank !== "deprecated" && !c.qualifiers?.P582); // P582 : date de fin
    return ((now.find((c) => c.rank === "preferred") ?? now.at(-1))?.mainsnak)?.datavalue?.value;
  };
  const venue = first(await entity(p.pageprops.wikibase_item), "P115");
  if (typeof venue !== "object") return null;
  const place = await entity(venue.id), image = first(place, "P18"), name = place.labels?.fr?.value ?? place.labels?.en?.value;
  return typeof image === "string" && name ? commons(get, "stadium", name + " · " + p.title, image) : null;
}

export async function portrait(get: Get, name: string, sport: string): Promise<Shot | null> {
  for (const wiki of ["en", "fr"]) {
    const d = await get(`https://${wiki}.wikipedia.org/w/api.php?action=query&format=json&formatversion=2&redirects=1&prop=pageimages|extracts&piprop=name&exintro=1&explaintext=1&exsentences=1&titles=` + encodeURIComponent(name)) as
      { query?: { pages: { title: string; pageimage?: string; extract?: string }[] } };
    const p = d.query?.pages[0];
    // La première phrase française ne se compare qu'aux noms de sport communs aux deux langues.
    if (!p?.pageimage || !sameSubject(name, sport, p)) continue;
    const s = await commons(get, "player", p.title.replace(/ \(.*\)$/, ""), p.pageimage.replace(/_/g, " "));
    if (s) return s;
  }
  return null;
}
