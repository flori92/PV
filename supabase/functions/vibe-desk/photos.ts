// Illustrations du journal : photo déjà en base, sinon Wikipédia puis Commons. Jamais une photo de presse.
import { fold, shot, type Get, type Shot } from "../media/lib.ts";

const TRADE: Record<string, RegExp> = {
  "Football": /football|soccer/, "Basketball": /basketball/, "Tennis": /tennis/, "Cricket": /cricket/, "Sports mécaniques": /racing|formula|motorcycle|rally|driver/,
  "MMA": /mixed martial|kickbox|fighter/, "Boxe": /box/, "Rugby": /rugby/, "NFL": /american football|quarterback|nfl/, "Baseball": /baseball/, "Athlétisme": /athlet|runner|sprinter|jumper|thrower|marathon/,
  "Cyclisme": /cycl/, "Handball": /handball/, "Volleyball": /volleyball/, "Hockey sur glace": /hockey/, "Golf": /golf/, "E-sport": /esports|e sports|gamer/,
};
/** L'homonyme est le principal risque : le titre doit être ce nom et la première phrase parler de ce sport. */
export function sameSubject(name: string, sport: string, page: { title: string; extract?: string }) {
  return fold(page.title.replace(/ \(.*\)$/, "")) === fold(name) && !!TRADE[sport]?.test(fold(page.extract ?? ""));
}

export async function portrait(get: Get, name: string, sport: string): Promise<Shot | null> {
  for (const wiki of ["en", "fr"]) {
    const d = await get(`https://${wiki}.wikipedia.org/w/api.php?action=query&format=json&formatversion=2&redirects=1&prop=pageimages|extracts&piprop=name&exintro=1&explaintext=1&exsentences=1&titles=` + encodeURIComponent(name)) as
      { query?: { pages: { title: string; pageimage?: string; extract?: string }[] } };
    const p = d.query?.pages[0];
    // La première phrase française ne se compare qu'aux noms de sport communs aux deux langues.
    if (!p?.pageimage || !sameSubject(name, sport, p)) continue;
    const title = p.pageimage.replace(/_/g, " ");
    const c = await get("https://commons.wikimedia.org/w/api.php?action=query&format=json&formatversion=2&prop=imageinfo&iiprop=url|size|extmetadata|mime&iiurlwidth=960&titles=" + encodeURIComponent("File:" + title)) as
      { query?: { pages: { imageinfo?: Parameters<typeof shot>[3][] }[] } };
    const s = shot("player", p.title.replace(/ \(.*\)$/, ""), title, c.query?.pages[0]?.imageinfo?.[0]);
    if (s) return s;
  }
  return null;
}
