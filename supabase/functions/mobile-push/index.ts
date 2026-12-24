import {createClient} from "npm:@supabase/supabase-js@2";
import {importPKCS8, SignJWT} from "npm:jose@6";

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
async function authorize(account) {
  const url = "https://oauth2.googleapis.com/token";
  const key = await importPKCS8(account.private_key,"RS256");
  const assertion = await new SignJWT({scope:"https://www.googleapis.com/auth/firebase.messaging"})
    .setProtectedHeader({alg:"RS256"}).setIssuer(account.client_email).setAudience(url)
    .setIssuedAt().setExpirationTime("10m").sign(key);
  const response = await fetch(url,{method:"POST",body:new URLSearchParams({
    grant_type:"urn:ietf:params:oauth:grant-type:jwt-bearer", assertion
  }),signal:AbortSignal.timeout(10000)});
  if (!response.ok) throw new Error("Falha ao autenticar FCM");
  return (await response.json()).access_token;
}

export function payload(job) {
  const {items,category,uid,aquarium,deadline}=job;
  const first=items[0];
  let body=first.title;
  if (category==="rotina_prevista") body="Hoje: "+first.name;
  if (category==="tpa") body="Hoje é dia de troca parcial de água.";
  if (category==="sem_medicao") body="Há mais de 45 dias sem medições. Que tal registrar os parâmetros?";
  if (first.expiry) {
    const date=first.expiry.split("-").reverse().join("/");
    body=(items.length===1 ? first.name+" vence" : items.length+" itens vencem")+
      (category==="item_validade_hoje" ? " hoje, " : " em ")+date+".";
  }
  return {uid,category,id:first.id,date:first.date||"",title:(aquarium||"Controle de Aquário").slice(0,90),
    body:body.slice(0,220),expires:String(Date.parse(deadline))};
}

Deno.serve(async req=>{
  if(req.method!=="POST") return new Response(null,{status:405});
  const input=await req.json().catch(()=>null);
  if(!/^[a-f0-9-]{36}$/.test(input?.key)) return new Response(null,{status:403});
  const {data,error}=await db.rpc("mobile_batch",{p_key:input.key});
  if(error) return new Response(null,{status:500});
  if(!data?.length) return new Response(null,{status:204});
  const account=JSON.parse(Deno.env.get("FCM_SERVICE_ACCOUNT")||"{}");
  if(!account.private_key) return new Response(null,{status:503});
  const access=await authorize(account);
  const done:string[]=[], invalid:string[]=[];
  await Promise.all(data.map(async job=>{
    const content=payload(job);
    const seconds=Math.floor((Number(content.expires)-Date.now())/1000);
    if(seconds<=0) return;
    try {
      const result=await fetch("https://fcm.googleapis.com/v1/projects/"+account.project_id+"/messages:send",{
        method:"POST",headers:{Authorization:"Bearer "+access,"Content-Type":"application/json"},
        body:JSON.stringify({message:{token:job.token,data:content,android:{priority:"high",ttl:seconds+"s"}}}),
        signal:AbortSignal.timeout(15000)
      });
      if(result.ok) done.push(job.lease);
      else if((await result.json()).error?.details?.some(d=>d.errorCode==="UNREGISTERED")) invalid.push(job.lease);
      else console.warn("FCM",result.status);
    } catch {console.warn("Envio pendente de nova tentativa");}
  }));
  const finished=await db.rpc("mobile_finish",{p_done:done,p_invalid:invalid});
  return new Response(null,{status:finished.error?500:204});
});
