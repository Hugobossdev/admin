import { test } from "node:test";
import assert from "node:assert/strict";
import { editableGroups } from "../lib/catalog-editor";
test("legacy builder fields cannot be silently erased by the editor", () => {
  const valid = {
    id: "sauce",
    title: "Sauce",
    selection: "single",
    min: 0,
    max: 1,
    options: [
      {
        id: "hot",
        label: "Piment",
        priceDelta: 100,
        available: true,
        allergens: [],
        incompatibleWith: [],
      },
    ],
  };
  assert.equal(editableGroups([valid]), true);
  assert.equal(
    editableGroups([{ ...valid, dependencies: ["historical-rule"] }]),
    false,
  );
  assert.equal(
    editableGroups([
      {
        ...valid,
        options: [{ ...valid.options[0], recipeId: "historical-rule" }],
      },
    ]),
    false,
  );
  for (const invalid of [null, {}, ["legacy"], [{ ...valid, options: null }]])
    assert.equal(editableGroups(invalid), false);
});
