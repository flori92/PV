// Sources libres et sans clé : Wikidata (club, stade, effectif), Wikipédia (contrôle), Commons (photo et licence), flux YouTube.
export type Team = { id: number; name: string; label: string | null; wikidata: string | null; sport: string; venue: string | null; stadium: boolean };
export type Shot = { kind: "stadium" | "player"; caption: string; credit: string; page: string; thumb: string };
export type Get = (url: string) => Promise<unknown>;

const SPORT: Record<string, string> = {
  football: "Q2736", basketball: "Q5372", hockey: "Q41466", handball: "Q8418", volleyball: "Q1734", rugby: "Q5849", nfl: "Q41323", cricket: "Q5375", baseball: "Q5369",
};
const NOISE = new Set("fc cf sc afc ac as rc sv vfl vfb tsg fsv sk fk sd ud cd rcd ssc us ss acf bc cfc kv krc club de del the calcio futbol football futebol clube spor kulubu basket basketball handball hockey hc ev ehc volley rugby bk hk tsv bm hsg e v".split(" "));
export const fold = (s: string) =>
  s.replace(/ı/g, "i").replace(/[øØ]/g, "o").replace(/ß/g, "ss").replace(/[łŁ]/g, "l").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().replace(/[^a-z0-9]+/g, " ").trim();
// Sans les lettres isolées : « S.L. Benfica » se réduit à « benfica ».
export const core = (s: string) => fold(s).split(" ").filter((w) => w.length > 1 && !NOISE.has(w) && !/^\d+$/.test(w));

/** La page du joueur doit citer son club dès les premières phrases : écarte les transferts que Wikidata ignore encore. */
export function playsFor(intro: string, names: string[]) {
  // Première phrase seulement : la suite raconte souvent les anciens clubs. « Jr. » ne la termine pas.
  const parts = intro.split(/(?<=[\p{L}\d)]{2})\.\s+(?=\p{Lu})/u);
  let first = parts.shift() ?? "";
  while (first.length < 90 && parts.length) first += " " + parts.shift();
  const text = " " + fold(first) + " ";
  if (/ (former|retired|was an?) /.test(text.slice(0, 260))) return false;
  return names.some((n) => { const w = core(n); return w.length > 0 && w.every((x) => text.includes(" " + x + " ")); });
}

type Info = { width: number; height: number; mime: string; descriptionurl: string; thumburl?: string; url: string; extmetadata?: Record<string, { value: string }> };
const OK = /^(CC0|Public domain|CC BY(-SA)? \d)/;
const BAD = /\b(logo|map|crest|badge|kit|flag|locator|diagram|plan|model|construction|demolition|ticket|statue|signature|oval office|autograph|wedding)\b/;
/** Licence libre, auteur connu, format exploitable : sinon rien. */
export function shot(kind: Shot["kind"], caption: string, title: string, i: Info | undefined): Shot | null {
  if (!i || !["image/jpeg", "image/png", "image/webp"].includes(i.mime) || BAD.test(fold(title))) return null;
  const lic = i.extmetadata?.LicenseShortName?.value ?? "";
  const who = (i.extmetadata?.Artist?.value ?? "").replace(/<[^>]+>/g, " ").replace(/&amp;/g, "&").replace(/&[a-z#0-9]+;/g, " ").replace(/\s+/g, " ").trim().slice(0, 80);
  if (!OK.test(lic) || (lic.startsWith("CC BY") && !who)) return null;
  const ratio = i.width / i.height;
  if (kind === "stadium" ? i.width < 1000 || ratio < 1.2 || ratio > 2.8 : i.width < 300 || ratio > 1.6) return null;
  const credit = [who, lic.replace("Public domain", "domaine public"), "Wikimedia Commons"].filter(Boolean).join(" · ");
  return { kind, caption: caption.slice(0, 80), credit, page: i.descriptionurl, thumb: i.thumburl ?? i.url };
}

const file = (url: string) => decodeURIComponent(url.split("/").pop()!).replace(/_/g, " ");
const sparql = async (get: Get, q: string) =>
  ((await get("https://query.wikidata.org/sparql?format=json&query=" + encodeURIComponent(q))) as { results: { bindings: Record<string, { value: string }>[] } }).results.bindings;

async function commons(get: Get, titles: string[], width: number) {
  const out = new Map<string, Info>();
  if (!titles.length) return out;
  const d = await get("https://commons.wikimedia.org/w/api.php?action=query&format=json&formatversion=2&prop=imageinfo&iiprop=url|size|extmetadata|mime&iiurlwidth=" + width +
    "&titles=" + encodeURIComponent(titles.map((t) => "File:" + t).join("|"))) as { query?: { normalized?: { from: string; to: string }[]; pages: { title: string; imageinfo?: Info[] }[] } };
  const back = new Map((d.query?.normalized ?? []).map((n) => [n.to, n.from]));
  for (const p of d.query?.pages ?? []) if (p.imageinfo) out.set((back.get(p.title) ?? p.title).slice(5), p.imageinfo[0]);
  return out;
}

async function identify(get: Get, t: Team) {
  const sport = SPORT[t.sport];
  if (!sport) return null;
  const ids = new Set<string>();
  for (const name of new Set([t.name, t.sport === "football" ? t.name + " FC" : t.name])) {
    const d = await get("https://www.wikidata.org/w/api.php?action=wbsearchentities&format=json&language=en&type=item&limit=12&search=" + encodeURIComponent(name)) as { search?: { id: string }[] };
    d.search?.forEach((s) => ids.add(s.id));
  }
  if (!ids.size) return null;
  const rows = await sparql(get, `SELECT ?t ?l ?n WHERE { VALUES ?t { ${[...ids].map((i) => "wd:" + i).join(" ")} } ?t wdt:P641 wd:${sport}; wikibase:sitelinks ?n; rdfs:label ?l. FILTER(LANG(?l) IN ("en","mul")) FILTER NOT EXISTS { ?t wdt:P576 ?x } FILTER NOT EXISTS { ?t wdt:P569 ?b } }`);
  const want = core(t.name);
  const hit = rows.filter((r) => !/\b(women|ladies|femeni|feminin|frauen|u\d\d|youth|academy|reserves?|season)\b|\b(ii|b)$|\d{4}/.test(fold(r.l.value)) && want.every((w) => core(r.l.value).includes(w)))
    .sort((a, b) => Number(b.n.value) - Number(a.n.value))[0];
  return hit ? hit.t.value.split("/").pop()! : null;
}

export async function research(get: Get, t: Team) {
  const id = t.wikidata ?? await identify(get, t);
  if (!id) return { wikidata: null, channel: null, shots: [] as Shot[], outcome: "club introuvable" };
  const [info] = await sparql(get, `SELECT ?ch ?en ?vt WHERE { OPTIONAL { wd:${id} wdt:P2397 ?ch } OPTIONAL { ?a schema:about wd:${id}; schema:isPartOf <https://en.wikipedia.org/>; schema:name ?en }
    OPTIONAL { wd:${id} p:P115 ?s. ?s ps:P115 ?v. FILTER NOT EXISTS { ?s pq:P582 ?e } ?b schema:about ?v; schema:isPartOf <https://en.wikipedia.org/>; schema:name ?vt } } LIMIT 1`);
  const names = [t.name, t.label, info?.en?.value].filter((x): x is string => !!x), shots: Shot[] = [];

  if (!t.stadium) {
    const place = t.venue ?? info?.vt?.value;
    if (place) {
      const d = await get("https://en.wikipedia.org/w/api.php?action=query&format=json&formatversion=2&redirects=1&prop=pageimages|extracts&piprop=name&exintro=1&explaintext=1&exsentences=1&titles=" + encodeURIComponent(place)) as { query?: { pages: { title: string; pageimage?: string; extract?: string }[] } };
      const p = d.query?.pages[0];
      // Le lieu peut porter le nom d'une ville ou d'une personne : la page doit parler d'une enceinte sportive.
      if (p?.pageimage && /stadium|arena|venue|sports|ground|hall|centre|center|rink/i.test(p.extract ?? "")) {
        const title = p.pageimage.replace(/_/g, " "), s = shot("stadium", p.title.replace(/ \(.*\)$/, ""), title, (await commons(get, [title], 960)).get(title));
        if (s) shots.push(s);
      }
    }
  }

  const squad = await sparql(get, `SELECT ?en ?img ?n WHERE { ?p p:P54 ?s. ?s ps:P54 wd:${id}; pq:P580 ?start. FILTER NOT EXISTS { ?s pq:P582 ?e } FILTER(?start > "2013-01-01T00:00:00Z"^^xsd:dateTime)
    ?p wdt:P18 ?img; wikibase:sitelinks ?n; wdt:P569 ?b. FILTER(?b > "1984-01-01T00:00:00Z"^^xsd:dateTime) FILTER NOT EXISTS { ?p wdt:P570 ?d } FILTER NOT EXISTS { ?p wdt:P2032 ?w }
    ?a schema:about ?p; schema:isPartOf <https://en.wikipedia.org/>; schema:name ?en } ORDER BY DESC(?n) LIMIT 14`);
  const players = squad.map((r) => ({ page: r.en.value, name: r.en.value.replace(/ \(.*\)$/, ""), img: file(r.img.value) }))
    .filter((p, i, all) => all.findIndex((q) => q.page === p.page) === i && fold(p.img).includes(fold(p.name).split(" ").pop()!));
  if (players.length) {
    const d = await get("https://en.wikipedia.org/w/api.php?action=query&format=json&formatversion=2&prop=extracts&exintro=1&explaintext=1&exsentences=2&exlimit=max&titles=" + encodeURIComponent(players.map((p) => p.page).join("|"))) as { query?: { pages: { title: string; extract?: string }[] } };
    const intro = new Map((d.query?.pages ?? []).map((p) => [p.title, p.extract ?? ""]));
    const now = players.filter((p) => playsFor(intro.get(p.page) ?? "", names)).slice(0, 6), files = await commons(get, now.map((p) => p.img), 500);
    for (const p of now) { const s = shot("player", p.name, p.img, files.get(p.img)); if (s && shots.filter((x) => x.kind === "player").length < 3) shots.push(s); }
  }
  return { wikidata: id, channel: info?.ch?.value ?? null, shots, outcome: `${shots.filter((s) => s.kind === "player").length} joueur(s), ${shots.some((s) => s.kind === "stadium") ? "stade trouvé" : t.stadium ? "stade déjà connu" : "stade introuvable"}` };
}

const text = (s: string) => s.replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&amp;/g, "&").trim();
// Règle du produit : aucun contenu de pari, même sponsorisé.
export const betting = (s: string) => /\b(bet|bets|betting|bookmaker|casino|parlay|gambl\w*|wager\w*|sportsbook|odds|paris? sportifs?|cotes?|fanduel|draftkings|betmgm|betclic|unibet|bwin|1xbet|apuestas?|scommesse|wetten?)\b/i.test(s);
export function videos(xml: string, channel: string) {
  return [...xml.matchAll(/<entry>([\s\S]*?)<\/entry>/g)].map(([, e]) => ({
    id: e.match(/<yt:videoId>([\w-]{11})</)?.[1] ?? "", channel, title: text(e.match(/<title>([\s\S]*?)<\/title>/)?.[1] ?? "").slice(0, 200),
    at: e.match(/<published>([^<]+)</)?.[1] ?? "", short: /\/shorts\//.test(e),
  })).filter((v) => v.id && v.title && v.at && !betting(v.title));
}
