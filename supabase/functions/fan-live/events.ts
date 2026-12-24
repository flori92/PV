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
type Row=Record<string,string|null|undefined>;
const count=(v?:string|null)=>/^\d{1,4}(\.\d{1,2})?%?$/.test(v??"")?parseFloat(v!):null;
const STATS:Record<string,string>={"expected_goals":"xg","ball possession":"possession","passes accurate":"passes","shots on goal":"on_target",
  "total shots":"shots","shots insidebox":"inside","shots outsidebox":"outside","blocked shots":"blocked","corner kicks":"corners","fouls":"fouls","goalkeeper saves":"saves"};
/** Statistiques TheSportsDB. La domination est une estimation : moyenne des parts de possession ou passes, de tirs et de buts attendus. */
export function normalizeStats(list:unknown){
  const rows=(Array.isArray(list)?list as Row[]:[]).slice(0,40).flatMap(s=>{
    const key=STATS[(s.strStat??"").trim().toLowerCase()],home=count(s.intHome),away=count(s.intAway);
    return key&&home!==null&&away!==null?[{key,home,away}]:[];
  });
  const pair=(...keys:string[])=>{
    const r=rows.filter(x=>keys.includes(x.key)),home=r.reduce((n,x)=>n+x.home,0),sum=home+r.reduce((n,x)=>n+x.away,0);
    return sum?home/sum:null;
  };
  const shares=[pair("possession")??pair("passes"),pair("shots")??pair("inside","outside"),pair("xg")].filter(x=>x!==null) as number[];
  return {rows,...(shares.length>1?{home:Math.round(100*shares.reduce((a,b)=>a+b)/shares.length)}:{})};
}
/** Actions TheSportsDB (cinq au plus avec la clé gratuite), dans la forme du fil. */
export function normalizeTimeline(list:unknown){
  const events=new Map();
  for(const e of (Array.isArray(list)?list as Row[]:[]).slice(0,160)){
    const kind=({goal:"goal",card:"card",subst:"sub",var:"var"} as Record<string,string>)[(e.strTimeline??"").toLowerCase()];
    const minute=/^\d{1,3}$/.test(e.intTime??"")?Number(e.intTime):null,detail=clean(e.strTimelineDetail??"");
    if(!kind||minute===null||minute>150||!/^(yes|no)$/i.test(e.strHome??"")||(kind==="goal"&&/missed|cancelled/i.test(detail)))continue;
    const key=[kind,e.strHome,minute,clean(e.strPlayer??""),detail].join("-").slice(0,160);
    events.set(key,{key,kind,home:/yes/i.test(e.strHome!),red:/red/i.test(detail),minute,player:clean(e.strPlayer??""),
      other:kind==="sub"?clean(e.strAssist??""):"",detail});
  }
  return [...events.values()];
}
export type Plan={fixture:string;id:string|null;home:string;away:string;kickoff:string};
/** Même affiche, même heure à dix minutes près, sinon rien : pas de statistiques d'un autre match. */
export function sameMatch(list:unknown,p:Plan){
  const at=Date.parse(p.kickoff),name=(x?:string|null)=>(x??"").normalize("NFD").replace(/[^a-z0-9]/gi,"").toLowerCase();
  return (Array.isArray(list)?list as Row[]:[]).find(e=>e.strSport==="Soccer"&&/^\d{1,12}$/.test(e.idEvent??"")&&name(e.strEvent)===name(p.home+" vs "+p.away)
    &&Math.abs(Date.parse(e.strTimestamp+"Z")-at)<=600000)?.idEvent??null;
}
export async function fetchFeed(p:Plan,key:string){
  const read=async(path:string,query:Record<string,string>)=>{
    const r=await fetch(`https://www.thesportsdb.com/api/v1/json/${encodeURIComponent(key)}/${path}.php?${new URLSearchParams(query)}`,{signal:AbortSignal.timeout(9000),redirect:"error"});
    if(!r.ok)throw Error("upstream");
    return r.json();
  };
  const id=p.id??sameMatch((await read("searchevents",{e:(p.home+" vs "+p.away).replaceAll(" ","_"),d:new Date(p.kickoff).toISOString().slice(0,10)}))?.event,p);
  if(!id)return {source:"-",events:[],stats:{rows:[]}};
  const [stats,line]=await Promise.all([read("lookupeventstats",{id}),read("lookuptimeline",{id})]);
  return {source:id,events:normalizeTimeline(line?.timeline),stats:normalizeStats(stats?.eventstats)};
}
export function acceptedEndpoint(s:string){
  return /^https:\/\/(fcm\.googleapis\.com|([a-z0-9-]+\.)*push\.apple\.com|updates\.push\.services\.mozilla\.com|([a-z0-9-]+\.)+notify\.windows\.com)\/[a-zA-Z0-9_?&:%=./+-]+$/.test(s);
}
type Alert={slug?:string;title?:string;lead?:string;stories?:number;briefs?:number;home:string;away:string;fixture:string;score?:string;sport?:string;minute?:string;domination?:number;
  goal?:{team?:string;player?:string};event?:{kind:string;red?:boolean;player?:string;minute:number|null}};
export function message(kind:string,p:Alert,locale:string) {
  const en=locale==="en"?1:0;
  if(kind==="journal")return {title:"PredVibe · "+clean(p.title),body:clean(p.lead)+[` · ${p.stories} articles et ${p.briefs} brèves`,` · ${p.stories} stories and ${p.briefs} briefs`][en],slug:p.slug,kind};
  const names:Record<string,string[]>={kickoff:["Match dans moins d’une heure","Kick-off within an hour"],started:["Coup d’envoi","Kick-off"],
    lineups:["Compositions disponibles","Lineups available"],halftime:["Mi-temps","Half-time"],final:["Score final","Final score"],
    score:["Score actualisé","Score update"],postponed:["Match reporté","Postponed"],cancelled:["Match annulé","Cancelled"],
    goal:["But","Goal"],card:p.event?.red?["Carton rouge","Red card"]:["Carton jaune","Yellow card"],
    sub:["Remplacement","Substitution"],var:["VAR","VAR"]};
  let what=names[p.event?.kind??kind]?.[en]??"PredVibe";
  if(kind==="score"&&p.goal?.team) what=["But pour ","Goal for "][en]+clean(p.goal.team)+" !";
  const minute=p.event?p.event.minute:kind==="score"&&/^\d+/.test(p.minute??"")?p.minute!.match(/^\d+/)![0]:null;
  const home=typeof p.domination==="number"&&p.domination>=0&&p.domination<=100?p.domination:null;
  const lead=home===null?"":home===50?["Match équilibré","Even game"][en]:
    clean(home>50?p.home:p.away)+[" domine à "," on top, "][en]+Math.max(home,100-home)+["\u00a0%","%"][en];
  return {title:clean(p.home)+" – "+clean(p.away),body:[what,p.score,minute!=null&&minute+"′",clean(p.event?.player??p.goal?.player),lead].filter(Boolean).join(" · "),
    fixture:p.fixture,kind};
}
