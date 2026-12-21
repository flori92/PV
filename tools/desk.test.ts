import test from "node:test";
import assert from "node:assert/strict";
import { compose, disciplines, publish, shortlist, slot, validate, validSlug, type Article } from "../supabase/functions/vibe-desk/engine.ts";
import { collect, due, normalize, leagues } from "../supabase/functions/vibe-desk/sports.ts";
import { runLive } from "../supabase/functions/sync/live.ts";
import { readFileSync } from "node:fs";

const now = new Date("2026-12-19T06:00:00Z");
const morning = slot(now)!;
const evening = new Date("2026-12-19T17:00:00Z");
const articles = ["bbc.com", "espn.com", "lemonde.fr"].map((host,i) => ({
  title: "Test " + i, url: "https://www." + host + "/sport/news-" + i + "?utm=foo",
  date: "2026-12-19T01:00:00Z",
  snippet: "Synthetic evidence for deterministic tests only. A victory at the end of the final match was reported after an intense but fair competition.",
}));
const sources = shortlist(articles, now);
const stories = ["Football", "Tennis", "Boxe"].map((sport,i) => ({
  sport, title: "Actualité " + sport, refs: [i],
  body: "Pour cette rencontre fictive, les spectateurs ont attendu les dernières minutes avant de connaître le résultat. Cette épreuve de test sert uniquement à contrôler la longueur de la revue de presse et la validation de chaque lien publié.",
}));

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
  assert.equal(slot(new Date(+now+3600000)),null);
  assert.ok(!validSlug.test("../attempts/2026-12-19-matin"));
});
test("sources datées, récentes, uniques, autorisées, sans tracking ni reprise du matin", () => {
  const x = articles[0];
  assert.deepEqual(shortlist([...articles, x, {...x,title:"bis"}, {...x,url:"https://bbc.com.evil.example/news",title:"faux"},
    {...x,url:"https://bbc.com/x",date:"2026-12-18T05:59Z",title:"ancien"},
    {...x,url:"https://bbc.com/y",date:"2026-12-20",title:"futur"}],now,[sources[0].url]),sources.slice(1));
  assert.equal(sources[0].url,"https://www.bbc.com/sport/news-0");
});
test("texte court et sourcé, aucune copie des extraits ou des données de travail", () => {
  const edition = validate(morning,now,stories,sources);
  assert.ok(edition.minutes<=4);
  assert.ok(!JSON.stringify(edition).includes("snippet"));
  for (const change of [{sport:"Darts"},{refs:[-1]},{title:"Score 98-92"},{title:"<script>"},
    {body:stories[0].body+" "+sources[0].snippet}]) {
    assert.throws(()=>validate(morning,now,[{...stories[0],...change},...stories.slice(1)],sources));
  }
  assert.throws(()=>validate(morning,now,stories.map(x=>({...x,refs:[0]})),sources),/diversity/);
  assert.throws(()=>validate(morning,now,stories.map(x=>({...x,body:"test ".repeat(201)})),sources),/too_long/);
});
test("recherche, rédaction puis contrôle indépendant obligatoire", async t => {
  const responses = [{results:articles},{stories},{approved:false}];
  t.mock.method(globalThis,"fetch",async () => {
    const next = responses.shift();
    return Response.json(next && "results" in next ? next :
      {candidates:[{finishReason:"STOP",content:{parts:[{text:JSON.stringify(next)}]}}]});
  });
  await assert.rejects(compose(morning,now,"demo","demo"),/review_failed/);
  assert.equal(responses.length,0);
});
test("concurrence, reprise, arrêt après succès et exclusion de l’édition du matin", async () => {
  const files = new Map<string,unknown>();
  const store = {
    read: async (k:string)=>files.get(k) as Article|undefined,
    write: async (k:string,v:unknown)=>{ if(files.has(k))return false;files.set(k,v);return true; },
  };
  let n=0;
  const fail=async ()=>{n++;throw new Error("offline");};
  await Promise.allSettled(Array.from({length:10},()=>publish(now,store,fail)));
  assert.equal(n,1);
  const article=validate(morning,now,stories,sources);
  assert.equal(await publish(new Date(+now+1200000),store,async()=>article),"published");
  assert.equal(await publish(new Date(+now+2400000),store,fail),"idle");
  await publish(evening,store,async(s,previous)=>{
    assert.deepEqual(previous,article);
    return validate(s,evening,stories,sources);
  });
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
