// Run the native client against the real service in an isolated local runtime.
// The fixture uses one disposable host credential and no personal pairing.
// Only loopback is allowed. There are no outbound Worker fetches.
import assert from "node:assert/strict";
import {generateKeyPairSync} from "node:crypto";
import {spawn} from "node:child_process";
import {mkdtempSync,writeFileSync,unlinkSync,rmdirSync,readFileSync} from "node:fs";
import {tmpdir} from "node:os";
import {join} from "node:path";
import {fileURLToPath} from "node:url";
import {Miniflare,convertV4MiniflareOptions} from "miniflare";

const {privateKey,publicKey}=generateKeyPairSync("ec",{namedCurve:"prime256v1"});
const {x,y}=publicKey.export({format:"jwk"});
const raw=Buffer.concat([Buffer.from([4]),Buffer.from(x,"base64url"),Buffer.from(y,"base64url")]);
const site=new URL("../../../.build/beta-site/",import.meta.url);
const mf=new Miniflare(convertV4MiniflareOptions({
  host:"127.0.0.1",port:8847,compatibilityDate:"2026-01-15",compatibilityFlags:["nodejs_compat","enable_request_signal"],
  modules:true,script:readFileSync(new URL("./dist/store.bundle.mjs",import.meta.url),"utf8"),
  assets:{directory:fileURLToPath(site),routerConfig:{has_user_worker:true},assetConfig:{not_found_handling:"none"}},
  bindings:{BRIDGE_KEY:raw.toString("base64"),STORE_ENVIRONMENT:"Sandbox",STORE_HOST_LIMIT:"1"},
  durableObjects:{MEETINGS:{className:"Meeting",useSQLite:true},ALERT_BUDGET:{className:"AlertBudget",useSQLite:true},
    STORE_ACCOUNTS:{className:"StoreAccount",useSQLite:true}},
  outboundService:async()=>{throw Error("Unexpected outbound service request");}
}));
const folder=mkdtempSync(join(tmpdir(),"horizon-test-"));
const key=join(folder,"fixture.env");
try {
  const ready=await mf.ready;
  assert.equal(ready.origin,"http://127.0.0.1:8847");
  for(const file of ["index","help","privacy","downloads"]) {
    const response=await mf.dispatchFetch(ready.origin+"/"+(file==="index"?"":file));
    assert.equal(response.status,200);
    assert.equal(response.headers.get("referrer-policy"),"no-referrer");
    assert.equal(response.headers.get("x-content-type-options"),"nosniff");
    assert.match(response.headers.get("content-security-policy")??"",/default-src 'none'/);
    assert.equal(await response.text(),readFileSync(new URL(file+".html",site),"utf8"));
  }
  for(const file of ["dashboard","dashboard-narrow","desktop","icon","iphone","paired","reading"]) {
    const response=await mf.dispatchFetch(ready.origin+"/"+file+".png");
    assert.equal(response.status,200);
    assert.equal(response.headers.get("content-type"),"image/png");
    assert.ok(Buffer.from(await response.arrayBuffer()).equals(readFileSync(new URL(file+".png",site))),file);
  }
  console.log("The combined Worker served all four pages with the expected headers and seven approved images.");
  for (const [path,method,status] of [["/membership","HEAD",404],["/membership/notifications","POST",404],
      ["/membership/sandbox","HEAD",503],["/membership/sandbox","POST",503],["/membership/sandbox/notifications","POST",404],
      ["/alert","POST",404],["/wait","POST",403],["/bridge","GET",403],["/v1","POST",400],
      ["/.env","GET",404],["/store.bundle.mjs","GET",404]]) {
    const response=await mf.dispatchFetch("https://local.invalid"+path,{method});
    assert.equal(response.status,status,path);
    await response.body?.cancel();
  }
  console.log("Beta pages and isolated API paths verified");
  const test=privateKey.export({format:"jwk"});
  writeFileSync(key,"BRIDGE_SIGNING_KEY="+Buffer.from(test.d,"base64url").toString("base64"),{mode:0o600,flag:"wx"});
  const env={...process.env,HORIZON_BRIDGE_TEST:key};
  delete env.HORIZON_TRIAL_HOST;
  delete env.HORIZON_TRIAL_PEER_HOST;
  let output="";
  const exit=await new Promise((resolve,reject)=>{
    const child=spawn("swift",["test","-c","release","--filter","syntheticEncryptedFallback"],{
      env,cwd:fileURLToPath(new URL("../../../",import.meta.url)),stdio:["ignore","pipe","pipe"],timeout:240000
    });
    for (const source of [child.stdout,child.stderr]) source.on("data",data=>{
      process.stdout.write(data);
      output=(output+data.toString()).slice(-16384);
    });
    child.once("error",reject);
    child.once("close",resolve);
  });
  assert.equal(exit,0);
  assert.match(output,/syntheticEncryptedFallback\(\) passed after/,"The native transport fixture must execute");
} finally {
  try { unlinkSync(key); } catch (error) { if (error.code!=="ENOENT") throw error; }
  rmdirSync(folder);
  await mf.dispose();
}
