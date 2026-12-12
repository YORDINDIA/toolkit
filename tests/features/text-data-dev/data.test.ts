import { describe, expect, it, vi } from "vitest";
import type { ToolRunContext } from "../../../src/core/types";
import csvStudio from "../../../src/features/data/csv-studio";
import csvAnalyzer from "../../../src/features/data/csv-analyzer";
import csvToJson from "../../../src/features/data/csv-to-json";
import jsonToCsv from "../../../src/features/data/json-to-csv";
import jsonValidator from "../../../src/features/data/json-validator";
import jsonPath from "../../../src/features/data/json-path";
import jsonFlatten from "../../../src/features/data/json-flatten";
import jsonUnflatten from "../../../src/features/data/json-unflatten";
import jsonSchema from "../../../src/features/data/json-schema";
import jsonDiff from "../../../src/features/data/json-diff";
import jsonToTs from "../../../src/features/data/json-to-typescript";
import stats from "../../../src/features/data/statistics-calculator";
import yamlJson from "../../../src/features/data/yaml-json";
import csvToSql from "../../../src/features/data/csv-to-sql";
import mockCsv from "../../../src/features/data/mock-csv";

function ctx(): ToolRunContext {
  return { signal: new AbortController().signal, onProgress: vi.fn() };
}

const CSV = 'name,note,age\nAlice,"hello, world",30\nBob,"line\nbreak",25\n';

describe("data tools", () => {
  it("parses quoted commas and embedded newlines with PapaParse", async () => {
    const result = await csvStudio({ text: CSV }, ctx());
    expect(result.metadata).toMatchObject({ rows: 2, columns: 3 });
    expect(result.preview?.data).toMatchObject({ headers: ["name", "note", "age"] });
  });

  it("converts CSV to JSON and JSON to CSV without echoing", async () => {
    const json = await csvToJson({ text: CSV }, ctx());
    expect(json.json).toEqual([
      { name: "Alice", note: "hello, world", age: "30" },
      { name: "Bob", note: "line\nbreak", age: "25" },
    ]);
    const csv = await jsonToCsv({ text: JSON.stringify(json.json) }, ctx());
    expect(csv.text).toContain('"hello, world"');
  });

  it("reports JSON syntax errors with exact line and column", async () => {
    const bad = await jsonValidator({ text: '{\n  "a": 1,\n  "b": 2\n  "c": 3\n}' }, ctx());
    expect(bad.json).toMatchObject({ valid: false, line: 4, column: 3 });
    expect(bad.text).toContain("line 4");
    const good = await jsonValidator({ text: '{"a":1}' }, ctx());
    expect(good.json).toEqual({ valid: true });
  });

  it("queries JSONPath with wildcards and filters", async () => {
    const doc = JSON.stringify({ store: { books: [{ title: "A", price: 5 }, { title: "B", price: 15 }] } });
    expect((await jsonPath({ text: doc, options: { path: "$.store.books[*].title" } }, ctx())).json).toEqual(["A", "B"]);
    expect((await jsonPath({ text: doc, options: { path: "$.store.books[?(@.price>10)].title" } }, ctx())).json).toEqual(["B"]);
  });

  it("rejects malformed JSONPath instead of returning empty matches", async () => {
    const doc = JSON.stringify({ store: { books: [{ title: "A" }] } });
    for (const bad of ["$.store[[[bad", "$.store]", "$.store[]", "$.store['title", "$.store."]) {
      await expect(jsonPath({ text: doc, options: { path: bad } }, ctx())).rejects.toThrow(/JSONPath/);
    }
  });

  it("flattens and unflattens JSON", async () => {
    const flat = await jsonFlatten({ text: '{"a":{"b":1},"c":[2,3]}' }, ctx());
    expect(flat.json).toEqual({ "a.b": 1, c: [2, 3] });
    const nested = await jsonUnflatten({ text: JSON.stringify(flat.json) }, ctx());
    expect(nested.json).toEqual({ a: { b: 1 }, c: [2, 3] });
  });

  it("infers schema, generates TypeScript and diffs documents ignoring key order", async () => {
    expect((await jsonSchema({ text: '{"a":1,"b":[{"c":true}]}' }, ctx())).json).toMatchObject({ type: "object" });
    const ts = await jsonToTs({ text: '{"name":"A","age":1}' }, ctx());
    expect(ts.text).toContain("export interface Root");
    expect(ts.text).toContain("name: string;");
    const diff = await jsonDiff({ text: '{"a":1,"b":2}', options: { second: '{"b":2,"a":3}' } }, ctx());
    expect(diff.json).toEqual([{ path: "$.a", type: "changed", left: 1, right: 3 }]);
  });

  it("computes statistics with real values", async () => {
    const result = await stats({ text: "1 2 3 4 100" }, ctx());
    expect(result.json).toMatchObject({ count: 5, mean: 22, median: 3, min: 1, max: 100 });
    expect(result.json).toHaveProperty("stdDevSample");
  });

  it("converts YAML both ways", async () => {
    expect((await yamlJson({ text: "a: 1\nb:\n  - x\n  - y\n" }, ctx())).text).toContain('"a": 1');
    expect((await yamlJson({ text: '{"a":1}', options: { direction: "json-to-yaml" } }, ctx())).text).toBe("a: 1\n");
  });

  it("generates escaped SQL inserts and CSV fixtures", async () => {
    const sql = await csvToSql({ text: "id,name\n1,\"O'Brien\"" }, ctx());
    expect(sql.text).toContain("INSERT INTO");
    expect(sql.text).toContain("'O''Brien'");
    const mock = await mockCsv({ text: "", options: { count: 3, columns: "id,email" } }, ctx());
    expect(mock.text!.split("\n").length).toBe(4);
    expect(mock.text!).toContain("user1@example.com");
  });

  it("honors alias presets through the canonical impl", async () => {
    const profile = await csvAnalyzer({ text: CSV }, ctx());
    expect(profile.json).toMatchObject({ rowCount: 2 });
    const validator = await csvStudio({ text: CSV, options: { view: "validate" } }, ctx());
    expect(validator.json).toMatchObject({ valid: true });
    const jsonValidatorAlias = await csvStudio({ text: '{"a":1}', options: { view: "validate" } }, ctx());
    expect(jsonValidatorAlias.json).toMatchObject({ valid: true });
  });
});
