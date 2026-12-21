// Low-frequency public calendars. All fetches require a reserved provider budget.
import { leagues, normalize } from "./sports.ts";
export const calendarLeagues = {...leagues,tennis:[5872],esports:[4528]};
export type Calendar = keyof typeof calendarLeagues;
export function fromSchedule(feed: Calendar, league: number, raw: unknown, now: Date) {
  const events=(raw as {events?:unknown})?.events;
  if (events===null) return [];
  if (!Array.isArray(events)) throw Error("schema");
  const valid=events.slice(0,100).flatMap(row=>{
    if (Number(row?.idLeague)!==league || !/^\d+$/.test(row.idEvent)) return [];
    // The basic schedule uses the generic event envelope, even for tennis and esports.
    const e=normalize("boxing",row);
    if(!e)return [];
    const day=row.dateEvent;
    const start=typeof day==="string" && /^\d{4}-\d{2}-\d{2}$/.test(day)
      && (!row.strTime || /^00:00/.test(row.strTime)) ? day : e.start;
    return [{...e,id:feed+":"+row.idEvent,start}];
  });
  if(events.length&&!valid.length)throw Error("unverified_league");
  return valid.filter(e=>e.start.length===10 ? e.start>=now.toISOString().slice(0,10) : Date.parse(e.start)>+now);
}
export async function schedule(feed:Calendar,now:Date,key:string){
  const events=[];
  for(const id of calendarLeagues[feed]){
    const res=await fetch("https://www.thesportsdb.com/api/v1/json/"+encodeURIComponent(key)+"/eventsnextleague.php?id="+id,
      {signal:AbortSignal.timeout(9000),redirect:"error"});
    if(!res.ok) throw Error("schedule_"+res.status);
    events.push(...fromSchedule(feed,id,await res.json(),now));
  }
  return {feed,updatedAt:now.toISOString(),provider:"TheSportsDB",
    events:Array.from(new Map(events.map(x=>[x.id,x])).values()).sort((a,b)=>a.start.localeCompare(b.start)).slice(0,100)};
}
