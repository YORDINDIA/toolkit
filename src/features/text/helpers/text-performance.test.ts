import { describe, expect, it } from "vitest";
import duplicateWordFinder from "../duplicate-word-finder";
import markdownDiff from "../markdown-diff";
import textDiff from "../text-diff";
import { diffLines, type DiffRow } from "./shared";

function referenceDiff(left: string, right: string): DiffRow[] {
  const a = left.split(/\r?\n/);
  const b = right.split(/\r?\n/);
  const matrix = Array.from({ length: a.length + 1 }, () => new Uint32Array(b.length + 1));
  for (let i = a.length - 1; i >= 0; i--) {
    for (let j = b.length - 1; j >= 0; j--) {
      matrix[i][j] = a[i] === b[j] ? matrix[i + 1][j + 1] + 1 : Math.max(matrix[i + 1][j], matrix[i][j + 1]);
    }
  }
  const rows: DiffRow[] = [];
  let i = 0;
  let j = 0;
  while (i < a.length || j < b.length) {
    if (i < a.length && j < b.length && a[i] === b[j]) {
      rows.push({ type: "equal", text: a[i++] });
      j++;
    } else if (i < a.length && (j === b.length || matrix[i + 1][j] >= matrix[i][j + 1])) {
      rows.push({ type: "remove", text: a[i++] });
    } else {
      rows.push({ type: "add", text: b[j++] });
    }
  }
  return rows;
}

describe("text performance paths", () => {
  it("line diff matches full-matrix backtracking across repeated lines and mixed line endings", () => {
    let sequences: string[][] = [[]];
    const inputs: string[] = [];
    for (let length = 1; length <= 4; length++) {
      sequences = sequences.flatMap((prefix) => ["a", "b", ""].map((line) => [...prefix, line]));
      inputs.push(...sequences.map((lines) => lines.join(length % 2 === 0 ? "\r\n" : "\n")));
    }
    for (const left of inputs) {
      for (const right of inputs) {
        expect(diffLines(left, right)).toEqual(referenceDiff(left, right));
      }
    }
  });

  it("keeps the line-pair limit even when identical lines could be skipped", async () => {
    const accepted = Array.from({ length: 2000 }, (_, i) => `line ${i}`).join("\n");
    const context = { signal: new AbortController().signal };
    for (const run of [textDiff, markdownDiff]) {
      const unchanged = await run({ text: accepted, options: { second: accepted } }, context);
      expect(unchanged.text).toBe("");
      expect(unchanged.metadata).toEqual({ added: 0, removed: 0 });
      const changed = await run({ text: accepted, options: { second: accepted.replace(/1999$/, "last") } }, context);
      expect(changed.text).toContain("- line 1999\n+ line last");
      expect(changed.metadata).toEqual({ added: 1, removed: 1 });
      const rejected = accepted + "\nextra";
      await expect(run({ text: rejected, options: { second: rejected } }, context)).rejects.toThrow("4 million line pairs");
    }
  });

  it("keeps first-encounter ordering for words and for immediate runs independently", async () => {
    const result = await duplicateWordFinder(
      { text: "Café beta BETA café café co-op co-op beta DON’T don't don’t" },
      { signal: new AbortController().signal },
    );
    expect(result.json).toEqual({
      repeated: [["café", 3], ["beta", 3], ["co-op", 2], ["don’t", 2]],
      doubles: ["beta", "café", "co-op"],
    });
    expect(result.text).toBe("Repeated words\ncafé: 3\nbeta: 3\nco-op: 2\ndon’t: 2\n\nImmediate doubles\nbeta, café, co-op");
    expect(result.metadata).toEqual({ repeated: 4, doubles: 3 });
  });
});
