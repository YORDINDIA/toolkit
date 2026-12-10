import { describe, expect, it } from "vitest";
import aliases from "../../scripts/impl-aliases.json";
import { IMPL_LOADERS } from "./impl-manifest.generated";
import { ALL_IMPL_IDS } from "./registry";
import type { ToolRunInput } from "./types";
import { runDataAlias } from "../features/data/helpers/shared";
import { runDeveloperAlias } from "../features/developer/helpers/shared";
import { runTextAlias } from "../features/text/helpers/shared";

describe("grouped lazy implementation aliases", () => {
  it("keeps every catalog implementation loadable and preserves module identity", async () => {
    expect(ALL_IMPL_IDS.every((id) => Object.hasOwn(IMPL_LOADERS, id))).toBe(true);
    for (const id of Object.values(aliases).flat()) {
      expect(Object.hasOwn(IMPL_LOADERS, id), id).toBe(true);
      const [a, b] = await Promise.all([IMPL_LOADERS[id](), IMPL_LOADERS[id]()]);
      expect(typeof a.default).toBe("function");
      expect(a.default).toBe(b.default);
    }
  });

  it("passes the same ID, input, options, signal, and callback to the underlying tool", async () => {
    const fixtures = [
      ["json-formatter", runDataAlias, { text: '{"hello":[1,true,null]}', options: { indent: 4 } }],
      ["url-encoder", runDeveloperAlias, { text: "café / 日本語 + x?", options: { mode: "full" } }],
      ["line-counter", runTextAlias, { text: "A\r\n\nص\n" }],
    ] as const satisfies readonly (readonly [string, typeof runTextAlias, ToolRunInput])[];
    for (const [id, run, input] of fixtures) {
      const options = ["with-progress", "cancelled"] as const;
      for (const scenario of options) {
        const controller = new AbortController();
        if (scenario === "cancelled") controller.abort();
        async function capture(tool: () => Promise<unknown>) {
          try { return { result: await tool() }; }
          catch (error) {
            if (!(error instanceof Error)) throw error;
            return { name: error.name, message: error.message };
          }
        }
        const expectedProgress: unknown[][] = [];
        const actualProgress: unknown[][] = [];
        const alias = (await IMPL_LOADERS[id]()).default;
        expect(await capture(() => alias(input, { signal: controller.signal, onProgress: (...args) => actualProgress.push(args) })))
          .toEqual(await capture(() => run(id, input, { signal: controller.signal, onProgress: (...args) => expectedProgress.push(args) })));
        expect(actualProgress).toEqual(expectedProgress);
      }
    }
  });
});
