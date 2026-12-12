// Shared data-tool logic. Excluded from the impl manifest (helpers/ directory).
// No top-level DOM access: all code here runs in a Web Worker.
import Papa from "papaparse";
import YAML from "yaml";
import type { ToolResult, ToolRunContext, ToolRunInput } from "../../../core/types";
import {
  bopt, check, escapeHtml, nopt, opt, output, requiredText, sopt, secondText, tick, toLines,
} from "../../text/helpers/shared";

export type ToolFn = (input: ToolRunInput, context: ToolRunContext) => Promise<ToolResult>;

/* ------------------------------------------------------------------ */
/* CSV                                                                 */
/* ------------------------------------------------------------------ */

export interface CsvData { headers: string[]; rows: Record<string, string>[]; errors: string[] }

export function delimiterOf(input: ToolRunInput, key = "delimiter"): string {
  const named: Record<string, string> = { comma: ",", tab: "\t", semicolon: ";", pipe: "|", csv: ",", tsv: "\t", auto: ",", detect: "," };
  const value = sopt(input, key, ",");
  return (named[value] ?? value.slice(0, 1)) || ",";
}

export function parseCsv(text: string, delimiter = ","): CsvData {
  if (!text.trim()) throw new Error("CSV input is empty.");
  const parsed = Papa.parse<Record<string, string>>(text, {
    header: true,
    delimiter,
    skipEmptyLines: "greedy",
    transformHeader: (h) => h.trim(),
  });
  if (parsed.errors.length && !parsed.data.length) {
    throw new Error(`CSV parse error: ${parsed.errors[0].message}`);
  }
  const headers = (parsed.meta.fields ?? []).filter((h) => h !== "");
  const rows = parsed.data.map((row) => Object.fromEntries(headers.map((h) => [h, String(row[h] ?? "")])));
  return { headers, rows, errors: parsed.errors.map((e) => `Row ${e.row ?? "?"}: ${e.message}`) };
}

export function csvText(data: Pick<CsvData, "headers" | "rows">, delimiter = ","): string {
  return Papa.unparse(
    { fields: data.headers, data: data.rows.map((r) => data.headers.map((h) => r[h] ?? "")) },
    { delimiter, newline: "\n" },
  );
}

function tableHtml(data: CsvData, limit = 100): string {
  const head = data.headers.map((h) => `<th>${escapeHtml(h)}</th>`).join("");
  const body = data.rows.slice(0, limit).map((row) => `<tr>${data.headers.map((h) => `<td>${escapeHtml(row[h] ?? "")}</td>`).join("")}</tr>`).join("");
  return `<table class="dsh-table"><thead><tr>${head}</tr></thead><tbody>${body}</tbody></table>`;
}

/* ------------------------------------------------------------------ */
/* JSON with error positions                                           */
/* ------------------------------------------------------------------ */

export interface JsonError { line: number; column: number; message: string; index: number }

export function jsonPosition(text: string, index: number): { line: number; column: number } {
  const before = text.slice(0, index);
  const lines = before.split("\n");
  return { line: lines.length, column: lines[lines.length - 1].length + 1 };
}

export function parseJson(text: string): { value: unknown; error: JsonError | null } {
  if (!text.trim()) return { value: null, error: { line: 1, column: 1, message: "JSON input is empty.", index: 0 } };
  let i = 0;
  const fail = (message: string, at = i): never => {
    const pos = jsonPosition(text, at);
    throw Object.assign(new Error(message), { line: pos.line, column: pos.column, index: at });
  };
  const ws = () => { while (i < text.length && /\s/.test(text[i])) i++; };
  const str = (): string => {
    if (text[i] !== '"') fail("Expected a string starting with a double quote.");
    i++;
    let out = "";
    while (i < text.length) {
      const ch = text[i++];
      if (ch === '"') return out;
      if (ch === "\\") {
        const esc = text[i++];
        if (esc === undefined) fail("Unterminated escape sequence.", i - 1);
        if (esc === "u") {
          const hex = text.slice(i, i + 4);
          if (!/^[0-9a-fA-F]{4}$/.test(hex)) fail("Invalid Unicode escape sequence.", i);
          out += String.fromCharCode(parseInt(hex, 16));
          i += 4;
        } else {
          const map: Record<string, string> = { '"': '"', "\\": "\\", "/": "/", b: "\b", f: "\f", n: "\n", r: "\r", t: "\t" };
          if (!(esc in map)) fail(`Invalid escape sequence "\\${esc}".`, i - 1);
          out += map[esc];
        }
      } else if (ch.charCodeAt(0) < 0x20) fail("Unescaped control character in string.", i - 1);
      else out += ch;
    }
    return fail("Unterminated string.");
  };
  const num = (): number => {
    const start = i;
    if (text[i] === "-") i++;
    if (text[i] === "0") i++;
    else if (/[1-9]/.test(text[i] ?? "")) { while (/\d/.test(text[i] ?? "")) i++; }
    else fail("Expected a number.", start);
    if (text[i] === ".") { i++; if (!/\d/.test(text[i] ?? "")) fail("Expected digits after decimal point.", i); while (/\d/.test(text[i] ?? "")) i++; }
    if (text[i] === "e" || text[i] === "E") { i++; if (text[i] === "+" || text[i] === "-") i++; if (!/\d/.test(text[i] ?? "")) fail("Expected digits in exponent.", i); while (/\d/.test(text[i] ?? "")) i++; }
    return Number(text.slice(start, i));
  };
  const value = (): unknown => {
    ws();
    const ch = text[i];
    if (ch === "{") {
      i++;
      const obj: Record<string, unknown> = {};
      ws();
      if (text[i] === "}") { i++; return obj; }
      for (;;) {
        ws();
        const key = str();
        ws();
        if (text[i] !== ":") fail("Expected ':' after object key.", i);
        i++;
        obj[key] = value();
        ws();
        if (text[i] === "}") { i++; return obj; }
        if (text[i] !== ",") fail("Expected ',' or '}' in object.", i);
        i++;
      }
    }
    if (ch === "[") {
      i++;
      const arr: unknown[] = [];
      ws();
      if (text[i] === "]") { i++; return arr; }
      for (;;) {
        arr.push(value());
        ws();
        if (text[i] === "]") { i++; return arr; }
        if (text[i] !== ",") fail("Expected ',' or ']' in array.", i);
        i++;
      }
    }
    if (ch === '"') return str();
    if (ch === "t" && text.startsWith("true", i)) { i += 4; return true; }
    if (ch === "f" && text.startsWith("false", i)) { i += 5; return false; }
    if (ch === "n" && text.startsWith("null", i)) { i += 4; return null; }
    if (ch === "-" || /\d/.test(ch ?? "")) return num();
    return fail(ch === undefined ? "Unexpected end of JSON input." : `Unexpected token '${ch}'.`);
  };
  try {
    const parsed = value();
    ws();
    if (i < text.length) fail(`Unexpected trailing character '${text[i]}'.`);
    return { value: parsed, error: null };
  } catch (err) {
    const e = err as Error & { line?: number; column?: number; index?: number };
    return { value: null, error: { line: e.line ?? 1, column: e.column ?? 1, message: e.message, index: e.index ?? i } };
  }
}

export function parseJsonOrThrow(text: string): unknown {
  const result = parseJson(text);
  if (result.error) throw new Error(`Invalid JSON at line ${result.error.line}, column ${result.error.column}: ${result.error.message}`);
  return result.value;
}

/* ------------------------------------------------------------------ */
/* JSON transformations                                                */
/* ------------------------------------------------------------------ */

export function flatten(value: unknown, prefix = "", out: Record<string, unknown> = {}): Record<string, unknown> {
  if (value && typeof value === "object" && !Array.isArray(value)) {
    for (const [key, child] of Object.entries(value as Record<string, unknown>)) {
      const path = prefix ? `${prefix}.${key}` : key;
      if (child && typeof child === "object" && !Array.isArray(child) && Object.keys(child as object).length) flatten(child, path, out);
      else out[path] = child;
    }
  } else out[prefix] = value;
  return out;
}

export function unflatten(value: Record<string, unknown>): Record<string, unknown> {
  const root: Record<string, unknown> = {};
  for (const [path, v] of Object.entries(value)) {
    const parts = path.split(".").filter(Boolean);
    if (!parts.length) continue;
    let cursor = root;
    parts.forEach((part, i) => {
      if (i === parts.length - 1) cursor[part] = v;
      else {
        if (!cursor[part] || typeof cursor[part] !== "object" || Array.isArray(cursor[part])) cursor[part] = {};
        cursor = cursor[part] as Record<string, unknown>;
      }
    });
  }
  return root;
}

export function sortKeys(value: unknown): unknown {
  if (Array.isArray(value)) return value.map(sortKeys);
  if (value && typeof value === "object") {
    return Object.fromEntries(Object.keys(value as object).sort().map((k) => [k, sortKeys((value as Record<string, unknown>)[k])]));
  }
  return value;
}

export function inferSchema(value: unknown): Record<string, unknown> {
  const kind = (v: unknown): string => v === null ? "null" : Array.isArray(v) ? "array" : typeof v;
  if (Array.isArray(value)) return { type: "array", items: value.length ? inferSchema(value[0]) : {} };
  if (value && typeof value === "object") {
    const props: Record<string, unknown> = {};
    for (const [k, v] of Object.entries(value as Record<string, unknown>)) props[k] = inferSchema(v);
    return { type: "object", properties: props, required: Object.keys(props) };
  }
  return { type: kind(value) };
}

export interface JsonDiffRow { path: string; type: "added" | "removed" | "changed"; left?: unknown; right?: unknown }

export function jsonDiff(left: unknown, right: unknown, prefix = "$", rows: JsonDiffRow[] = []): JsonDiffRow[] {
  if (left && right && typeof left === "object" && typeof right === "object" && !Array.isArray(left) && !Array.isArray(right)) {
    const a = left as Record<string, unknown>;
    const b = right as Record<string, unknown>;
    for (const key of Object.keys(a)) {
      if (!(key in b)) rows.push({ path: `${prefix}.${key}`, type: "removed", left: a[key] });
      else jsonDiff(a[key], b[key], `${prefix}.${key}`, rows);
    }
    for (const key of Object.keys(b)) if (!(key in a)) rows.push({ path: `${prefix}.${key}`, type: "added", right: b[key] });
    return rows;
  }
  if (Array.isArray(left) && Array.isArray(right)) {
    const len = Math.max(left.length, right.length);
    for (let i = 0; i < len; i++) {
      if (i >= left.length) rows.push({ path: `${prefix}[${i}]`, type: "added", right: right[i] });
      else if (i >= right.length) rows.push({ path: `${prefix}[${i}]`, type: "removed", left: left[i] });
      else jsonDiff(left[i], right[i], `${prefix}[${i}]`, rows);
    }
    return rows;
  }
  if (!Object.is(left, right)) rows.push({ path: prefix, type: "changed", left, right });
  return rows;
}

function pathTokens(path: string): string[] {
  const tokens: string[] = [];
  const re = /\.\.([A-Za-z_$\p{L}\p{N}-]+)|(\[\s*\*\s*\])|\[\s*(?:'([^']*)'|"([^"]*)"|(\d+)|([^\]]+))\s*\]|\.([A-Za-z_$\p{L}\p{N}-]+)|([A-Za-z_$\p{L}\p{N}-]+)/gu;
  let m: RegExpExecArray | null;
  while ((m = re.exec(path))) {
    if (m[1]) tokens.push(`..${m[1]}`);
    else if (m[2] !== undefined) tokens.push("[*]");
    else if (m[3] !== undefined || m[4] !== undefined) tokens.push(`key:${m[3] ?? m[4]}`);
    else if (m[5] !== undefined) tokens.push(`idx:${m[5]}`);
    else if (m[6] !== undefined) tokens.push(`filter:${m[6].trim()}`);
    else if (m[7]) tokens.push(`key:${m[7]}`);
    else if (m[8]) tokens.push(`key:${m[8]}`);
  }
  return tokens;
}

function assertValidJsonPath(path: string): void {
  if (path.trim().endsWith(".")) throw new Error("JSONPath syntax error: trailing '.'.");
  let depth = 0;
  let quote: string | null = null;
  let lastSignificant = "";
  for (let i = 0; i < path.length; i++) {
    const ch = path[i];
    if (quote) {
      if (ch === quote) {
        quote = null;
        lastSignificant = ch;
      }
      continue;
    }
    if (ch === "'" || ch === '"') {
      quote = ch;
      continue;
    }
    if (ch === "[") depth++;
    else if (ch === "]") {
      if (depth === 0) throw new Error(`JSONPath syntax error: unmatched ']' at position ${i + 1}.`);
      if (lastSignificant === "[") throw new Error("JSONPath syntax error: empty brackets [].");
      depth--;
    }
    if (!/\s/.test(ch)) lastSignificant = ch;
  }
  if (quote) throw new Error("JSONPath syntax error: unterminated quote.");
  if (depth > 0) throw new Error("JSONPath syntax error: unmatched '['. Close every '[' with ']'.");
}

export function jsonPath(doc: unknown, path: string): unknown[] {
  if (!path.trim().startsWith("$")) throw new Error("JSONPath must start with '$'.");
  assertValidJsonPath(path);
  let current: unknown[] = [doc];
  const tokens = pathTokens(path);
  if (tokens[0] === "key:$") tokens.shift();
  for (const token of tokens) {
    const next: unknown[] = [];
    if (token.startsWith("..")) {
      const name = token.slice(2);
      const visit = (node: unknown): void => {
        if (node && typeof node === "object") {
          for (const [k, v] of Object.entries(node as Record<string, unknown>)) {
            if (k === name) next.push(v);
            visit(v);
          }
        }
      };
      for (const node of current) visit(node);
    } else if (token.startsWith("key:")) {
      const key = token.slice(4);
      for (const node of current) if (node && typeof node === "object" && key in (node as object)) next.push((node as Record<string, unknown>)[key]);
    } else if (token.startsWith("idx:")) {
      const index = Number(token.slice(4));
      for (const node of current) if (Array.isArray(node) && index < node.length) next.push(node[index]);
    } else if (token === "[*]" || token === "key:*") {
      for (const node of current) {
        if (Array.isArray(node)) next.push(...node);
        else if (node && typeof node === "object") next.push(...Object.values(node as Record<string, unknown>));
      }
    } else if (token.startsWith("filter:")) {
      const expr = token.slice(7).replace(/^\?\s*\(\s*@\s*/, "").replace(/\)\s*$/, "").trim();
      const match = expr.match(/^([\w$.]+)\s*(===|==|!==|!=|>=|<=|>|<|=)\s*(.+)$/);
      if (!match) throw new Error(`Unsupported JSONPath filter "${expr}".`);
      const [, field, operator, rawRight] = match;
      const rightText = rawRight.trim().replace(/^['"]|['"]$/g, "");
      for (const node of current) {
        const entries = Array.isArray(node) ? node : node && typeof node === "object" ? Object.values(node as Record<string, unknown>) : [];
        for (const item of entries) {
          const left = field.startsWith(".") ? field.slice(1).split(".").reduce<unknown>((acc, k) => (acc && typeof acc === "object" ? (acc as Record<string, unknown>)[k] : undefined), item) : item;
          const lt = String(left);
          const rt = rightText;
          const ok = operator === "===" || operator === "==" || operator === "=" ? lt === rt
            : operator === "!==" || operator === "!=" ? lt !== rt
            : operator === ">" ? Number(lt) > Number(rt) : operator === "<" ? Number(lt) < Number(rt)
            : operator === ">=" ? Number(lt) >= Number(rt) : Number(lt) <= Number(rt);
          if (ok) next.push(item);
        }
      }
    }
    current = next;
  }
  return current;
}

function tsType(value: unknown, name: string, interfaces: Map<string, string>): string {
  if (value === null) return "null";
  if (Array.isArray(value)) {
    if (!value.length) return "unknown[]";
    return `${tsType(value[0], name, interfaces)}[]`;
  }
  if (typeof value === "object") {
    const key = name.replace(/[^A-Za-z0-9_]/g, "") || "Anonymous";
    if (!interfaces.has(key)) {
      interfaces.set(key, "");
      const lines = Object.entries(value as Record<string, unknown>).map(([k, v]) => {
        const clean = /^[A-Za-z_$][\w$]*$/.test(k) ? k : `"${k}"`;
        return `  ${clean}: ${tsType(v, k.charAt(0).toUpperCase() + k.slice(1), interfaces)};`;
      });
      interfaces.set(key, `export interface ${key} {\n${lines.join("\n")}\n}`);
    }
    return key;
  }
  return typeof value as "string" | "number" | "boolean";
}

export function jsonToTypeScript(value: unknown, rootName = "Root"): string {
  const interfaces = new Map<string, string>();
  tsType(value, rootName, interfaces);
  return Array.from(interfaces.values()).join("\n\n") + "\n";
}

/* ------------------------------------------------------------------ */
/* Statistics                                                          */
/* ------------------------------------------------------------------ */

export function numbersFrom(input: ToolRunInput): number[] {
  const option = opt(input, "values", undefined);
  let raw: string;
  if (Array.isArray(option)) raw = option.join(",");
  else if (typeof option === "string" && option.trim()) raw = option;
  else raw = requiredText(input);
  const values = raw.split(/[\s,;]+/).filter(Boolean).map(Number).filter((n) => Number.isFinite(n));
  if (!values.length) throw new Error("No numeric values found. Supply numbers as text or in the 'values' option.");
  return values;
}

export function quantile(sorted: number[], q: number): number {
  if (!sorted.length) return 0;
  const pos = (sorted.length - 1) * q;
  const low = Math.floor(pos);
  const high = Math.ceil(pos);
  return sorted[low] + (sorted[high] - sorted[low]) * (pos - low);
}

export function stats(values: number[]) {
  const sorted = [...values].sort((a, b) => a - b);
  const n = values.length;
  const mean = values.reduce((s, v) => s + v, 0) / n;
  const variance = values.reduce((s, v) => s + (v - mean) ** 2, 0) / n;
  const counts = new Map<number, number>();
  values.forEach((v) => counts.set(v, (counts.get(v) ?? 0) + 1));
  const maxCount = Math.max(...counts.values());
  const mode = Array.from(counts.entries()).filter(([, c]) => c === maxCount).map(([v]) => v);
  const q1 = quantile(sorted, 0.25);
  const q3 = quantile(sorted, 0.75);
  const iqr = q3 - q1;
  return {
    count: n, mean, median: quantile(sorted, 0.5), mode, min: sorted[0], max: sorted[n - 1],
    range: sorted[n - 1] - sorted[0], variancePopulation: variance, varianceSample: n > 1 ? variance * n / (n - 1) : 0,
    stdDevPopulation: Math.sqrt(variance), stdDevSample: n > 1 ? Math.sqrt(variance * n / (n - 1)) : 0,
    q1, q2: quantile(sorted, 0.5), q3, iqr,
    outliers: sorted.filter((v) => v < q1 - 1.5 * iqr || v > q3 + 1.5 * iqr),
    sorted,
  };
}

/* ------------------------------------------------------------------ */
/* SQL helpers                                                         */
/* ------------------------------------------------------------------ */

export function sqlIdentifier(name: string, dialect: string): string {
  const clean = name.replace(/[^A-Za-z0-9_]/g, "_");
  if (dialect === "mysql") return `\`${clean}\``;
  if (dialect === "mssql") return `[${clean}]`;
  return `"${clean}"`;
}

export function sqlLiteral(value: unknown): string {
  if (value === null || value === undefined || value === "") return "NULL";
  if (typeof value === "number") return String(value);
  if (typeof value === "boolean") return value ? "TRUE" : "FALSE";
  return `'${String(value).replace(/'/g, "''")}'`;
}

export function inserts(headers: string[], rows: Record<string, string>[], table = "data", dialect = "postgres"): string {
  if (!headers.length) throw new Error("At least one column is required for SQL output.");
  const t = sqlIdentifier(table, dialect);
  const cols = headers.map((h) => sqlIdentifier(h, dialect)).join(", ");
  return rows.map((row) => `INSERT INTO ${t} (${cols}) VALUES (${headers.map((h) => sqlLiteral(row[h])).join(", ")});`).join("\n");
}

export function createTable(headers: string[], table = "data", dialect = "postgres"): string {
  const t = sqlIdentifier(table, dialect);
  const defs = headers.map((h) => `${sqlIdentifier(h, dialect)} TEXT`).join(",\n  ");
  return `CREATE TABLE ${t} (\n  ${defs}\n);`;
}

/* ------------------------------------------------------------------ */
/* Tools                                                               */
/* ------------------------------------------------------------------ */

const T: Record<string, ToolFn> = {};

T["csv-studio"] = async (input, ctx) => {
  const delim = delimiterOf(input);
  const data = parseCsv(requiredText(input), delim);
  tick(ctx, data.rows.length, Math.max(data.rows.length, 1), "Loading table");
  const html = `<div class="dsh-csv-studio">${tableHtml(data)}</div>`;
  return {
    text: csvText(data, delim), html,
    json: { headers: data.headers, rowCount: data.rows.length, errors: data.errors, rows: data.rows.slice(0, 1000) },
    preview: { kind: "table", data: { headers: data.headers, rows: data.rows.slice(0, 100) }, caption: `${data.rows.length} rows, ${data.headers.length} columns` },
    metadata: { rows: data.rows.length, columns: data.headers.length },
  };
};

T["json-studio"] = async (input, ctx) => {
  const text = requiredText(input);
  const result = parseJson(text);
  if (result.error) throw new Error(`Invalid JSON at line ${result.error.line}, column ${result.error.column}: ${result.error.message}`);
  tick(ctx, text.length, Math.max(text.length, 1), "Parsing");
  const pretty = JSON.stringify(result.value, null, nopt(input, "indent", 2));
  const html = `<pre class="dsh-json-tree">${escapeHtml(pretty)}</pre>`;
  return { text: pretty, html, json: result.value, preview: { kind: "code", data: pretty }, metadata: { bytes: new TextEncoder().encode(text).length } };
};

T["csv-analyzer"] = async (input, ctx) => {
  const data = parseCsv(requiredText(input), delimiterOf(input));
  const columns = data.headers.map((header) => {
    const values = data.rows.map((r) => r[header] ?? "");
    const nonempty = values.filter((v) => v.trim() !== "");
    const numeric = nonempty.filter((v) => Number.isFinite(Number(v))).map(Number);
    const kind = numeric.length === nonempty.length && nonempty.length ? "number"
      : nonempty.every((v) => /^\d{4}-\d{2}-\d{2}/.test(v)) ? "date"
      : nonempty.every((v) => /@/.test(v)) ? "email"
      : nonempty.every((v) => /^https?:\/\//.test(v)) ? "url"
      : nonempty.every((v) => /^(true|false|yes|no|0|1)$/i.test(v)) ? "boolean" : "string";
    const top = Array.from(new Set(nonempty)).slice(0, 5);
    return {
      header, type: kind, missing: values.length - nonempty.length, distinct: new Set(nonempty).size,
      min: numeric.length ? Math.min(...numeric) : null, max: numeric.length ? Math.max(...numeric) : null,
      mean: numeric.length ? Math.round((numeric.reduce((s, v) => s + v, 0) / numeric.length) * 1000) / 1000 : null,
      topValues: top,
    };
  });
  tick(ctx, columns.length, Math.max(columns.length, 1), "Profiling");
  const text = columns.map((c) => `${c.header}: ${c.type}, missing ${c.missing}, distinct ${c.distinct}`).join("\n");
  return { text, json: { rowCount: data.rows.length, columns }, preview: { kind: "table", data: columns }, metadata: { columns: columns.length, rows: data.rows.length } };
};

T["csv-cleaner"] = async (input, ctx) => {
  let data = parseCsv(requiredText(input), delimiterOf(input));
  if (bopt(input, "trim", true)) {
    data = { ...data, headers: data.headers.map((h) => h.trim()), rows: data.rows.map((r) => Object.fromEntries(Object.entries(r).map(([k, v]) => [k, v.trim()]))) };
  }
  if (bopt(input, "removeEmptyRows", true)) data = { ...data, rows: data.rows.filter((r) => Object.values(r).some((v) => v.trim() !== "")) };
  if (bopt(input, "dedupe", true)) {
    const seen = new Set<string>();
    data = { ...data, rows: data.rows.filter((r) => { const key = data.headers.map((h) => r[h]).join("\u0000"); if (seen.has(key)) return false; seen.add(key); return true; }) };
  }
  const drop = String(sopt(input, "dropColumns", "")).split(",").map((s) => s.trim()).filter(Boolean);
  if (drop.length) data = { ...data, headers: data.headers.filter((h) => !drop.includes(h)), rows: data.rows.map((r) => Object.fromEntries(Object.entries(r).filter(([k]) => !drop.includes(k)))) };
  const rename = input.options?.rename;
  if (rename && typeof rename === "object") {
    const map = rename as Record<string, string>;
    data = { ...data, headers: data.headers.map((h) => map[h] ?? h), rows: data.rows.map((r) => Object.fromEntries(Object.entries(r).map(([k, v]) => [map[k] ?? k, v]))) };
  }
  tick(ctx, data.rows.length, Math.max(data.rows.length, 1), "Cleaning");
  const text = csvText(data);
  return output(text, { preview: { kind: "table", data: { headers: data.headers, rows: data.rows.slice(0, 100) } }, metadata: { rows: data.rows.length } });
};

T["csv-chart"] = async (input, ctx) => {
  const data = parseCsv(requiredText(input), delimiterOf(input));
  const type = sopt(input, "chart", "bar");
  const yCol = sopt(input, "y", data.headers.find((h) => data.rows.some((r) => Number.isFinite(Number(r[h])))) ?? data.headers[1] ?? "");
  const xCol = sopt(input, "x", data.headers[0] ?? "");
  if (!xCol || !yCol) throw new Error("The CSV needs at least two columns to chart.");
  const points = data.rows.slice(0, 50).map((r) => ({ label: r[xCol] ?? "", value: Number(r[yCol]) || 0 }));
  tick(ctx, points.length, Math.max(points.length, 1), "Charting");
  const svg = renderSvgChart(type, points, sopt(input, "title", `${yCol} by ${xCol}`));
  return { text: svg, html: svg, preview: { kind: "chart", data: svg, caption: `${type} chart` }, json: points, metadata: { points: points.length, type } };
};

function renderSvgChart(type: string, points: Array<{ label: string; value: number }>, title: string): string {
  const width = 720, height = 420, pad = 48;
  const max = Math.max(1, ...points.map((p) => Math.abs(p.value)));
  const min = Math.min(0, ...points.map((p) => p.value));
  const scale = (v: number) => pad + (height - pad * 2) * (1 - (v - min) / (max - min || 1));
  const colors = ["#3b82f6", "#10b981", "#f59e0b", "#ef4444", "#8b5cf6"];
  let body = "";
  if (type === "pie") {
    const total = points.reduce((s, p) => s + Math.max(0, p.value), 0) || 1;
    let angle = -Math.PI / 2;
    const cx = width / 2, cy = height / 2 + 10, r = Math.min(width, height) / 2 - pad;
    points.forEach((p, i) => {
      const a = (Math.max(0, p.value) / total) * Math.PI * 2;
      const x1 = cx + r * Math.cos(angle), y1 = cy + r * Math.sin(angle);
      angle += a;
      const x2 = cx + r * Math.cos(angle), y2 = cy + r * Math.sin(angle);
      body += `<path d="M ${cx} ${cy} L ${x1.toFixed(2)} ${y1.toFixed(2)} A ${r} ${r} 0 ${a > Math.PI ? 1 : 0} 1 ${x2.toFixed(2)} ${y2.toFixed(2)} Z" fill="${colors[i % colors.length]}" stroke="#fff"/>`;
    });
  } else if (type === "scatter") {
    body = points.map((p, i) => `<circle cx="${(pad + (i + 0.5) * ((width - pad * 2) / Math.max(points.length, 1))).toFixed(2)}" cy="${scale(p.value).toFixed(2)}" r="6" fill="${colors[i % colors.length]}"/>`).join("");
  } else if (type === "line") {
    const coords = points.map((p, i) => `${(pad + i * ((width - pad * 2) / Math.max(points.length - 1, 1))).toFixed(2)},${scale(p.value).toFixed(2)}`).join(" ");
    body = `<polyline points="${coords}" fill="none" stroke="#3b82f6" stroke-width="3"/>` + points.map((p, i) => `<circle cx="${(pad + i * ((width - pad * 2) / Math.max(points.length - 1, 1))).toFixed(2)}" cy="${scale(p.value).toFixed(2)}" r="3" fill="#3b82f6"/>`).join("");
  } else if (type === "histogram") {
    const bins = 12; const counts = Array(bins).fill(0);
    points.forEach((p) => { const idx = Math.min(bins - 1, Math.floor(((p.value - min) / (max - min || 1)) * bins)); counts[idx]++; });
    const bw = (width - pad * 2) / bins;
    body = counts.map((c, i) => `<rect x="${(pad + i * bw).toFixed(2)}" y="${(height - pad - c / Math.max(...counts, 1) * (height - pad * 2)).toFixed(2)}" width="${(bw - 2).toFixed(2)}" height="${(c / Math.max(...counts, 1) * (height - pad * 2)).toFixed(2)}" fill="#3b82f6"/>`).join("");
  } else {
    const bw = (width - pad * 2) / Math.max(points.length, 1);
    body = points.map((p, i) => `<rect x="${(pad + i * bw).toFixed(2)}" y="${scale(p.value).toFixed(2)}" width="${(bw - 4).toFixed(2)}" height="${(height - pad - scale(p.value)).toFixed(2)}" fill="${colors[i % colors.length]}"/>`).join("");
  }
  const axis = `<line x1="${pad}" y1="${height - pad}" x2="${width - pad}" y2="${height - pad}" stroke="#94a3b8"/><line x1="${pad}" y1="${pad}" x2="${pad}" y2="${height - pad}" stroke="#94a3b8"/>`;
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${width} ${height}" role="img"><title>${escapeHtml(title)}</title>${axis}${body}</svg>`;
}

T["csv-duplicates"] = async (input, ctx) => {
  const data = parseCsv(requiredText(input), delimiterOf(input));
  const groups = new Map<string, number[]>();
  data.rows.forEach((row, i) => {
    tick(ctx, i, data.rows.length, "Finding duplicates");
    const key = data.headers.map((h) => row[h] ?? "").join("\u0000");
    groups.set(key, [...(groups.get(key) ?? []), i]);
  });
  const dup = Array.from(groups.entries()).filter(([, idx]) => idx.length > 1);
  const remove = bopt(input, "remove", false);
  const kept = remove ? data.rows.filter((_, i) => { const key = data.headers.map((h) => data.rows[i][h] ?? "").join("\u0000"); return groups.get(key)![0] === i; }) : data.rows;
  const text = dup.map(([key, idx]) => `Rows ${idx.map((i) => i + 1).join(", ")}: ${key.split("\u0000").join(" | ")}`).join("\n") || "No duplicate rows.";
  return output(remove ? csvText({ ...data, rows: kept }) : text, { json: dup.map(([key, idx]) => ({ rowIndexes: idx, values: key.split("\u0000") })), metadata: { duplicateGroups: dup.length, removed: data.rows.length - kept.length } });
};

T["csv-missing"] = async (input, ctx) => {
  const data = parseCsv(requiredText(input), delimiterOf(input));
  const columns = data.headers.map((h) => {
    tick(ctx, data.headers.indexOf(h), data.headers.length, "Scanning");
    const missing = data.rows.reduce((n, r) => n + (!(r[h] ?? "").trim() ? 1 : 0), 0);
    return { header: h, missing, percent: Math.round((missing / Math.max(data.rows.length, 1)) * 1000) / 10 };
  });
  const text = columns.map((c) => `${c.header}: ${c.missing} missing (${c.percent}%)`).join("\n");
  return output(text, { json: columns, preview: { kind: "table", data: columns }, metadata: { columns: columns.length } });
};

T["csv-split-column"] = async (input, ctx) => {
  const data = parseCsv(requiredText(input), delimiterOf(input));
  const column = sopt(input, "column", data.headers[0] ?? "");
  if (!data.headers.includes(column)) throw new Error(`Column "${column}" does not exist.`);
  const split = sopt(input, "splitBy", ",");
  const max = Math.max(1, nopt(input, "parts", 0));
  const names = Array.from({ length: max || Math.max(...data.rows.map((r) => (r[column] ?? "").split(split).length), 1) }, (_, i) => `${column}_${i + 1}`);
  const headers = [...data.headers.slice(0, data.headers.indexOf(column) + 1), ...names, ...data.headers.slice(data.headers.indexOf(column) + 1)];
  const rows = data.rows.map((r) => { tick(ctx, data.rows.indexOf(r), data.rows.length, "Splitting"); const parts = (r[column] ?? "").split(split); return { ...r, ...Object.fromEntries(names.map((n, i) => [n, parts[i] ?? ""])) }; });
  const text = csvText({ headers, rows });
  return output(text, { preview: { kind: "table", data: { headers, rows: rows.slice(0, 100) } } });
};

T["csv-merge-columns"] = async (input, ctx) => {
  const data = parseCsv(requiredText(input), delimiterOf(input));
  const columns = String(sopt(input, "columns", "")).split(",").map((s) => s.trim()).filter((s) => data.headers.includes(s));
  if (columns.length < 2) throw new Error("Select at least two existing columns to merge.");
  const target = sopt(input, "target", columns.join("_"));
  const sep = sopt(input, "separator", " ");
  const headers = [...data.headers.filter((h) => !columns.includes(h)), target];
  const rows = data.rows.map((r) => { tick(ctx, data.rows.indexOf(r), data.rows.length, "Merging"); return { ...Object.fromEntries(Object.entries(r).filter(([k]) => !columns.includes(k))), [target]: columns.map((c) => r[c] ?? "").join(sep) }; });
  const text = csvText({ headers, rows });
  return output(text, { preview: { kind: "table", data: { headers, rows: rows.slice(0, 100) } } });
};

T["csv-sort-filter"] = async (input, ctx) => {
  let data = parseCsv(requiredText(input), delimiterOf(input));
  const query = sopt(input, "query", "");
  if (query) data = { ...data, rows: data.rows.filter((r) => Object.values(r).some((v) => v.toLowerCase().includes(query.toLowerCase()))) };
  const filterColumn = sopt(input, "column", "");
  const filterValue = sopt(input, "value", "");
  if (filterColumn && filterValue) {
    if (!data.headers.includes(filterColumn)) throw new Error(`Column "${filterColumn}" does not exist.`);
    data = { ...data, rows: data.rows.filter((r) => (r[filterColumn] ?? "").toLowerCase().includes(filterValue.toLowerCase())) };
  }
  const sortColumn = sopt(input, "sortBy", "");
  if (sortColumn) {
    if (!data.headers.includes(sortColumn)) throw new Error(`Column "${sortColumn}" does not exist.`);
    const numeric = data.rows.every((r) => Number.isFinite(Number(r[sortColumn])));
    data = { ...data, rows: [...data.rows].sort((a, b) => {
      const av = a[sortColumn] ?? "", bv = b[sortColumn] ?? "";
      const cmp = numeric ? Number(av) - Number(bv) : av.localeCompare(bv);
      return bopt(input, "descending", false) ? -cmp : cmp;
    }) };
  }
  tick(ctx, data.rows.length, Math.max(data.rows.length, 1), "Sorting and filtering");
  const text = csvText(data);
  return output(text, { preview: { kind: "table", data: { headers: data.headers, rows: data.rows.slice(0, 100) } }, metadata: { rows: data.rows.length } });
};

T["csv-to-json"] = async (input, ctx) => {
  const data = parseCsv(requiredText(input), delimiterOf(input));
  tick(ctx, data.rows.length, Math.max(data.rows.length, 1), "Converting");
  const text = JSON.stringify(data.rows, null, nopt(input, "indent", 2));
  return output(text, { json: data.rows, preview: { kind: "code", data: text }, metadata: { records: data.rows.length } });
};

T["json-to-csv"] = async (input, ctx) => {
  const value = parseJsonOrThrow(requiredText(input));
  const array = Array.isArray(value) ? value : [value];
  if (!array.length || array.some((item) => !item || typeof item !== "object" || Array.isArray(item))) throw new Error("JSON to CSV needs an array of objects.");
  const flat = array.map((item) => flatten(item));
  const headers = Array.from(new Set(flat.flatMap((item) => Object.keys(item))));
  const rows = flat.map((item) => Object.fromEntries(headers.map((h) => [h, item[h] === undefined ? "" : String(item[h])])));
  const delim = delimiterOf(input);
  tick(ctx, rows.length, Math.max(rows.length, 1), "Converting");
  const text = csvText({ headers, rows }, delim);
  return output(text, { preview: { kind: "table", data: { headers, rows: rows.slice(0, 100) } }, metadata: { records: rows.length, columns: headers.length } });
};

T["json-formatter"] = async (input, ctx) => {
  const value = parseJsonOrThrow(requiredText(input));
  const indent = nopt(input, "indent", 2);
  const minify = bopt(input, "minify", false);
  const text = minify ? JSON.stringify(value) : JSON.stringify(value, null, indent);
  tick(ctx, text.length, Math.max(text.length, 1), "Formatting");
  return output(text, { json: value, preview: { kind: "code", data: text }, metadata: { characters: text.length } });
};

T["json-validator"] = async (input, ctx) => {
  const text = requiredText(input);
  const result = parseJson(text);
  tick(ctx, text.length, Math.max(text.length, 1), "Validating");
  if (result.error) {
    const { line, column, message } = result.error;
    return { text: `Invalid JSON at line ${line}, column ${column}: ${message}`, json: { valid: false, line, column, message }, preview: { kind: "text", data: `Line ${line}, column ${column}` }, metadata: { valid: 0 } };
  }
  return { text: "Valid JSON.", json: { valid: true }, metadata: { valid: 1 } };
};

T["json-viewer"] = async (input, ctx) => {
  const value = parseJsonOrThrow(requiredText(input));
  const render = (node: unknown, key = "root"): string => {
    if (node && typeof node === "object") {
      const entries = Object.entries(node as Record<string, unknown>);
      const body = entries.map(([k, v]) => `<li><details><summary>${escapeHtml(k)} <small>(${Array.isArray(v) ? "array" : "object"})</small></summary>${render(v, k)}</details></li>`).join("");
      return `<ul>${body}</ul>`;
    }
    return `<code>${escapeHtml(JSON.stringify(node))}</code>`;
  };
  const html = `<div class="dsh-json-tree">${render(value)}</div>`;
  tick(ctx, html.length, Math.max(html.length, 1), "Building tree");
  return { text: JSON.stringify(value, null, 2), html, preview: { kind: "html", data: html }, json: value };
};

T["json-schema"] = async (input, ctx) => {
  const value = parseJsonOrThrow(requiredText(input));
  const schema = inferSchema(value);
  tick(ctx, 1, 1, "Inferring");
  const text = JSON.stringify(schema, null, 2);
  return output(text, { json: schema, preview: { kind: "code", data: text } });
};

T["json-diff"] = async (input, ctx) => {
  const left = parseJsonOrThrow(requiredText(input));
  const right = parseJsonOrThrow(secondText(input));
  const rows = jsonDiff(left, right);
  tick(ctx, rows.length, Math.max(rows.length, 1), "Comparing");
  const text = rows.map((r) => `${r.type.toUpperCase()} ${r.path}: ${r.type === "added" ? JSON.stringify(r.right) : r.type === "removed" ? JSON.stringify(r.left) : `${JSON.stringify(r.left)} -> ${JSON.stringify(r.right)}`}`).join("\n") || "Documents are identical.";
  return output(text, { json: rows, preview: { kind: "diff", data: text }, metadata: { changes: rows.length } });
};

T["tsv-to-csv"] = async (input, ctx) => {
  const delim = delimiterOf(input, "from");
  const data = parseCsv(requiredText(input), delim);
  tick(ctx, data.rows.length, Math.max(data.rows.length, 1), "Converting");
  const text = csvText(data, sopt(input, "to", ",") === "tab" ? "\t" : ",");
  return output(text, { preview: { kind: "table", data: { headers: data.headers, rows: data.rows.slice(0, 100) } } });
};

T["csv-to-tsv"] = async (input, ctx) => {
  const data = parseCsv(requiredText(input), delimiterOf(input));
  tick(ctx, data.rows.length, Math.max(data.rows.length, 1), "Converting");
  return output(csvText(data, "\t"));
};

T["csv-delimiter-converter"] = async (input, ctx) => {
  const data = parseCsv(requiredText(input), delimiterOf(input, "from"));
  tick(ctx, data.rows.length, Math.max(data.rows.length, 1), "Converting");
  return output(csvText(data, delimiterOf(input, "to")));
};

T["csv-validator"] = async (input, ctx) => {
  const text = requiredText(input);
  const data = parseCsv(text, delimiterOf(input));
  const headerCounts = new Map<string, number>();
  data.headers.forEach((h) => headerCounts.set(h, (headerCounts.get(h) ?? 0) + 1));
  const issues: string[] = [];
  data.headers.forEach((h, i) => { if (!h.trim()) issues.push(`Header ${i + 1} is empty.`); });
  headerCounts.forEach((count, h) => { if (count > 1) issues.push(`Duplicate header "${h}" (${count} times).`); });
  data.errors.forEach((e) => issues.push(e));
  const emptyHeaders = data.rows.filter((r) => data.headers.every((h) => !(r[h] ?? "").trim())).length;
  if (emptyHeaders) issues.push(`${emptyHeaders} empty row(s).`);
  tick(ctx, data.rows.length, Math.max(data.rows.length, 1), "Validating");
  return {
    text: issues.join("\n") || "CSV is valid.",
    json: { valid: issues.length === 0, issues, rows: data.rows.length, columns: data.headers.length },
    metadata: { valid: issues.length ? 0 : 1, issues: issues.length },
  };
};

T["csv-formatter"] = async (input, ctx) => {
  const data = parseCsv(requiredText(input), delimiterOf(input));
  data.rows = data.rows.map((r) => Object.fromEntries(Object.entries(r).map(([k, v]) => [k, v.trim()])));
  const text = Papa.unparse({ fields: data.headers, data: data.rows.map((r) => data.headers.map((h) => r[h] ?? "")) }, { delimiter: delimiterOf(input, "to"), quotes: bopt(input, "quoteAll", false), newline: "\n" });
  tick(ctx, data.rows.length, Math.max(data.rows.length, 1), "Formatting");
  return output(text, { preview: { kind: "table", data: { headers: data.headers, rows: data.rows.slice(0, 100) } } });
};

T["statistics-calculator"] = async (input, ctx) => {
  const values = numbersFrom(input);
  tick(ctx, values.length, Math.max(values.length, 1), "Calculating");
  const s = stats(values);
  const rows = Object.entries(s).filter(([, v]) => !Array.isArray(v)).map(([k, v]) => `${k}: ${typeof v === "number" ? Math.round(v * 10000) / 10000 : v}`);
  const text = rows.join("\n");
  return output(text, { json: s, preview: { kind: "text", data: text }, metadata: { count: s.count } });
};

T["standard-deviation"] = async (input, ctx) => {
  const s = stats(numbersFrom(input));
  tick(ctx, s.count, Math.max(s.count, 1), "Calculating");
  const text = `Sample standard deviation: ${s.stdDevSample}\nPopulation standard deviation: ${s.stdDevPopulation}\nSample variance: ${s.varianceSample}\nPopulation variance: ${s.variancePopulation}`;
  return output(text, { json: { count: s.count, stdDevSample: s.stdDevSample, stdDevPopulation: s.stdDevPopulation, varianceSample: s.varianceSample, variancePopulation: s.variancePopulation } });
};

T["percentile-calculator"] = async (input, ctx) => {
  const values = numbersFrom(input);
  const s = stats(values);
  const rows = [10, 20, 25, 30, 40, 50, 60, 70, 75, 80, 90, 95, 99].map((p) => `P${p}: ${quantile(s.sorted, p / 100)}`);
  tick(ctx, values.length, Math.max(values.length, 1), "Calculating");
  return output([`Q1: ${s.q1}`, `Q2: ${s.q2}`, `Q3: ${s.q3}`, `IQR: ${s.iqr}`, ...rows].join("\n"), { json: { q1: s.q1, q2: s.q2, q3: s.q3, iqr: s.iqr, percentiles: Object.fromEntries([10, 20, 25, 50, 75, 90, 95, 99].map((p) => [`p${p}`, quantile(s.sorted, p / 100)])) } });
};

T["yaml-json"] = async (input, ctx) => {
  const text = requiredText(input);
  const direction = sopt(input, "direction", "auto");
  let result: string;
  if (direction === "json-to-yaml" || (direction === "auto" && /^[\s]*[\[{]/.test(text))) {
    const value = parseJsonOrThrow(text);
    result = YAML.stringify(value);
  } else {
    const value = YAML.parse(text);
    if (value === undefined) throw new Error("YAML input is empty or invalid.");
    result = JSON.stringify(value, null, nopt(input, "indent", 2));
  }
  tick(ctx, text.length, Math.max(text.length, 1), "Converting");
  return output(result, { preview: { kind: "code", data: result } });
};

T["json-minifier"] = async (input, ctx) => {
  const value = parseJsonOrThrow(requiredText(input));
  const before = new TextEncoder().encode(JSON.stringify(value, null, 2)).length;
  const text = JSON.stringify(value);
  const after = new TextEncoder().encode(text).length;
  tick(ctx, 1, 1, "Minifying");
  return output(text, { metadata: { beforeBytes: before, afterBytes: after, savedBytes: Math.max(0, before - after) }, json: { savedBytes: Math.max(0, before - after) } });
};

T["json-sort-keys"] = async (input, ctx) => {
  const value = parseJsonOrThrow(requiredText(input));
  const sorted = sortKeys(value);
  tick(ctx, 1, 1, "Sorting");
  const text = JSON.stringify(sorted, null, nopt(input, "indent", 2));
  return output(text, { json: sorted, preview: { kind: "code", data: text } });
};

T["json-flatten"] = async (input, ctx) => {
  const value = parseJsonOrThrow(requiredText(input));
  const flat = flatten(value);
  tick(ctx, Object.keys(flat).length, Math.max(Object.keys(flat).length, 1), "Flattening");
  const text = JSON.stringify(flat, null, 2);
  return output(text, { json: flat, preview: { kind: "code", data: text } });
};

T["json-unflatten"] = async (input, ctx) => {
  const value = parseJsonOrThrow(requiredText(input));
  if (!value || typeof value !== "object" || Array.isArray(value)) throw new Error("JSON Unflatten needs an object with dot-path keys.");
  const nested = unflatten(value as Record<string, unknown>);
  tick(ctx, 1, 1, "Unflattening");
  const text = JSON.stringify(nested, null, nopt(input, "indent", 2));
  return output(text, { json: nested, preview: { kind: "code", data: text } });
};

T["json-escape"] = async (input) => output(JSON.stringify(requiredText(input)));

T["json-unescape"] = async (input, ctx) => {
  const text = requiredText(input);
  try {
    const value = JSON.parse(text);
    if (typeof value !== "string") throw new Error("The JSON literal is not a string.");
    tick(ctx, text.length, Math.max(text.length, 1), "Unescaping");
    return output(value);
  } catch (err) {
    throw new Error(`Invalid JSON string literal: ${(err as Error).message}`);
  }
};

T["json-path"] = async (input, ctx) => {
  const value = parseJsonOrThrow(requiredText(input));
  const path = sopt(input, "path", "$");
  const matches = jsonPath(value, path);
  tick(ctx, matches.length, Math.max(matches.length, 1), "Querying");
  const text = JSON.stringify(matches, null, 2);
  return output(text, { json: matches, metadata: { matches: matches.length } });
};

T["json-to-typescript"] = async (input, ctx) => {
  const value = parseJsonOrThrow(requiredText(input));
  const text = jsonToTypeScript(value, sopt(input, "rootName", "Root"));
  tick(ctx, text.length, Math.max(text.length, 1), "Generating");
  return output(text, { preview: { kind: "code", data: text } });
};

T["csv-to-sql"] = async (input, ctx) => {
  const data = parseCsv(requiredText(input), delimiterOf(input));
  const dialect = sopt(input, "dialect", "postgres");
  const table = sopt(input, "table", "data");
  tick(ctx, data.rows.length, Math.max(data.rows.length, 1), "Generating SQL");
  const withTable = bopt(input, "createTable", false);
  const text = [withTable ? createTable(data.headers, table, dialect) : "", inserts(data.headers, data.rows, table, dialect)].filter(Boolean).join("\n\n");
  return output(text, { preview: { kind: "code", data: text }, metadata: { statements: data.rows.length } });
};

T["json-to-sql"] = async (input, ctx) => {
  const value = parseJsonOrThrow(requiredText(input));
  const array = Array.isArray(value) ? value : [value];
  if (!array.length || array.some((v) => !v || typeof v !== "object" || Array.isArray(v))) throw new Error("JSON to SQL needs an array of objects.");
  const flat = array.map((v) => flatten(v));
  const headers = Array.from(new Set(flat.flatMap((v) => Object.keys(v))));
  const rows = flat.map((v) => Object.fromEntries(headers.map((h) => [h, v[h] === undefined || v[h] === null ? "" : String(v[h])])));
  const dialect = sopt(input, "dialect", "postgres");
  const table = sopt(input, "table", "data");
  tick(ctx, rows.length, Math.max(rows.length, 1), "Generating SQL");
  const text = inserts(headers, rows, table, dialect);
  return output(text, { preview: { kind: "code", data: text }, metadata: { statements: rows.length } });
};

/* ------------------------------------------------------------------ */
/* Mock data                                                           */
/* ------------------------------------------------------------------ */

function seeded(seed: number): () => number {
  let state = seed >>> 0;
  return () => { state = (state * 1664525 + 1013904223) >>> 0; return state / 0x100000000; };
}

function valueFor(field: string, i: number, rand: () => number): string | number | boolean {
  const f = field.toLowerCase();
  if (/id$/.test(f)) return i + 1;
  if (/name/.test(f)) return ["Avery", "Blair", "Casey", "Devon", "Elliot", "Finley"][Math.floor(rand() * 6)];
  if (/email/.test(f)) return `user${i + 1}@example.com`;
  if (/age/.test(f)) return 18 + Math.floor(rand() * 60);
  if (/price|amount|total/.test(f)) return Math.round(rand() * 100000) / 100;
  if (/date|created|updated/.test(f)) return new Date(Date.UTC(2024, 0, 1 + Math.floor(rand() * 700))).toISOString().slice(0, 10);
  if (/active|enabled|paid/.test(f)) return rand() > 0.5;
  if (/city/.test(f)) return ["London", "Paris", "Tokyo", "Delhi", "Toronto"][Math.floor(rand() * 5)];
  if (/status/.test(f)) return ["pending", "active", "shipped", "cancelled"][Math.floor(rand() * 4)];
  return `value-${i + 1}`;
}

const USER_FIELDS = ["id", "name", "email", "age", "city", "active"];
const ORDER_FIELDS = ["id", "userId", "total", "status", "created"];

function mockRecords(input: ToolRunInput, ctx: ToolRunContext, defaultFields: string[]): Array<Record<string, unknown>> {
  const count = Math.min(1000, Math.max(1, nopt(input, "count", 10)));
  const kind = sopt(input, "kind", "users");
  const fields = kind === "orders" ? ORDER_FIELDS : defaultFields;
  const rand = seeded(nopt(input, "seed", 42));
  const records: Array<Record<string, unknown>> = [];
  for (let i = 0; i < count; i++) {
    tick(ctx, i, count, "Generating");
    records.push(Object.fromEntries(fields.map((f) => [f, valueFor(f, i, rand)])));
  }
  return records;
}

function mockOutput(input: ToolRunInput, records: Array<Record<string, unknown>>, ctx: ToolRunContext): ToolResult {
  const format = sopt(input, "format", "json");
  tick(ctx, records.length, Math.max(records.length, 1), "Formatting");
  if (format === "csv") {
    const headers = Object.keys(records[0] ?? {});
    return output(csvText({ headers, rows: records.map((r) => Object.fromEntries(headers.map((h) => [h, String(r[h])]))) }), { json: records });
  }
  if (format === "sql") {
    const headers = Object.keys(records[0] ?? {});
    return output(inserts(headers, records.map((r) => Object.fromEntries(headers.map((h) => [h, String(r[h])]))), sopt(input, "table", "data"), "postgres"));
  }
  if (format === "typescript") return output(jsonToTypeScript(records, "Record"));
  const text = JSON.stringify(records, null, nopt(input, "indent", 2));
  return output(text, { json: records, metadata: { records: records.length } });
}

T["mock-data-generator"] = async (input, ctx) => mockOutput(input, mockRecords(input, ctx, USER_FIELDS), ctx);

T["mock-csv"] = async (input, ctx) => {
  const option = input.options?.columns;
  let fields = USER_FIELDS;
  if (typeof option === "string" && option.trim()) fields = option.split(",").map((s) => s.trim()).filter(Boolean);
  else if (Array.isArray(option)) fields = option.map(String);
  else if (option && typeof option === "object") {
    const parsed = parseJson(JSON.stringify(option));
    if (!parsed.error && Array.isArray(parsed.value)) fields = parsed.value.map(String);
  }
  if (!fields.length) throw new Error("No columns supplied for mock CSV.");
  const records = mockRecords({ ...input, options: { ...input.options, kind: "custom" } }, ctx, fields);
  return output(csvText({ headers: fields, rows: records.map((r) => Object.fromEntries(fields.map((f) => [f, String(r[f])]))) }), { json: records, metadata: { records: records.length, columns: fields.length } });
};

T["mock-json"] = async (input, ctx) => {
  const records = mockRecords(input, ctx, USER_FIELDS);
  return mockOutput({ ...input, options: { ...input.options, format: "json" } }, records, ctx);
};

export const DATA_TOOLS: Readonly<Record<string, ToolFn>> = T;

export async function runDataTool(id: string, input: ToolRunInput, context: ToolRunContext): Promise<ToolResult> {
  check(context);
  const fn = T[id];
  if (!fn) throw new Error(`Unknown data implementation "${id}".`);
  return fn(input, context);
}

T["average-calculator"] = async (input, ctx) => {
  const s = stats(numbersFrom(input));
  tick(ctx, s.count, Math.max(s.count, 1), "Calculating");
  const text = `Average (mean): ${s.mean}\nMedian: ${s.median}\nCount: ${s.count}`;
  return output(text, { json: { mean: s.mean, median: s.median, count: s.count } });
};

T["weighted-average"] = async (input, ctx) => {
  const raw = String(sopt(input, "weights", ""));
  const values = numbersFrom(input);
  // No weights control in the registry: an empty weights option means equal weights.
  const weights = raw.trim() ? raw.split(/[\s,;]+/).filter(Boolean).map(Number) : values.map(() => 1);
  if (weights.length !== values.length) throw new Error("The number of weights must match the number of values.");
  const total = weights.reduce((a, b) => a + b, 0);
  if (!total) throw new Error("The sum of weights must not be zero.");
  const mean = values.reduce((s, v, i) => s + v * weights[i], 0) / total;
  tick(ctx, values.length, Math.max(values.length, 1), "Calculating");
  return output(`Weighted average: ${mean}`, { json: { weightedAverage: mean, count: values.length } });
};

const VIEW_ALIAS: Record<string, string> = {
  columns: "csv-analyzer", clean: "csv-cleaner", chart: "csv-chart", duplicates: "csv-duplicates",
  missing: "csv-missing", split: "csv-split-column", merge: "csv-merge-columns", sort: "csv-sort-filter",
  json: "csv-to-json", "from-json": "json-to-csv", "from-tsv": "tsv-to-csv", tsv: "csv-to-tsv",
  delimiter: "csv-delimiter-converter", validate: "csv-validator", format: "csv-formatter", sql: "csv-to-sql",
  raw: "json-formatter", tree: "json-viewer", schema: "json-schema", diff: "json-diff", yaml: "yaml-json",
  minify: "json-minifier", flatten: "json-flatten", unflatten: "json-unflatten", escape: "json-escape",
  unescape: "json-unescape", path: "json-path", typescript: "json-to-typescript",
};

function looksLikeJson(input: ToolRunInput): boolean {
  const text = (input.text ?? "").trimStart();
  return text.startsWith("{") || text.startsWith("[");
}

/** Resolve catalog alias presets for csv-studio/json-studio/statistics/mock tools. */
export async function runDataAlias(id: string, input: ToolRunInput, context: ToolRunContext): Promise<ToolResult> {
  check(context);
  const view = sopt(input, "view", "");
  if (view) {
    let target = VIEW_ALIAS[view];
    // Two catalog aliases share {"view":"sql"}, {"view":"sort"} and {"view":"validate"}.
    // The input shape disambiguates them.
    if (view === "sql" && looksLikeJson(input)) target = "json-to-sql";
    if (view === "sort" && looksLikeJson(input)) target = "json-sort-keys";
    if (view === "validate" && looksLikeJson(input)) target = "json-validator";
    if (target && target !== id && T[target]) return T[target](input, context);
  }
  const mode = sopt(input, "mode", "");
  if (mode && T[mode] && mode !== id) return T[mode](input, context);
  if (id === "mock-data-generator" && sopt(input, "format", "json") === "csv") return T["mock-csv"](input, context);
  return runDataTool(id, input, context);
}
