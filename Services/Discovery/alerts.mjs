// Only enabled on separately provisioned deployments. The APNs token is in
// the request body, never a query, room name, log or persistent record.
import {registeredPermission,registryFor,storeEnabled} from "./registry.mjs";
const empty = status => new Response(null,{status,headers:{"Cache-Control":"no-store"}});
const hex = bytes => Array.from(bytes,b=>b.toString(16).padStart(2,"0")).join("");
const url64 = bytes => btoa(String.fromCharCode(...bytes)).replaceAll("+","-").replaceAll("/","_").replace(/=+$/,"");
const encode = value => new TextEncoder().encode(value);
const field = obj => url64(encode(JSON.stringify(obj)));
const nowSeconds = () => Math.floor(Date.now()/1000);
const validTopic = topic => typeof topic==="string" && /^[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)+$/.test(topic)
  && topic.length<=180;

// Validate the deployment before promising delivery to a subscriber. This
// is a local capability check. No device token or network call is involved.
export async function productionAlertsReady(env) {
  if (env.APNS_ENVIRONMENT!=="production" || !env.ALERT_BUDGET || !validTopic(env.APNS_TOPIC) ||
      typeof env.APNS_PRIVATE_KEY!=="string" || !env.APNS_PRIVATE_KEY || env.APNS_KEY_ID===env.STORE_KEY_ID)
    return false;
  try {
    await authorization(env,nowSeconds());
    return true;
  } catch { return false; }
}

function valid(body, env, now) {
  return body.length >= 42 && body.length <= 154 && body[0] === 1 &&
    ["development","production"].includes(env.APNS_ENVIRONMENT) &&
    body[1] === (env.APNS_ENVIRONMENT === "production" ? 1 : 0) &&
    Math.abs(now - Number(new DataView(body.buffer,body.byteOffset).getBigUint64(2))) <= 30;
}

export async function requestAlert(request,env) {
  if (!env.ALERT_BUDGET || !(registryFor(env) || storeEnabled(env)) || !env.APNS_PRIVATE_KEY) return empty(404);
  const len = Number(request.headers.get("content-length"));
  if (request.method !== "POST" || request.headers.has("origin") ||
      request.headers.get("content-type") !== "application/octet-stream" ||
      request.headers.has("content-encoding") || !Number.isInteger(len) || len<42 || len>154) return empty(400);
  try {
    const body = new Uint8Array(await request.arrayBuffer());
    const now = nowSeconds();
    if (body.length !== len || !valid(body,env,now)) return empty(400);
    const proof = new Uint8Array([...encode("Horizon/task-alert/1/"),...body]);
    const host = await registeredPermission(request,env,proof,"alert",now);
    if (!host) return empty(403);
    const budget = env.ALERT_BUDGET.get(env.ALERT_BUDGET.idFromName(host));
    return await budget.fetch("https://internal.invalid/",{method:"POST",body});
  } catch { return empty(503); }
}

// Keep the JWT only in this isolate. Drop it on a signing-key change.
let cached;
async function authorization(env,now) {
  const {APNS_KEY_ID:kid,APNS_TEAM_ID:iss,APNS_PRIVATE_KEY:pem} = env;
  if (![kid,iss].every(id=>typeof id==="string" && /^[A-Z0-9]{10}$/.test(id))) throw Error();
  const raw = Uint8Array.from(atob(pem.replace(/-----[A-Z ]+-----|\s/g,"")),c=>c.charCodeAt(0));
  const id = iss+kid+hex(new Uint8Array(await crypto.subtle.digest("SHA-256",raw)));
  if (cached?.id===id && now>=cached.at && now-cached.at<2700) return cached.bearer;
  const key = await crypto.subtle.importKey("pkcs8",raw,{name:"ECDSA",namedCurve:"P-256"},false,["sign"]);
  const message = field({alg:"ES256",kid})+"."+field({iss,iat:now});
  const sig = await crypto.subtle.sign({name:"ECDSA",hash:"SHA-256"},key,encode(message));
  const bearer = "bearer "+message+"."+url64(new Uint8Array(sig));
  cached = {id,at:now,bearer};
  return bearer;
}

export async function deliver(body,env,send = fetch) {
  const now = nowSeconds();
  if (!valid(body,env,now) || !validTopic(env.APNS_TOPIC)) return empty(400);
  const domain = body[1] ? "api.push.apple.com" : "api.sandbox.push.apple.com";
  const authorizationHeader = await authorization(env,now);
  // Count the delivery window from the signed event. Clock skew cannot
  // extend the window past five minutes from this Worker's receipt.
  const issued = Number(new DataView(body.buffer,body.byteOffset).getBigUint64(2));
  const expires = Math.min(issued,now) + 300;
  // No external URL, body, badge or text supplied by a device. No automatic retries.
  const result = await send("https://"+domain+"/3/device/"+hex(body.subarray(26)),{
    method:"POST",redirect:"manual",signal:AbortSignal.timeout(5000),
    headers:{"authorization":authorizationHeader,"apns-topic":env.APNS_TOPIC,
      "apns-push-type":"alert","apns-priority":"10","apns-expiration":String(expires),
      "apns-collapse-id":hex(body.subarray(10,26)),"content-type":"application/json"},
    body:JSON.stringify({aps:{alert:{title:"Horizon",body:"Check your Mac for a task update."},sound:"default"},
      horizon:"check-in"})
  });
  // The provider's response headers settle this one-shot attempt. A stream
  // cleanup failure must not misreport an accepted alert as an unknown send.
  try { await result.body?.cancel(); } catch {}
  return empty(result.status===200 ? 202 : result.status===410 ? 410 : 503);
}

export function reserve(previous,id,now) {
  const recent = (previous??[]).filter(entry=>entry.time>now-3600);
  if (recent.some(entry=>entry.id===id) || recent.length>=24 ||
      recent.filter(entry=>entry.time>now-60).length>=4) return null;
  return [...recent,{id,time:now}];
}

// One per approved host. Serialize the limits before external I/O. Store
// only random event nonces + times for an hour, including unknown outcomes.
export class AlertBudget {
  constructor(ctx,env) { this.ctx=ctx; this.env=env; }
  async fetch(request) {
    try {
      const body = new Uint8Array(await request.arrayBuffer());
      const now = nowSeconds();
      if (!valid(body,this.env,now)) return empty(400);
      const storage = this.ctx.storage;
      const saved = await storage.transaction(async tx=>{
        const next = reserve(await tx.get("recent"),hex(body.subarray(10,26)),now);
        if (!next) return false;
        await tx.put("recent",next);
        await tx.setAlarm((next[0].time+3601)*1000);
        return true;
      });
      return saved ? await deliver(body,this.env) : empty(429);
    } catch { return empty(503); }
  }
  async alarm() {
    const now = nowSeconds();
    await this.ctx.storage.transaction(async tx=>{
      const recent = (await tx.get("recent")??[]).filter(entry=>entry.time>now-3600);
      if (!recent.length) return tx.delete("recent");
      await tx.put("recent",recent);
      await tx.setAlarm((recent[0].time+3601)*1000);
    });
  }
}
