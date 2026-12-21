import assert from "node:assert/strict";
import test from "node:test";
import { betting, playsFor, shot, videos } from "../supabase/functions/media/lib.ts";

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
