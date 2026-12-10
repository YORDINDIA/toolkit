// Run after npm ci. Resolves tools through their registry implementation + actual preset.
import assert from "node:assert/strict";
import path from "node:path";
import {readFile} from "node:fs/promises";
import {fileURLToPath,pathToFileURL} from "node:url";
import {createRequire} from "node:module";
const dir=path.dirname(fileURLToPath(import.meta.url)), root=path.resolve(process.env.TOOLKIT_ROOT||path.join(dir,"../.."));
const {TOOLS}=await import(pathToFileURL(path.join(root,"src/core/registry.ts")));
const req=createRequire(path.join(root,"package.json"));
const jiti=req("jiti").createJiti(path.join(root,"package.json"),{fsCache:false});
const {IMPL_LOADERS}=await jiti.import(path.join(root,"src/core/impl-manifest.generated.ts"));
const fixtures=JSON.parse(await readFile(path.join(dir,"common-vectors.json"),"utf8"));
for(const [id,input,expected] of fixtures){
 const t=TOOLS.find(x=>x.id===id);assert(t,id);
 const run=(await IMPL_LOADERS[t.impl]()).default;
 const go=()=>run({text:input,options:{...t.preset}}, {signal:new AbortController().signal,onProgress(){}});
 if(expected===null)await assert.rejects(go,undefined,id);else assert.equal((await go()).text,expected,id);
}
console.log(fixtures.length+" common vectors passed on production web engines.");
