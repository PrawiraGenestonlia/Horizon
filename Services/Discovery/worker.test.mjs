import assert from "node:assert/strict";
import test from "node:test";
import {randomBytes} from "node:crypto";
import worker, {Meeting} from "./worker.mjs";

function candidate(role, challenge = Buffer.alloc(16)) {
  const b = Buffer.alloc(111);
  b[0] = role;
  b.writeBigUInt64BE(BigInt(Math.floor(Date.now()/1000)), 33);
  b.writeUInt32BE(0x01010101,41); // example only, never contacted
  b.writeUInt16BE(50000,45);
  randomBytes(16).copy(b,47);
  challenge.copy(b,63);
  randomBytes(32).copy(b,79);
  return b;
}

function request(body) {
  return new Request("https://example.invalid/v1", {method:"POST", body,
    headers:{"content-type":"application/octet-stream","content-length":String(body.length)}});
}

test("one viewer request receives a later host answer, without another read", async () => {
  const room=new Meeting();
  const ask=candidate(1), answer=candidate(2,ask.subarray(47,63));
  const submit=async body=>{
    const r=request(body);
    r.headers.set("x-hz-reply","1");
    r.headers.set("x-hz-internal","must-not-propagate");
    return worker.fetch(r,{MEETINGS:{idFromName:v=>v,get:()=>({fetch:(url,init)=>{
      const inner=new Request(url,init);
      assert.equal(inner.headers.has("x-hz-internal"),false);
      assert.equal(inner.headers.get("x-hz-reply"),body[0]===1?"1":null);
      return room.fetch(inner);
    }})}});
  };
  try {
    const pending=submit(ask);
    await new Promise(resolve=>setImmediate(resolve));
    assert.equal(typeof room.answerWait,"function");
    assert.equal((await submit(candidate(1))).status,409);
    assert.equal((await submit(ask)).status,204);
    assert.equal((await submit(answer)).status,204);
    assert.deepEqual(Buffer.from(await (await pending).arrayBuffer()),answer.subarray(33));
    assert.equal(room.answerWait,undefined);
  } finally { room.erase(); }
});

test("a burst of 128 phones receives 128 answers with one viewer request per phone", async () => {
  const rooms=new Map();
  let objectCalls=0;
  const service={MEETINGS:{
    idFromName:name=>name,
    get:name=>({fetch:(url,init)=>{
      if (!rooms.has(name)) rooms.set(name,new Meeting());
      objectCalls++;
      return rooms.get(name).fetch(new Request(url,init));
    }})
  }};
  const entries=Array.from({length:128},()=>{
    const ask=candidate(1);
    randomBytes(32).copy(ask,1);
    const answer=candidate(2,ask.subarray(47,63));
    ask.copy(answer,1,1,33);
    const r=request(ask);
    r.headers.set("x-hz-reply","1");
    return {pending:worker.fetch(r,service),answer};
  });
  try {
    await new Promise(resolve=>setImmediate(resolve));
    assert.equal(rooms.size,128);
    assert.ok([...rooms.values()].every(room=>typeof room.answerWait==="function"));
    for(const {answer} of entries.toReversed()) {
      assert.equal((await worker.fetch(request(answer),service)).status,204);
    }
    for(const {pending,answer} of entries) {
      assert.deepEqual(Buffer.from(await (await pending).arrayBuffer()),answer.subarray(33));
    }
    assert.equal(objectCalls,256);
    assert.ok([...rooms.values()].every(room=>!room.answerWait));
  } finally {
    for (const room of rooms.values()) room.erase();
  }
});

test("a timed out, cancelled or expired wait cannot see the next offer", async () => {
  for (const end of ["timeout","abort","erase"]) {
    const room=new Meeting(),ask=candidate(1);
    const abort=new AbortController();
    const r=new Request(request(ask),{signal:abort.signal});
    r.headers.set("x-hz-reply","1");
    try {
      const waiting=room.fetch(r);
      await new Promise(resolve=>setImmediate(resolve));
      assert.equal(typeof room.answerWait,"function");
      if (end==="abort") abort.abort();
      if (end==="erase") room.erase();
      assert.equal((await waiting).status,204);
      assert.equal(room.answerWait,undefined);
      if (end!=="erase") assert.ok(room.viewer);
    } finally { room.erase(); }
  }
});

test("one answer, two roles, no overwrites, expiration", async () => {
  const room = new Meeting();
  const ask = candidate(1);
  const answer = candidate(2,ask.subarray(47,63));
  const get = async body => room.fetch(request(body));
  try {
    assert.equal((await get(Buffer.alloc(33))).status,204);
    assert.equal((await get(ask)).status,204);
    assert.equal((await get(candidate(1))).status,409);
    assert.equal((await get(candidate(2,randomBytes(16)))).status,409);
    assert.deepEqual(Buffer.from(await (await get(Buffer.alloc(33))).arrayBuffer()), ask.subarray(33));
    assert.equal((await get(answer)).status,204);
    assert.deepEqual(Buffer.from(await (await get(ask)).arrayBuffer()), answer.subarray(33));
    room.expires = Date.now()-1;
    assert.equal((await get(Buffer.alloc(33))).status,204);
    assert.equal((await get(answer)).status,409);
  } finally {
    room.erase();
  }
});

test("an old direct-discovery timer cannot erase a replacement offer", async t => {
  const callbacks=[];
  t.mock.method(globalThis,"setTimeout",run=>{ callbacks.push(run); });
  const room=new Meeting();
  const first=candidate(1), retry=candidate(1);
  try {
    assert.equal((await room.fetch(request(first))).status,204);
    room.expires=Date.now()-1;
    assert.equal((await room.fetch(request(retry))).status,204);
    callbacks[0]();
    assert.deepEqual(Buffer.from(await (await room.fetch(request(Buffer.alloc(33)))).arrayBuffer()),
      retry.subarray(33));
    callbacks[1]();
    assert.equal((await room.fetch(request(Buffer.alloc(33)))).status,204);
  } finally { room.erase(); }
});

test("256 concurrent local rooms keep answers isolated across expired attempts", async()=>{
  const rooms=new Map();
  const env={MEETINGS:{idFromName:key=>key,get:key=>{
    if (!rooms.has(key)) rooms.set(key,new Meeting());
    return {fetch:(url,init)=>rooms.get(key).fetch(new Request(url,init))};
  }}};
  const submit=body=>worker.fetch(request(body),env);
  const asks=Array.from({length:256},(_,i)=>{
    const ask=candidate(1);
    ask.writeUInt32BE(i,1);
    return ask;
  });
  try {
    for (const round of [1,2]) {
      await Promise.all(asks.map(async ask=>{
        const response=candidate(2,ask.subarray(47,63));
        ask.copy(response,1,1,33);
        assert.equal((await submit(ask)).status,204);
        assert.equal((await submit(response)).status,204);
        assert.deepEqual(Buffer.from(await (await submit(ask)).arrayBuffer()),response.subarray(33));
      }));
      assert.equal(rooms.size,256);
      if (round===1) {
        for(const room of rooms.values()) room.expires=Date.now()-1;
        for(const ask of asks) randomBytes(16).copy(ask,47);
      }
    }
  } finally { for (const room of rooms.values()) room.erase(); }
});

test("reject malformed records before looking up a room", async () => {
  const mismatched=request(candidate(1));
  mismatched.headers.set("content-length","33");
  assert.equal((await worker.fetch(mismatched,{})).status,400);
  const stale = candidate(1);
  stale.writeBigUInt64BE(1n,33);
  const local = candidate(1);
  local.writeUInt32BE(0x7f000001,41);
  for (const msg of [stale,local,candidate(3),candidate(2),Buffer.alloc(1100),Buffer.alloc(34)]) {
    assert.equal((await worker.fetch(request(msg),{})).status,400);
  }
});

function extended(value, dual = false) {
  const bytes = Buffer.alloc(129);
  value.copy(bytes, 0, 0, 79);
  if (!dual) bytes.fill(0,41,47);
  bytes.writeUInt32BE(0x26064700,79);
  bytes[94] = 1;
  bytes.writeUInt16BE(51111,95);
  randomBytes(32).copy(bytes,97);
  return bytes;
}

test("capable pollers negotiate a single common family and ignore answered offers", async () => {
  for (const kind of ["v4","dual","v6"]) {
    const room = new Meeting();
    const get = async body => room.fetch(request(body));
    try {
      const ask = kind === "v4" ? candidate(1) : extended(candidate(1),kind === "dual");
      const reply = candidate(2, ask.subarray(47,63));
      const poll = Buffer.alloc(33);
      assert.equal((await get(ask)).status,204);
      assert.equal((await get(poll)).status,kind === "v4" ? 200 : 204);
      poll[0] = 3;
      assert.deepEqual(Buffer.from(await (await get(poll)).arrayBuffer()),ask.subarray(33));
      if (kind === "v6") assert.equal((await get(reply)).status,409);
      if (kind === "v4") assert.equal((await get(extended(reply))).status,409);
      const chosen = kind === "v4" ? reply : extended(reply);
      assert.equal((await get(chosen)).status,204);
      assert.equal((await get(poll)).status,204);
      assert.deepEqual(Buffer.from(await (await get(ask)).arrayBuffer()),chosen.subarray(33));
    } finally { room.erase(); }
  }
});

test("reject scoped, documentation, transitional and malformed IPv6 addresses", async () => {
  for (const prefix of [0,0xfc000000,0xff000000,0xfe800000,0x20010db8,0x20020000,0x3fff0000]) {
    const bytes = extended(candidate(1));
    bytes.writeUInt32BE(prefix,79);
    assert.equal((await worker.fetch(request(bytes),{})).status,400);
  }
  const ambiguous = extended(candidate(2,randomBytes(16)),true);
  assert.equal((await worker.fetch(request(ambiguous),{})).status,400);
  const privileged = extended(candidate(1));
  privileged.writeUInt16BE(80,95);
  assert.equal((await worker.fetch(request(privileged),{})).status,400);
});

test("static policy needs no binding, has no scripts and matches both local copies", async () => {
  const {readFileSync} = await import("node:fs");
  const source = url => readFileSync(new URL(url,import.meta.url),"utf8");
  const app = source("../../Sources/App/PrivacyPolicy.swift");
  const request = new Request("https://example.invalid/privacy");
  const response = await worker.fetch(request,{});
  assert.equal(response.status,200);
  assert.equal(response.headers.get("referrer-policy"),"no-referrer");
  assert.match(response.headers.get("cache-control"), /\bno-transform\b/);
  assert.equal(response.headers.get("set-cookie"),null);
  assert.equal((await worker.fetch(new Request(request,{method:"HEAD"}),{})).body,null);
  const html = await response.text();
  assert.doesNotMatch(html,/<script|<iframe|<img/i);
  const versions = new Set(Array.from(source("../../Horizon.xcodeproj/project.pbxproj")
    .matchAll(/MARKETING_VERSION = ([0-9.]+);/g), match => match[1]));
  assert.equal(versions.size,1);
  assert.ok(html.includes("Version "+[...versions][0]+" ·"));
  const paragraphs=source("../../PRIVACY.md").trim().split("\n\n");
  const date=paragraphs[1].split(" · ")[1];
  assert.ok(date && app.includes('Text("'+date+'")'),"The installed policy date must match the website");
  for (const paragraph of paragraphs) {
    if (paragraph.startsWith("[")) continue;
    assert.ok(html.includes(paragraph.replace(/^#+ /,"")));
    if (!paragraph.startsWith("#") && !paragraph.startsWith("Version")) assert.ok(app.includes(paragraph));
  }
});

test("only a registered host may pair with a waiting fallback viewer",async()=>{
  const {admission}=await import("./bridge.mjs");
  const algorithm={name:"ECDSA",namedCurve:"P-256"};
  const pair=await crypto.subtle.generateKey(algorithm,true,["sign","verify"]);
  const env={BRIDGE_KEY:Buffer.from(await crypto.subtle.exportKey("raw",pair.publicKey)).toString("base64")};
  const room=randomBytes(32).toString("base64");
  const ticket=randomBytes(64);
  ticket.writeBigUInt64BE(BigInt(Math.floor(Date.now()/1000)));
  const offer=ticket.toString("base64");
  const headers={"x-hz-side":"host","x-hz-room":room,"x-hz-offer":offer,upgrade:"websocket"};
  const request=changes=>new Request("https://example.invalid/bridge",{headers:{...headers,...changes}});
  assert.equal(await admission(request(),env),null);
  headers["x-hz-host"]=Buffer.from(await crypto.subtle.sign({name:"ECDSA",hash:"SHA-256"},
      pair.privateKey,Buffer.from("Horizon/bridge/1/"+room+"/"+offer))).toString("base64");
  assert.equal(await admission(request(),env),room);
  assert.equal(await admission(request({"x-hz-room":randomBytes(32).toString("base64")}),env),null);
  assert.equal(await admission(request({origin:"https://example.org"}),env),null);
  assert.equal(await admission(request(),{}),null);
  assert.equal(await admission(request({"x-hz-side":"viewer"}),env),room);
  assert.equal(await admission(request({"x-hz-side":"viewer","x-hz-offer":Buffer.alloc(64).toString("base64")}),env),null);
});

test("only opted-in hosts can discover a fallback request",async()=>{
  const meeting=new Meeting();
  const ticket=randomBytes(64);
  ticket.writeBigUInt64BE(BigInt(Math.floor(Date.now()/1000)));
  meeting.bridge.offer=ticket.toString("base64");
  meeting.bridge.viewer={};
  async function ask(role){
    const msg=Buffer.alloc(33);
    msg[0]=role;
    return meeting.fetch(request(msg));
  }
  for(const role of [0,3]) assert.equal((await ask(role)).status,204);
  assert.deepEqual(Buffer.from(await (await ask(6)).arrayBuffer()),ticket);
  meeting.bridge.host={};
  assert.equal((await ask(6)).status,204);
});

test("fallback isolates paired sockets, closes at either quota and discards expired state", async t => {
  const {Bridge}=await import("./bridge.mjs");
  const original=globalThis.Response;
  const pairType=globalThis.WebSocketPair;
  class Socket extends EventTarget {
    sent=[];
    closed=false;
    bufferedAmount=0;
    accept() {}
    send(bytes) { this.sent.push([...new Uint8Array(bytes)]); }
    close() { this.closed=true; }
    receive(bytes) { this.dispatchEvent(new MessageEvent("message",{data:bytes})); }
  }
  // Node fetch excludes status 101. Emulate only the Worker upgrade objects.
  globalThis.Response=class {
    constructor(_,options) { Object.assign(this,options); }
  };
  globalThis.WebSocketPair=class {
    0=new Socket();
    1=new Socket();
  };
  const bridge=new Bridge();
  t.after(()=>{
    bridge.stop();
    globalThis.Response=original;
    if (pairType===undefined) delete globalThis.WebSocketPair;
    else globalThis.WebSocketPair=pairType;
  });
  const ticket=randomBytes(64);
  ticket.writeBigUInt64BE(BigInt(Math.floor(Date.now()/1000)));
  const offer=ticket.toString("base64");
  function join(role,token=offer) {
    const headers={"x-hz-side":role,"x-hz-offer":token};
    return bridge.join(new Request("https://example.invalid/bridge",{headers})).status;
  }
  function connect() {
    assert.equal(join("host"),409);
    assert.equal(join("viewer"),101);
    assert.equal(join("viewer"),409);
    assert.equal(join("host",randomBytes(64).toString("base64")),409);
    assert.equal(join("host"),101);
    assert.equal(join("host"),409);
    assert.deepEqual(bridge.viewer.sent,[[2]]);
    assert.deepEqual(bridge.host.sent,[[2]]);
    assert.equal(bridge.pending(),null);
    return [bridge.viewer,bridge.host];
  }
  const frame=(...bytes)=>new Uint8Array(bytes).buffer;
  const [viewer,host]=connect();
  viewer.receive(frame(0,7));
  host.receive(frame(1,8));
  assert.deepEqual(host.sent,[[2],[0,7]]);
  assert.deepEqual(viewer.sent,[[2],[1,8]]);
  bridge.bytes=512*1024*1024-2;
  viewer.receive(frame(0,3));
  assert.equal(host.closed,false);
  viewer.receive(frame(0,4));
  assert.ok(viewer.closed && host.closed);
  assert.deepEqual(host.sent.at(-1),[0,3]);
  const [next,other]=connect();
  viewer.receive(frame(0,5));
  viewer.dispatchEvent(new Event("close"));
  assert.deepEqual(other.sent,[[2]]);
  bridge.frames=239999;
  next.receive(frame(1,6));
  assert.equal(other.closed,false);
  next.receive(frame(1,7));
  assert.ok(next.closed && other.closed);
  for (const invalid of [frame(2,1),frame(0),new ArrayBuffer(65538),"text"]) {
    const [a,b]=connect();
    a.receive(invalid);
    assert.ok(a.closed && b.closed);
    assert.deepEqual(b.sent,[[2]]);
  }
  const [source,dest]=connect();
  dest.bufferedAmount=1024*1024+1;
  source.receive(frame(0,1));
  assert.ok(source.closed && dest.closed);
  assert.equal(bridge.offer,undefined);
  assert.equal(bridge.pending(),null);

  // Keep old callbacks to simulate delayed delivery even after clearTimeout.
  const timeouts=[];
  t.mock.method(globalThis,"setTimeout",(run,ms)=>{timeouts.push({run,ms});return undefined;});
  assert.equal(join("viewer"),101);
  const waiting=bridge.viewer;
  bridge.deadline=Date.now()-1;
  assert.equal(join("viewer"),101);
  assert.equal(waiting.closed,true);
  const retry=bridge.viewer;
  assert.equal(join("host"),101);
  timeouts[0].run();
  timeouts[1].run();
  assert.equal(bridge.viewer,retry);
  assert.equal(join("viewer"),409);
  bridge.host.readyState=2;
  assert.equal(join("viewer"),101);
  assert.equal(retry.closed,true);
  const fresh=bridge.viewer;
  assert.equal(join("host"),101);
  timeouts[2].run();
  retry.dispatchEvent(new Event("close"));
  retry.receive(frame(0,3));
  assert.equal(bridge.viewer,fresh);
  assert.deepEqual(bridge.host.sent,[[2]]);
  bridge.deadline=Date.now()-1;
  fresh.receive(frame(0,4));
  assert.equal(fresh.closed,true);
  assert.equal(bridge.host,undefined);
  assert.deepEqual(timeouts.map(t=>t.ms),[22000,22000,1800000,22000,1800000]);

  const [active,remote]=connect();
  bridge.watchLease({check:async()=>0,until:Date.now()+600000});
  const revoked=timeouts.at(-1);
  assert.equal(revoked.ms,45000);
  await revoked.run();
  assert.ok(active.closed && remote.closed);
  const [stalled]=connect();
  bridge.watchLease({check:async()=>{throw Error("offline");},until:Date.now()+600000});
  await timeouts.at(-1).run();
  assert.ok(bridge.accessDeadline<=Date.now()+60000);
  bridge.accessDeadline=Date.now()-1;
  stalled.receive(frame(0,8));
  assert.ok(stalled.closed);
  const [renewed]=connect();
  bridge.watchLease({check:async()=>Date.now()+600000,until:Date.now()+12000});
  await timeouts.at(-1).run();
  assert.ok(bridge.accessDeadline>Date.now()+55000);
  await revoked.run();
  assert.equal(renewed.closed,false);
  assert.equal(bridge.viewer,renewed);
});

test("only a signed host can wait, only a new viewer offer emits a hint", async () => {
  const {waitAdmission,admission} = await import("./bridge.mjs");
  const pair = await crypto.subtle.generateKey({name:"ECDSA",namedCurve:"P-256"},true,["sign","verify"]);
  const env = {BRIDGE_KEY:Buffer.from(await crypto.subtle.exportKey("raw",pair.publicKey)).toString("base64")};
  const room = randomBytes(32).toString("base64"), now = Math.floor(Date.now()/1000);
  const sig = Buffer.from(await crypto.subtle.sign({name:"ECDSA",hash:"SHA-256"},
    pair.privateKey,Buffer.from("Horizon/wait/1/"+room+"/"+now))).toString("base64");
  const req = extra => new Request("https://example.invalid/wait",{headers:{
    "x-hz-room":room,"x-hz-time":String(now),"x-hz-host":sig,upgrade:"websocket",...extra}});
  const streamSignature=Buffer.from(await crypto.subtle.sign({name:"ECDSA",hash:"SHA-256"},
    pair.privateKey,Buffer.from("Horizon/stream/1/"+room+"/"+now))).toString("base64");
  const stream=(extra={},body)=>new Request("https://example.invalid/wait",{method:"POST",body,headers:{
    "x-hz-room":room,"x-hz-time":String(now),"x-hz-host":streamSignature,...extra}});
  assert.equal(await waitAdmission(stream(),env,now),room);
  const held=Buffer.from(await crypto.subtle.sign({name:"ECDSA",hash:"SHA-256"},
    pair.privateKey,Buffer.from("Horizon/hold/1/"+room+"/"+now))).toString("base64");
  assert.equal(await waitAdmission(stream({"x-hz-host":held,"x-hz-wait":"2"}),env,now),room);
  const short=Buffer.from(await crypto.subtle.sign({name:"ECDSA",hash:"SHA-256"},
    pair.privateKey,Buffer.from("Horizon/hold/2/"+room+"/"+now))).toString("base64");
  assert.equal(await waitAdmission(stream({"x-hz-host":short,"x-hz-wait":"3"}),env,now),room);
  const buffered=Buffer.from(await crypto.subtle.sign({name:"ECDSA",hash:"SHA-256"},
    pair.privateKey,Buffer.from("Horizon/hold/3/"+room+"/"+now))).toString("base64");
  assert.equal(await waitAdmission(stream({"x-hz-host":buffered,"x-hz-wait":"4"}),env,now),room);
  for(const mode of ["2","3","5"]) {
    assert.equal(await waitAdmission(stream({"x-hz-host":buffered,"x-hz-wait":mode}),env,now),null);
  }
  assert.equal(await waitAdmission(stream({"x-hz-host":short,"x-hz-wait":"4"}),env,now),null);
  assert.equal(await waitAdmission(stream({"x-hz-host":buffered,"x-hz-wait":"4"},"data"),env,now),null);
  assert.equal(await waitAdmission(stream({"x-hz-host":short,"x-hz-wait":"2"}),env,now),null);
  assert.equal(await waitAdmission(stream({"x-hz-host":held,"x-hz-wait":"3"}),env,now),null);
  assert.equal(await waitAdmission(req({"x-hz-host":short,"x-hz-wait":"3"}),env,now),null);
  assert.equal(await waitAdmission(stream({"x-hz-host":held}),env,now),null);
  assert.equal(await waitAdmission(stream({"x-hz-wait":"2"}),env,now),null);
  assert.equal(await waitAdmission(req({"x-hz-wait":"2"}),env,now),null);
  assert.equal(await waitAdmission(stream({"x-hz-wait":"invalid"}),env,now),null);
  assert.equal(await waitAdmission(stream({"x-hz-host":sig}),env,now),null);
  assert.equal(await waitAdmission(req({"x-hz-host":streamSignature}),env,now),null);
  assert.equal(await waitAdmission(stream({origin:"https://example.invalid"}),env,now),null);
  assert.equal(await waitAdmission(stream({},"payload"),env,now),null);
  assert.equal(await waitAdmission(stream({"content-length":"3"},"abc"),env,now),null);
  assert.equal(await waitAdmission(stream(),env,now+21),null);
  assert.equal(await waitAdmission(req(),env),room);
  assert.equal(await admission(req(),env),null);
  assert.equal(await waitAdmission(req(),env,now+21),null);
  assert.equal(await waitAdmission(req({origin:"https://example.invalid"}),env),null);
  assert.equal((await worker.fetch(req(),{})).status,403);
  const hints = [];
  const meeting = new Meeting({getWebSockets:tag => tag==="wait" ? [{send:v=>hints.push(v),close(){}}] : []});
  try {
    await meeting.fetch(request(Buffer.alloc(33)));
    assert.deepEqual(hints,[]);
    const viewer = candidate(1);
    await meeting.fetch(request(viewer));
    await meeting.fetch(request(viewer));
    assert.deepEqual(hints,["check"]);
  } finally { meeting.erase(); }
});

test("pilot hosts can be added and removed independently for both wait and fallback", async () => {
  const {admission,waitAdmission} = await import("./bridge.mjs");
  const makeHost = async () => {
    const pair = await crypto.subtle.generateKey({name:"ECDSA",namedCurve:"P-256"},true,["sign","verify"]);
    const key = Buffer.from(await crypto.subtle.exportKey("raw",pair.publicKey)).toString("base64");
    const sign = async value => Buffer.from(await crypto.subtle.sign(
      {name:"ECDSA",hash:"SHA-256"},pair.privateKey,Buffer.from(value))).toString("base64");
    return {key,sign};
  };
  const hosts = await Promise.all(Array.from({length:5},makeHost));
  const keys = hosts.map(host => host.key);
  const now = Math.floor(Date.now()/1000);
  const room = randomBytes(32).toString("base64");
  const offer = randomBytes(64);
  offer.writeBigUInt64BE(BigInt(now));
  const ticket = offer.toString("base64");
  const request = (route, extra) => new Request("https://example.invalid/"+route, {headers:{
    upgrade:"websocket","x-hz-room":room,...extra}});
  const viewer = request("bridge", {"x-hz-side":"viewer","x-hz-offer":ticket});
  const requests = await Promise.all(hosts.map(async host => ({
    join:request("bridge",{"x-hz-side":"host","x-hz-offer":ticket,
      "x-hz-host":await host.sign("Horizon/bridge/1/"+room+"/"+ticket)}),
    wait:request("wait",{"x-hz-time":String(now),"x-hz-host":await host.sign("Horizon/wait/1/"+room+"/"+now)})
  })));
  async function check(env, allowed) {
    for (const [i, {join,wait}] of requests.entries()) {
      const expected = allowed.includes(i) ? room : null;
      assert.equal(await admission(join,env),expected);
      assert.equal(await waitAdmission(wait,env,now),expected);
    }
    assert.equal(await admission(viewer,env),allowed.length ? room : null);
  }
  const env = {BRIDGE_KEY:keys[0], BRIDGE_KEYS:keys.slice(0,4)};
  await check(env,[0,1,2,3]);
  env.BRIDGE_KEYS = JSON.stringify([keys[2],keys[4]]);
  await check(env,[2,4]);
  for (const value of [null, "", "[", [], keys, [keys[0],keys[0]], [keys[0],null],
                       [keys[0],"invalid"], [keys[0],Buffer.alloc(65).toString("base64")]]) {
    env.BRIDGE_KEYS = value;
    await check(env,[]);
  }
  delete env.BRIDGE_KEYS;
  await check(env,[0]);
});

test("indexed admission uses one lookup and rejects expired, revoked, cross-scope or unavailable records",async t=>{
  const {admission,waitAdmission} = await import("./bridge.mjs");
  const {registrationID} = await import("./registry.mjs");
  const records = new Map();
  let calls = 0;
  const env = {HOST_REGISTRY:{get:async id=>{calls++;return records.get(id);}}};
  const now = Math.floor(Date.now()/1000);
  // Both admission paths must evaluate the same instant. Key generation can
  // cross a second boundary and make the future grant valid during the test.
  t.mock.method(Date, "now", () => now * 1000);
  const room = randomBytes(32).toString("base64");
  const offer = randomBytes(64);
  offer.writeBigUInt64BE(BigInt(now));
  const ticket = offer.toString("base64");
  const make = async () => {
    const key = await crypto.subtle.generateKey({name:"ECDSA",namedCurve:"P-256"},true,["sign","verify"]);
    const raw = await crypto.subtle.exportKey("raw",key.publicKey);
    const id = await registrationID(raw);
    const sign = async body => Buffer.from(await crypto.subtle.sign(
      {name:"ECDSA",hash:"SHA-256"},key.privateKey,Buffer.from(body))).toString("base64");
    const pub = Buffer.from(raw).toString("base64");
    const headers = {upgrade:"websocket","x-hz-room":room,"x-hz-registration":pub};
    const wait = new Request("https://example.invalid/wait",{headers:{...headers,"x-hz-time":String(now),
      "x-hz-host":await sign("Horizon/wait/1/"+room+"/"+now)}});
    const join = new Request("https://example.invalid/bridge",{headers:{...headers,"x-hz-side":"host",
      "x-hz-offer":ticket,"x-hz-host":await sign("Horizon/bridge/1/"+room+"/"+ticket)}});
    return {wait,join,id,pub};
  };
  const grant = {v:1,enabled:true,from:now-8,until:now+20,bridge:true,wait:true};
  const hosts = await Promise.all(Array.from({length:50},make));
  for (const host of hosts) records.set(host.id,grant);
  for (const host of hosts) {
    assert.equal(await waitAdmission(host.wait,env,now),room);
    assert.equal(await admission(host.join,env),room);
  }
  assert.equal(calls,100);
  const [a,b] = hosts;
  for (const patch of [{enabled:false},{until:now},{until:now+14*86400},{from:now+1},{until:"never"},{v:2},{bridge:false,wait:false}]) {
    records.set(a.id,{...grant,...patch});
    assert.equal(await waitAdmission(a.wait,env,now),null);
    assert.equal(await admission(a.join,env),null);
  }
  records.set(a.id,{...grant,bridge:false});
  assert.equal(await waitAdmission(a.wait,env,now),room);
  assert.equal(await admission(a.join,env),null);
  assert.equal(await admission(b.join,env),room);
  records.delete(a.id);
  assert.equal(await waitAdmission(a.wait,{...env,BRIDGE_KEY:a.pub},now),null);
  assert.equal(await admission(b.join,{HOST_REGISTRY:{get:()=>{throw Error();}}}),null);
  const mixed = {...env,BRIDGE_KEY:a.pub};
  for (const active of [a.wait,a.join]) {
    const old = new Request(active);
    old.headers.delete("x-hz-registration");
    assert.equal(await waitAdmission(old,mixed,now),null);
    assert.equal(await admission(old,mixed),null);
  }
  const before = calls;
  a.wait.headers.set("x-hz-registration",b.pub);
  assert.equal(await waitAdmission(a.wait,env,now),null);
  assert.equal(calls,before);
});

test("park keeps recent listeners, replaces one old listener after a handoff, and bounds closing sockets",async()=>{
  const {reserveWait} = await import("./worker.mjs");
  const socket = opened => ({readyState:1,deserializeAttachment:()=>({opened}),close(){this.readyState=2;}});
  const a=socket(1), b=socket(9000);
  assert.equal(reserveWait([a,b],30000),false);
  assert.equal(reserveWait([b,a],30001),true);
  assert.equal(a.readyState,2);
  assert.equal(b.readyState,1);
  assert.equal(reserveWait([a,b],30001),true);
  assert.equal(reserveWait([a,a,a,b],30001),false);
});

test("early handoff needs two matching owners, newer proof and a retry interval",async()=>{
  const {reserveWait}=await import("./worker.mjs");
  const socket=data=>({readyState:1,deserializeAttachment:()=>data,close(){this.readyState=2;}});
  const first=socket({opened:500,owner:"a",issued:120});
  const second=socket({opened:600,owner:"a",issued:121});
  const next={owner:"a",issued:122};
  const slots=[second,first];
  assert.equal(reserveWait(slots,1499,next),false);
  for (const request of [undefined,{}, {owner:"a",issued:121},{owner:"a",issued:117},
    {owner:"b",issued:122},{owner:"a",issued:NaN}]) {
    assert.equal(reserveWait(slots,1500,request),false);
  }
  for (const other of [{opened:600},{opened:600,owner:"b",issued:120}]) {
    assert.equal(reserveWait([first,socket(other)],1500,next),false);
  }
  assert.equal(reserveWait([...slots,first,first],1500,next),false);
  assert.equal(reserveWait(slots,1500,next),true);
  assert.equal(first.readyState,2);
  assert.equal(second.readyState,1);
});

test("wait forwards only room-scoped metadata and discards client overrides",async()=>{
  const pair=await crypto.subtle.generateKey({name:"ECDSA",namedCurve:"P-256"},true,["sign","verify"]);
  const forwarded=[];
  const env={
    BRIDGE_KEY:Buffer.from(await crypto.subtle.exportKey("raw",pair.publicKey)).toString("base64"),
    MEETINGS:{idFromName:key=>key,get:()=>({fetch:async(_,options)=>{
      forwarded.push(options.headers);
      return new Response(null,{status:204});
    }})}
  };
  const stamp=Math.floor(Date.now()/1000);
  const wait=async(room,verifiable=true)=>{
    const sig=await crypto.subtle.sign({name:"ECDSA",hash:"SHA-256"},pair.privateKey,
      Buffer.from("Horizon/wait/1/"+room+"/"+stamp));
    return worker.fetch(new Request("https://example.invalid/wait",{headers:{
      "x-hz-room":room,"x-hz-time":String(stamp),"x-hz-host":verifiable?Buffer.from(sig).toString("base64"):"",
      "x-wait-owner":"forged","x-wait-issued":"9999999999",upgrade:"websocket"
    }}),env);
  };
  const room=randomBytes(32).toString("base64");
  assert.equal((await wait(room,false)).status,403);
  for (const key of [room,room,randomBytes(32).toString("base64")]) assert.equal((await wait(key)).status,204);
  assert.equal(forwarded.length,3);
  for (const headers of forwarded) {
    assert.deepEqual(Object.keys(headers).sort(),["upgrade","x-wait-issued","x-wait-owner"]);
    assert.equal(headers["x-wait-issued"],String(stamp));
    assert.notEqual(headers["x-wait-owner"],env.BRIDGE_KEY);
    assert.notEqual(headers["x-wait-owner"],"forged");
  }
  assert.equal(forwarded[0]["x-wait-owner"],forwarded[1]["x-wait-owner"]);
  assert.notEqual(forwarded[0]["x-wait-owner"],forwarded[2]["x-wait-owner"]);
});
