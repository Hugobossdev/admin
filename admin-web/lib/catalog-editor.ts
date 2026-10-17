import type { components } from "../../packages/api-contracts/core";
export type CatalogEdit = components["schemas"]["CatalogEditDto"];
export type Group = components["schemas"]["ModifierGroupDto"];
export type Option = components["schemas"]["ModifierOptionDto"];
const record = (v: unknown): v is Record<string, unknown> =>
  !!v && typeof v === "object" && !Array.isArray(v);
const strings = (v: unknown): v is string[] =>
  Array.isArray(v) && v.every((s) => typeof s === "string");
// Unknown legacy fields must not be silently discarded by an editor that cannot preserve them.
export function editableGroups(v: unknown): v is Group[] {
  return (
    Array.isArray(v) &&
    v.every(
      (g) =>
        record(g) &&
        Object.keys(g).every((k) =>
          ["id", "title", "selection", "min", "max", "options"].includes(k),
        ) &&
        typeof g.id === "string" &&
        typeof g.title === "string" &&
        ["single", "multiple"].includes(String(g.selection)) &&
        Number.isInteger(g.min) &&
        Number.isInteger(g.max) &&
        Array.isArray(g.options) &&
        g.options.every(
          (o) =>
            record(o) &&
            Object.keys(o).every((k) =>
              [
                "id",
                "label",
                "priceDelta",
                "available",
                "allergens",
                "incompatibleWith",
              ].includes(k),
            ) &&
            typeof o.id === "string" &&
            typeof o.label === "string" &&
            Number.isInteger(o.priceDelta) &&
            typeof o.available === "boolean" &&
            strings(o.allergens) &&
            strings(o.incompatibleWith),
        ),
    )
  );
}
export const commaList = (value: string) =>
  value
    .split(",")
    .map((v) => v.trim())
    .filter(Boolean);
