// Shared parser for the manifest generator and catalog validator.
import { readFile } from "node:fs/promises";

export const ALIAS_FAMILIES = Object.freeze({
  data: "runDataAlias",
  developer: "runDeveloperAlias",
  text: "runTextAlias",
});

export async function readImplementationAliases() {
  const source = JSON.parse(await readFile(new URL("./impl-aliases.json", import.meta.url), "utf8"));
  if (!source || typeof source !== "object" || Array.isArray(source)) throw new Error("Invalid implementation alias map.");
  const aliases = new Map();
  for (const [family, ids] of Object.entries(source)) {
    if (!Object.hasOwn(ALIAS_FAMILIES, family) || !Array.isArray(ids)) throw new Error(`Invalid implementation alias family: ${family}`);
    for (const id of ids) {
      if (typeof id !== "string" || id.length > 48 || !/^[a-z][a-z0-9]*(?:-[a-z0-9]+)*$/.test(id)) {
        throw new Error(`Invalid implementation alias: ${String(id)}`);
      }
      if (aliases.has(id)) throw new Error(`Duplicate implementation alias: ${id}`);
      aliases.set(id, family);
    }
  }
  return aliases;
}
