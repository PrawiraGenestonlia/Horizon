// Local workerd only. The test entry point is never in the deployable bundle.
// No valid transactions, live credentials, Apple traffic or user identifiers.
import {strict as assert} from "node:assert";
import {generateKeyPairSync,randomBytes,sign} from "node:crypto";
import {spawn} from "node:child_process";
import {readFileSync} from "node:fs";
import {createRequire} from "node:module";
import {fileURLToPath} from "node:url";
import {bundle} from "./build.mjs";
import {registrationID} from "../registry.mjs";
const {Miniflare,convertV4MiniflareOptions=opts=>opts}=createRequire(import.meta.url)("miniflare");
const root=readFileSync(process.argv[2]).toString("base64");
const input=String.raw`
import service from "./worker.mjs";
export {StoreAccount,Meeting,AlertBudget} from "./worker.mjs";
import {appleProvider} from "./provider.mjs";
import {enroll,receiveNotice} from "./membership.mjs";
export default {async fetch(req,env) {
  const path=new URL(req.url).pathname;
  if (path==="/unconfigured") {
    return service.fetch(new Request("https://test.invalid/membership/sandbox",req),
      {...env,STORE_RATE:{limit:async()=>({success:true})},STORE_IAP_KEY:undefined});
  }
  if (path==="/local-preflight") {
    const overrides=await req.json();
    return service.fetch(new Request("https://test.invalid/membership/sandbox",{method:"HEAD"}),
      {...env,STORE_RATE:{limit:async()=>({success:true})},...overrides});
  }
  if(path==="/native-alert") {
    return service.fetch(new Request("https://test.invalid/alert",req),env);
  }
  const native=path==="/native-purchase" || path==="/native-refund";
  if (native || path==="/local-purchase" || path==="/local-refund") {
    // Only the boundary with Apple is simulated. Run the client signature,
    // enrollment, notification, status, registration and budget paths together.
    const refunded=path.endsWith("-refund");
    const signedTransactionInfo="fixture.signed.transaction";
    const tx={environment:"Sandbox",transactionId:"55",originalTransactionId:"33",
      appTransactionId:native?"native-restore":"local-restore",subscriptionGroupIdentifier:"30",productId:"horizon.mac.monthly",
      bundleId:env.STORE_BUNDLE,inAppOwnershipType:"PURCHASED",type:"Auto-Renewable Subscription",
      purchaseDate:Date.now()-60000,expiresDate:Date.now()+86400000};
    const adapter=async()=>({
      transaction:async()=>tx,currentTransaction:async()=>tx,
      notification:async()=>({version:"2.0",signedDate:Date.now(),notificationType:"REFUND",
        data:{environment:"Sandbox",bundleId:env.STORE_BUNDLE,signedTransactionInfo}}),
      status:async()=>({environment:"Sandbox",bundleId:env.STORE_BUNDLE,
        data:[{subscriptionGroupIdentifier:"30",lastTransactions:[
          {signedTransactionInfo,originalTransactionId:"33",status:refunded?5:1}]}]})
    });
    // A separate test fleet keeps this exercise independent of the two
    // concurrent hosts under test. Use the real SQLite account objects.
    const accounts=native?{getByName:name=>env.STORE_ACCOUNTS.getByName(
      name==="hosting-capacity-v1" ? "native-capacity" : name)}:env.STORE_ACCOUNTS;
    return (refunded?receiveNotice:enroll)(req,{...env,STORE_ACCOUNTS:accounts,STORE_NOTIFICATIONS:"enabled",
      STORE_RATE:{limit:async()=>({success:true})}},adapter);
  }
  if(path==="/status") {
    const client=await appleProvider(env);
    const invalid=await client.transaction("not.a.purchase");
    const status=await client.status("33");
    return Response.json([invalid,status.bundleId]);
  }
  if(path==="/lease") {
    const {name,call,args}=await req.json();
    const account=env.STORE_ACCOUNTS.getByName(name);
    return Response.json((await account[call](...args))??null);
  }
  return service.fetch(req,{...env,STORE_RATE:{limit:async()=>({success:true})}});
}};
`;
const script=bundle({stdin:{contents:input,resolveDir:fileURLToPath(new URL(".",import.meta.url))}});
const bindings={
  APNS_ENVIRONMENT:"production",APNS_KEY_ID:"EXAMPLE123",APNS_TEAM_ID:"EXAMPLE456",APNS_TOPIC:"org.example.phone",
  APNS_PRIVATE_KEY:generateKeyPairSync("ec",{namedCurve:"prime256v1"}).privateKey.export({type:"pkcs8",format:"pem"}),
  STORE_ENVIRONMENT:"Sandbox", STORE_APP_ID:"10", STORE_BUNDLE:"org.example.host", STORE_GROUP:"30",STORE_HOST_LIMIT:"2",
  STORE_ROOT_G3:root, STORE_ISSUER:"00000000-0000-0000-0000-000000000001", STORE_KEY_ID:"TESTKEY123",
  STORE_IAP_KEY:generateKeyPairSync("ec",{namedCurve:"prime256v1"}).privateKey.export({type:"pkcs8",format:"pem"})
};
let calls=0,pushes=0;
const mf=new Miniflare(convertV4MiniflareOptions({
  host:"127.0.0.1",
  modules:true,script,compatibilityDate:"2026-01-15",compatibilityFlags:["nodejs_compat","enable_request_signal"],bindings,
  durableObjects:{STORE_ACCOUNTS:{className:"StoreAccount",useSQLite:true},
    ALERT_BUDGET:{className:"AlertBudget",useSQLite:true},MEETINGS:{className:"Meeting",useSQLite:true}},
  outboundService:async req=>{
    const url=new URL(req.url);
    if (url.hostname==="api.push.apple.com") {
      pushes++;
      assert.equal(req.headers.get("apns-topic"),bindings.APNS_TOPIC);
      assert.equal((await req.json()).horizon,"check-in");
      return new Response(null,{status:200});
    }
    calls++;
    assert.equal(url.hostname,"api.storekit-sandbox.apple.com");
    assert.equal(url.pathname,"/inApps/v1/subscriptions/33");
    assert.ok(req.headers.get("authorization")?.startsWith("Bearer "));
    return Response.json({bundleId:bindings.STORE_BUNDLE,environment:"Sandbox",data:[]});
  }
}));
const fetch=(path,opts)=>mf.dispatchFetch("https://test.invalid/"+path,opts);
const rpc=async(name,call,...args)=>{
  const result=await fetch("lease",{method:"POST",body:JSON.stringify({name,call,args})});
  assert.equal(result.status,200);
  return result.json();
};
try {
  assert.equal((await fetch("membership",{method:"HEAD"})).status,404);
  const head=await fetch("membership/sandbox",{method:"HEAD"});
  assert.equal(head.status,204);
  assert.equal((await fetch("membership/notifications",{method:"POST"})).status,404);
  assert.equal((await fetch("membership/sandbox/notifications",{method:"POST"})).status,404);
  assert.equal(head.headers.get("x-hz-store"),"Sandbox");
  const before=calls;
  for (const method of ["HEAD","POST"]) {
    const result=await fetch("unconfigured",{method,...(method==="POST"?{body:"fixture"}:{})});
    assert.equal(result.status,503);
    assert.equal(result.headers.has("x-hz-store"),false);
    assert.equal(result.headers.get("cache-control"),"no-store");
    assert.equal(await result.text(),"");
  }
  for (const fields of [{STORE_ROOT_G3:"truncated"}, {STORE_ISSUER:"bad"}, {STORE_IAP_KEY:"damaged"},
    {STORE_IAP_KEY:bindings.APNS_PRIVATE_KEY.replaceAll("\n","\r\n")},
    {STORE_KEY_ID:bindings.APNS_KEY_ID}, {STORE_IAP_KEY:"-----BEGIN PRIVATE KEY-----\nAAAA\n-----END PRIVATE KEY-----"}]) {
    const refused=await fetch("local-preflight",{method:"POST",body:JSON.stringify(fields)});
    assert.equal(refused.status,503);
    assert.equal(refused.headers.get("x-hz-store"),null);
    assert.equal(refused.headers.get("cache-control"),"no-store");
  }
  assert.equal(calls,before);
  const now=Date.now(),issued=Math.floor(now/1000);
  const keys=Array.from({length:12},()=>"host-v1:"+randomBytes(32).toString("hex"));
  const slots=(key,deadline=issued+600)=>rpc("simulated-load","reserveHost",key,deadline);
  const admitted=await Promise.all(keys.map(k=>slots(k)));
  assert.equal(admitted.filter(Boolean).length,2);
  for (const [i,k] of keys.entries()) assert.equal(await slots(k,issued+1200),admitted[i]);
  assert.equal(await slots(keys[0],issued+4000),false);
  assert.equal(await slots("bad"),false);
  console.log("Capacity admitted two concurrent hosts, refused ten and kept both renewals");
  const grant={host:"first",period:"period1",now,issued,until:issued+1799,connections:true,alerts:false,
    generation:await rpc("one","generation")};
  const firstAttempt={...grant,generation:await rpc("first-refund","generation")};
  assert.equal(await rpc("first-refund","beginNotice",grant.period),false);
  assert.equal(await rpc("first-refund","admit",firstAttempt),false);
  assert.equal(await rpc("first-refund","hasState"),false);
  assert.equal(await rpc("first-refund","permits",grant.host,"wait"),false);
  console.log("Refund during first status lookup blocked the delayed grant without storing an account");
  assert.equal(await rpc("one","admit",grant),true);
  assert.equal(await rpc("one","admit",grant),false);
  assert.equal(await rpc("two","permits","first","wait"),false);
  assert.equal(await rpc("two","hasState"),false);
  assert.equal(await rpc("one","hasPeriod",grant.period),true);
  assert.equal(await rpc("one","permits","first","wait"),true);
  assert.equal(await rpc("one","permits","first","alert"),false);
  assert.equal(await rpc("one","admit",{...grant,host:"other",connections:false,alerts:true}),true);
  assert.equal(await rpc("one","permits","other","alert"),true);
  assert.equal(await rpc("one","permits","other","bridge"),false);
  await rpc("one","invalidate","period1",now+5);
  assert.equal(await rpc("one","permits","first","wait"),false);
  assert.equal(await rpc("one","permits","other","alert"),false);
  assert.equal(await rpc("one","admit",{...grant,host:"pending"}),false);
  grant.generation=await rpc("one","generation");
  assert.equal(await rpc("one","admit",{...grant,host:"stale"}),false);
  assert.equal(await rpc("one","admit",{...grant,period:"period2",now:now+6,issued:issued+1}),true);
  await rpc("one","invalidate","period1",now+7);
  assert.equal(await rpc("one","permits","first","bridge"),true);
  assert.equal(await rpc("one","admit",{...grant,host:"expired",until:issued}),false);
  // An account restores on two independent Macs. One event can use one
  // shared alert allowance. A refund closes both without replaying a push.
  let account;
  const body=randomBytes(58);
  body[0]=body[1]=1;
  body.writeBigUInt64BE(BigInt(issued),2);
  async function mac() {
    const {publicKey,privateKey}=generateKeyPairSync("ec",{namedCurve:"prime256v1"});
    const {x,y}=publicKey.export({format:"jwk"});
    const raw=Buffer.concat([Buffer.from([4]),Buffer.from(x,"base64url"),Buffer.from(y,"base64url")]);
    const host=await registrationID(raw);
    const receipt="sample."+randomBytes(58).toString("base64url")+".local";
    const proof=Buffer.from("Horizon/store/1/"+issued+"/both/"+receipt);
    const signature=sign("sha256",proof,{key:privateKey,dsaEncoding:"ieee-p1363"});
    const request={method:"POST",body:receipt,headers:{"content-type":"application/octet-stream",
      "x-hz-time":String(issued),"x-hz-scope":"both","x-hz-registration":raw.toString("base64"),
      "x-hz-host":signature.toString("base64")}};
    const grantResponse=await fetch("local-purchase",request);
    assert.equal(grantResponse.status,200);
    const result=await grantResponse.json();
    assert.match(result.account,/^test-[0-9a-f]{64}$/);
    account??=result.account;
    assert.equal(result.account,account);
    assert.equal((await fetch("local-purchase",request)).status,409);
    assert.equal(await rpc(account,"permits",host,"wait"),true);
    assert.equal(await rpc(account,"permits",host,"bridge"),true);
    const post=async()=>{
      const proof=Buffer.concat([Buffer.from("Horizon/task-alert/1/"),body]);
      const signature=sign("sha256",proof,{key:privateKey,dsaEncoding:"ieee-p1363"});
      return (await fetch("alert",{method:"POST",body,headers:{"content-type":"application/octet-stream",
        "x-hz-registration":raw.toString("base64"),"x-hz-account":account,"x-hz-host":signature.toString("base64")}})).status;
    };
    const connect=async()=>{
      const room=randomBytes(32).toString("base64"),ticket=randomBytes(64);
      ticket.writeBigUInt64BE(BigInt(Math.floor(Date.now()/1000)));
      const offer=ticket.toString("base64");
      const headers={upgrade:"websocket","x-hz-room":room,"x-hz-offer":offer};
      const viewer=await fetch("bridge",{headers:{...headers,"x-hz-side":"viewer"}});
      assert.equal(viewer.status,101);
      const auth=sign("sha256",Buffer.from("Horizon/bridge/1/"+room+"/"+offer),
        {key:privateKey,dsaEncoding:"ieee-p1363"});
      const paired=await fetch("bridge",{headers:{...headers,"x-hz-side":"host",
        "x-hz-registration":raw.toString("base64"),"x-hz-account":account,"x-hz-host":auth.toString("base64")}});
      assert.equal(paired.status,101);
      const sockets=[viewer.webSocket,paired.webSocket];
      const event=(ws,name,delay)=>new Promise((resolve,reject)=>{
        const timer=setTimeout(()=>reject(Error("Timed out waiting for "+name)),delay);
        ws.addEventListener(name,e=>{clearTimeout(timer);resolve(e);},{once:true});
      });
      const ready=sockets.map(ws=>event(ws,"message",3000));
      for(const ws of sockets) ws.accept();
      for(const first of await Promise.all(ready)) assert.deepEqual([...new Uint8Array(first.data)],[2]);
      const packet=event(paired.webSocket,"message",3000);
      viewer.webSocket.send(new Uint8Array([0,17,23]));
      assert.deepEqual([...new Uint8Array((await packet).data)],[0,17,23]);
      return ()=>Promise.all(sockets.map(ws=>event(ws,"close",65000)));
    };
    return {post,host,connect};
  }
  const [first,second]=await Promise.all([mac(),mac()]);
  assert.deepEqual((await Promise.all([first.post(),second.post()])).sort(),[202,429]);
  assert.equal(pushes,1);
  const awaitClosure=await first.connect();
  const refund={method:"POST",body:JSON.stringify({signedPayload:"sample."+randomBytes(58).toString("base64url")+".notice"}),
    headers:{"content-type":"application/json"}};
  assert.equal((await fetch("local-refund",refund)).status,204);
  assert.equal((await fetch("local-refund",refund)).status,204);
  for (const {host} of [first,second]) {
    for (const scope of ["wait","bridge","alert"]) assert.equal(await rpc(account,"permits",host,scope),false);
  }
  randomBytes(16).copy(body,10);
  assert.deepEqual(await Promise.all([first.post(),second.post()]),[403,403]);
  assert.equal(pushes,1);
  const closed=await awaitClosure();
  for(const event of closed) assert.equal(event.reason,"Ended");
  console.log("Active Store fallback closed on both sides after a simulated withdrawal");
  assert.equal(calls,0);
  const status=await fetch("status");
  assert.equal(status.status,200);
  assert.deepEqual(await status.json(),[null,bindings.STORE_BUNDLE]);
  assert.equal(calls,1);
  console.log("Local Apple adapter, SQLite grants, two-Mac alert deduplication and refund checks passed");
  if (process.argv.includes("--native")) {
    const local=await mf.ready;
    assert.equal(local.hostname,"127.0.0.1");
    assert.ok(Number(local.port)>0);
    const env={...process.env,HORIZON_TEST_STORE_PORT:local.port};
    for(const name of ["HORIZON_TRIAL_HOST","HORIZON_BRIDGE_TEST","HORIZON_TEST_KEYCHAIN"]) delete env[name];
    let log="";
    const code=await new Promise((resolve,reject)=>{
      const child=spawn("swift",["test","-c","release","--filter","nativeStoreRoundTrip"],{
        cwd:fileURLToPath(new URL("../../../",import.meta.url)),env,timeout:300000,stdio:["ignore","pipe","pipe"]});
      for(const stream of [child.stdout,child.stderr]) stream.on("data",chunk=>{
        log=(log+chunk.toString()).slice(-8192);
        process.stdout.write(chunk);
      });
      child.once("error",reject);
      child.once("close",resolve);
    });
    assert.equal(code,0);
    assert.match(log,/nativeStoreRoundTrip\(\) passed after/);
    assert.equal(pushes,2,"Exactly one additional simulated alert must arrive");
    assert.equal(calls,1,"No other provider requests expected");
    console.log("Swift subscription, alert deduplication and post-refund denial passed over loopback");
  }
} finally { await mf.dispose(); }
