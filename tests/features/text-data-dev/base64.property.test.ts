import { Buffer } from "node:buffer";
import { describe, expect, it } from "vitest";
import fixtures from "../../../native/contracts/text-tools.v1.json";
import { IMPL_LOADERS } from "../../../src/core/impl-manifest.generated";
import { TOOLS } from "../../../src/core/registry";
import type { ToolRunInput } from "../../../src/core/types";

const encodeRoute = TOOLS.find(tool => tool.id === "base64")!;
const decodeRoute = TOOLS.find(tool => tool.id === "base64-decode")!;
const encodeImpl = await IMPL_LOADERS[encodeRoute.impl]();
const decodeImpl = await IMPL_LOADERS[decodeRoute.impl]();

const prefix = "data:text/plain;base64,";
const whitespace = [
  ..."\t\n\v\f\r \u00a0\u1680\u2000\u2001\u2002\u2003\u2004\u2005\u2006\u2007\u2008\u2009\u200a\u2028\u2029\u202f\u205f\u3000\ufeff",
];
const context = { signal: new AbortController().signal };
const encode = (input: ToolRunInput) =>
  encodeImpl.default({ ...input, options: { ...encodeRoute.preset, ...input.options } }, context);
const decode = (input: ToolRunInput) =>
  decodeImpl.default({ ...input, options: { ...decodeRoute.preset, ...input.options } }, context);

function* scalarInputs(): Generator<string> {
  // Boundary scalars and mixed widths, with a fixed seed independent of the implementation.
  yield* ["", "a", "ab", "abc", "\0", "\u007f", "\u0080", "\u07ff", "\u0800", "\ud7ff", "\ue000",
    "\uffff", "\u{10000}", "\u{10ffff}", "\u00e9", "e\u0301", "👩🏽‍💻", "\r\n", "नमस्ते"];
  let state = 0x9e3779b9;
  for (let run = 0; run < 256; run++) {
    let out = "";
    for (let i = 0; i <= run % 31; i++) {
      state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
      const bank = run % 4;
      let scalar = bank === 0 ? state % 0x80 : bank === 1 ? 0x80 + state % 0x780 :
        bank === 2 ? 0x800 + state % 0xf800 : 0x10000 + state % 0x100000;
      if ((scalar >= 0xd800 && scalar <= 0xdfff) || scalar === 0xfeff) scalar = 0xfffd;
      out += String.fromCodePoint(scalar);
    }
    yield out;
  }
}

describe("Base64 text engine invariants", () => {
  it("uses the same option-aware Base64 fixture rows as the native suites", async () => {
    for (const row of fixtures.cases.filter(row => row.id === "base64" || row.id === "base64-decode")) {
      const run = row.id === "base64" ? encode : decode;
      const result = run({ text: row.input, options: row.options }, context);
      if (row.outcome === "error") await expect(result, JSON.stringify(row.input)).rejects.toThrow();
      else expect((await result).text, JSON.stringify(row.input)).toBe(row.expected);
    }
  });

  it("emits canonical padded Base64 and exactly round-trips BOM-free scalar strings", async () => {
    for (const input of scalarInputs()) {
      const bytes = Buffer.from(input, "utf8");
      const raw = (await encode({ text: input }, context)).text!;
      const url = (await encode({ text: input, options: { dataUrl: true } }, context)).text!;
      const padding = (3 - bytes.length % 3) % 3;
      expect(raw).toBe(bytes.toString("base64"));
      expect(raw).toHaveLength(4 * Math.ceil(bytes.length / 3));
      expect(raw.endsWith("=".repeat(padding))).toBe(true);
      expect(raw.replace(/=+$/, "")).not.toContain("=");
      expect(url).toBe(prefix + raw);
      expect((await decode({ text: raw }, context)).text).toBe(input);
      expect((await decode({ text: url }, context)).text).toBe(input);
    }
  });

  it("ignores each ECMAScript whitespace character in every canonical payload position", async () => {
    for (const [body, expected] of [["", ""], ["YQ==", "a"], ["YWI=", "ab"], ["YWJj", "abc"], ["4piD8J+MjQ==", "☃🌍"]]) {
      for (let position = 0; position <= body.length; position++) {
        for (const space of whitespace) {
          const decorated = body.slice(0, position) + space + body.slice(position);
          expect((await decode({ text: decorated }, context)).text).toBe(expected);
          expect((await decode({ text: space + prefix + decorated + space }, context)).text).toBe(expected);
        }
      }
    }
  });

  it("rejects impossible length, misplaced padding and non-ECMAScript whitespace", async () => {
    for (const text of ["YQ", "YQ=", "YQ===", "Y=Q=", "YQ**", "====", "YQ==\u0085", "Y\u180eQ==", "_w=="]) {
      await expect(decode({ text }, context), JSON.stringify(text)).rejects.toThrow();
    }
  });

  it("does not confuse permissive decode with canonical encoding", async () => {
    const decoded = (await decode({ text: "YR==" })).text;
    expect(decoded).toBe("a");
    expect((await encode({ text: decoded })).text).toBe("YQ==");
  });

  it("consumes exactly one leading decoded BOM rather than normalizing all BOMs", async () => {
    const roundTrip = async (text: string) => (await decode(
      { text: (await encode({ text }, context)).text }, context,
    )).text;
    const once = await roundTrip("\ufeff\ufeffpayload");
    expect(once).toBe("\ufeffpayload");
    expect(await roundTrip(once!)).toBe("payload");
    expect(await roundTrip("a\ufeffb")).toBe("a\ufeffb");
  });
});
