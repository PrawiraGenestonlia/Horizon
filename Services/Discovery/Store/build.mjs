// Bundle the opt-in Store entry separately. Keep the original discovery
// deployment independent from StoreKit and its Node dependencies.
import {createRequire} from "node:module";
import {fileURLToPath} from "node:url";
import {mkdirSync,writeFileSync,readFileSync,readdirSync,existsSync,lstatSync} from "node:fs";
import {join,resolve} from "node:path";
import {createHash} from "node:crypto";

const here=fileURLToPath(new URL(".",import.meta.url));
const root=resolve(here,"..");
const sha=value=>createHash("sha256").update(value).digest("hex");
const local=new Set(["worker.mjs","alerts.mjs","bridge.mjs","registry.mjs","privacy.mjs",
  "Store/worker.mjs","Store/provider.mjs","Store/membership.mjs"].map(name=>join(root,name)));

// Collect only runtime modules that contributed bytes. Bundling eliminates
// node_modules, so carry the required notices in the artifact itself.
export function notices(inputs) {
  const packages=new Map();
  for (const input of inputs) {
    const path=resolve(input);
    if (local.has(path)) continue;
    const split=path.lastIndexOf("/node_modules/");
    if (split<0) throw Error("Unexpected source in the Store service.");
    const names=path.slice(split+14).split("/");
    const name=names.slice(0,names[0].startsWith("@")?2:1).join("/");
    const folder=join(path.slice(0,split),"node_modules",name);
    if (!existsSync(join(folder,"package.json"))) throw Error("Missing runtime package metadata.");
    const pkg=JSON.parse(readFileSync(join(folder,"package.json"),"utf8"));
    const id=pkg.name+"@"+pkg.version;
    if (packages.has(id)) continue;
    if (name!==pkg.name || !["MIT","ISC","BSD-3-Clause","Apache-2.0"].includes(pkg.license) ||
        ["miniflare","esbuild","wrangler","workerd"].includes(name)) throw Error("Review runtime package "+id);
    let file=readdirSync(folder).find(f=>/^licen[sc]e(\.txt|\.md)?$/i.test(f));
    let terms;
    if (file) terms=readFileSync(join(folder,file),"utf8");
    else if (id==="jsrsasign@11.1.5") {
      terms=readFileSync(join(here,"Notices/jsrsasign-11.1.5.txt"),"utf8");
      if (sha(terms)!=="48f562b8fee57b265aaed45d6ec839eaaf665709d87491344472d2309e6fb6b9")
        throw Error("Review the pinned jsrsasign notice.");
    }
    if (!terms?.trim()) throw Error("No bundled notice found for "+id);
    packages.set(id,{id,license:pkg.license,terms});
  }
  return [...packages.values()].sort((a,b)=>a.id<b.id?-1:a.id>b.id?1:0);
}

function compile(input) {
  const esbuild=createRequire(import.meta.url)("esbuild");
  return esbuild.buildSync({
    ...input,platform:"node",format:"esm",external:["cloudflare:workers"],bundle:true,
    minify:true,write:false,metafile:true,legalComments:"inline",
    // jws expects the Node CommonJS Stream constructor. workerd exposes it
    // on the namespace returned by node:module.createRequire().
    banner:{js:'import {createRequire} from "node:module";const core=createRequire("/index.js"); const require=(name)=>name==="stream"?core("node:stream").Stream:core(name);'}
  });
}
export function bundle(input) {
  return compile(input??{entryPoints:[join(here,"worker.mjs")]}).outputFiles[0].text;
}
if(process.argv[1] && resolve(process.argv[1])===fileURLToPath(import.meta.url)) {
  const result=compile({entryPoints:[join(here,"worker.mjs")]});
  const packages=notices(Object.keys(Object.values(result.metafile.outputs)[0].inputs));
  const terms=packages.map(p=>p.id+" ("+p.license+")\n"+p.terms.trim()).join("\n\n");
  const built=result.outputFiles[0].text+"\n"+terms.split(/[\r\n\u2028\u2029]/).map(l=>"// "+l).join("\n")+"\n";
  const destination=join(here,"dist");
  mkdirSync(destination,{recursive:true});
  if (lstatSync(destination).isSymbolicLink() || readdirSync(destination,{withFileTypes:true})
      .some(f=>f.name!=="store.bundle.mjs" || !f.isFile())) throw Error("Review unexpected files in dist.");
  writeFileSync(join(destination,"store.bundle.mjs"),built);
  console.log(JSON.stringify({sha256:sha(built),bytes:Buffer.byteLength(built),
    lockfile:sha(readFileSync(join(here,"pnpm-lock.yaml"))),dependencies:packages.map(
      ({id,license,terms})=>({id,license,notice:sha(terms)}))},null,2));
}
