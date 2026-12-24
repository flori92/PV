import assert from "node:assert/strict";
import {test} from "node:test";
import {normalizeMatch, normalizeStats, normalizeTimeline, message, acceptedEndpoint, fetchMatches, sameMatch} from "../supabase/functions/fan-live/events.ts";

const fixture = {id:123,status:{elapsed:55}};
const team = {name:"Stars", id:1};
const startXI = Array.from({length:11},(_,i)=>({player:{name:"N°"+(i+1),number:i+1}}));
const side = {team, startXI, formation:"4-3-3"};
const visitor = {...side,team:{name:"Tigers",id:2}};

test("compositions · deux équipes distinctes et 22 titulaires requis",()=>{
  for(const lineups of [[side],[side,side],[side,{...visitor,startXI:startXI.slice(1)}]]) {
    assert.deepEqual(normalizeMatch({fixture,lineups}).lineups,[]);
  }
  const data=normalizeMatch({fixture,lineups:[side,visitor]});
  assert.equal(data.lineups.length,2);
  assert.equal(data.lineups[0].starters[9].number,10);
  assert.equal(data.eventsAvailable,false);
});

test("actions · ignorer les doublons et les penalties manqués",()=>{
  const goal={team,time:{elapsed:45,extra:2},type:"Goal",detail:"Normal Goal",player:{name:"Abel"}};
  const data=normalizeMatch({fixture,events:[goal,goal,{...goal,detail:"Missed Penalty"},
    {...goal,type:"Card",detail:"Red Card"}, {...goal,type:"subst",assist:{name:"Eric"}}]});
  assert.equal(data.eventsAvailable,true);
  assert.deepEqual(data.events.map(e=>e.kind),["goal","card","sub"]);
  assert.equal(data.events[0].extra,2);
  assert.equal(data.events[1].red,true);
  assert.equal(data.events[2].other,"Eric");
  const payload={home:"A",away:"B",fixture:"123",event:data.events[1]};
  assert.match(message("incident",payload,"fr").body,/Carton rouge.*Abel/);
  assert.match(message("incident",payload,"en").body,/Red card/);
});

test("direct gratuit · statistiques, domination et actions partielles",()=>{
  const s=(strStat:string,intHome:string|null,intAway:string|null)=>({strStat,intHome,intAway});
  const full=normalizeStats([s("Passes accurate","513","206"),s("Shots insidebox","14","5"),s("Shots outsidebox","5","4"),s("expected_goals","1.47","1.48"),s("Inconnu","1","2"),s("Fouls",null,"3")]);
  assert.equal(full.rows.length,4);
  assert.equal(full.home,63);
  assert.deepEqual(normalizeStats([s("Passes accurate","10","5")]),{rows:[{key:"passes",home:10,away:5}]});
  assert.deepEqual(normalizeStats(null),{rows:[]});
  const line=normalizeTimeline([
    {strTimeline:"Goal",strTimelineDetail:"Normal Goal",strHome:"No",intTime:"9",strPlayer:"Alysson"},
    {strTimeline:"Goal",strTimelineDetail:"Missed Penalty",strHome:"No",intTime:"12",strPlayer:"X"},
    {strTimeline:"Card",strTimelineDetail:"Red Card",strHome:"Yes",intTime:"44",strPlayer:"Iñaki"},
    {strTimeline:"Goal",strTimelineDetail:"Normal Goal",strHome:null,intTime:"50"}]);
  assert.deepEqual(line.map(e=>[e.kind,e.home,e.minute,e.red]),[["goal",false,9,false],["card",true,44,true]]);
  const base={home:"Lions",away:"Tigres",fixture:"1",score:"1–0",minute:"62",domination:36};
  assert.equal(message("score",{...base,goal:{team:"Lions",player:"Abel"}},"fr").body,"But pour Lions ! · 1–0 · 62′ · Abel · Tigres domine à 64\u00a0%");
});

test("direct gratuit · retrouver le bon match, jamais un autre",()=>{
  const p={fixture:"x",id:null,home:"Atalanta BC",away:"FC Köln",kickoff:"2026-12-27T16:30:00+00:00"};
  const e={strSport:"Soccer",idEvent:"12",strEvent:"Atalanta BC vs FC Koln",strTimestamp:"2026-12-27T16:30:00"};
  assert.equal(sameMatch([e],p),"12");
  for(const bad of [{...e,strTimestamp:"2026-12-27T19:30:00"},{...e,strEvent:"Atalanta BC vs FC Koln Women"},{...e,strSport:"Basketball"}])assert.equal(sameMatch([bad],p),null);
  assert.equal(message("journal",{slug:"2026-12-24-soir",title:"Le débrief du soir",lead:"Titre",stories:5,briefs:7} as never,"fr").body,"Titre · 5 articles et 7 brèves");
});

test("Web Push · refuser les hôtes non reconnus et appels hors limite",async()=>{
  for (const url of ["https://web.push.apple.com/Q_", "https://fcm.googleapis.com/fcm/send/test","https://updates.push.services.mozilla.com/wpush/v2/x"]) assert.equal(acceptedEndpoint(url),true);
  for(const url of ["http://web.push.apple.com/a","https://push.apple.com.other.org/x","https://push.apple.com@other.org/x","https://localhost/x"]) assert.equal(acceptedEndpoint(url),false);
  for(const ids of [[],["1&2"],Array(21).fill("1")])await assert.rejects(fetchMatches(ids,""),/invalid_ids/);
});
