import test from "node:test";
import assert from "node:assert/strict";
import { strike, whole, compose, disciplines, feeds, parseFeed, publish, refusal, shortlist, slot, unsupported, validSlug, type Edition } from "../supabase/functions/vibe-desk/engine.ts";
import { ground, patient, sameSubject } from "../supabase/functions/vibe-desk/photos.ts";
import { collect, due, normalize, leagues } from "../supabase/functions/vibe-desk/sports.ts";
import { runLive } from "../supabase/functions/sync/live.ts";
import { readFileSync } from "node:fs";

const now = new Date("2026-12-19T06:00:00Z");
const morning = slot(now)!;
const evening = new Date("2026-12-19T17:00:00Z");
const hosts = feeds.map(([p]) => p);
const rows = Array.from({ length: 12 }, (_, i) => ({
  title: "Test " + i, url: "https://www." + hosts[i % hosts.length] + "/sport/news-" + i + "?utm=foo", publisher: hosts[i % hosts.length],
  date: "Sat, 19 Dec 2026 01:00:00 GMT",
  snippet: "Synthetic evidence for deterministic tests only. Fictional club " + i + " won at the end of the final match after an intense but fair competition.",
}));
const sources = shortlist(rows, now);
const text = "Pour cette rencontre fictive, les spectateurs ont attendu les dernières minutes avant de connaître le résultat. Cette épreuve sert uniquement à contrôler la longueur de la revue de presse. ";
const item = (sport: string, i: number, n = 3) => ({ sport, title: "Actualité " + i, chapo: "Un résumé court de la rencontre fictive.", subject: "Fictional club " + i, refs: [i], body: text.repeat(n).trim() });
const long = ["Football", "Tennis", "Boxe", "Football"].map((s, i) => item(s, i)), short = ["Rugby", "Golf"].map((s, i) => ({ ...item(s, i + 4, 1), chapo: undefined }));
const replies = (rejected: object[] = [], first: object[] = long, checked: object = { issues: rejected }) => async (system: string) => structuredClone(
  system.includes("Tu es vérificateur") ? checked : system.includes("ont été refusés") ? { items: [long[3]] } : system.includes("Tu es correcteur") ? { items: [{ ...long[0], id: 0, sport: "Cyclisme" }, { ...long[1], id: 1, title: "Score 98-92" }] } : system.includes("Tu composes la une") ? { order: [1, 0] } : system.includes("12 brèves") ? { items: short } : { items: first });

test("17 sports, les deux créneaux de Douala et aucun chemin arbitraire", () => {
  assert.equal(new Set(disciplines).size,17);
  const dart = readFileSync(new URL("../apps/mobile/lib/core/state.dart", import.meta.url),"utf8").split("sportNames() => {")[1].split("};")[0];
  assert.deepEqual([...dart.matchAll(/^\s*'(\w+)':/gm)].map(x=>x[1]), [
    "football","basketball","tennis","cricket","motorsport","fighting","boxing","rugby","nfl","baseball",
    "athletics","cycling","handball","volleyball","hockey","golf","esports",
  ]);
  assert.equal(morning.slug,"2026-12-19-matin");
  assert.equal(slot(evening)?.slug,"2026-12-19-soir");
  assert.equal(slot(new Date(+now-1)),null);
  assert.equal(slot(new Date(+now+3600000))?.attempt,2);
  assert.equal(slot(new Date(+now+5*3600000)),null);
  assert.deepEqual(slot(evening)?.previous,["2026-12-19-matin","2026-12-18-soir"]);
  assert.ok(!validSlug.test("../attempts/2026-12-19-matin"));
});
test("sources datées, récentes, uniques, du bon domaine, sans tracking ni reprise", () => {
  const x = rows[0];
  assert.deepEqual(shortlist([...rows, x, {...x,title:"bis"}, {...x,url:"https://rfi.fr.evil.example/news",title:"faux"},
    {...x,url:"https://rfi.fr/x",date:"Thu, 17 Dec 2026 17:00:00 GMT",title:"ancien"}, {...x,url:"https://rfi.fr/y",date:"Sun, 20 Dec 2026 00:00:00 GMT",title:"futur"},
    {...x,url:"https://rfi.fr/z",title:"Best betting odds"}],now,[sources[0].url]),sources.slice(1));
  assert.ok(!sources[0].url.includes("utm"));
});
test("flux RSS : CDATA, HTML échappé et accents", () => {
  const [r] = parseFeed("<rss><item><title><![CDATA[L&#39;OM gagne]]></title><link>https://rfi.fr/a</link><description>&lt;p&gt;R&eacute;sum&eacute; &amp;amp; suite&lt;/p&gt;</description><pubDate>Sat, 19 Dec 2026 01:00:00 GMT</pubDate></item></rss>", "rfi.fr");
  assert.equal(r.title, "L'OM gagne");
  assert.equal(r.snippet, "Résumé & suite");
});
test("texte refusé : sport inconnu, source inventée, chiffre absent, balise, pari, copie", () => {
  assert.equal(refusal(long[0], sources, [55, 210]), null);
  for (const [change, why] of [[{sport:"Darts"},"sport"],[{refs:[-1]},"refs"],[{refs:[99]},"refs"],[{title:"Score 98-92"},"unsupported_number"],[{title:"<script>"},"plain_text"],
    [{chapo:"Les cotes du bookmaker"},"betting"],[{body:"Trop court."},"length"],[{body:long[0].body+" "+sources[0].snippet},"copied_text"]] as const)
    assert.equal(refusal({...long[0],...change} as typeof long[0], sources, [55, 210]), why);
});
test("édition : le texte rejeté disparaît seul, le contrôle est obligatoire, la photo exige un nom cité", async () => {
  const e = await compose(morning, now, rows, replies([{ id: 3, reason: "test" }]));
  assert.deepEqual([e.stories.length, e.briefs.length], [3, 2]);
  assert.equal(e.stories[0].subject, "Fictional club 1");
  assert.ok(!JSON.stringify(e).includes("Synthetic evidence"));
  await assert.rejects(compose(morning, now, rows, replies([0, 1, 2].map((id) => ({ id })))), /too_few_stories/);
  await assert.rejects(compose(morning, now, rows, replies([], long, {})), /review_failed/);
  await assert.rejects(compose(morning, now, rows, replies(), [e]), /insufficient_sources/);
});
test("phrase non prouvée : retirée du corps, sinon le sujet tombe ; texte copié : une réécriture", async () => {
  const x = { ...item("Football", 0), body: "Un fait vérifié ouvre le texte. Les fans attendent avec impatience.\n\nUn second fait." };
  assert.ok(strike(x, "Les fans attendent avec impatience.", 5));
  assert.equal(x.body, "Un fait vérifié ouvre le texte.\n\nUn second fait.");
  assert.ok(strike(x, "vérifié ouvre", 3));
  assert.equal(x.body, "Un second fait.");
  assert.ok(!strike(x, "Phrase absente du corps.", 5));
  const copy = { ...long[3], body: long[3].body + " " + sources[3].snippet };
  assert.equal((await compose(morning, now, rows, replies([], [...long.slice(0, 3), copy]))).stories.length, 4);
});
test("article sans chapeau refusé ; relecture : rubrique corrigée, correction douteuse ignorée", async () => {
  assert.equal(refusal({ ...long[0], chapo: undefined } as unknown as typeof long[0], sources, [55, 210], true), "chapo");
  const e = await compose(morning, now, rows, replies());
  assert.deepEqual(e.stories.map((x) => [x.title, x.sport]).slice(0, 2), [["Actualité 1", "Tennis"], ["Actualité 0", "Cyclisme"]]);
});
test("Wikimedia : reprise après un refus 429, abandon sur une autre erreur", async () => {
  const waits: number[] = [], replies = [new Response("", { status: 429, headers: { "retry-after": "3" } }), Response.json({ ok: 1 }), new Response("", { status: 404 })];
  const get = patient(async () => replies.shift()!, async (ms) => { waits.push(ms); });
  assert.deepEqual(await get("a"), { ok: 1 });
  assert.deepEqual(waits, [2500, 3000, 2500]);
  await assert.rejects(get("b"), /wiki_404/);
});
test("brèves : le même duel raconté par deux médias ne paraît qu'une fois", async () => {
  const duel = [{ ...short[0], title: "Alpha affronte Beta", subject: "Alpha" }, { ...short[1], title: "Beta face à Alpha", subject: "Beta" }];
  const base = replies(), e = await compose(morning, now, rows, async (system) => system.includes("12 brèves") ? { items: structuredClone(duel) } : base(system));
  assert.deepEqual(e.briefs.map((x) => x.title), [duel[0].title]);
});
test("stade : le club doit être le bon, l'ancien stade est écarté", async () => {
  const claim = (value: unknown, end = false) => ({ rank: "normal", mainsnak: { datavalue: { value } }, ...(end ? { qualifiers: { P582: [] } } : {}) });
  const get = async (url: string) => url.includes("wikipedia") ? { query: { pages: [{ title: "Udinese Calcio", extract: "Udinese Calcio is an Italian football club.", pageprops: { wikibase_item: "Q1" } }] } }
    : url.includes("commons") ? { query: { pages: [{ imageinfo: [{ mime: "image/jpeg", width: 2000, height: 1200, url: "https://x/a.jpg", descriptionurl: "https://x/p", extmetadata: { LicenseShortName: { value: "CC BY 4.0" }, Artist: { value: "Ana" } } }] }] } }
    : url.endsWith("Q1") ? { entities: { Q1: { claims: { P115: [claim({ id: "Q2" }), claim({ id: "Q3" }, true)] } } } } : { entities: { Q2: { labels: { fr: { value: "Stade du Frioul" } }, claims: { P18: [claim("Friuli.jpg")] } } } };
  assert.equal((await ground(get, "Udinese", "Football"))?.caption, "Stade du Frioul · Udinese Calcio");
  assert.equal(await ground(get, "Udinese", "Boxe"), null);
  assert.equal(await ground(get, "Juventus", "Football"), null);
});
test("nombres : date de parution, saison abrégée et nombre en toutes lettres admis, le reste nommé", () => {
  assert.deepEqual(unsupported("Le 19, trois buts : 3 en 2030, puis 45.", [{ ...sources[0], snippet: "Trois buts lors de la saison 2029-30." }]), ["45"]);
});
test("photo : homonyme ou autre sport refusés", () => {
  assert.ok(sameSubject("Kylian Mbappé", "Football", { title: "Kylian Mbappé", extract: "Kylian Mbappé is a French professional footballer." }));
  assert.ok(!sameSubject("Danny Murphy", "Boxe", { title: "Danny Murphy", extract: "Danny Murphy is an English former footballer." }));
  assert.ok(!sameSubject("Paul", "Boxe", { title: "Paul the Apostle", extract: "Paul boxed." }));
});
test("concurrence, reprise, arrêt après succès, éditions précédentes transmises", async () => {
  const files = new Map<string,unknown>();
  const store = {
    read: async (k:string)=>files.get(k) as Edition|undefined,
    write: async (k:string,v:unknown)=>{ if(files.has(k))return false;files.set(k,v);return true; },
  };
  let n=0;
  const fail=async ()=>{n++;throw new Error("offline");};
  await Promise.allSettled(Array.from({length:10},()=>publish(now,store,fail)));
  assert.equal(n,1);
  const edition=await compose(morning,now,rows,replies());
  assert.equal(await publish(new Date(+now+1800000),store,async()=>edition),"published");
  assert.equal(await publish(new Date(+now+3600000),store,fail),"idle");
  await publish(evening,store,async(_,recent)=>{ assert.deepEqual(recent,[edition]); return edition; });
  assert.equal([...files.keys()].filter(x=>x.startsWith("published/")).length,2);
});
test("tennis, MMA, F1, e-sport et sept calendriers de ligues", () => {
  const date="2026-12-20T14:00:00Z";
  const first={name:"A"},second={name:"B"};
  assert.equal(normalize("tennis",{id:12,players:{p1:first,p2:second},score:{sets:[1,0],games:[[6,3],[4,2]]}},true)?.score,"1–0 sets  6–4 / 3–2");
  assert.equal(normalize("tennis",{id:13,player1_name:"A",player2_name:"B",event_date:"2026-12-20"})?.start,"2026-12-20");
  assert.equal(normalize("mma",{id:14,date,fighters:{first,second}})?.title,"A – B");
  assert.equal(normalize("formula1",{id:15,date,competition:first})?.title,"A");
  assert.equal(normalize("esports",{id:16,begin_at:date,opponents:[{opponent:first}]}),null);
  assert.equal(normalize("esports",{id:17,begin_at:date,opponents:[{opponent:first},{opponent:second}]})?.title,"A – B");
  for (const k of Object.keys(leagues) as (keyof typeof leagues)[]) {
    assert.equal(normalize(k,{idEvent:"13",strEvent:"Test",strTimestamp:date})?.title,"Test");
    assert.equal(normalize(k,{idEvent:"13",strEvent:"Test",strTimestamp:date,strStatus:"Cancelled"}),null);
  }
  assert.ok(due("boxing",now));
  assert.ok(!due("boxing",evening));
});
test("déduplication des calendriers et arrêt en cas d’erreur fournisseur", async t=>{
  const duplicate={idEvent:"123",strEvent:"Fight",dateEvent:"2026-12-21"};
  const responses = [{schedule:[duplicate,duplicate]}, {errors:{quota:"full"},response:[]}];
  t.mock.method(globalThis,"fetch",async()=>Response.json(responses.shift()));
  assert.equal((await collect("boxing",now,"demo")).events.length,1);
  await assert.rejects(collect("formula1",now,"demo"),/schema/);
});
test("cadence Pro uniquement sur demande, le quota reste prioritaire",async t=>{
  const recent=new Date(Date.now()-90000).toISOString();
  let granted=false;
  const mocked=t.mock.method(globalThis,"fetch",async()=>Response.json({response:[]}));
  const rpc=async (fn:string)=>{
    if(fn==="worker_live_plan")return {openligadb:[],live:true,results:[],state:{"api-football":{calendar:recent,live:recent}}};
    if(fn==="worker_quota")return granted;
    return 0;
  };
  const keys={apiFootball:"demo",proFeeds:["api-football"]};
  await runLive(rpc,keys);
  granted=true;
  await runLive(rpc,{apiFootball:"demo"});
  assert.equal(mocked.mock.callCount(),0);
  await runLive(rpc,keys);
  assert.equal(mocked.mock.callCount(),1);
});

import {fromSchedule} from "../supabase/functions/vibe-desk/agenda.ts";
test("agendas · vérifier la compétition et ne pas inventer une heure",()=>{
 const now=new Date('2026-12-01T10:00:00Z');
 const e={idLeague:'4443',idEvent:'46',strEvent:'A – B',strTimestamp:'2027-01-16T00:00:00',strTime:'00:00:00',dateEvent:'2027-01-16'};
 const data=fromSchedule('ufc',4443,{events:[e]},now);
 assert.equal(data[0].start,'2027-01-16');
 assert.equal(data[0].id,'ufc:46');
 assert.throws(()=>fromSchedule('golf',4425,{events:[e]},now));
 assert.deepEqual(fromSchedule('ufc',4443,{events:null},now),[]);
 assert.deepEqual(fromSchedule('ufc',4443,{events:[e]},new Date('2027-02-01')),[]);
});

test("une amorce coupée ne fournit que ses phrases entières", () => {
  assert.equal(whole("Le pilote a gagné la course. Son équipe a souvent fait ... Continuez de lire"), "Le pilote a gagné la course.");
  assert.equal(whole("Le jeune latéral gauche camerounais […]"), "");
  assert.equal(whole("USA lost 4-1 against Belgium anyway. Continue reading..."), "USA lost 4-1 against Belgium anyway.");
  assert.equal(whole("Il a signé jusqu’en 2031. The post Benfica : il prolonge jusqu’en 2031 appeared first on AfricaFootUnited ."), "Il a signé jusqu’en 2031.");
  assert.equal(whole("Le club a gagné 2-1."), "Le club a gagné 2-1.");
});
