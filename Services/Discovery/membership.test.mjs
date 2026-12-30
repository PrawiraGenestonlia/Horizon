import assert from "node:assert/strict";
import test from "node:test";
import {randomBytes} from "node:crypto";
import {enroll,entitlement,receiveNotice,routeSettings,hostLimit} from "./Store/membership.mjs";
import {waitAdmission} from "./bridge.mjs";
import {registrationID,acceptsAccount} from "./registry.mjs";

const now=Date.now(), s=Math.floor(now/1000);
const id="102",group="30",bundle="org.example.host";
const cfg={STORE_ENVIRONMENT:"Production",STORE_APP_ID:"10",STORE_BUNDLE:bundle,STORE_GROUP:group,STORE_HOST_LIMIT:"1"};
const tx={environment:"Production",transactionId:"55",originalTransactionId:"33",appTransactionId:id,
  subscriptionGroupIdentifier:group,productId:"horizon.mac.monthly",bundleId:bundle,inAppOwnershipType:"PURCHASED",
  type:"Auto-Renewable Subscription",purchaseDate:now-10000,expiresDate:now+7*86400000};
const record={originalTransactionId:"33",status:1,signedTransactionInfo:"latest",signedRenewalInfo:"renewal"};
const apple=({presented={},latest={},row={},renew={},status={}}={})=>({
  transaction:async()=>({...tx,...presented}),
  currentTransaction:async token=>{assert.equal(token,"latest");return {...tx,...latest};},
  renewal:async()=>({...tx,gracePeriodExpiresDate:now+180000,...renew}),
  status:async original=>{
    assert.equal(original,"33");
    return {environment:"Production",appAppleId:10,bundleId:bundle,...status,
      data:[{subscriptionGroupIdentifier:group,lastTransactions:[{...record,...row}]}]};
  }
});
test("two subscription periods restore under one Apple Account, not across accounts",async()=>{
  const grant=await entitlement("receipt",cfg,apple(),now);
  assert.equal(grant.until,s+1800);
  assert.match(grant.account,/^[0-9a-f]{64}$/);
  const other=async change=>entitlement("receipt",cfg,apple({latest:change,presented:change}),now);
  const annual=await other({productId:"horizon.mac.annual",transactionId:"56"});
  assert.equal(annual.account,grant.account);
  assert.notEqual(annual.period,grant.period);
  assert.notEqual((await other({appTransactionId:"103"})).account,grant.account);
  assert.equal((await other({expiresDate:now+31000})).until,s+31);
});
test("sandbox and live receipts cannot cross routes or inherit approval after test access ends",async()=>{
  const env={...cfg,STORE_ACCOUNTS:{},STORE_NOTIFICATIONS:"enabled"};
  const dual={...env,STORE_ALLOW_SANDBOX:"enabled"};
  const testOnly={...env,STORE_ENVIRONMENT:"Sandbox"};
  const path="/membership/sandbox";
  assert.equal(routeSettings(env,path),null);
  assert.equal(routeSettings(testOnly,"/membership"),null);
  assert.equal(routeSettings(testOnly,path),testOnly);
  assert.equal(routeSettings(dual,path+"/other"),null);
  const sandbox=routeSettings(dual,path);
  assert.equal(sandbox.STORE_ENVIRONMENT,"Sandbox");
  assert.equal(routeSettings(dual,path+"/notifications").STORE_NOTIFICATIONS,undefined);
  assert.equal(routeSettings(dual,"/membership/notifications").STORE_NOTIFICATIONS,"enabled");
  assert.equal(dual.STORE_ENVIRONMENT,"Production");
  const appleTest=apple({presented:{environment:"Sandbox"},latest:{environment:"Sandbox"},status:{environment:"Sandbox"}});
  assert.equal(await entitlement("sample",sandbox,apple(),now),null);
  assert.equal(await entitlement("sample",env,appleTest,now),null);
  const trial=await entitlement("sample",sandbox,appleTest,now);
  const paid=await entitlement("sample",env,apple(),now);
  assert.match(trial.account,/^test-[0-9a-f]{64}$/);
  assert.notEqual(trial.account.slice(5),paid.account);
  for (const [settings,live,test] of [[env,true,false],[dual,true,true],[testOnly,false,true]]) {
    assert.equal(acceptsAccount(settings,trial.account),test);
    assert.equal(acceptsAccount(settings,paid.account),live);
    assert.equal(acceptsAccount(settings,"hosting-capacity-v1"),false);
  }
});
test("invalid budgets fail closed and service saturation cannot grant a host",async()=>{
  const key=await signer();
  for(const limit of [undefined,"","-1","2.0","03",null,100]) assert.equal(hostLimit({STORE_HOST_LIMIT:limit}),null);
  assert.equal(hostLimit({STORE_HOST_LIMIT:"0"}),0);
  let reservations=0;
  const env={...cfg,STORE_RATE:{limit:async()=>({success:true})},STORE_ACCOUNTS:{getByName:name=>({
    generation:async()=>"initial",
    reserveHost:async(host,until)=>{
      assert.equal(name,"hosting-capacity-v1");
      assert.match(host,/^host-v1:[0-9a-f]{64}$/);
      assert.ok(until>s);
      reservations++; return false;
    },
    admit:async()=>assert.fail("no host can be approved on a full service")
  })}};
  assert.equal((await enroll(await request(key),{...env,STORE_HOST_LIMIT:undefined},async()=>apple())).status,503);
  assert.equal((await enroll(await request(key),env,async()=>apple({latest:{environment:"Sandbox"}}))).status,403);
  assert.equal(reservations,0);
  assert.equal((await enroll(await request(key),env,async()=>apple())).status,429);
  assert.equal(reservations,1);
});
test("client proof alone never grants service, including product and environment mismatch",async()=>{
  for (const changes of [{presented:{revocationDate:now}},{presented:{appTransactionId:""}},
      {status:{appAppleId:11}},{status:{environment:"Sandbox"}},{status:{bundleId:"other"}},
      ...[{bundleId:"other"},{transactionId:"56"},{appTransactionId:"103"},{originalTransactionId:"777"},
      {subscriptionGroupIdentifier:"other"},{type:"Consumable"},{productId:"horizon.mac.annual"},
      {environment:"Xcode"},{inAppOwnershipType:"FAMILY_SHARED"},{expiresDate:undefined}].map(latest=>({latest}))]) {
    assert.equal(await entitlement("receipt",cfg,apple(changes),now),null);
  }
  const none=await entitlement("receipt",cfg,apple({row:{signedTransactionInfo:null}}),now);
  assert.equal(none,null);
});
test("refund, replacement, expiry and billing retry close the matching period, grace is bounded",async()=>{
  for (const changes of [{latest:{revocationDate:now}},{latest:{isUpgraded:true}},{latest:{expiresDate:now}},
      ...[2,3,5].map(status=>({row:{status}}))]) {
    assert.equal((await entitlement("receipt",cfg,apple(changes),now)).until,0);
  }
  const grace={row:{status:4},latest:{expiresDate:now-100}};
  assert.equal((await entitlement("receipt",cfg,apple(grace),now)).until,s+180);
  assert.equal(await entitlement("receipt",cfg,apple({...grace,renew:{originalTransactionId:"32"}}),now),null);
  assert.equal((await entitlement("receipt",cfg,apple({...grace,renew:{gracePeriodExpiresDate:now}}),now)).until,0);
});
const signer=()=>crypto.subtle.generateKey({name:"ECDSA",namedCurve:"P-256"},true,["sign","verify"]);
const raw=async key=>Buffer.from(await crypto.subtle.exportKey("raw",key.publicKey));
const sign=async(key,content)=>Buffer.from(await crypto.subtle.sign(
  {name:"ECDSA",hash:"SHA-256"},key.privateKey,Buffer.from(content))).toString("base64");
const proof="test."+randomBytes(42).toString("base64url")+".data";
async function request(key,scope="connections",issued=s){
  return new Request("https://test.invalid/membership",{method:"POST",body:proof,headers:{
    "Content-Type":"application/octet-stream","Content-Length":String(proof.length),
    "X-HZ-Registration":(await raw(key)).toString("base64"),"X-HZ-Time":String(issued),"X-HZ-Scope":scope,
    "X-HZ-Host":await sign(key,"Horizon/store/1/"+issued+"/"+scope+"/"+proof)}});
}
test("host approval binds scope and device, protects the pilot and never stores transaction text",async()=>{
  const key=await signer(),other=await signer(),saved=new Map();
  const env={...cfg,STORE_RATE:{limit:async()=>({success:true})}, STORE_ACCOUNTS:{getByName:account=>({
    generation:async()=>"initial",reserveHost:async()=>true,
    admit:async grant=>{ saved.set(account,grant); return true; },
    permits:async (host,scope)=>saved.get(account)?.host===host && scope==="wait"
  })}};
  let calls=0;
  const submit=(req,options=env)=>enroll(req,options,async()=>{calls++;return apple()});
  for (const bad of [await request(key,"connections",s-80),await request(key,"invalid")])
    assert.equal((await submit(bad)).status,400);
  const altered=await request(key);
  altered.headers.set("X-HZ-Scope","both");
  assert.equal((await submit(altered)).status,403);
  assert.equal((await submit(await request(key),{...env,STORE_RATE:null})).status,503);
  const busy=await submit(await request(key),{...env,STORE_RATE:{limit:async()=>({success:false})}});
  assert.equal(busy.status,429);
  assert.equal(busy.headers.get("retry-after"),"60");
  assert.equal(busy.headers.get("cache-control"),"no-store");
  assert.equal(calls,0);
  const grant=await (await submit(await request(key))).json();
  assert.equal(grant.alerts,false);
  assert.equal(saved.get(grant.account).host,await registrationID(await raw(key)));
  assert(!JSON.stringify([...saved]).includes(proof));
  const room=randomBytes(32).toString("base64");
  const wait=async (k,account)=>waitAdmission(new Request("https://test.invalid/wait",{headers:{
    "upgrade":"websocket","x-hz-room":room,"x-hz-time":String(s),"x-hz-registration":(await raw(k)).toString("base64"),
    "x-hz-account":account,"x-hz-host":await sign(k,"Horizon/wait/1/"+room+"/"+s)}}),env,s);
  assert.equal(await wait(key,grant.account),room);
  assert.equal(await wait(other,grant.account),null);
  assert.equal(await wait(key,"a".repeat(64)),null);
  assert.equal(await wait(key,""),null);
  assert.equal((await enroll(await request(key),env,async()=>{throw Error("offline")})).status,503);
});

test("account identity matches the Mac and does not assume a numeric download ID",async()=>{
  const a=await entitlement("receipt",cfg,apple(),now);
  assert.equal(a.account,"70a9d63031725fbe513fb4d8c6ca4941a389c92fe329e694892de4a169359175");
  const opaque={appTransactionId:"app-test-opaque"};
  const b=await entitlement("receipt",cfg,apple({presented:opaque,latest:opaque}),now);
  assert.notEqual(a.account,b.account);
});

test("one day of renewals stays covered only with fresh approval",async()=>{
  const grants=[];
  for(let elapsed=0;elapsed<=86400;elapsed+=1200) {
    const renewal=await entitlement("receipt",cfg,apple(),now+elapsed*1000);
    const last=grants.at(-1);
    if(last) {
      assert.equal(renewal.account,last.account);
      assert.equal(renewal.period,last.period);
      assert.ok(last.until>s+elapsed);
    }
    assert.equal(renewal.until,s+elapsed+1800);
    grants.push(renewal);
  }
  assert.equal(grants.length,73);
  const refunded=await entitlement("receipt",cfg,apple({row:{status:5}}),now+86401*1000);
  assert.equal(refunded.until,0);
});

test("an alert-only Mac never acquires fallback and missing provider settings stay disabled",async()=>{
  const key=await signer();
  const provider=await signer();
  const pem=Buffer.from(await crypto.subtle.exportKey("pkcs8",provider.privateKey)).toString("base64");
  const permissions=[];
  const env={...cfg,STORE_ACCOUNTS:{getByName:()=>({
    generation:async()=>"initial",reserveHost:async()=>true,
    admit:async grant=>{permissions.push(grant);return true;}
  })},STORE_RATE:{limit:async()=>({success:true})},ALERT_BUDGET:{},
    APNS_ENVIRONMENT:"production",APNS_PRIVATE_KEY:pem,APNS_KEY_ID:"TESTKEY123",
    APNS_TEAM_ID:"EXAMPLE456",APNS_TOPIC:"org.example.phone"};
  const submit=async(scope,settings)=>enroll(await request(key,scope),settings,async()=>apple());
  for (const bad of [{APNS_TEAM_ID:""},{APNS_ENVIRONMENT:"development"},{APNS_TOPIC:"bad..topic"},
    {APNS_KEY_ID:"broken"},{STORE_KEY_ID:env.APNS_KEY_ID},{APNS_PRIVATE_KEY:"not-key-material"}]) {
    assert.equal((await submit("alerts",{...env,...bad})).status,503);
  }
  assert.equal(permissions.length,0);
  assert.equal((await submit("alerts",env)).status,200);
  assert.deepEqual(permissions.map(p=>[p.alerts,p.connections]),[[true,false]]);
  // A rotation to a broken key must not reuse the previously cached token.
  const fallback=await submit("both",{...env,APNS_PRIVATE_KEY:"invalid"});
  assert.equal(fallback.status,200);
  assert.equal((await fallback.json()).alerts,false);
  assert.deepEqual(permissions.map(p=>[p.alerts,p.connections]),[[true,false],[false,true]]);
});

async function notice({event={},data={},latest={},row={},presented={},provider={},settings={},timeoutMs,
    payload=proof,body=JSON.stringify({signedPayload:payload}),enrolled=true,method="POST"}={}) {
  const changed=[];
  let checked=0,lookups=0;
  const env={...cfg,STORE_NOTIFICATIONS:"enabled",STORE_RATE:{limit:async()=>({success:true})},
    STORE_ACCOUNTS:{getByName:account=>({
      beginNotice:async period=>{lookups++; return enrolled;},
      invalidate:async period=>changed.push({account,period}),
      admit:async()=>assert.fail("Apple notices must never grant a lease")
    })},...settings};
  const request=new Request("https://test.invalid/membership/notifications",{method,body,headers:{
    "content-type":"application/json; charset=utf-8","content-length":String(Buffer.byteLength(body))}});
  const mock=apple({latest,row,presented});
  const adapter=async()=>({...mock,
    notification:async token=>{
      assert.equal(token,proof);
      return {notificationType:"REFUND",version:"2.0",signedDate:now,
        data:{bundleId:bundle,appAppleId:10,environment:"Production",signedTransactionInfo:proof,...data},...event};
    },
    status:async id=>{checked++;return mock.status(id);},...provider});
  const response=await receiveNotice(request,env,adapter,timeoutMs);
  assert.equal(await response.text(),"");
  return {status:response.status,changed,checked,lookups};
}
test("timeouts leave no late enrollment, capacity reservation or withdrawal",async()=>{
  const key=await signer();
  const writes=[];
  const env={...cfg,STORE_RATE:{limit:async()=>({success:true})},STORE_ACCOUNTS:{getByName:()=>({
    generation:async()=>"initial",reserveHost:async()=>{writes.push("reserve");return true;},
    admit:async()=>{writes.push("grant");return true;}
  })}};
  let release;
  const late=new Promise(resolve=>{release=resolve;});
  const status=async id=>{await late;return apple().status(id);};
  const response=await enroll(await request(key),env,async()=>({...apple(),status}),15);
  assert.equal(response.status,503);
  assert.equal(await response.text(),"");
  const withdrawal=await notice({provider:{status:async id=>{
    await late;
    return apple({row:{status:5}}).status(id);
  }},timeoutMs:15});
  assert.equal(withdrawal.status,503);
  release();
  await new Promise(resolve=>setTimeout(resolve,30));
  assert.deepEqual(writes,[]);
  assert.deepEqual(withdrawal.changed,[]);
  assert.equal((await enroll(await request(key),env,async()=>apple())).status,200);
  assert.deepEqual(writes,["reserve","grant"]);
});

test("a refund before the first lease closes the admission window without creating a row",async()=>{
  const key=await signer();
  let revision=1, access=false;
  const grants={
    generation:async()=>revision,
    reserveHost:async()=>true,
    beginNotice:async()=>{revision++;return false;},
    admit:async grant=>{access=grant.generation===revision;return access;}
  };
  const settings={STORE_ACCOUNTS:{getByName:()=>grants}};
  const env={...cfg,...settings,STORE_RATE:{limit:async()=>({success:true})}};
  const adapter=async()=>({...apple(),status:async id=>{
    const earlier=await apple().status(id);
    const outcome=await notice({settings,row:{status:5}});
    assert.equal(outcome.status,204);
    return earlier;
  }});
  assert.equal((await enroll(await request(key),env,adapter)).status,409);
  assert.equal(access,false);
  assert.equal((await enroll(await request(key),env,async()=>apple())).status,200);
  assert.equal(access,true);
});

test("a new verified period retires the old receipt without granting its successor",async()=>{
  const prior=await entitlement("receipt",cfg,apple(),now);
  const key=await signer(), withdrawals=[];
  const env={...cfg,STORE_RATE:{limit:async()=>({success:true})},STORE_ACCOUNTS:{getByName:account=>({
    generation:async()=>"before",
    invalidate:async period=>withdrawals.push({period,account}),
    reserveHost:async()=>assert.fail("no new host for stale receipt")
  })}};
  const response=await enroll(await request(key),env,async()=>apple({
    latest:{transactionId:"56",productId:"horizon.mac.annual",purchaseDate:now-10}
  }));
  assert.equal(response.status,403);
  assert.deepEqual(withdrawals,[{account:prior.account,period:prior.period}]);
});

test("a verified refund or expired period withdraws only that period after a fresh Apple status",async()=>{
  const {period,account}=await entitlement("receipt",cfg,apple(),now);
  for (const item of [{row:{status:5},presented:{revocationDate:now},latest:{revocationDate:now}},
      {event:{notificationType:"EXPIRED"},row:{status:2}},
      {event:{notificationType:"GRACE_PERIOD_EXPIRED"},row:{status:3}},
      {latest:{transactionId:"91",productId:"horizon.mac.annual",purchaseDate:now-20}}]) {
    const result=await notice(item);
    assert.deepEqual(result,{status:204,changed:[{account,period}],checked:1,lookups:1});
  }
});
test("reversed refunds and billing grace stay active, renewal or test messages never confer access",async()=>{
  for (const item of [{},{event:{notificationType:"DID_FAIL_TO_RENEW"},row:{status:4}},
      ...["TEST","REFUND_REVERSED","DID_RENEW","DID_CHANGE_RENEWAL_STATUS"].map(notificationType=>({event:{notificationType}}))]) {
    const result=await notice(item);
    assert.equal(result.status,204);
    assert.deepEqual(result.changed,[]);
  }
  for(const item of [{event:{signedDate:now-1900000}},{enrolled:false}]) {
    const result=await notice({...item,row:{status:5}});
    assert.equal(result.status,204);
    assert.equal(result.checked,0);
    assert.deepEqual(result.changed,[]);
  }
});
test("invalid notices, switched accounts and temporary provider failures cannot change service access",async()=>{
  for(const item of [{payload:"bad"},{body:"x".repeat(65537)},{data:{signedTransactionInfo:"bad"}},
      {provider:{notification:async()=>null}},{provider:{transaction:async()=>null}},
      {presented:{inAppOwnershipType:"FAMILY_SHARED"}},{event:{version:"1.0"}},
      {event:{signedDate:now+180000}}, {data:{environment:"Sandbox"}},{data:{bundleId:"org.wrong"}},
      {data:{appAppleId:45}}]) {
    const result=await notice(item);
    assert.equal(result.status,400);
    assert.deepEqual(result.changed,[]);
    assert.equal(result.lookups,0);
  }
  for(const item of [{provider:{status:async()=>{throw Error("offline")}}},{latest:{appTransactionId:"other"}},
      {provider:{currentTransaction:async()=>null}},{row:{status:90}},
      {provider:{notification:async()=>{throw Error("retryable certificate check")}}}]) {
    const result=await notice(item);
    assert.equal(result.status,503);
    assert.deepEqual(result.changed,[]);
  }
  assert.equal((await notice({settings:{STORE_NOTIFICATIONS:undefined}})).status,404);
  assert.equal((await notice({settings:{STORE_RATE:{limit:async()=>({success:false})}}})).status,429);
});
