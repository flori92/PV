import webpush from "npm:web-push@3.6.7";
import {acceptedEndpoint,fetchFeed,fetchMatches,message,type Plan} from "./events.ts";

const env=(key:string)=>Deno.env.get(key)??"";
async function rpc(name:string,args:Record<string,unknown>={}){
  const key=env("SUPABASE_SERVICE_ROLE_KEY");
  const r=await fetch(env("SUPABASE_URL")+"/rest/v1/rpc/"+name,{
    method:"POST",headers:{apikey:key,authorization:"Bearer "+key,"content-type":"application/json"},
    body:JSON.stringify(args),signal:AbortSignal.timeout(9000),
  });
  if(!r.ok) throw Error(name);
  return r.status===204?null:r.json();
}
type Job={id:string;device:string;kind:string;locale:string;payload:Parameters<typeof message>[1];subscription:{endpoint:string;keys:{auth:string;p256dh:string}}};
type Keys={publicKey:string;privateKey:string};
async function deliver(job:Job,keys:Keys){
  const {subscription,id,device}=job;
  try{
    if(!acceptedEndpoint(subscription.endpoint)) return {id,device,status:410};
    const data={...message(job.kind,job.payload,job.locale),id};
    const request=webpush.generateRequestDetails(subscription,JSON.stringify(data),{
      // Un téléphone éteint reçoit encore le journal des heures plus tard, mais pas un but dépassé.
      TTL:({journal:21600,final:7200,kickoff:2400} as Record<string,number>)[job.kind]??600,urgency:job.kind==="journal"?"normal":"high",vapidDetails:{...keys,subject:"https://predvibe.app"},
    });
    const headers=new Headers(request.headers);
    headers.delete("Content-Length");
    const response=await fetch(subscription.endpoint,{method:"POST",headers,body:request.body,redirect:"error",signal:AbortSignal.timeout(4500)});
    await response.body?.cancel();
    return {id,device,status:response.status};
  }catch{return {id,device,status:503};}
}
Deno.serve(async req=>{
  const token=req.headers.get("x-sync-secret")??"";
  if(req.method!=="POST"||token.length<32||await rpc("worker_authorize",{p_secret:token}).catch(()=>false)!==true)
    return new Response("Forbidden",{status:403});
  let keys=await rpc("worker_fan_keys",{p_keys:null});
  if(!keys)keys=await rpc("worker_fan_keys",{p_keys:webpush.generateVAPIDKeys()});
  if((await req.json().catch(()=>({})))?.action==="init")return Response.json({ready:!!keys,footballConfigured:!!env("API_FOOTBALL_KEY")});
  let matches=0;
  try{
    if(env("API_FOOTBALL_KEY")){
      const ids:string[]=await rpc("worker_fan_plan");
      if(ids.length){
        const rows=await fetchMatches(ids,env("API_FOOTBALL_KEY"));
        await rpc("worker_fan_feed",{p_rows:rows});
        matches=rows.length;
      }
    }
  }catch{console.error("fan-live: provider unavailable");}
  try{
    const plan:Plan[]=await rpc("worker_feed_plan");
    for(const p of plan){
      const feed=await fetchFeed(p,env("SPORTSDB_KEY")||"123");
      await rpc("worker_feed_store",{p_fixture:p.fixture,p_source:feed.source,p_events:feed.events,p_stats:feed.stats});
      matches++;
    }
  }catch(e){console.error("fan-live: feed",(e as Error).message);}
  const jobs:Job[]=await rpc("worker_fan_outbox");
  let delivered=0;
  for(let i=0;i<jobs.length;i+=15){
    const rows=await Promise.all(jobs.slice(i,i+15).map(j=>deliver(j,keys)));
    await rpc("worker_fan_ack",{p_rows:rows});
    delivered+=rows.filter(r=>r.status>=200&&r.status<300).length;
  }
  return Response.json({matches,queued:jobs.length,delivered});
});
