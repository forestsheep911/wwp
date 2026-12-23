import assert from "node:assert/strict";
import http from "node:http";
import { once } from "node:events";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import path from "node:path";
import test, { type TestContext } from "node:test";
import { LocalCollectionDocumentStore } from "@wwpdw/cache-store";
import { handleMemberProgress } from "./member-progress.js";

const clip = { assetKey: "work", id: "episode/1", line: "domestic", name: "测试", seconds: 10, duration: 24 };
async function fixture(t: TestContext) {
  const root = await mkdtemp(path.join(tmpdir(), "wwp-progress-"));
  const store = new LocalCollectionDocumentStore(root);
  const server = http.createServer((req, res) => {
    const memberId = req.url!.slice(1);
    void handleMemberProgress(req, res, { role: memberId === "admin" ? "admin" : "member", memberId, canPlay: memberId !== "reader" }, store);
  });
  server.listen(0, "127.0.0.1");
  await once(server, "listening");
  t.after(async () => {
    await new Promise<void>(resolve => server.close(() => resolve()));
    await rm(root, { recursive: true, force: true });
  });
  const addr = server.address();
  assert.ok(addr && typeof addr !== "string");
  return (member: string, data?: unknown, method = data ? "POST" : "GET") =>
    fetch("http://127.0.0.1:" + addr.port + "/" + member, { method, body: JSON.stringify(data) });
}

test("progress is private to a playable member and never cacheable", async t => {
  const call = await fixture(t);
  for (const key of ["admin", "reader", ""]) {
    assert.equal((await call(key)).status, 403);
    assert.equal((await call(key, { revision: "0", entries: [] })).status, 403);
  }
  assert.equal((await call("a", undefined, "DELETE")).status, 405);
  const result = await call("a", { revision: "0", entries: [clip], memberId: "b" });
  assert.equal(result.status, 200);
  assert.match(result.headers.get("cache-control")!, /private, no-store/);
  assert.deepEqual((await (await call("a")).json()).entries, [clip]);
  assert.deepEqual(await (await call("b")).json(), { revision: "0", entries: [] });
});

test("only one concurrent writer wins and a stale write cannot resurrect a completed episode", async t => {
  const call = await fixture(t);
  const writes = await Promise.all([1, 2].map(seconds => call("a", { revision: "0", entries: [{ ...clip, seconds }] })));
  assert.deepEqual(writes.map(r => r.status).sort(), [200, 409]);
  const saved = await (await call("a")).json();
  assert.equal((await call("a", { revision: saved.revision, entries: [] })).status, 200);
  assert.equal((await call("a", saved)).status, 409);
  assert.deepEqual((await (await call("a")).json()).entries, []);
});

test("reject invalid time ranges, duplicate keys, credentials, URLs and oversized snapshots", async t => {
  const call = await fixture(t);
  for (const entries of [[clip, clip], Array(51).fill(clip), ...[
    { seconds: 0 }, { seconds: 23.5 }, { duration: -1 }, { line: "auto" }, { id: "" },
    { assetKey: "https://invalid.test/file" }, { playbackUrl: "/api/media" }, { csrfToken: "invalid" }
  ].map(change => [{ ...clip, ...change }])]) {
    assert.equal((await call("a", { revision: "0", entries })).status, 400);
  }
  assert.equal((await call("a", { junk: "x".repeat(530000) })).status, 413);
  assert.deepEqual((await (await call("a")).json()).entries, []);
});

test("channel markers follow retained assets across old and new clients", async t => {
  const call = await fixture(t);
  for (const extraAssetKeys of [["missing"], ["work", "work"], "work", [null]]) {
    assert.equal((await call("a", { revision: "0", entries: [clip], extraAssetKeys })).status, 400);
  }
  const first = await (await call("a", { revision: "0", entries: [clip], extraAssetKeys: ["work"] })).json();
  assert.deepEqual((await (await call("a")).json()).extraAssetKeys, ["work"]);
  assert.equal((await (await call("b")).json()).extraAssetKeys, undefined);
  const second = await (await call("a", { revision: first.revision, entries: [{ ...clip, id: "episode/2" }] })).json();
  assert.deepEqual(second.extraAssetKeys, ["work"]);
  const cleared = await (await call("a", { revision: second.revision, entries: [] })).json();
  assert.equal(cleared.extraAssetKeys, undefined);
});
