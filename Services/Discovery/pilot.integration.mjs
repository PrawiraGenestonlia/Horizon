// Run separately with Miniflare 4 or 5 available. No external network, real keys,
// saved hosts, phones or per-developer setup are involved.
import {createRequire} from "node:module";
import {randomBytes} from "node:crypto";
import {fileURLToPath} from "node:url";
import assert from "node:assert/strict";
import {registrationID} from "./registry.mjs";

const {Miniflare,convertV4MiniflareOptions = value=>value}=createRequire(import.meta.url)("miniflare");
const key=()=>crypto.subtle.generateKey({name:"ECDSA",namedCurve:"P-256"},true,["sign","verify"]);
const service=await key();
const signer=await key();
const production=process.argv.includes("--production");
const namespace=production?"PILOT_REGISTRY":"HOST_REGISTRY";
const legacy=await key();
const legacyPublic=Buffer.from(await crypto.subtle.exportKey("raw",legacy.publicKey)).toString("base64");
const raw=Buffer.from(await crypto.subtle.exportKey("raw",signer.publicKey));
const id=await registrationID(raw);
const body=randomBytes(58);
const seconds=()=>Math.floor(Date.now()/1000);
body[0]=1;
body[1]=production?1:0;
body.writeBigUInt64BE(BigInt(seconds()),2);
let providerCalls=0;
let providerStatus=200;
const mf=new Miniflare(convertV4MiniflareOptions({
  modulesRoot:fileURLToPath(new URL(".",import.meta.url)),
  compatibilityDate:"2026-01-15",compatibilityFlags:["enable_request_signal"],
  modules:["worker","registry","alerts","bridge","privacy"].map(name=>({
    type:"ESModule",path:fileURLToPath(new URL(name+".mjs",import.meta.url))
  })),
  kvNamespaces:[namespace],
  durableObjects:{MEETINGS:{className:"Meeting",useSQLite:true}, ALERT_BUDGET:{className:"AlertBudget",useSQLite:true}},
  bindings:{...(production?{BRIDGE_KEY:legacyPublic}:{}),
    APNS_ENVIRONMENT:production?"production":"development",APNS_TOPIC:"org.example.Horizon",
    APNS_KEY_ID:"EXAMPLE123",APNS_TEAM_ID:"EXAMPLE456",
    APNS_PRIVATE_KEY:Buffer.from(await crypto.subtle.exportKey("pkcs8",service.privateKey)).toString("base64")},
  // Intercept *all* calls. This callback never forwards the request.
  outboundService:async request=>{
    const domain=production?"api.push.apple.com":"api.sandbox.push.apple.com";
    assert.equal(request.url,"https://"+domain+"/3/device/"+body.subarray(26).toString("hex"));
    assert.equal(request.headers.get("apns-topic"),"org.example.Horizon");
    const [header,claims,signature]=request.headers.get("authorization").replace(/^bearer /,"").split(".");
    assert.equal(JSON.parse(Buffer.from(header,"base64url")).kid,"EXAMPLE123");
    assert.equal(JSON.parse(Buffer.from(claims,"base64url")).iss,"EXAMPLE456");
    assert.equal(await crypto.subtle.verify({name:"ECDSA",hash:"SHA-256"},service.publicKey,
      Buffer.from(signature,"base64url"),Buffer.from(header+"."+claims)),true);
    assert.equal((await request.json()).horizon,"check-in");
    assert.equal(Number(request.headers.get("apns-expiration")),Number(body.readBigUInt64BE(2))+300);
    assert.equal(request.headers.get("apns-collapse-id"),body.subarray(10,26).toString("hex"));
    providerCalls++;
    return new Response(null,{status:providerStatus});
  }
}));
async function submit(){
  const signature=await crypto.subtle.sign({name:"ECDSA",hash:"SHA-256"},signer.privateKey,
    Buffer.concat([Buffer.from("Horizon/task-alert/1/"),body]));
  const response=await mf.dispatchFetch("https://pilot.invalid/alert",{method:"POST",body,headers:{
    "content-type":"application/octet-stream","X-HZ-Registration":raw.toString("base64"),
    "X-HZ-Host":Buffer.from(signature).toString("base64")}});
  return response.status;
}
// Use the actual routing, hibernating sockets, registrations and bridge in
// workerd. Only the remote Apple delivery is replaced by a local stub.
function receive(ws) {
  return new Promise((resolve,reject)=>{
    const timer=setTimeout(()=>reject(new Error("Local room timed out")),8000);
    ws.addEventListener("message",event=>{
      clearTimeout(timer);
      resolve(typeof event.data==="string" ? event.data : Array.from(new Uint8Array(event.data)));
    },{once:true});
  });
}
async function open(path,headers) {
  const response=await mf.dispatchFetch("https://pilot.invalid/"+path,{headers:{upgrade:"websocket",...headers}});
  assert.equal(response.status,101);
  return response.webSocket;
}
// Simulate switching networks repeatedly within one rotating room. Close a
// working wait after its replacement is ready. If slots leak, the third
// signed request will never get a wakeup. Use no production resources.
async function replaceListeners(room,proof) {
  const {origin,hostname}=await mf.ready;
  assert.equal(hostname,"127.0.0.1");
  let release;
  try {
    for (let i=0;i<6;i++) {
      const mode=["websocket","stream","buffered"][i%3];
      const deadline=Date.now()+3000;
      let response;
      do {
        const now=seconds();
        const route=mode==="websocket"?"wait/1":mode==="stream"?"stream/1":"hold/3";
        const headers={"x-hz-room":room,"x-hz-time":String(now),...await proof(route+"/"+room+"/"+now)};
        if (mode==="websocket") headers.upgrade="websocket";
        if (mode==="buffered") headers["x-hz-wait"]="4";
        response=mode==="websocket"
          ? await mf.dispatchFetch("https://pilot.invalid/wait",{headers})
          : await fetch(origin+"/wait",{method:"POST",headers,redirect:"error",signal:AbortSignal.timeout(8000)});
        if (response.status!==409) break;
        await response.body?.cancel();
        await new Promise(resolve=>setTimeout(resolve,1000));
      } while (Date.now()<deadline);
      let close;
      if (mode==="websocket") {
        assert.equal(response.status,101,"A socket could not replace a closed listener at step "+i);
        const socket=response.webSocket;
        const ready=receive(socket);
        socket.accept();
        assert.equal(await ready,"ready");
        close=()=>socket.close(1000,"");
      } else {
        assert.equal(response.status,200,"An HTTP wait could not replace a closed listener.");
        const reader=response.body.getReader();
        const {done,value}=await reader.read();
        assert.equal(done,false);
        assert.deepEqual([...value],[1]);
        close=()=>reader.cancel();
      }
      const previous=release;
      release=close;
      await previous?.();
    }
  } finally { await release?.(); }
}
async function exerciseRoom(registry,index,personal=false) {
  const pair=personal ? legacy : await key();
  const pub=Buffer.from(await crypto.subtle.exportKey("raw",pair.publicKey));
  const identity=await registrationID(pub);
  const room=randomBytes(32).toString("base64");
  const registered=seconds();
  if (!personal) await registry.put(identity,JSON.stringify({v:1,enabled:true,from:registered-1,until:registered+600,wait:true,bridge:true}));
  const proof=async text=>({
    ...(personal?{}:{"x-hz-registration":pub.toString("base64")}),
    "x-hz-host":Buffer.from(await crypto.subtle.sign({name:"ECDSA",hash:"SHA-256"},pair.privateKey,
      Buffer.from("Horizon/"+text))).toString("base64")
  });
  if (process.argv.includes("--handoff") && !personal && index<16) {
    await replaceListeners(room,proof);
    await new Promise(resolve=>setTimeout(resolve,1000));
  }
  const now=seconds();
  const ticket=randomBytes(64);
  ticket.writeBigUInt64BE(BigInt(now));
  const offer=ticket.toString("base64");
  const common={"x-hz-room":room,"x-hz-offer":offer};
  const sockets=[];
  let stream;
  try {
    let hint;
    if(index%4===2) {
      const version=index%16===14?"4":index%8===2?"3":"2";
      const headers={"x-hz-room":room,"x-hz-time":String(now),"x-hz-wait":version,
        ...await proof("hold/"+(Number(version)-1)+"/"+room+"/"+now)};
      hint=mf.dispatchFetch("https://pilot.invalid/wait",{method:"POST",headers}).then(async waiting=>{
        assert.equal(waiting.status,200);
        assert.equal(waiting.headers.get("x-hz-wait"),version);
        const bytes=[...new Uint8Array(await waiting.arrayBuffer())];
        if (version==="4") {
          assert.equal(bytes.shift(),1);
          while(bytes[0]===0) bytes.shift();
        }
        assert.deepEqual(bytes,[2]);
        return "check";
      });
    } else if(index%2===1) {
      const waiting=await mf.dispatchFetch("https://pilot.invalid/wait",{method:"POST",
        headers:{"x-hz-room":room,"x-hz-time":String(now),...await proof("stream/1/"+room+"/"+now)}});
      assert.equal(waiting.status,200);
      assert.equal(waiting.headers.get("x-hz-wait"),"1");
      stream=waiting.body.getReader();
      const bytes=[];
      const read=async()=>{
        while (!bytes.length) {
          const part=await stream.read();
          assert.equal(part.done,false);
          bytes.push(...part.value);
        }
        return bytes.shift();
      };
      assert.equal(await read(),1);
      if(index===101) assert.equal(await read(),0);
      hint=(async()=>{
        let b;
        do {b=await read();} while (b===0);
        assert.equal(b,2);
        assert.equal((await stream.read()).done,true);
        return "check";
      })();
    } else {
      const waiting=await open("wait",{"x-hz-room":room,"x-hz-time":String(now),
        ...await proof("wait/1/"+room+"/"+now)});
      sockets.push(waiting);
      const ready=receive(waiting);
      waiting.accept();
      assert.equal(await ready,"ready");
      hint=receive(waiting);
    }
    const viewer=await open("bridge",{...common,"x-hz-side":"viewer"});
    sockets.push(viewer);
    const viewerReady=receive(viewer);
    viewer.accept();
    assert.equal(await hint,"check");
    const host=await open("bridge",{...common,"x-hz-side":"host",...await proof("bridge/1/"+room+"/"+offer)});
    sockets.push(host);
    const hostReady=receive(host);
    host.accept();
    assert.deepEqual(await Promise.all([viewerReady,hostReady]),[[2],[2]]);
    const got=Promise.all([receive(host),receive(viewer)]);
    viewer.send(new Uint8Array([0,index,31]));
    host.send(new Uint8Array([1,index,99]));
    assert.deepEqual(await got,[[0,index,31],[1,index,99]]);
  } finally {
    await stream?.cancel();
    for (const socket of sockets) if (socket.readyState===1) socket.close(1000,"");
    if (!personal) await registry.delete(identity);
  }
}
try {
  const registry=await mf.getKVNamespace(namespace);
  if (production) await exerciseRoom(registry,100,true);
  body[1]^=1;
  assert.equal(await submit(),400);
  body[1]^=1;
  assert.equal(await submit(),403);
  await registry.put(id,JSON.stringify({v:1,enabled:true,from:seconds()-30,until:seconds()+900,alert:true}));
  assert.deepEqual((await Promise.all([submit(),submit(),submit()])).sort(),[202,429,429]);
  assert.equal(providerCalls,1);
  for (const status of [410,503,200]) {
    randomBytes(16).copy(body,10);
    providerStatus=status;
    assert.equal(await submit(),status===200 ? 202 : status);
    assert.equal(await submit(),429);
  }
  randomBytes(16).copy(body,10);
  assert.equal(await submit(),429); // four distinct attempts already spent this minute
  assert.equal(providerCalls,4);
  await registry.delete(id);
  assert.equal(await submit(),403);
  assert.equal(providerCalls,4);
  await Promise.all(Array.from({length:64},(_,i)=>exerciseRoom(registry,i)));
  if (process.argv.includes("--handoff"))
    console.log("16 rooms each replaced six waits and completed a two-way session after cancellation.");
  if (process.argv.includes("--idle")) {
    const now=seconds();
    await registry.put(id,JSON.stringify({v:1,enabled:true,from:now-1,until:now+300,wait:true}));
    await Promise.all(["2","3","4"].map(async mode=>{
      const room=randomBytes(32).toString("base64");
      const signature=await crypto.subtle.sign({name:"ECDSA",hash:"SHA-256"},signer.privateKey,
        Buffer.from("Horizon/hold/"+(Number(mode)-1)+"/"+room+"/"+now));
      const started=Date.now();
      const idle=await mf.dispatchFetch("https://pilot.invalid/wait",{method:"POST",headers:{
        "x-hz-host":Buffer.from(signature).toString("base64"),"x-hz-room":room,
        "x-hz-wait":mode,"x-hz-time":String(now),"x-hz-registration":raw.toString("base64")}});
      assert.equal(idle.status,200);
      assert.equal(idle.headers.get("x-hz-wait"),mode);
      if (mode==="4") {
        const reader=idle.body.getReader();
        const bytes=[];
        let last=started;
        while (true) {
          const {done,value}=await reader.read();
          // Model a gateway that cuts an inactive upstream at 30s and
          // returns the complete response to the client in one block.
          assert.ok(Date.now()-last<30000);
          if (done) break;
          last=Date.now();
          bytes.push(...value);
        }
        assert.ok(bytes.length>=10 && bytes.length<=13);
        assert.equal(bytes.shift(),1);
        assert.equal(bytes.pop(),3);
        assert.ok(bytes.every(b=>b===0));
      } else assert.deepEqual([...new Uint8Array(await idle.arrayBuffer())],[3]);
      const elapsed=Date.now()-started;
      assert.ok(mode==="3"?elapsed>=22000 && elapsed<30000:elapsed>=50000 && elapsed<65000);
    }));
    await registry.delete(id);
    console.log("25s and 55s HTTP waits and 55s buffered with 30s idle cutoff closed without a false hint");
  }
  if (production) {
    await exerciseRoom(registry,101,true);
    console.log("Production simulation preserved the original personal listener and fallback.");
  }
  console.log("64 registered rooms (16 socket, 32 stream, 4 long, 4 buffered, 8 short) passed wake and bidirectional isolation checks.");
  console.log("Alert checks passed. Simulated success, invalid token, unavailability, rate limit, replay and revocation.");
} finally { await mf.dispose(); }
