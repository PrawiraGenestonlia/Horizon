import test from "node:test";
import assert from "node:assert/strict";
import {randomBytes} from "node:crypto";
import worker from "./worker.mjs";
import {AlertBudget, deliver, reserve} from "./alerts.mjs";
import {registrationID} from "./registry.mjs";

const seconds = () => Math.floor(Date.now()/1000);
const key = () => crypto.subtle.generateKey({name:"ECDSA",namedCurve:"P-256"},true,["sign","verify"]);
const payload = (production=false,at=seconds()) => {
  const body = randomBytes(58);
  body[0]=1;
  body[1]=production?1:0;
  body.writeBigUInt64BE(BigInt(at),2);
  return body;
};
async function signed(host,body) {
  const raw = Buffer.from(await crypto.subtle.exportKey("raw",host.publicKey));
  const proof = Buffer.concat([Buffer.from("Horizon/task-alert/1/"),body]);
  const signature = await crypto.subtle.sign({name:"ECDSA",hash:"SHA-256"},host.privateKey,proof);
  return new Request("https://unit.invalid/alert", {method:"POST",body,headers:{
    "content-length":String(body.length), "content-type":"application/octet-stream",
    "X-HZ-Host":Buffer.from(signature).toString("base64"), "X-HZ-Registration": raw.toString("base64")
  }});
}

test("an alert needs its own active grant, a fresh request and the right environment",async()=>{
  const host=await key(), other=await key(), body=payload();
  const id=await registrationID(new Uint8Array(await crypto.subtle.exportKey("raw",host.publicKey)));
  let enabled=true, forwards=0;
  const env={APNS_ENVIRONMENT:"development",APNS_PRIVATE_KEY:"test-only",
    HOST_REGISTRY:{get:async requested=>requested===id?
      {v:1,enabled:true,from:seconds()-1,until:seconds()+300,bridge:true,alert:enabled}:null},
    ALERT_BUDGET:{idFromName:value=>value,get:value=>({fetch:async(url,options)=>{
      assert.equal(value,id);
      assert.deepEqual(Buffer.from(options.body),body);
      forwards++;
      return new Response(null,{status:202});
    }})}};
  const send = async (b=body,k=host,e=env) => (await worker.fetch(await signed(k,b),e)).status;
  assert.equal(await send(body,host,{}),404);
  assert.equal(await send(payload(true)),400);
  assert.equal(await send(payload(false,seconds()-100)),400);
  assert.equal(await send(body,other),403);
  enabled=false;
  assert.equal(await send(),403);
  enabled=true;
  assert.equal(await send(),202);
  assert.equal(forwards,1);
});

test("pilot alert access is separate from legacy access and cannot override a migration",async()=>{
  const personal=await key(),pilot=await key();
  const pub=Buffer.from(await crypto.subtle.exportKey("raw",personal.publicKey)).toString("base64");
  let lookups=0,delivered=0;
  const env={
    BRIDGE_KEY:pub, APNS_ENVIRONMENT:"production",APNS_PRIVATE_KEY:"test-only",
    PILOT_REGISTRY:{get:async()=>{lookups++;return {v:1,enabled:true,from:seconds()-1,until:seconds()+300,alert:true};}},
    ALERT_BUDGET:{idFromName:v=>v,get:()=>({fetch:async()=>{delivered++;return new Response(null,{status:202});}})}
  };
  const send=async(host,patch={})=>(await worker.fetch(await signed(host,payload(true)),{...env,...patch})).status;
  assert.equal(await send(personal),403);
  assert.equal(await send(pilot,{PILOT_REGISTRY:undefined}),404);
  assert.equal(await send(pilot,{HOST_REGISTRY:{get:async()=>null}}),403);
  assert.equal(await send(pilot,{HOST_REGISTRY:{get:async()=>{throw Error();}}}),403);
  assert.equal(await send(pilot,{BRIDGE_KEYS:[pub]}),404);
  assert.equal(lookups,0);
  assert.equal(await send(pilot),202);
  assert.equal(lookups,1);
  assert.equal(delivered,1);
});

test("only an opaque fixed payload goes to the configured Apple environment, with no retries", async()=>{
  const temporary=await key();
  const pem=Buffer.from(await crypto.subtle.exportKey("pkcs8",temporary.privateKey)).toString("base64");
  for(const production of [false,true]){
    const body=payload(production,seconds()-10);
    const env={APNS_ENVIRONMENT:production?"production":"development",APNS_TOPIC:"org.example.Unit",
      APNS_KEY_ID:"EXAMPLE123",APNS_TEAM_ID:"EXAMPLE456",APNS_PRIVATE_KEY:pem};
    for (const [code,expected] of [[200,202],[410,410],[307,503],[429,503],[500,503],[503,503]]) {
      let count=0;
      const result=await deliver(body,env,async(url,options)=>{
        count++;
        const domain=production?"api.push.apple.com":"api.sandbox.push.apple.com";
        assert.equal(url,"https://"+domain+"/3/device/"+body.subarray(26).toString("hex"));
        assert.equal(options.redirect,"manual");
        assert.equal(Number(options.headers["apns-expiration"]),Number(body.readBigUInt64BE(2))+300);
        assert.equal(options.headers["apns-collapse-id"],body.subarray(10,26).toString("hex"));
        assert.equal(options.headers["apns-topic"],env.APNS_TOPIC);
        assert.match(options.headers.authorization,/^bearer \S+\.\S+\.\S+$/);
        assert.deepEqual(JSON.parse(options.body),{aps:{alert:{title:"Horizon",
          body:"Check your Mac for a task update."},sound:"default"},horizon:"check-in"});
        return new Response(new ReadableStream({cancel(){throw new Error("closed");}}),{status:code});
      });
      assert.equal(count,1);
      assert.equal(result.status,expected);
    }
  }
});

test("the one-shot limit survives an ambiguous send and erases its history",async()=>{
  const body=payload();
  let stored,alarm;
  const tx={put:async(k,v)=>{stored=v;},get:async()=>stored,delete:async()=>{stored=undefined;},
    setAlarm:async t=>{alarm=t;}};
  const budget=new AlertBudget({storage:{transaction: fn=>fn(tx)}},{APNS_ENVIRONMENT:"development"});
  const send=async()=> (await budget.fetch(new Request("https://unit.invalid/",{method:"POST",body}))).status;
  // Intentionally incomplete provider setup stops delivery before any network call.
  assert.equal(await send(),400);
  assert.equal(await send(),429);
  assert.deepEqual(Object.keys(stored[0]).sort(),["id","time"]);
  assert.equal(stored[0].id,body.subarray(10,26).toString("hex"));
  assert.ok(alarm> Date.now());
  stored[0].time-=3601;
  await budget.alarm();
  assert.equal(stored,undefined);
  let records=[];
  for (let group=0;group<6;group++){
    const now=group*60;
    for(let i=0;i<4;i++) records=reserve(records,String(group*4+i),now);
    assert.equal(reserve(records,"extra",now),null);
  }
  assert.equal(reserve(records,"extra",601),null);
  assert.equal(reserve(records,"extra",3600).length,21);
});
