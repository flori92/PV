import assert from "node:assert/strict";
import test from "node:test";
import { betting, kindOf, matchOf, playsFor, shot, videos } from "../supabase/functions/media/lib.ts";

test("un joueur parti n'illustre plus son ancien club", () => {
  const marner = "Mitchell Marner (born May 5, 1997) is a Canadian professional ice hockey player who is a right winger for the Vegas Golden Knights of the National Hockey League (NHL). Marner was drafted by the Toronto Maple Leafs.";
  assert.equal(playsFor(marner, ["Toronto Maple Leafs"]), false);
  assert.equal(playsFor(marner, ["Vegas Golden Knights"]), true);
  assert.equal(playsFor("Ronald Holland Jr. (born 2005) is an American basketball player for the Detroit Pistons of the NBA.", ["Detroit Pistons"]), true);
  assert.equal(playsFor("Enzo Barrenechea (born 2001) is an Argentine professional footballer who plays as a midfielder for Primeira Liga club Benfica.", ["Sport Lisboa e Benfica", "S.L. Benfica"]), true);
  assert.equal(playsFor("Blake Griffin is an American former professional basketball player, last for the Boston Celtics.", ["Boston Celtics"]), false);
});

test("photo : licence libre et auteur exigés, cadrage selon l'usage", () => {
  const i = (lic: string, x = {}) => ({ width: 1600, height: 900, mime: "image/jpeg", descriptionurl: "https://c/x", url: "https://c/x.jpg", extmetadata: { LicenseShortName: { value: lic }, Artist: { value: "<a>Awa</a>" } }, ...x });
  assert.equal(shot("stadium", "Anfield", "Anfield.jpg", i("CC BY-SA 4.0"))?.credit, "Awa · CC BY-SA 4.0 · Wikimedia Commons");
  for (const l of ["CC BY-NC 4.0", "Copyrighted", ""]) assert.equal(shot("stadium", "x", "x.jpg", i(l)), null);
  assert.equal(shot("stadium", "x", "x.jpg", i("CC0", { width: 700 })), null);
  assert.equal(shot("stadium", "x", "Club logo.jpg", i("CC0")), null);
});

test("vidéos : lecture du flux, contenus de pari écartés", () => {
  const e = (id: string, t: string, s = "watch?v=") => `<entry><yt:videoId>${id}</yt:videoId><title>${t}</title><link href="https://www.youtube.com/${s}${id}"/><published>2026-12-21T10:00:00+00:00</published></entry>`;
  const l = videos(e("abcdefghijk", "Lens &amp; Lille") + e("abcdefghijl", "Best odds today") + e("abcdefghijm", "But", "shorts/"), "UC1");
  assert.deepEqual(l.map((v) => [v.title, v.short]), [["Lens & Lille", false], ["But", true]]);
  assert.equal(betting("Paris Saint-Germain – Bastia"), false);
});

test("rubriques du jour : titres réels relevés le 21/12/2026", () => {
  const at = "2026-12-21T08:00:00Z";
  for (const [kind, titles] of Object.entries({
    resume: ["RC DEPORTIVO 0 - 3 REAL MADRID | RESUMEN LALIGA EA SPORTS", "Wild 5-Goal Battle! | FC AUGSBURG - SC PADERBORN | Highlights | Matchday 14 – Bundesliga 2026/27", "Le résumé de Arsenal / Man. United - Premier League 2026-27 (J16)", "MILAN-COMO 1-1 | EXTENDED HIGHLIGHTS | SERIE A 2026/27", "NBA's Nightly Recap | December 20, 2026", "🎥 ملخص مباراة #الشباب والانفاق"],
    buts: ["ALL The Weekend's Goals From Matchweek 16 | 2026/27 Premier League Highlights", "NBA's Top 10 Plays of the Night | December 20, 2026", "AKLIOUCHE, GOUIRI, NDJANTOU : les plus BEAUX BUTS des 32es de Coupe de France !", "BEST Goals Conference League Goals Scored In Matchday 6 | Highlights", "TOP Essais de la J12 – TOP 14 – Saison 2026-2027"],
    emission: ["GETAFE CF vs LEVANTE UD | RUEDA DE PRENSA", "FRANCE ARE CHAMPIONS 🏆🌟 | Women's EHF EURO 2026 | The Spin: Podcast", "Arsenal Defeats United, Real Madrid KEEP WINNING | Golazo Matchday FULL SHOW", "TOP 14 - Pauline rembobine la 12e journée"],
    autre: ["Spurs U18 vs Chelsea U18 | HIGHLIGHTS | U18 PL | 2026-27", "Arsenal Fans Had NO IDEA What Was Coming... | Arsenal v Man Utd 2023/24", "Nadal vs Ferrer | Classic Match | Roland-Garros 2013", "Who Is the Best Golfer in MLB?"],
  })) for (const x of titles) assert.equal(kindOf(x, at), kind, x);
});

test("vidéo reliée à son match : clubs partageant un mot, ancien match, doute", () => {
  const at = "2026-12-20T22:00:00Z", m = (id: string, home: string, away: string, k = "2026-12-20T18:00:00Z", sport = "football") => ({ id, home, away, at: k, sport });
  const list = [m("a", "RC Deportivo La Coruña", "Real Madrid"), m("b", "Athletic Club", "Real Betis Balompié"), m("c", "Manchester City", "Newcastle United"), m("d", "New York Rangers", "New York Islanders", undefined, "hockey"), m("e", "Bayern München", "Werder Bremen", "2026-12-01T18:00:00Z")];
  assert.equal(matchOf("RC DEPORTIVO 0 - 3 REAL MADRID | RESUMEN", "football", at, list), "a"); // « Deportivo » est vague, « Madrid » tranche
  assert.equal(matchOf("Real v Athletic | Highlights", "football", at, list), null); // deux noms vagues
  assert.equal(matchOf("Deportivo La Coruña 0-3 Real Madrid | Highlights", "football", at, list), "a");
  assert.equal(matchOf("Rangers vs. Islanders | NHL Highlights", "hockey", at, list), "d");
  assert.equal(matchOf("Rangers vs. Islanders | NHL Highlights", "football", at, list), null);
  assert.equal(matchOf("FC BAYERN - WERDER BREMEN | Highlights", "football", at, list), null); // joué trois semaines avant
  assert.equal(matchOf("Best goals of the weekend", "multi", at, list), null);
});
