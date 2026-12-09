// Node 22.18+; intentionally consumes the production registry, never directory names.
import assert from "node:assert/strict";
import {readFile,writeFile} from "node:fs/promises";
import path from "node:path";
import {createHash} from "node:crypto";
import {fileURLToPath,pathToFileURL} from "node:url";
const dir=path.dirname(fileURLToPath(import.meta.url)), root=path.resolve(process.env.TOOLKIT_ROOT||path.join(dir,"../.."));
const {TOOLS}=await import(pathToFileURL(path.join(root,"src/core/registry.ts")));
const source=JSON.parse(await readFile(path.join(root,"src/sourceCatalog.json"),"utf8"));
const surfaceText=await readFile(path.join(root,"src/core/surface-manifest.generated.ts"),"utf8");
const surfaces=new Set([...surfaceText.matchAll(/^  "([^"]+)": \(\) => import\(/gm)].map(m=>m[1]));
const bySlug=new Map;
for(const row of source){const p=row.category+"-";assert(row.id.startsWith(p)); const id=row.id.slice(p.length);const cats=bySlug.get(id)??new Set;assert(!cats.has(row.category),row.id);cats.add(row.category);bySlug.set(id,cats)}
const pick=(s,...ids)=>ids.includes(s);
function lane(t) {
  const {id,impl,input,category,preview}=t;
  if(pick(id,"screen-recorder","webcam-recorder","webcam-photo","voice-recorder","qr-scanner")) return "capture";
  if(pick(id,"javascript-playground","css-playground","html-playground","user-agent","browser-info","keyboard-tester")) return "runtime";
  if(impl.includes("pdf")||id.includes("pdf")) return "document";
  if(pick(id,"http-client","curl-converter","curl-generator","fetch-generator","axios-generator","httpie-generator")) return "offline-code-text";
  if(category==="security"||pick(impl,"totp-generator","key-pair-generator","encrypt-file","file-hash","hash-generator","jwt-decoder","password-generator"))return "privacy";
  if(category==="media"||["video","audio"].includes(preview))return "av";
  if(["images","design"].includes(category)||preview==="image")return "graphics";
  if(input==="folder"||category==="files")return "files";
  if(category==="data"||["table","chart"].includes(preview))return "data";
  return "compute";
}
const seen=new Set;
const rows=TOOLS.map(t=>{
 assert(!seen.has(t.id));seen.add(t.id);const cats=[t.category,...(t.alsoIn??[])];assert.deepEqual(new Set(cats),bySlug.get(t.id),t.id);
 const contract=Object.fromEntries(["description","accepts","multiple","preset","options","action","hint"].map(k=>[k,t[k]??null]));
 const contractHash=createHash("sha256").update(JSON.stringify(contract)).digest("hex");
 return [t.id,cats,t.impl,t.input,t.preview,t.exports,lane(t),surfaces.has(t.impl),contractHash]
}).sort((a,b)=>a[0]<b[0]?-1:a[0]>b[0]?1:0);
assert.equal(seen.size,bySlug.size);
const snapshot={schema:1,columns:["slug","categories","webImplementation","webInput","webPreview","webExports","planningLane","webHasCustomSurface","detailsSHA256"],rows};
const {rows:entries,...meta}=snapshot;
const encoded=JSON.stringify(meta).slice(0,-1)+',"rows":[\n'+entries.map(x=>JSON.stringify(x)).join(",\n")+"\n]}\n";
const file=path.join(dir,"catalog-baseline.json");
if(process.argv.includes("--write"))await writeFile(file,encoded);else assert.equal(await readFile(file,"utf8")===encoded,true,"Web catalog changed; inspect the diff and refresh via --write intentionally.");
console.log(rows.length+" unique routes; "+source.length+" category entries; "+new Set(rows.map(r=>r[2])).size+" referenced web engines. These are not native coverage counts.");
