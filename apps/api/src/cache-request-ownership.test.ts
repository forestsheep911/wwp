import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { mkdtemp, rm } from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import { runInNewContext } from "node:vm";
import ts from "typescript";
import { isFreshReady } from "@wwpdw/cache-store";
import { LocalCacheStore } from "../../../packages/cache-store/src/local.js";
import type { CacheAsset, CacheJob, SearchResult } from "@wwpdw/shared";

const source = ts.createSourceFile("server.ts", readFileSync(new URL("./server.ts", import.meta.url), "utf8"), ts.ScriptTarget.Latest, true);
const declaration = source.statements.find(node => ts.isFunctionDeclaration(node) && node.name?.text === "handleEnsureCache");
assert.ok(declaration);
const executable = ts.transpile(declaration.getText(source), { target: ts.ScriptTarget.ES2022 });

for (const retry of [false, true]) test(`cache request metadata cannot revert a worker's ready ${retry ? 'replacement attempt' : 'current attempt'}`, async t => {
  const dir = await mkdtemp(path.join(os.tmpdir(), "wwp-cache-request-"));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const backing = new LocalCacheStore(path.join(dir, "cache.json"));
  const result: SearchResult = {
    assetKey: "film", title: "Film", source: "local", sourceUrl: "https://source.example/film.mp4",
    durationLabel: "1:00", summary: "Test film", updatedAt: new Date().toISOString()
  };
  let ready!: CacheAsset;
  let workerStarts = 0;
  const store = new Proxy(backing, {
    get(target, property) {
      if (property === "ensureCache") return async () => {
        const old = await backing.ensureCache(result);
        let current = old;
        if (retry) {
          await backing.saveJob({ ...old.job, status: "failed" });
          await backing.saveAsset({ ...old.asset, status: "failed" });
          current = (await backing.retryJob(old.job.id))!;
          assert.notEqual(current.job.attemptId, old.job.attemptId);
        }
        const completed: CacheJob = { ...current.job, status: "ready", progress: 100 };
        assert.equal(await backing.saveJobForAttempt(completed), true);
        ready = (await backing.updateAssetForJob(completed, asset => ({
          ...asset, status: "ready", playbackUrl: "https://media.example/current.mp4",
          media: { contentLength: 12345, checkedAt: new Date().toISOString() }, cachedAt: new Date().toISOString()
        })))!;
        return old;
      };
      if (property === "saveJob" || property === "saveAsset") return () => { throw new Error("Unconditional metadata replacement is forbidden."); };
      const value = Reflect.get(target, property);
      return typeof value === "function" ? value.bind(target) : value;
    }
  });
  const handler = runInNewContext(`${executable}; handleEnsureCache`, {
    Date, store, terminalJobStatuses: ["ready", "failed"], creditBillingEnabled: false,
    readBody: async () => ({ assetKey: "film", line: "international", result }),
    refreshResultBeforeCache: async (value: SearchResult) => value,
    requestPlaybackLine: () => "international", resultCacheCreditCost: () => 1,
    isFreshReady, preparationQueueSnapshot: undefined,
    preparationQueueJob: async (job: CacheJob) => job,
    workerTrigger: { start: async () => { workerStarts++; return { status: "started" }; } },
    durationMs: () => 0, logInfo() {}, logWarn() {},
    sendJson(response: { status?: number; body?: { job: CacheJob; asset: CacheAsset } }, status: number, body: { job: CacheJob; asset: CacheAsset }) { response.status = status; response.body = body; }
  });
  const response: { status?: number; body?: { job: CacheJob; asset: CacheAsset } } = {};
  await handler({}, response, { requestId: "late-cache-request" }, { role: "member", memberId: "member", memberName: "Member" });
  assert.equal(response.status, 200);
  const asset = await backing.getAsset("film");
  const job = await backing.getJob(ready.jobId!);
  assert.equal(asset?.status, "ready");
  assert.equal(asset?.attemptId, ready.attemptId);
  assert.equal(asset?.playbackUrl, ready.playbackUrl);
  assert.equal(asset?.media?.contentLength, 12345);
  assert.equal(job?.status, "ready");
  assert.equal(job?.attemptId, ready.attemptId);
  assert.equal(response.body?.job.status, "ready");
  assert.equal(response.body?.asset.attemptId, ready.attemptId);
  assert.equal(workerStarts, 0);
  if (!retry) assert.equal(asset?.requestedByMemberId, "member");
});
