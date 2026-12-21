const sampleText = {
  json: '[{"name":"Ada","count":12},{"name":"Max","count":19}]',
  csv: "name,count\nAda,12\nMax,19\nAda,12",
  url: "https://example.org/page?a=2&utm_source=test",
  xml: "<root><value>12</value></root>",
  sql: "select name from sample where count > 1",
  yaml: "name: Ada\ncount: 12",
  html: "<p>Hello world</p>",
  css: "body { color: red; }",
  regex: "One 12 two 34",
};
const token = "eyJhbGciOiJub25lIiwidHlwIjoiSldUIn0.eyJzdWIiOiJ0ZXN0In0.";
const overrides = {
  "json-unflatten":'{"user.name":"Ada"}', "jwt-decoder":token, "jwt-inspect":token, "jwt-generator":'{"sub":"sample"}',
  "utm-cleaner":sampleText.url, "utm-builder":"url=https://example.org/\nsource=sample\nmedium=email\ncampaign=test", "query-string-builder":"name=Ada",
  "cidr-splitter":"10.0.0.0/16","ip-range-to-cidr":"192.168.0.1 - 192.168.0.20",
  "find-replace":"Hello world", "sql-insert-generator":sampleText.csv,
  "base64-decode": "SGVsbG8=", "hex-decoder":"48656c6c6f", "text-favicon":"TK",
  "url-decoder":"hello%20world", "mime-lookup":"image/png","cron-helper":"0 0 * * *",
  "curl-converter":"curl https://example.org/", "semver-parser":"1.2.3", "semver-calculator":"1.2.3",
  "github-url-parser":"https://github.com/org/name", "statistics-calculator":"1,2,3",
  "standard-deviation":"1,2,3", "percentile-calculator":"1,2,3", "json-unescape":'"hello"',
  "timestamp-converter":"1700000000","unix-timestamp":"1700000000","tsv-to-csv":"a\tb\n2\t3",
  "color-tools":"#abcdef", "contrast-checker":"#222222", "ip-converter":"127.0.0.1",
  "subnet-calculator":"192.168.0.1/24", "ipv6-calculator":"::1","chmod-calculator":"755",
  "ean-barcode":"123456789012","upc-barcode":"12345678901",
};
const options = {
  "pdf-protect":{password:"Test-only-42"}, "pdf-change-password":{password:"Test-only-42"}, "pdf-restrict":{ownerPassword:"Sample-only-42"},
  "csv-merge-columns":{columns:"name,count"}, "regex-tester":{pattern:"[0-9]+"}, "regex-splitter":{pattern:" "},
  "diff-checker":{second:"Two"}, "text-diff":{second:"Two"}, "json-diff":{second:"{}"}, "markdown-diff":{second:"Two"},
  "jwt-generator":{secret:"sample-only"},
  "find-replace":{search:"Hello",replace:"Hi"}, "iso-8601-formatter":{date:"2025-06-01"},
  "decrypt-text":{password:"example-only"}, "decrypt-file":{password:"example-only"},
  "image-resize":{ width:"", height:64 }, "batch-resize":{ width:64 }, "pdf-delete-pages":{ mode:"ranges", ranges:"1" },
  "image-watermark":{text:"Test"}, "add-text-to-image":{text:"Hello"}, "add-caption":{caption:"hello"},
  "meme-generator":{topText:"Hello"},"pdf-redact":{regions:[{page:1,x:15,y:15,width:90,height:40}]},
  "pdf-annotate":{text:"Note"},"pdf-sign":{name:"Sample"},"pdf-delete-blank":{mode:"ranges",ranges:"1"}, "encrypt-file":{ password:"example-only" }, "encrypt-text":{ password:"example-only" },
};
export function sample(t) {
  const key = t.id.split("-")[0];
  const input = { type:"run", options:options[t.id] };
  if (t.input === "text") input.text = overrides[t.id] ?? sampleText[key] ?? "Hello world\nOne two three\nHello world";
  if (["file","files","folder"].includes(t.input)) {
    const accept = (t.accepts ?? []).join(" ");
    const ext = ({ "avif-to-jpg":"avif","avif-to-png":"avif","bmp-to-png":"bmp","gif-to-png":"gif","jpg-to-png":"jpg","jpg-to-webp":"jpg","webp-to-png":"webp","webp-to-jpg":"webp",
      "font-inspector":"woff2","zip-tool":"zip","zip-browser":"zip","encrypt-file":"txt","docx-to-pdf":"docx","pptx-to-pdf":"pptx" })[t.id]
      ?? (t.id.startsWith("svg-") ? "svg" : /pdf/.test(accept) ? "pdf" : /audio/.test(accept) ? "wav" : /video/.test(accept) ? "webm" : /gif/.test(accept) ? "gif" : "png");
    const name = t.id==="pdf-images" ? "pdf-two-images.pdf" : t.id==="signature-extractor" ? "signature-ink.png" : ["pptx","docx","avif"].includes(ext) ? "sample-input."+ext : ext === "woff2" ? "sample-font.woff2" : ext === "pdf" ? "template-three-page.pdf" : "sample." + ext;
    const mime = ({pdf:"application/pdf",jpg:"image/jpeg",svg:"image/svg+xml",wav:"audio/wav",webm:"video/webm",txt:"text/plain",zip:"application/zip"})[ext] ?? "image/" + ext;
    input.files = Array.from({ length:t.id==="image-compare" || t.multiple || t.input !== "file" ? 2 : 1 }, (_,i) => ({ name:i+"-"+name, mime, path:"/fixtures/"+name, relative:t.input === "folder" ? "sample/"+i+"-"+name : "" }));
  }
  return input;
}
