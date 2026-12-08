import assert from "node:assert/strict";
import test from "node:test";
import { refreshPublishedPage } from "../publish-short-drama.mjs";

test("refreshes the parent for incremental indexing without rewriting other metadata", async () => {
  const calls = [];
  const notion = { pages: {
    retrieve: async ({ page_id }) => {
      calls.push(["read", page_id]);
      return { properties: { 剧名: { title: [{ plain_text: "沈辞" }] } } };
    },
    update: async (input) => {
      calls.push(["update", input]);
      return { last_edited_time: "2026-12-08T06:00:00Z" };
    }
  } };
  const result = await refreshPublishedPage(notion, "page-id", "沈辞");
  assert.equal(result.last_edited_time, "2026-12-08T06:00:00Z");
  assert.deepEqual(calls, [
    ["read", "page-id"],
    ["update", { page_id: "page-id", properties: { 剧名: { title: [{ type: "text", text: { content: "沈辞" } }] } } }]
  ]);
});

test("parent refresh preserves a title changed by another editor", async () => {
  let writes = 0;
  const notion = { pages: {
    retrieve: async () => ({ properties: { 剧名: { title: [{ plain_text: "新片名" }] } } }),
    update: async () => { writes += 1; }
  } };
  await assert.rejects(refreshPublishedPage(notion, "page-id", "沈辞"), /title changed/);
  assert.equal(writes, 0);
});
