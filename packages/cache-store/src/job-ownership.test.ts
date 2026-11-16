import assert from "node:assert/strict";
import { execFile } from "node:child_process";
import { mkdir, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { createServer, type ServerResponse } from "node:http";
import os from "node:os";
import path from "node:path";
import test, { type TestContext } from "node:test";
import { fileURLToPath } from "node:url";
import { promisify } from "node:util";
import type { CacheAsset, CacheJob, SearchResult } from "@wwpdw/shared";
import { AzureCacheStore } from "./azure.js";
import { FilesystemCacheStore } from "./filesystem.js";
import { CacheJobOwnershipError, cacheJobAttemptKey } from "./job-ownership.js";
import { LocalCacheStore } from "./local.js";
import type { CacheStore } from "./types.js";

type Entity = { partitionKey: string; rowKey: string; payload: string; etag?: string; [key: string]: unknown };
class MemoryTable {
  private readonly rows = new Map<string, { version: number; entity: Entity }>();
  beforeUpdate?: () => Promise<void>;
  conditionalWrites = 0;
  async upsertEntity(entity: Entity) {
    const key = `${entity.partitionKey}|${entity.rowKey}`;
    this.rows.set(key, { entity: structuredClone(entity), version: (this.rows.get(key)?.version ?? 0) + 1 });
  }
  async getEntity(partition: string, row: string) {
    const value = this.rows.get(`${partition}|${row}`);
    if (!value) throw Object.assign(new Error("Missing entity"), { statusCode: 404 });
    return { ...structuredClone(value.entity), etag: String(value.version) };
  }
  async updateEntity(entity: Entity, _mode: string, options: { etag: string }) {
    const beforeUpdate = this.beforeUpdate;
    this.beforeUpdate = undefined;
    await beforeUpdate?.();
    const key = `${entity.partitionKey}|${entity.rowKey}`;
    const current = this.rows.get(key);
    if (!current) throw Object.assign(new Error("Deleted entity"), { statusCode: 404 });
    if (String(current.version) !== options.etag) throw Object.assign(new Error("ETag conflict"), { statusCode: 412 });
    this.conditionalWrites += 1;
    await this.upsertEntity(entity);
  }
  async deleteEntity(partition: string, row: string) { this.rows.delete(`${partition}|${row}`); }
}

function azureFixture() {
  const assetTable = new MemoryTable();
  const jobTable = new MemoryTable();
  function instance(): AzureCacheStore {
    return Object.assign(Object.create(AzureCacheStore.prototype), {
      ensureReady: async () => undefined,
      assetTable, jobTable, assetLookupCache: new Map(),
      queueClient: { sendMessage: async () => undefined }
    });
  }
  return { store: instance(), peer: instance(), assetTable, jobTable };
}

const result: SearchResult = {
  assetKey: "film", title: "Film", source: "test", sourceUrl: "http://127.0.0.1/media.mp4",
  durationLabel: "", updatedAt: new Date().toISOString(), summary: ""
};
function job(overrides: Partial<CacheJob> = {}): CacheJob {
  return { id: "job", attemptId: "attempt-1", assetKey: "film", title: "Film", source: "test", status: "uploading", progress: 24, message: "",
    createdAt: new Date().toISOString(), updatedAt: new Date().toISOString(), ...overrides };
}
function asset(owner = job(), overrides: Partial<CacheAsset> = {}): CacheAsset {
  return { assetKey: owner.assetKey, title: owner.title, source: owner.source, jobId: owner.id, attemptId: owner.attemptId,
    status: owner.status, lastRequestedAt: owner.createdAt, ...overrides };
}

async function fixture(t: TestContext, backend: "local" | "filesystem" | "azure") {
  if (backend === "azure") return azureFixture();
  const dir = await mkdtemp(path.join(os.tmpdir(), `wwp-job-owner-${backend}-`));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const store = backend === "local" ? new LocalCacheStore(path.join(dir, "cache.json")) : new FilesystemCacheStore(dir);
  const peer = backend === "local" ? new LocalCacheStore(path.join(dir, "cache.json")) : new FilesystemCacheStore(dir);
  if (store instanceof FilesystemCacheStore) t.after(() => { store.close(); (peer as FilesystemCacheStore).close(); });
  return { store: store as CacheStore, peer: peer as CacheStore };
}

for (const backend of ["local", "filesystem", "azure"] as const) {
  test(`${backend}: stale jobs cannot replace a newer ready asset or recreate a deleted asset`, async (t) => {
    const { store, peer } = await fixture(t, backend);
    const old = job();
    await store.saveJob(old);
    const current = asset(job({ id: "new-job", attemptId: "new-attempt" }), { status: "ready", playbackUrl: "https://media.example/new.mp4" });
    await peer.saveAsset(current);
    assert.equal(await store.updateAssetForJob(old, (value) => ({ ...value, status: "failed", playbackUrl: undefined })), undefined);
    assert.deepEqual(await peer.getAsset("film", { fresh: true }), current);
    const missing = job({ assetKey: "deleted" });
    assert.equal(await store.updateAssetForJob(missing, () => asset(missing)), undefined);
    assert.equal(await peer.getAsset("deleted", { fresh: true }), undefined);
  });

  test(`${backend}: retrying the same job id changes the attempt and fences both job and asset writes`, async (t) => {
    const { store, peer } = await fixture(t, backend);
    const first = await store.ensureCache(result);
    assert.ok(first.job.attemptId);
    assert.equal(first.asset.attemptId, first.job.attemptId);
    await store.saveJobForAttempt({ ...first.job, status: "failed" });
    const retried = await peer.retryJob(first.job.id);
    assert.ok(retried);
    assert.equal(retried.job.id, first.job.id);
    assert.notEqual(retried.job.attemptId, first.job.attemptId);
    assert.equal(await store.saveJobForAttempt({ ...first.job, status: "failed", error: "Late failure" }), false);
    assert.equal(await store.updateAssetForJob(first.job, (value) => ({ ...value, status: "failed" })), undefined);
    assert.equal((await peer.getJob(first.job.id))?.attemptId, retried.job.attemptId);
    assert.equal((await peer.getAsset("film", { fresh: true }))?.status, "queued");
  });

  test(`${backend}: legacy attempts remain usable and terminal states cannot regress`, async (t) => {
    const { store } = await fixture(t, backend);
    const legacy = job({ attemptId: undefined, status: "ready" });
    await store.saveJob(legacy);
    await store.saveAsset(asset(legacy, { playbackUrl: "https://media.example/legacy.mp4" }));
    assert.equal(await store.saveJobForAttempt({ ...legacy, status: "failed" }), false);
    assert.equal(await store.updateAssetForJob(legacy, (value) => ({ ...value, status: "failed", playbackUrl: undefined })), undefined);
    assert.equal(await store.saveJobForAttempt(legacy), true);
    assert.equal((await store.updateAssetForJob(legacy, (value) => ({ ...value, lastPlayedAt: "2026-10-23" })))?.status, "ready");
  });

  test(`${backend}: a failed job is repairable only with published ready media belonging to that exact attempt`, async (t) => {
    const { store } = await fixture(t, backend);
    const failed = job({ status: "failed" });
    await store.saveJob(failed);
    await store.saveAsset(asset(failed));
    assert.equal(await store.saveJobForAttempt({ ...failed, status: "ready" }), false);
    await store.saveAsset(asset(failed, { status: "ready", playbackUrl: "https://media.example/ready.mp4" }));
    assert.equal(await store.saveJobForAttempt({ ...failed, status: "ready" }), true);
    assert.equal((await store.getJob(failed.id))?.status, "ready");
    await store.saveJob({ ...failed, attemptId: "new-attempt" });
    assert.equal(await store.saveJobForAttempt({ ...failed, status: "ready" }), false);
    assert.equal((await store.getJob(failed.id))?.attemptId, "new-attempt");
  });

  test(`${backend}: a delayed playback touch cannot restore a replaced ready asset`, async (t) => {
    const { store, peer } = await fixture(t, backend);
    const owner = job({ status: "ready" });
    const initial = asset(owner, { playbackUrl: backend === "azure" ? "azure://cached-videos/old.mp4" : "https://media.example/old.mp4", media: { checkedAt: new Date().toISOString(), contentLength: 1024 } });
    await store.saveAsset(initial);
    const current = asset(job({ id: "new-job", attemptId: "new-attempt" }), { status: "queued" });
    const update = store.updateAssetForJob.bind(store);
    store.updateAssetForJob = async (token, updater) => {
      await peer.saveAsset(current);
      return update(token, updater);
    };
    if (backend === "azure") Object.assign(store, { config: { containerName: "cached-videos" } });
    assert.equal(await store.getPlayback("film"), undefined);
    assert.deepEqual(await peer.getAsset("film", { fresh: true }), current);
  });
}

test("Azure: an owner change between read and write fails ETag and cannot overwrite the new asset", async () => {
  const { store, peer, assetTable } = azureFixture();
  const old = job();
  await store.saveAsset(asset(old));
  const current = asset(job({ id: "new-job", attemptId: "new-attempt" }), { status: "ready", playbackUrl: "https://media.example/new.mp4" });
  assetTable.beforeUpdate = async () => { await peer.saveAsset(current); };
  assert.equal(await store.updateAssetForJob(old, (value) => ({ ...value, status: "failed" })), undefined);
  assert.deepEqual(await store.getAsset("film", { fresh: true }), current);
  assert.equal(assetTable.conditionalWrites, 0);
});

test("Azure: a retry racing a job progress write fails ETag and preserves the new attempt", async () => {
  const { store, peer, jobTable } = azureFixture();
  const old = job();
  await store.saveJob(old);
  const current = { ...old, attemptId: "new-attempt", status: "queued" as const };
  jobTable.beforeUpdate = async () => { await peer.saveJob(current); };
  assert.equal(await store.saveJobForAttempt({ ...old, progress: 80 }), false);
  assert.deepEqual(await store.getJob(old.id), current);
  assert.equal(jobTable.conditionalWrites, 0);
});

test("Azure: same-owner CAS retries recalculate against fresh metadata rather than replacing it with a stale snapshot", async () => {
  const { store, peer, assetTable } = azureFixture();
  const owner = job();
  await store.saveAsset(asset(owner, { requestedByMemberName: "First" }));
  assetTable.beforeUpdate = async () => { await peer.saveAsset(asset(owner, { requestedByMemberName: "Latest" })); };
  let recalculations = 0;
  const updated = await store.updateAssetForJob(owner, (value) => { recalculations += 1; return { ...value, status: "processing" }; });
  assert.equal(updated?.requestedByMemberName, "Latest");
  assert.equal(recalculations, 2);
  assert.equal(assetTable.conditionalWrites, 1);
});

test("Azure: a cache-hit touch cannot revert a worker's newer ready status", async () => {
  const { store, peer, assetTable } = azureFixture();
  const owner = job({ status: "queued", progress: 0 });
  await store.saveJob(owner);
  await store.saveAsset(asset(owner));
  const ready = asset(owner, { status: "ready", playbackUrl: "azure://cached-videos/new.mp4" });
  assetTable.beforeUpdate = async () => { await peer.saveAsset(ready); };
  const response = await store.ensureCache(result);
  assert.equal(response.asset.status, "ready");
  assert.equal((await store.getAsset("film", { fresh: true }))?.playbackUrl, ready.playbackUrl);
});

test("Azure: ready publication losing ownership removes only its isolated old-attempt output", async (t) => {
  const server = createServer((_request, response) => response.end("local-media"));
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  t.after(() => new Promise<void>((resolve) => server.close(() => resolve())));
  const address = server.address();
  assert.ok(address && typeof address !== "string");
  const { store, peer } = azureFixture();
  const owner = job({ sourceUrl: `http://127.0.0.1:${address.port}/media.mp4` });
  await store.saveJob(owner);
  await store.saveAsset(asset(owner));
  let inspected!: () => void;
  let finishInspection!: () => void;
  const entered = new Promise<void>((resolve) => { inspected = resolve; });
  const inspection = new Promise<void>((resolve) => { finishInspection = resolve; });
  const blobs: string[] = [];
  const deleted: string[] = [];
  Object.assign(store, {
    config: { containerName: "cached-videos" },
    containerClient: { getBlockBlobClient: (name: string) => {
      blobs.push(name);
      return { deleteIfExists: async () => { deleted.push(name); } };
    } },
    uploadSourceToBlockBlob: async (_blob: unknown, input: { body: ReadableStream }) => {
      await input.body.cancel();
      return { bytesUploaded: 11, blockCount: 1 };
    },
    inspectCachedBlob: async () => { inspected(); await inspection; return { contentLength: 11 }; }
  });
  const pending = store.finalizeReadyAsset(owner);
  const rejected = assert.rejects(pending, CacheJobOwnershipError);
  await entered;
  const current = asset(job({ id: "new-job", attemptId: "new-attempt" }), { status: "ready", playbackUrl: "azure://cached-videos/new.mp4" });
  await peer.saveAsset(current);
  finishInspection();
  await rejected;
  assert.match(blobs[0], new RegExp(`/attempts/${cacheJobAttemptKey(owner)}/[0-9a-f-]{36}/cached\\.mp4$`));
  assert.deepEqual(deleted, [blobs[0]]);
  assert.deepEqual(await store.getAsset("film", { fresh: true }), current);
});

test("attempt output identities differ for both retries and distinct jobs", () => {
  assert.notEqual(cacheJobAttemptKey(job()), cacheJobAttemptKey(job({ attemptId: "attempt-2" })));
  assert.notEqual(cacheJobAttemptKey(job()), cacheJobAttemptKey(job({ id: "other-job" })));
});

test("Azure: concurrent materializations of one attempt use separate blobs and preserve the first ready publication", async (t) => {
  const server = createServer((_request, response) => response.end("local-media"));
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  t.after(() => new Promise<void>((resolve) => server.close(() => resolve())));
  const address = server.address();
  assert.ok(address && typeof address !== "string");
  const { store } = azureFixture();
  const owner = job({ sourceUrl: `http://127.0.0.1:${address.port}/media.mp4` });
  await store.saveJob(owner);
  await store.saveAsset(asset(owner));
  let began!: () => void;
  let resume!: () => void;
  const entered = new Promise<void>((resolve) => { began = resolve; });
  const wait = new Promise<void>((resolve) => { resume = resolve; });
  const blobs: string[] = [];
  const deleted: string[] = [];
  let inspected = 0;
  Object.assign(store, {
    config: { containerName: "cached-videos" },
    containerClient: { getBlockBlobClient: (name: string) => {
      blobs.push(name);
      return { deleteIfExists: async () => { deleted.push(name); } };
    } },
    uploadSourceToBlockBlob: async (_blob: unknown, input: { body: ReadableStream }) => {
      await input.body.cancel();
      return { bytesUploaded: 11, blockCount: 1 };
    },
    inspectCachedBlob: async () => {
      inspected += 1;
      if (inspected === 1) { began(); await wait; }
      return { contentLength: 11 };
    }
  });
  const slow = store.finalizeReadyAsset({ ...owner });
  await entered;
  const ready = await store.finalizeReadyAsset({ ...owner });
  const persistedReady = await store.getAsset(owner.assetKey, { fresh: true });
  assert.notEqual(blobs[0], blobs[1]);
  resume();
  assert.deepEqual(await slow, persistedReady);
  assert.deepEqual(deleted, [blobs[0]]);
  assert.equal((await store.getAsset(owner.assetKey, { fresh: true }))?.playbackUrl, ready.playbackUrl);
  assert.ok(ready.playbackUrl?.endsWith(blobs[1]));
});

test("local JSON mutations serialize across two real Node processes without losing unrelated assets", async (t) => {
  const dir = await mkdtemp(path.join(os.tmpdir(), "wwp-cache-process-lock-"));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const statePath = path.join(dir, "cache.json");
  const storeUrl = new URL("./local.ts", import.meta.url).href;
  const script = `import {LocalCacheStore} from ${JSON.stringify(storeUrl)}; const store=new LocalCacheStore(process.argv[1]); for(let i=0;i<8;i++)await store.ensureCache({assetKey:process.argv[2]+i,title:'Test',source:'test',durationLabel:'',updatedAt:'',summary:''});`;
  const run = promisify(execFile);
  const cwd = fileURLToPath(new URL("../../../", import.meta.url));
  await Promise.all(["a", "b"].map((prefix) => run(process.execPath, ["--import", "tsx", "--input-type=module", "-e", script, statePath, prefix], { cwd })));
  const state = JSON.parse(await readFile(statePath, "utf8"));
  assert.equal(Object.keys(state.assets).length, 16);
  assert.equal(Object.keys(state.jobs).length, 16);
});

test("local JSON releases its cross-process lock when a mutation rejects", async (t) => {
  const dir = await mkdtemp(path.join(os.tmpdir(), "wwp-cache-lock-failure-"));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const store = new LocalCacheStore(path.join(dir, "cache.json"));
  const initial = await store.ensureCache(result);
  await assert.rejects(store.updateAssetForJob(initial.job, () => { throw new Error("Rejected mutation"); }), /Rejected mutation/);
  assert.ok(await store.updateAssetForJob(initial.job, (value) => ({ ...value, status: "fetching" })));
});

test("filesystem: deleting an old job preserves the current owner's media bytes", async (t) => {
  const root = await mkdtemp(path.join(os.tmpdir(), "wwp-delete-old-job-"));
  t.after(() => rm(root, { recursive: true, force: true }));
  const store = new FilesystemCacheStore(root);
  t.after(() => store.close());
  const old = job({ id: "old", status: "failed" });
  const current = job({ id: "new", attemptId: "new-attempt", status: "ready" });
  const mediaPath = path.join(root, "media", "new-attempt", "cached.mp4");
  await mkdir(path.dirname(mediaPath), { recursive: true });
  await writeFile(mediaPath, "current-owner-media");
  await store.saveJob(old);
  await store.saveJob(current);
  const ready = asset(current, { playbackUrl: "filesystem://media/new-attempt/cached.mp4" });
  await store.saveAsset(ready);
  const deleted = await store.deleteCacheEntry({ jobId: old.id });
  assert.equal(deleted.deletedJob, true);
  assert.equal(deleted.deletedAsset, false);
  assert.equal(deleted.deletedBlob, false);
  assert.equal(await readFile(mediaPath, "utf8"), "current-owner-media");
  assert.deepEqual(await store.getAsset("film"), ready);
});

test("filesystem: an old partial download finishing after a retry cannot overwrite the new ready file", async (t) => {
  const oldMedia = Buffer.alloc(32 * 1024, 1);
  const newMedia = Buffer.alloc(32 * 1024, 2);
  let oldResponse!: ServerResponse;
  const server = createServer((request, response) => {
    response.writeHead(200, { "content-type": "video/mp4", "content-length": oldMedia.length });
    if (request.url === "/old.mp4") {
      oldResponse = response;
      response.write(oldMedia.subarray(0, 1024));
    } else response.end(newMedia);
  });
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  t.after(() => new Promise<void>((resolve) => { server.closeAllConnections(); server.close(() => resolve()); }));
  const address = server.address();
  assert.ok(address && typeof address !== "string");
  const root = await mkdtemp(path.join(os.tmpdir(), "wwp-attempt-files-"));
  t.after(() => rm(root, { recursive: true, force: true }));
  const store = new FilesystemCacheStore(root);
  t.after(() => store.close());
  const initial = await store.ensureCache({ ...result, sourceUrl: `http://127.0.0.1:${address.port}/old.mp4` });
  const save = store.saveJobForAttempt.bind(store);
  let started!: () => void;
  const entered = new Promise<void>((resolve) => { started = resolve; });
  store.saveJobForAttempt = async (value) => {
    const saved = await save(value);
    if (value.attemptId === initial.job.attemptId && value.status === "uploading") started();
    return saved;
  };
  const pending = store.finalizeReadyAsset(initial.job);
  const rejected = assert.rejects(pending, CacheJobOwnershipError);
  await entered;
  await store.saveJob({ ...initial.job, status: "failed" });
  const retried = await store.retryJob(initial.job.id, { ...result, sourceUrl: `http://127.0.0.1:${address.port}/new.mp4` });
  assert.ok(retried);
  const ready = await store.finalizeReadyAsset(retried.job);
  await store.saveJobForAttempt({ ...retried.job, status: "ready" });
  oldResponse.end(oldMedia.subarray(1024));
  await rejected;
  const media = await store.getMediaFile("film");
  assert.ok(media);
  assert.deepEqual(await readFile(media.absolutePath), newMedia);
  assert.equal((await store.getAsset("film"))?.playbackUrl, ready.playbackUrl);
  assert.match(ready.playbackUrl!, new RegExp(cacheJobAttemptKey(retried.job)));
});

test("filesystem: an interrupted execution resumes its own partial with Range without sharing staging with a later execution", async (t) => {
  const media = Buffer.alloc(32 * 1024, 7);
  const ranges: Array<string | undefined> = [];
  let firstResponse!: ServerResponse;
  const server = createServer((request, response) => {
    ranges.push(request.headers.range);
    const start = Number(request.headers.range?.match(/^bytes=(\d+)-$/)?.[1] ?? 0);
    response.writeHead(start ? 206 : 200, {
      "content-type": "video/mp4", "content-length": media.length - start,
      ...(start ? { "content-range": `bytes ${start}-${media.length - 1}/${media.length}` } : {})
    });
    if (ranges.length === 1) { firstResponse = response; response.write(media.subarray(0, 1024)); }
    else response.end(media.subarray(start));
  });
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  t.after(() => new Promise<void>((resolve) => { server.closeAllConnections(); server.close(() => resolve()); }));
  const address = server.address();
  assert.ok(address && typeof address !== "string");
  const root = await mkdtemp(path.join(os.tmpdir(), "wwp-execution-resume-"));
  t.after(() => rm(root, { recursive: true, force: true }));
  const store = new FilesystemCacheStore(root);
  t.after(() => store.close());
  const initial = await store.ensureCache({ ...result, sourceUrl: `http://127.0.0.1:${address.port}/media.mp4` });
  const save = store.saveJobForAttempt.bind(store);
  let interrupted = false;
  store.saveJobForAttempt = async (value) => {
    const saved = await save(value);
    if (value.status === "uploading" && !interrupted) { interrupted = true; firstResponse.destroy(); }
    return saved;
  };
  await store.finalizeReadyAsset(initial.job);
  const file = await store.getMediaFile("film");
  assert.ok(file);
  assert.deepEqual(await readFile(file.absolutePath), media);
  assert.deepEqual(ranges, [undefined, "bytes=1024-"]);
});
