import assert from "node:assert/strict";
import test from "node:test";
import { compareExtrasSchema, extrasPropertySchema } from "./notion-extras-schema.js";

test("compareExtrasSchema validates core fields while permitting custom Notion options", () => {
  const schema = extrasPropertySchema();
  const actual = Object.fromEntries(
    Object.entries(schema).map(([name, config]) => {
      const type = Object.keys(config)[0];
      const details = (config as Record<string, unknown>)[type];
      return [name, { type, [type]: details }];
    })
  );

  // Add a custom user option in Notion 可见分组 and ensure it is allowed.
  const visibleGroups = actual["可见分组"] as { type: string; multi_select: { options: Array<{ name: string }> } };
  visibleGroups.multi_select = {
    options: [...visibleGroups.multi_select.options, { name: "妈妈专享" }]
  };

  const result = compareExtrasSchema(actual);
  assert.deepEqual(result.missing, []);
  assert.deepEqual(result.typeMismatches, []);
  assert.deepEqual(result.missingOptions, []);
  assert.deepEqual(result.extra, []);
});
