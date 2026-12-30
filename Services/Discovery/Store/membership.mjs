// Business logic receives verified Apple data through an adapter. No request
// can supply the environment, effective expiry, account name or server URL.
import {signedHost,storeEnabled,sandboxEnabled} from "../registry.mjs";
import {productionAlertsReady} from "../alerts.mjs";

const products=new Set(["horizon.mac.monthly","horizon.mac.annual"]);
const utf8=new TextEncoder();
const decimal=s=>typeof s==="string" && /^[0-9]{1,32}$/.test(s);
export const hex=bytes=>Array.from(new Uint8Array(bytes),b=>b.toString(16).padStart(2,"0")).join("");
const digest=async text=>hex(await crypto.subtle.digest("SHA-256",utf8.encode(text)));
const reply=(status,data)=>new Response(data ? JSON.stringify(data) : null,
  {status,headers:{"Content-Type":"application/json","Cache-Control":"no-store",
    ...(status===429?{"Retry-After":"60"}:{})}});
const validDate=d=>Number.isSafeInteger(d) && d>0;
// The Apple client does not expose cancellation on each lookup. Bound the
// entire read phase, and keep *all* writes outside the raced promise. A late
// Apple response can never occupy a slot, issue an approval or revoke it.
async function checkedRead(operation,ms) {
  let timer;
  const deadline=Date.now()+ms;
  try {
    const result=await Promise.race([operation(),new Promise((_,reject)=>{
      timer=setTimeout(()=>reject(Error()),ms);
    })]);
    if (Date.now()>=deadline) throw Error();
    return result;
  } finally { clearTimeout(timer); }
}
export function routeSettings(env,path) {
  if (path==="/membership" || path==="/membership/notifications") {
    return env.STORE_ENVIRONMENT==="Production" ? env : null;
  }
  if ((path!=="/membership/sandbox" && path!=="/membership/sandbox/notifications") || !sandboxEnabled(env))
    return null;
  if (env.STORE_ENVIRONMENT==="Sandbox") return env;
  return {...env,STORE_ENVIRONMENT:"Sandbox",STORE_NOTIFICATIONS:env.STORE_SANDBOX_NOTIFICATIONS};
}

// A single service budget shared across subscriptions, separate from the
// right to restore on another Mac. Zero pauses new registrations only.
export function hostLimit(env) {
  const limit=env.STORE_HOST_LIMIT;
  if (typeof limit!=="string" || !/^(0|[1-9][0-9]{0,5})$/.test(limit)) return null;
  return Number(limit);
}
export const configured=env=>storeEnabled(env) && !!env.STORE_RATE && decimal(env.STORE_GROUP) &&
  decimal(env.STORE_APP_ID) && Number.isSafeInteger(Number(env.STORE_APP_ID)) && Number(env.STORE_APP_ID)>0 &&
  /^[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)+$/.test(env.STORE_BUNDLE??"");
const matches=(t,cfg)=> t?.environment===cfg.STORE_ENVIRONMENT && t.bundleId===cfg.STORE_BUNDLE &&
  t.subscriptionGroupIdentifier===cfg.STORE_GROUP && products.has(t.productId) &&
  t.type==="Auto-Renewable Subscription" && t.inAppOwnershipType==="PURCHASED" &&
  decimal(t.originalTransactionId) && decimal(t.transactionId) &&
  typeof t.appTransactionId==="string" && /^[!-~]{1,256}$/.test(t.appTransactionId);

async function verifiedPurchase(jws,cfg,apple) {
  const presented=await apple.transaction(jws);
  if (!matches(presented,cfg) || presented.revocationDate!=null || presented.isUpgraded===true) return null;
  return presented;
}

export async function entitlement(jws,cfg,apple,now) {
  const presented=await verifiedPurchase(jws,cfg,apple);
  return presented ? currentPeriod(presented,cfg,apple,now) : null;
}

// Capture the account generation before asking Apple. A refund arriving
// during the first registration has no existing lease to find yet.
async function readEnrollment(jws,cfg,apple,now) {
  const presented=await verifiedPurchase(jws,cfg,apple);
  if (!presented) return null;
  const {account}=await fingerprints(presented,cfg);
  const grants=cfg.STORE_ACCOUNTS.getByName(account);
  const generation=await grants.generation();
  const period=await currentPeriod(presented,cfg,apple,now,true);
  if (!period || period.account!==account) return null;
  return {...period,grants,generation};
}

async function fingerprints(t,cfg) {
  const prefix=cfg.STORE_ENVIRONMENT+"/"+cfg.STORE_BUNDLE+"/";
  return {account:(cfg.STORE_ENVIRONMENT==="Sandbox"?"test-":"")+await digest(prefix+"account/"+t.appTransactionId),
    period:await digest(prefix+"period/"+t.transactionId)};
}

async function currentPeriod(presented,cfg,apple,now,notice=false) {
  // A locally signed transaction can still represent a later refund. Ask
  // Apple about this exact subscription on every lease renewal.
  const status=await apple.status(presented.originalTransactionId);
  if (status?.environment!==cfg.STORE_ENVIRONMENT || status.bundleId!==cfg.STORE_BUNDLE ||
      (cfg.STORE_ENVIRONMENT==="Production" && String(status.appAppleId)!==cfg.STORE_APP_ID)) return null;
  const groups=status.data?.filter(group=>group.subscriptionGroupIdentifier===cfg.STORE_GROUP);
  if (groups?.length!==1) return null;
  const rows=groups[0].lastTransactions?.filter(r=>r.originalTransactionId===presented.originalTransactionId);
  if (rows?.length!==1) return null;
  const row=rows[0];
  if (!row.signedTransactionInfo) return null;
  const latest=await apple.currentTransaction(row.signedTransactionInfo);
  if (!matches(latest,cfg) || latest.appTransactionId!==presented.appTransactionId ||
      latest.originalTransactionId!==presented.originalTransactionId ||
      !validDate(latest.expiresDate) || !validDate(latest.purchaseDate) || latest.purchaseDate>now+30000)
    return null;
  // A delayed notification for an earlier period can never withdraw its successor.
  if (latest.transactionId!==presented.transactionId) {
    if (!notice || !validDate(presented.purchaseDate) || latest.purchaseDate<presented.purchaseDate) return null;
    return {...await fingerprints(presented,cfg),until:0};
  }
  if (latest.productId!==presented.productId || ![1,2,3,4,5].includes(row.status)) return null;
  const {account,period}=await fingerprints(latest,cfg);
  const inactive={account,period,until:0};
  if (latest.revocationDate!=null || latest.isUpgraded===true || ![1,4].includes(row.status)) return inactive;
  let end=latest.expiresDate;
  if (row.status===4) {
    if (!row.signedRenewalInfo) return null;
    const renewal=await apple.renewal(row.signedRenewalInfo);
    if (renewal.environment!==cfg.STORE_ENVIRONMENT || renewal.originalTransactionId!==latest.originalTransactionId ||
        renewal.productId!==latest.productId || !validDate(renewal.gracePeriodExpiresDate)) return null;
    end=renewal.gracePeriodExpiresDate;
  }
  if (end<=now) return inactive;
  return {account,period,until:Math.floor(Math.min(end,now+1800000)/1000)};
}

const compactJWS=text=>typeof text==="string" && /^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(text);
async function bodyText(request,limit) {
  const length=Number(request.headers.get("content-length"));
  if (!Number.isInteger(length) || length<64 || length>limit || !request.body) return null;
  const reader=request.body.getReader();
  const bytes=new Uint8Array(length);
  let count=0;
  for (;;) {
    const {value,done}=await reader.read();
    if (done) break;
    if (value.length>length-count) { await reader.cancel(); return null; }
    bytes.set(value,count);
    count+=value.length;
  }
  if (count!==length) return null;
  return new TextDecoder("utf-8",{fatal:true}).decode(bytes);
}

// App Store Server Notifications V2 are hints to re-check a specific period.
// They cannot enroll a Mac, extend an approval, send an alert or grant control.
// Keep disabled until the matching notice and Apple configuration are published.
export async function receiveNotice(request,env,provider,timeoutMs=10000) {
  if (env.STORE_NOTIFICATIONS!=="enabled") return reply(404);
  if (!configured(env)) return reply(503);
  if (request.method!=="POST" || request.headers.has("origin") || request.headers.has("content-encoding") ||
      !/^application\/json(?:\s*;\s*charset=utf-8)?$/i.test(request.headers.get("content-type")??"")) return reply(400);
  let payload;
  try {
    const envelope=JSON.parse(await bodyText(request,65536));
    payload=envelope?.signedPayload;
    if (!compactJWS(payload)) return reply(400);
  } catch { return reply(400); }
  try {
    const limit=await env.STORE_RATE.limit({key:"apple-notices"});
    if (!limit.success) return reply(429);
    const decision=await checkedRead(()=>readNotice(env,provider,payload),timeoutMs);
    if (decision instanceof Response) return decision;
    const {grants,period,now}=decision;
    await grants.invalidate(period,now);
    return reply(204);
  } catch { return reply(503); }
}

async function readNotice(env,provider,payload) {
    const apple=await provider(env);
    const event=await apple.notification(payload);
    if (!event || event.version!=="2.0" || !validDate(event.signedDate) ||
        event.signedDate>Date.now()+60000) return reply(400);
    if (!["REFUND","EXPIRED","GRACE_PERIOD_EXPIRED","REVOKE","DID_FAIL_TO_RENEW"].includes(event.notificationType))
      return reply(204);
    const data=event.data;
    if (data?.environment!==env.STORE_ENVIRONMENT || data.bundleId!==env.STORE_BUNDLE ||
        (env.STORE_ENVIRONMENT==="Production" && String(data.appAppleId)!==env.STORE_APP_ID) ||
        !compactJWS(data.signedTransactionInfo)) return reply(400);
    const transaction=await apple.transaction(data.signedTransactionInfo);
    if (!matches(transaction,env)) return reply(400);
    // All issued leases expire in 30 minutes. Older events cannot invalidate
    // an approval based on newer data. Do not repeat old lookups on replay.
    const now=Date.now();
    if (now-event.signedDate>1860000) return reply(204);
    const {account,period}=await fingerprints(transaction,env);
    const grants=env.STORE_ACCOUNTS.getByName(account);
    if (!await grants.beginNotice(period)) return reply(204);
    const result=await currentPeriod(transaction,env,apple,now,true);
    if (!result) return reply(503);
    return result.until ? reply(204) : {grants,period,now};
}

export async function enroll(request,env,provider,timeoutMs=10000) {
  if (!configured(env) || hostLimit(env)===null) return reply(503);
  const issued=request.headers.get("x-hz-time");
  const now=Date.now();
  const scope=request.headers.get("x-hz-scope");
  if (request.method!=="POST" || request.headers.has("origin") || request.headers.has("content-encoding") ||
      request.headers.get("content-type")!=="application/octet-stream" ||
      !["connections","alerts","both"].includes(scope) ||
      !/^\d{10}$/.test(issued) || Math.abs(now/1000-Number(issued))>45) return reply(400);
  let jws,host;
  try {
    jws=await bodyText(request,24576);
    if (!compactJWS(jws)) return reply(400);
    host=await signedHost(request,utf8.encode("Horizon/store/1/"+issued+"/"+scope+"/"+jws));
    if (!host || request.headers.get("x-hz-registration")===env.BRIDGE_KEY) return reply(403);
  } catch { return reply(400); }
  try {
    // Per-location overload protection before Apple or durable storage.
    const limit=await env.STORE_RATE.limit({key:"purchase-validation"});
    if (!limit.success) return reply(429);
    const proof=await checkedRead(async()=>readEnrollment(jws,env,await provider(env),now),timeoutMs);
    if (!proof) return reply(403);
    const {account,period,until,grants,generation}=proof;
    // A slow upload must not revive a stale signed request or approve an
    // already-ended period, even for a moment.
    const checked=Date.now();
    if (Math.abs(checked/1000-Number(issued))>45 || (until && until*1000<=checked)) return reply(409);
    const alerts=scope!=="connections" && await productionAlertsReady(env);
    const connections=scope!=="alerts";
    if (!until) {
      await grants.invalidate(period,now);
      return reply(403);
    }
    if (!alerts && !connections) return reply(503);
    // Only a current Apple-verified transaction may reserve a place.
    // Do not store a receipt, pairing, account ID or device name here.
    const budget=env.STORE_ACCOUNTS.getByName("hosting-capacity-v1");
    if (!await budget.reserveHost(host,until)) return reply(429);
    if (!await grants.admit({host,period,now,issued:Number(issued),until,alerts,connections,generation})) return reply(409);
    return reply(200,{account,until,alerts,connections});
  } catch {
    // Never log StoreKit data, device keys, provider errors or response bodies.
    return reply(503);
  }
}
