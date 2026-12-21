import assert from "node:assert/strict";
import {test} from "node:test";
import {normalizeMatch, message, acceptedEndpoint, fetchMatches} from "../supabase/functions/fan-live/events.ts";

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

test("Web Push · refuser les hôtes non reconnus et appels hors limite",async()=>{
  for (const url of ["https://web.push.apple.com/Q_", "https://fcm.googleapis.com/fcm/send/test","https://updates.push.services.mozilla.com/wpush/v2/x"]) assert.equal(acceptedEndpoint(url),true);
  for(const url of ["http://web.push.apple.com/a","https://push.apple.com.other.org/x","https://push.apple.com@other.org/x","https://localhost/x"]) assert.equal(acceptedEndpoint(url),false);
  for(const ids of [[],["1&2"],Array(21).fill("1")])await assert.rejects(fetchMatches(ids,""),/invalid_ids/);
});
