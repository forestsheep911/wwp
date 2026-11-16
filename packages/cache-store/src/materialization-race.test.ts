import assert from "node:assert/strict";
import { mkdtemp, mkdir, readFile, readdir, rm, writeFile } from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import test, { type TestContext } from "node:test";
import type { CacheJob, SearchResult } from "@wwpdw/shared";
import { FilesystemCacheStore } from "./filesystem.js";

function deferred() {
  let resolve!: () => void;
  const promise = new Promise<void>(accept => { resolve = accept; });
  return { promise, resolve };
}
function payload(value: number) {
  const box = (type: string, body = Buffer.alloc(0)) => {
    const result = Buffer.alloc(8 + body.length);
    result.writeUInt32BE(result.length, 0);
    result.write(type, 4, 4, "ascii");
    body.copy(result, 8);
    return result;
  };
  return Buffer.concat([box("ftyp", Buffer.from("isom")), box("moov"), box("mdat", Buffer.alloc(2048, value))]);
}
async function files(root: string): Promise<string[]> {
  const result: string[] = [];
  for (const entry of await readdir(root, { withFileTypes: true }).catch(() => [])) {
    const name = path.join(root, entry.name);
    if (entry.isDirectory()) result.push(...await files(name));
    else result.push(name);
  }
  return result.sort();
}
async function fixture(t: TestContext, builder?: (source: string, target: string) => Promise<void>) {
  const root = await mkdtemp(path.join(os.tmpdir(), "wwp-materialization-race-"));
  const previous = process.env.WWPDW_HLS_PLAYBACK_ENABLED;
  process.env.WWPDW_HLS_PLAYBACK_ENABLED = "false";
  const store = new FilesystemCacheStore(root, builder ? { hlsPlaybackBuilder: builder } : {});
  const pending: Promise<unknown>[] = [];
  const release: Array<() => void> = [];
  t.after(async () => {
    release.forEach(resolve => resolve());
    await Promise.allSettled(pending);
    store.close();
    if (previous === undefined) delete process.env.WWPDW_HLS_PLAYBACK_ENABLED;
    else process.env.WWPDW_HLS_PLAYBACK_ENABLED = previous;
    await rm(root, { recursive: true, force: true });
  });
  const result: SearchResult = { assetKey: "film", title: "Film", source: "test", sourceUrl: "https://source.example/media.mp4", durationLabel: "", summary: "", updatedAt: new Date().toISOString() };
  const initial = await store.ensureCache(result);
  const owner: CacheJob = { ...initial.job, status: "uploading", progress: 24 };
  await store.saveJob(owner);
  return { root, store, owner, pending, release };
}

test("two executions of the same attempt cannot remove the first published media when the slower download finishes", { timeout: 15000 }, async t => {
  const { root, store, owner, pending, release } = await fixture(t);
  const slowStarted = deferred(), finishSlow = deferred();
  release.push(finishSlow.resolve);
  const partials: string[] = [];
  const fastMedia = payload(2);
  const slowMedia = payload(1);
  Object.assign(store, {
    downloadToPartial: async (_job: CacheJob, _url: string, partial: string) => {
      partials.push(partial);
      const slow = partials.length === 1;
      const bytes = slow ? slowMedia : fastMedia;
      await writeFile(partial, bytes);
      if (slow) { slowStarted.resolve(); await finishSlow.promise; }
      return { bytes: bytes.length, expectedBytes: bytes.length, contentType: "video/mp4" };
    }
  });
  const slow = store.finalizeReadyAsset({ ...owner }).then(value => ({ value }), error => ({ error }));
  pending.push(slow);
  await slowStarted.promise;
  const fast = store.finalizeReadyAsset({ ...owner });
  pending.push(fast);
  const firstReady = await fast;
  await store.saveJob({ ...owner, status: "ready", progress: 100 });
  const before = await store.getMediaFile("film");
  assert.ok(before);
  assert.deepEqual(await readFile(before.absolutePath), fastMedia);
  finishSlow.resolve();
  await slow;
  const after = await store.getMediaFile("film");
  assert.ok(after, "a slower duplicate must not remove the published media file");
  assert.deepEqual(await readFile(after.absolutePath), fastMedia);
  assert.equal((await store.getAsset("film"))?.playbackUrl, firstReady.playbackUrl);
  assert.notEqual(partials[0], partials[1], "duplicate workers need independent staging files");
  assert.deepEqual(await files(path.join(root, "media")), [after.absolutePath]);
  assert.deepEqual(await files(path.join(root, "tmp")), [], "the losing execution must remove its own staging bytes and source identity");
});

test("the first ready publication wins while a same-attempt sibling is still building HLS, and losing output is removed", { timeout: 15000 }, async t => {
  const slowInspecting = deferred(), finishSlow = deferred();
  let builds = 0;
  const { root, store, owner, pending, release } = await fixture(t, async (_source, target) => {
    const slow = builds++ === 0;
    if (slow) { slowInspecting.resolve(); await finishSlow.promise; }
    await mkdir(target, { recursive: true });
    await writeFile(path.join(target, "index.m3u8"), '#EXTM3U\n#EXT-X-MAP:URI="init.mp4"\n#EXTINF:6,\nsegment-00000.m4s\n#EXT-X-ENDLIST\n');
    await writeFile(path.join(target, "init.mp4"), slow ? "slow init" : "fast init");
    await writeFile(path.join(target, "segment-00000.m4s"), slow ? "slow segment" : "fast segment");
  });
  release.push(finishSlow.resolve);
  let downloads = 0;
  const fastMedia = payload(2);
  Object.assign(store, {
    downloadToPartial: async (_job: CacheJob, _url: string, partial: string) => {
      const bytes = downloads++ === 0 ? payload(1) : fastMedia;
      await writeFile(partial, bytes);
      return { bytes: bytes.length, expectedBytes: bytes.length, contentType: "video/mp4" };
    }
  });
  const slow = store.finalizeReadyAsset({ ...owner }).then(value => ({ value }), error => ({ error }));
  pending.push(slow);
  await slowInspecting.promise;
  const fast = store.finalizeReadyAsset({ ...owner });
  pending.push(fast);
  const firstReady = await fast;
  const firstPublished = await store.getAsset("film");
  assert.equal(firstPublished?.playbackUrl, firstReady.playbackUrl);
  const firstMedia = await store.getMediaFile("film");
  assert.ok(firstMedia);
  assert.deepEqual(await readFile(firstMedia.absolutePath), fastMedia);
  const winnerDirectory = path.dirname(firstMedia.absolutePath);
  assert.equal(await readFile(path.join(winnerDirectory, "hls/init.mp4"), "utf8"), "fast init");
  finishSlow.resolve();
  await slow;
  const finalAsset = await store.getAsset("film");
  assert.deepEqual(finalAsset, firstPublished, "a second execution must not replace the first ready metadata");
  assert.deepEqual(await readFile(firstMedia.absolutePath), fastMedia);
  assert.equal(await readFile(path.join(winnerDirectory, "hls/init.mp4"), "utf8"), "fast init");
  assert.equal(await readFile(path.join(winnerDirectory, "hls/segment-00000.m4s"), "utf8"), "fast segment");
  const remaining = await files(path.join(root, "media"));
  assert.ok(remaining.length > 1);
  assert.ok(remaining.every(file => !path.relative(winnerDirectory, file).startsWith("..")), "losing media and HLS outputs must not remain as orphan files");
  assert.deepEqual(await files(path.join(root, "tmp")), []);
});

// Use the production Azure methods with real optimistic-concurrency semantics,
// while all rows and blob bytes remain in memory.
class EtagTable {
  readonly rows = new Map<string, { version: number; entity: Record<string, unknown> }>();
  beforeDelete?: () => Promise<void>;
  afterCreate?: (entity: Record<string, unknown>) => Promise<void>;
  private version = 0;
  async createEntity(entity: Record<string, unknown>) {
    const key = `${entity.partitionKey}|${entity.rowKey}`;
    if (this.rows.has(key)) throw Object.assign(new Error("Entity exists"), { statusCode: 409 });
    const response = await this.upsertEntity(entity);
    await this.afterCreate?.(entity);
    return response;
  }
  async updateEntity(entity: Record<string, unknown>, _mode: string, options?: { etag?: string }) {
    const value = this.rows.get(`${entity.partitionKey}|${entity.rowKey}`);
    if (!value) throw Object.assign(new Error("Missing entity"), { statusCode: 404 });
    if (options?.etag && options.etag !== "*" && options.etag !== String(value.version)) {
      throw Object.assign(new Error("ETag changed"), { statusCode: 412 });
    }
    return this.upsertEntity(entity);
  }
  async upsertEntity(entity: Record<string, unknown>) {
    const key = `${entity.partitionKey}|${entity.rowKey}`;
    this.rows.set(key, { version: ++this.version, entity: structuredClone(entity) });
    return { etag: String(this.version) };
  }
  async getEntity(partition: string, row: string) {
    const value = this.rows.get(`${partition}|${row}`);
    if (!value) throw Object.assign(new Error("Missing entity"), { statusCode: 404 });
    return { ...structuredClone(value.entity), etag: String(value.version) };
  }
  async deleteEntity(partition: string, row: string, options?: { etag?: string }) {
    const hook = this.beforeDelete;
    this.beforeDelete = undefined;
    await hook?.();
    const key = `${partition}|${row}`;
    const value = this.rows.get(key);
    if (!value) throw Object.assign(new Error("Missing entity"), { statusCode: 404 });
    if (options?.etag && options.etag !== "*" && options.etag !== String(value.version)) {
      throw Object.assign(new Error("ETag changed"), { statusCode: 412 });
    }
    this.rows.delete(key);
  }
  async *listEntities(options?: { queryOptions?: { filter?: string } }) {
    const partition = options?.queryOptions?.filter?.match(/PartitionKey eq '([^']+)'/)?.[1];
    const snapshot = [...this.rows.values()].filter(value => !partition || value.entity.partitionKey === partition)
      .sort((left, right) => String(left.entity.rowKey).localeCompare(String(right.entity.rowKey)))
      .map(value => ({ ...structuredClone(value.entity), etag: String(value.version) }));
    for (const entity of snapshot) yield entity;
  }
}
async function azureFixture() {
  const { AzureCacheStore } = await import("./azure.js");
  const assetTable = new EtagTable(), jobTable = new EtagTable();
  const blobs = new Map<string, string>([["old.mp4", "old media"], ["new.mp4", "new media"]]);
  let beforeBlobDelete: (() => Promise<void>) | undefined;
  let blobFailure: ((name: string) => Error | undefined) | undefined;
  const deletedBlobs: string[] = [];
  const newInstance = () => Object.assign(Object.create(AzureCacheStore.prototype), {
    ensureReady: async () => undefined,
    config: { containerName: "test" }, assetTable, jobTable, assetLookupCache: new Map(),
    containerClient: { deleteBlob: async (name: string) => {
      deletedBlobs.push(name);
      const hook = beforeBlobDelete;
      beforeBlobDelete = undefined;
      await hook?.();
      const failure = blobFailure?.(name);
      if (failure) throw failure;
      if (!blobs.has(name)) throw Object.assign(new Error("Blob is already absent"), { statusCode: 404 });
      blobs.delete(name);
    } }
  }) as InstanceType<typeof AzureCacheStore>;
  const store = newInstance();
  const oldDate = "2020-01-01T00:00:00.000Z";
  const oldJob: CacheJob = { id: "same-job", attemptId: "old-attempt", assetKey: "film", title: "Film", source: "test", status: "ready", progress: 100, message: "", createdAt: oldDate, updatedAt: oldDate };
  const oldAsset = { assetKey: "film", title: "Film", source: "test", status: "ready" as const, jobId: oldJob.id, attemptId: oldJob.attemptId, playbackUrl: "azure://test/old.mp4", cachedAt: oldDate, lastRequestedAt: oldDate };
  await store.saveJob(oldJob);
  await store.saveAsset(oldAsset);
  return {
    store, newInstance, oldJob, oldAsset, assetTable, jobTable, blobs, deletedBlobs,
    setBeforeBlobDelete: (hook: () => Promise<void>) => { beforeBlobDelete = hook; },
    setBlobFailure: (hook: (name: string) => Error | undefined) => { blobFailure = hook; }
  };
}

for (const mode of ["cleanup", "explicit delete"] as const) {
  test(`Azure ${mode} cannot delete a new same-id attempt created while the old blob deletion is pending`, async () => {
    const { store, oldJob, oldAsset, blobs, setBeforeBlobDelete } = await azureFixture();
    const nextJob = { ...oldJob, attemptId: "new-attempt", status: "queued" as const, updatedAt: new Date().toISOString() };
    const nextAsset = { ...oldAsset, attemptId: nextJob.attemptId, status: "ready" as const, playbackUrl: "azure://test/new.mp4", cachedAt: new Date().toISOString() };
    let replaced = false;
    setBeforeBlobDelete(async () => {
      replaced = true;
      await store.saveJob(nextJob);
      await store.saveAsset(nextAsset);
    });
    if (mode === "cleanup") await store.cleanupExpired();
    else await store.deleteCacheEntry({ assetKey: oldAsset.assetKey });
    assert.equal(replaced, true, "the fixture must exercise an actual pending old blob deletion");
    assert.deepEqual(await store.getAsset("film", { fresh: true }), nextAsset);
    assert.deepEqual(await store.getJob(oldJob.id), nextJob);
    assert.equal(blobs.get("new.mp4"), "new media");
  });
}

test("Azure cleanup that loses its asset ETag to playback touch preserves the still-referenced media and job", async () => {
  const { store, oldJob, oldAsset, assetTable, blobs } = await azureFixture();
  const touched = { ...oldAsset, lastPlayedAt: new Date().toISOString() };
  let playbackTouch = false;
  assetTable.beforeDelete = async () => {
    playbackTouch = true;
    await store.saveAsset(touched);
  };
  await store.cleanupExpired();
  assert.equal(playbackTouch, true, "the playback touch must race the attempted asset CAS delete");
  assert.deepEqual(await store.getAsset("film", { fresh: true }), touched);
  assert.deepEqual(await store.getJob(oldJob.id), oldJob);
  assert.equal(blobs.get("old.mp4"), "old media", "a CAS conflict must be resolved before deleting referenced blob bytes");
  assert.equal([...assetTable.rows.values()].filter(value => value.entity.partitionKey === "cleanup").length, 0,
    "a losing asset CAS must cancel its durable deletion intent");
});

test("Azure deleting only an old job fences a same-id retry before the fallback job delete", async () => {
  const { store, oldJob, oldAsset, jobTable, blobs } = await azureFixture();
  const currentAsset = { ...oldAsset, jobId: "other-job", attemptId: "other-attempt", playbackUrl: "azure://test/new.mp4", cachedAt: new Date().toISOString() };
  await store.saveAsset(currentAsset);
  const retriedJob = { ...oldJob, attemptId: "retried-same-id", status: "queued" as const, updatedAt: new Date().toISOString() };
  let retried = false;
  jobTable.beforeDelete = async () => {
    retried = true;
    await store.saveJob(retriedJob);
  };
  const deleted = await store.deleteCacheEntry({ jobId: oldJob.id });
  assert.equal(retried, true, "a retry must replace the old job between its read and CAS delete");
  assert.equal(deleted.deletedAsset, false);
  assert.equal(deleted.deletedJob, false);
  assert.equal(deleted.deletedBlob, false);
  assert.deepEqual(await store.getJob(oldJob.id), retriedJob);
  assert.deepEqual(await store.getAsset("film", { fresh: true }), currentAsset);
  assert.equal(blobs.get("new.mp4"), "new media");
});

function deletionIntents(table: EtagTable) {
  return [...table.rows.values()].filter(value => value.entity.partitionKey === "cleanup");
}
for (const alreadyAbsent of [false, true]) {
  test(`Azure failed blob deletion survives a new store instance and ${alreadyAbsent ? "an already-absent blob is idempotent" : "the next cleanup retries its durable intent"}`, async () => {
    const { store, newInstance, oldJob, assetTable, blobs, deletedBlobs, setBeforeBlobDelete } = await azureFixture();
    setBeforeBlobDelete(async () => { throw new Error("Temporary blob deletion outage"); });
    const failed = await store.deleteCacheEntry({ assetKey: "film" });
    assert.equal(failed.deletedAsset, true);
    assert.equal(failed.deletedBlob, false);
    assert.ok(failed.errors.some(error => error.includes("old.mp4")));
    assert.equal(await store.getAsset("film", { fresh: true }), undefined);
    assert.equal(blobs.get("old.mp4"), "old media");
    assert.ok(await store.getJob(oldJob.id), "a failed blob delete must retain the captured old job");
    const pendingIntents = deletionIntents(assetTable).length;
    if (alreadyAbsent) blobs.delete("old.mp4");
    const recovered = newInstance();
    await recovered.cleanupExpired();
    assert.equal(blobs.has("old.mp4"), false);
    assert.equal(await recovered.getJob(oldJob.id), undefined);
    assert.equal(pendingIntents, 1, "the old blob reference must survive even after asset metadata was removed");
    assert.equal(deletionIntents(assetTable).length, 0);
    assert.equal(blobs.get("new.mp4"), "new media");
    const deleteCount = deletedBlobs.length;
    await newInstance().cleanupExpired();
    assert.equal(deletedBlobs.length, deleteCount, "completed intent recovery must be idempotent");
  });
}

test("Azure pending deletion intent removes only old bytes when a new attempt owns the asset and same job id", async () => {
  const { store, newInstance, oldJob, oldAsset, assetTable, blobs, setBeforeBlobDelete } = await azureFixture();
  setBeforeBlobDelete(async () => { throw new Error("Temporary blob deletion outage"); });
  await store.deleteCacheEntry({ assetKey: "film" });
  const pendingIntents = deletionIntents(assetTable).length;
  const nextJob = { ...oldJob, attemptId: "new-attempt", status: "ready" as const, updatedAt: new Date().toISOString() };
  const nextAsset = { ...oldAsset, attemptId: nextJob.attemptId, playbackUrl: "azure://test/new.mp4", cachedAt: new Date().toISOString() };
  await store.saveJob(nextJob);
  await store.saveAsset(nextAsset);
  const recovered = newInstance();
  await recovered.cleanupExpired();
  assert.deepEqual(await recovered.getAsset("film", { fresh: true }), nextAsset);
  assert.deepEqual(await recovered.getJob(oldJob.id), nextJob);
  assert.equal(blobs.get("new.mp4"), "new media");
  assert.equal(blobs.has("old.mp4"), false);
  assert.equal(pendingIntents, 1);
  assert.equal(deletionIntents(assetTable).length, 0);
});

test("Azure deletion intent recovery protects media now referenced by a newer owner", async () => {
  const { store, newInstance, oldJob, oldAsset, blobs, deletedBlobs, setBeforeBlobDelete } = await azureFixture();
  setBeforeBlobDelete(async () => { throw new Error("Temporary blob deletion outage"); });
  await store.deleteCacheEntry({ assetKey: "film" });
  const nextJob = { ...oldJob, id: "new-owner", attemptId: "new-attempt", updatedAt: new Date().toISOString() };
  const referenced = { ...oldAsset, jobId: nextJob.id, attemptId: nextJob.attemptId, cachedAt: new Date().toISOString() };
  await store.saveJob(nextJob);
  await store.saveAsset(referenced);
  const recovered = newInstance();
  await recovered.cleanupExpired();
  assert.deepEqual(await recovered.getAsset("film", { fresh: true }), referenced);
  assert.deepEqual(await recovered.getJob(nextJob.id), nextJob);
  assert.equal(blobs.get("old.mp4"), "old media");
  assert.deepEqual(deletedBlobs, ["old.mp4"], "recovery must not delete a blob now referenced by a live owner");
});

test("Azure cleanup completes a fresh admin deletion after its intent committed but before the asset CAS was sent", async () => {
  const { store, newInstance, oldJob, oldAsset, assetTable, blobs } = await azureFixture();
  const fresh = { ...oldAsset, cachedAt: new Date().toISOString(), lastPlayedAt: new Date().toISOString() };
  await store.saveAsset(fresh);
  let intentCommitted = false;
  assetTable.afterCreate = async entity => {
    if (entity.partitionKey === "cleanup") {
      intentCommitted = true;
      throw new Error("Simulated stopped process after the durable intent committed");
    }
  };
  await store.deleteCacheEntry({ assetKey: "film" }).catch(() => undefined);
  assetTable.afterCreate = undefined;
  assert.equal(intentCommitted, true);
  assert.deepEqual(await store.getAsset("film", { fresh: true }), fresh);
  assert.equal(blobs.get("old.mp4"), "old media");
  for (let count = 0; count < 3; count++) await newInstance().cleanupExpired();
  assert.equal(blobs.has("old.mp4"), false, "recovery must honor an admin deletion even though the original asset is still fresh");
  assert.equal(await store.getAsset("film", { fresh: true }), undefined);
  assert.equal(await store.getJob(oldJob.id), undefined);
  assert.equal(deletionIntents(assetTable).length, 0);
});

for (const status of [404, 412]) {
  test(`Azure retains deletion recovery after the real TableClient retries a committed asset DELETE and receives ${status}`, async () => {
    const { TableClient, AzureNamedKeyCredential } = await import("@azure/data-tables");
    const { RestError, createHttpHeaders } = await import("@azure/core-rest-pipeline");
    const { store, newInstance, oldJob, oldAsset, assetTable, blobs } = await azureFixture();
    const nextJob = { ...oldJob, attemptId: "new-attempt", updatedAt: new Date().toISOString() };
    const nextAsset = { ...oldAsset, attemptId: nextJob.attemptId, playbackUrl: "azure://test/new.mp4", cachedAt: new Date().toISOString() };
    let sends = 0;
    const client = new TableClient("https://mock.table.core.windows.net", "assets", new AzureNamedKeyCredential("mock", Buffer.alloc(32).toString("base64")), {
      retryOptions: { maxRetries: 1, retryDelayInMs: 1, maxRetryDelayInMs: 1 },
      httpClient: { sendRequest: async request => {
        sends++;
        if (sends === 1) {
          for (const key of assetTable.rows.keys()) if (key.startsWith("asset|")) assetTable.rows.delete(key);
          if (status === 412) {
            await store.saveJob(nextJob);
            await store.saveAsset(nextAsset);
          }
          throw new RestError("The DELETE committed before its response was lost", { code: "ECONNRESET", request });
        }
        return {
          request, status, headers: createHttpHeaders({ "content-type": "application/json" }),
          bodyAsText: JSON.stringify({ "odata.error": { code: status === 404 ? "ResourceNotFound" : "UpdateConditionNotSatisfied", message: { lang: "en-US", value: status === 404 ? "The specified resource does not exist." : "The update condition was not satisfied." } } })
        };
      } }
    });
    const deleteEntity = assetTable.deleteEntity.bind(assetTable);
    assetTable.deleteEntity = async (partition, row, options) => {
      if (partition === "asset") { await client.deleteEntity(partition, row, options); return; }
      return deleteEntity(partition, row, options);
    };
    await store.deleteCacheEntry({ assetKey: "film" });
    assert.equal(sends, 2, "the fixture must exercise the Azure SDK retry pipeline");
    if (status === 404) assert.equal(await store.getAsset("film", { fresh: true }), undefined);
    await newInstance().cleanupExpired();
    assert.equal(blobs.has("old.mp4"), false, "an SDK retry result must not erase the only remaining old-blob reference");
    if (status === 404) assert.equal(await store.getJob(oldJob.id), undefined);
    else {
      assert.deepEqual(await store.getAsset("film", { fresh: true }), nextAsset);
      assert.deepEqual(await store.getJob(oldJob.id), nextJob);
      assert.equal(blobs.get("new.mp4"), "new media");
    }
    assert.equal(deletionIntents(assetTable).length, 0);
  });
}

for (const malformed of [false, true]) {
  test(`Azure bounded cleanup recovery does not starve a recoverable ninth intent behind eight ${malformed ? "malformed" : "permanently failing"} intents`, async () => {
    const { store, newInstance, oldJob, oldAsset, assetTable, blobs, setBlobFailure } = await azureFixture();
    await store.deleteCacheEntry({ assetKey: "film" });
    setBlobFailure(() => new Error("Initial blob storage outage"));
    for (let index = 0; index < 9; index++) {
      const name = `pending-${index}.mp4`;
      const owner = { ...oldJob, id: `job-${index}`, assetKey: `film-${index}`, attemptId: `attempt-${index}` };
      blobs.set(name, `media ${index}`);
      await store.saveJob(owner);
      await store.saveAsset({ ...oldAsset, assetKey: owner.assetKey, jobId: owner.id, attemptId: owner.attemptId, playbackUrl: `azure://test/${name}`, cachedAt: new Date().toISOString() });
      await store.deleteCacheEntry({ assetKey: owner.assetKey });
    }
    const queued = deletionIntents(assetTable).map(value => value.entity)
      .sort((left, right) => String(left.rowKey).localeCompare(String(right.rowKey)));
    assert.equal(queued.length, 9);
    const ninth = JSON.parse(String(queued[8].payload)).asset as { assetKey: string; jobId: string; playbackUrl: string };
    const recoverable = ninth.playbackUrl.slice("azure://test/".length);
    if (malformed) {
      for (const entity of queued.slice(0, 8)) await assetTable.upsertEntity({ ...entity, payload: "{invalid JSON" });
    }
    setBlobFailure(name => name === recoverable ? undefined : new Error("Permanently blocked old blob"));
    for (let round = 0; round < 4; round++) await newInstance().cleanupExpired();
    assert.equal(blobs.has(recoverable), false, "a bounded recovery batch must eventually reach later eligible intents");
    assert.equal(await store.getJob(ninth.jobId), undefined);
    assert.equal(deletionIntents(assetTable).length, 8, "failed recoveries must remain durable while later work advances");
    for (const value of queued.slice(0, 8)) {
      const pending = JSON.parse(String(value.payload)).asset as { playbackUrl: string };
      assert.ok(blobs.has(pending.playbackUrl.slice("azure://test/".length)));
    }
  });
}

test("Azure deletion finishes the captured same-attempt job after a metadata-only touch changes its ETag", async () => {
  const { store, oldJob, assetTable, blobs, setBeforeBlobDelete } = await azureFixture();
  let touched = false;
  setBeforeBlobDelete(async () => {
    touched = await store.saveJobForAttempt({ ...oldJob, updatedAt: new Date().toISOString() });
  });
  await store.deleteCacheEntry({ assetKey: "film" });
  assert.equal(touched, true);
  assert.equal(blobs.has("old.mp4"), false);
  assert.equal(await store.getJob(oldJob.id), undefined, "metadata-only changes must not strand the exact old attempt's job");
  assert.equal(deletionIntents(assetTable).length, 0);
});

test("Azure repeated metadata ETag conflicts preserve a retryable intent and a later instance completes it", async () => {
  const { store, newInstance, oldJob, assetTable, jobTable, blobs } = await azureFixture();
  let touches = 0;
  const touch = async () => {
    touches++;
    await store.saveJobForAttempt({ ...oldJob, updatedAt: new Date(Date.now() + touches).toISOString() });
    if (touches < 2) jobTable.beforeDelete = touch;
  };
  jobTable.beforeDelete = touch;
  await store.deleteCacheEntry({ assetKey: "film" });
  assert.equal(blobs.has("old.mp4"), false);
  assert.ok(await store.getJob(oldJob.id));
  assert.equal(deletionIntents(assetTable).length, 1, "an unresolved same-attempt job cleanup must retain its durable intent");
  assert.equal(touches, 2, "the fixture must race both bounded job deletion attempts");
  await newInstance().cleanupExpired();
  assert.equal(await store.getJob(oldJob.id), undefined);
  assert.equal(deletionIntents(assetTable).length, 0);
});
