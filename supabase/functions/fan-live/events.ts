type Player = { id?:number; name?:string; number?:number; pos?:string };
type Team = {name:string;id:number};
type Incident = {time:{elapsed:number; extra?:number};team:Team; type:string; detail:string; player?:Player; assist?:Player};
type Side = {team:Team; coach?:Player; formation?:string; startXI:{player:Player}[]; substitutes?:{player:Player}[]};
type Match = {fixture:{id:number;status:{elapsed:number|null}};lineups?:Side[];events?:Incident[]};
const clean=(s?:string)=>typeof s==="string"?s.replace(/[<>\u0000-\u001f]/g,"").trim().slice(0,80):"";
function players(rows:{player:Player}[]){
  return rows.filter(x=>clean(x.player?.name)).slice(0,30).map(({player:p})=>({
    name:clean(p.name), number:Number.isInteger(p.number)?p.number:null, position:clean(p.pos),
  }));
}
export function normalizeMatch(m:Match){
  const teams=(m.lineups??[]).filter(t=>clean(t.team?.name) && Array.isArray(t.startXI)).map(t=>({
    team:clean(t.team.name),formation:clean(t.formation),coach:clean(t.coach?.name),
    starters:players(t.startXI),bench:players(t.substitutes??[]),
  }));
  const events=new Map();
  for(const e of (m.events??[]).slice(0,160)){
    const kind=({Goal:"goal",Card:"card",subst:"sub",Var:"var"} as Record<string,string>)[e.type];
    if(!kind||!Number.isInteger(e.time?.elapsed)||!e.team?.id||e.time.elapsed<0||e.time.elapsed>150)continue;
    if(kind==="goal" && /missed|cancelled/i.test(e.detail)) continue;
    const key=[kind,e.team.id,e.time.elapsed,e.time.extra??0,e.player?.id??clean(e.player?.name),clean(e.detail)].join("-");
    events.set(key,{key,kind,red:/red/i.test(e.detail),minute:e.time.elapsed,extra:e.time.extra || null,team:clean(e.team.name),
      player:clean(e.player?.name),other:kind==="sub"?clean(e.assist?.name):"",detail:clean(e.detail)});
  }
  return {id:String(m.fixture.id),elapsed:m.fixture.status.elapsed,
    lineups:teams.length===2 && teams[0].team!==teams[1].team && teams.every(t=>t.starters.length===11)?teams:[],
    eventsAvailable:Array.isArray(m.events),events:[...events.values()]};
}
export async function fetchMatches(ids:string[],key:string){
  if(!ids.length || ids.length>20 || !ids.every(id=>/^\d+$/.test(id))) throw Error("invalid_ids");
  const url="https://v3.football.api-sports.io/fixtures?"+(ids.length>1?"ids=":"id=")+ids.join("-");
  const r=await fetch(url,{headers:{"x-apisports-key":key},signal:AbortSignal.timeout(10000),redirect:"error"});
  if(!r.ok)throw Error("upstream");
  const data=await r.json();
  if(Object.keys(data.errors??{}).length || !Array.isArray(data.response))throw Error("provider");
  return (data.response as Match[]).filter(m=>ids.includes(String(m.fixture?.id))).map(normalizeMatch);
}
export function acceptedEndpoint(s:string){
  return /^https:\/\/(fcm\.googleapis\.com|([a-z0-9-]+\.)*push\.apple\.com|updates\.push\.services\.mozilla\.com|([a-z0-9-]+\.)+notify\.windows\.com)\/[a-zA-Z0-9_?&:%=./+-]+$/.test(s);
}
export function message(kind:string,p:{home:string;away:string;fixture:string;score?:string;event?:{kind:string;red?:boolean;player:string;minute:number}},locale:string) {
  const names:Record<string,string[]>={kickoff:["Match dans moins d’une heure","Kick-off within an hour"],started:["Coup d’envoi","Kick-off"],
    lineups:["Compositions disponibles","Lineups available"],halftime:["Mi-temps","Half-time"],final:["Score final","Final score"],
    score:["Score actualisé","Score update"],postponed:["Match reporté","Postponed"],cancelled:["Match annulé","Cancelled"],
    goal:["But","Goal"],card:p.event?.red?["Carton rouge","Red card"]:["Carton jaune","Yellow card"],
    sub:["Remplacement","Substitution"],var:["VAR","VAR"]};
  const what=names[p.event?.kind??kind]?.[locale==="en"?1:0]??"PredVibe";
  return {title:clean(p.home)+" – "+clean(p.away),body:[what,p.score,p.event && p.event.minute+"′",clean(p.event?.player)].filter(Boolean).join(" · "),
    fixture:p.fixture,kind};
}
