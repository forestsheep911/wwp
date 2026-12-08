import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import { createCoordinatedNotionFetch } from "./notion-attachment-transport.mjs";

test("metadata clients share API pacing and a 429 pause across coordinators", async () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "wwp-notion-api-test-"));
  const previous = process.env.NOTION_TRANSFER_DB;
  process.env.NOTION_TRANSFER_DB = path.join(root, "coordinator.sqlite");
  const started = [];
  const first = await createCoordinatedNotionFetch(async () => {
    started.push(Date.now());
    return new Response("", { status: 429, headers: { "retry-after": "2" } });
  });
  const second = await createCoordinatedNotionFetch(async () => {
    started.push(Date.now());
    return new Response("{}");
  });
  try {
    assert.equal((await first.fetch("https://api.notion.com/v1/pages")).status, 429);
    assert.equal((await second.fetch("https://api.notion.com/v1/pages")).status, 200);
    assert.ok(started[1] - started[0] >= 1900, "Retry-After must delay the other client");
  } finally {
    first.close();
    second.close();
    if (previous === undefined) delete process.env.NOTION_TRANSFER_DB;
    else process.env.NOTION_TRANSFER_DB = previous;
    fs.rmSync(root, { recursive: true, force: true });
  }
});
