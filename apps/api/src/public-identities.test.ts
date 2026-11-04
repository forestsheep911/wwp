import assert from "node:assert/strict";
import test from "node:test";
import { mkdtemp, readFile, rm } from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import { PublicIdentityStore } from "./public-identities.js";
import { PublicIdentityConflict, type PublicIdentityRegistry, type PublicIdentityStorage } from "@wwpdw/cache-store";
test("durable IDs survive rename, restart, merge, empty index and concurrent sync", async (context) => {
 const dir = await mkdtemp(path.join(os.tmpdir(), "wwp-identity-")); const filename = path.join(dir,"ids.json");
 context.after(() => rm(dir, { recursive: true, force: true }));
 const store = new PublicIdentityStore(filename);
 const first = await store.sync([{kind:"work",key:"source-a",title:"同名"},{kind:"work",key:"source-b",title:"同名"}]);
 assert.notEqual(first[0].id,first[1].id);
 const next = await new PublicIdentityStore(filename).sync([{kind:"work",key:"source-new",aliases:["source-a"],title:"新名称 / ?"}]);
 assert.equal(next[0].id,first[0].id); assert.ok(next[0].path.includes(first[0].id));
 const merged = await new PublicIdentityStore(filename).sync([{kind:"work",key:"source-new",aliases:["source-a","source-b"],title:"合并"}]);
 assert.ok([merged[0].id,...merged[0].aliases].includes(first[0].id)); assert.ok([merged[0].id,...merged[0].aliases].includes(first[1].id));
 const reloaded = new PublicIdentityStore(filename); await reloaded.sync([]);
 const again=await reloaded.sync([{kind:"work",key:"source-new",title:"合并"}]); assert.equal(again[0].id,merged[0].id);
 await Promise.all([reloaded.sync([{kind:"person",key:"a",title:"人物"}]),reloaded.sync([{kind:"video",key:"v",title:"视频"}])]);
 const saved=JSON.parse(await readFile(filename,"utf8")); assert.equal(saved.entries.length,3); assert.ok(await readFile(`${filename}.bak`,"utf8"));
});

class SharedStorage implements PublicIdentityStorage {
  value?: PublicIdentityRegistry;
  revision = 0;
  conflicts = 0;
  failRead = false;
  loseWriteResponse = false;
  async read() {
    if (this.failRead) throw new Error("storage unavailable");
    return this.value ? { value: structuredClone(this.value), etag: String(this.revision) } : undefined;
  }
  async write(value: PublicIdentityRegistry, etag?: string) {
    if (etag !== (this.value ? String(this.revision) : undefined)) {
      this.conflicts++;
      throw new PublicIdentityConflict();
    }
    this.value = structuredClone(value);
    this.revision++;
    if (this.loseWriteResponse) { this.loseWriteResponse = false; throw new Error("connection reset after acceptance"); }
  }
}

test("retired People identities survive a film-only API revision and reactivation", async () => {
  const storage = new SharedStorage();
  const work = { kind: "work" as const, key: "film", title: "Film" };
  const video = { kind: "video" as const, key: "video", title: "Film" };
  const person = { kind: "person" as const, key: "person", title: "Person" };
  const original = await new PublicIdentityStore("unused.json", storage).sync([work, video, person]);
  const stored = structuredClone(storage.value);
  const revision = storage.revision;
  const filmOnly = await new PublicIdentityStore("unused.json", storage).sync([work, video]);
  assert.deepEqual(filmOnly, original.slice(0, 2));
  assert.deepEqual(storage.value, stored);
  assert.equal(storage.revision, revision);
  const restored = await new PublicIdentityStore("unused.json", storage).sync([work, video, person]);
  assert.deepEqual(restored, original);
});

test("cloud replicas on separate disks share IDs and merge simultaneous additions", async context => {
  const dir = await mkdtemp(path.join(os.tmpdir(), "wwp-identity-cloud-"));
  context.after(() => rm(dir, { recursive: true, force: true }));
  const storage = new SharedStorage();
  const a = new PublicIdentityStore(path.join(dir, "replica-a.json"), storage);
  const b = new PublicIdentityStore(path.join(dir, "replica-b.json"), storage);
  const candidate = { kind: "person" as const, key: "sydney", title: "Sydney Sweeney" };
  const [first, second] = await Promise.all([a.sync([candidate]), b.sync([candidate])]);
  assert.equal(first[0].id, second[0].id);
  assert.ok(storage.conflicts > 0, "must exercise the optimistic-write race");
  await Promise.all([
    a.sync([{ kind: "work", key: "work-a", title: "同名" }]),
    b.sync([{ kind: "work", key: "work-b", title: "同名" }])
  ]);
  assert.equal(storage.value?.entries.length, 3);
  const restarted = new PublicIdentityStore(path.join(dir, "fresh-container.json"), storage);
  const renamed = await restarted.sync([{ ...candidate, title: "西德妮·斯威尼" }]);
  assert.equal(renamed[0].id, first[0].id);
  const again = await a.sync([candidate]);
  assert.equal(again[0].id, first[0].id);
  assert.equal(storage.value?.entries.length, 3);
});

test("cloud migration retains all existing file IDs, including temporarily absent entries", async context => {
  const dir = await mkdtemp(path.join(os.tmpdir(), "wwp-identity-seed-"));
  context.after(() => rm(dir, { recursive: true, force: true }));
  const file = path.join(dir, "registry.json");
  const candidates = [{ kind: "work" as const, key: "a", title: "A" }, { kind: "work" as const, key: "b", title: "B" }];
  const existing = await new PublicIdentityStore(file).sync(candidates);
  const storage = new SharedStorage();
  const migrated = await new PublicIdentityStore(file, storage).sync([candidates[0]]);
  assert.equal(migrated[0].id, existing[0].id);
  assert.equal(storage.value?.entries.length, 2);
  const returned = await new PublicIdentityStore(path.join(dir, "new.json"), storage).sync([candidates[1]]);
  assert.equal(returned[0].id, existing[1].id);
});

test("storage outage never falls back to newly generated IDs or caches a failed write", async context => {
  const dir = await mkdtemp(path.join(os.tmpdir(), "wwp-identity-outage-"));
  context.after(() => rm(dir, { recursive: true, force: true }));
  const storage = new SharedStorage();
  const reader = new PublicIdentityStore(path.join(dir, "ids.json"), storage);
  const candidate = { kind: "video" as const, key: "video", title: "Video" };
  storage.failRead = true;
  await assert.rejects(reader.sync([candidate]), /storage unavailable/);
  assert.equal(storage.revision, 0);
  storage.failRead = false;
  storage.loseWriteResponse = true;
  await assert.rejects(reader.sync([candidate]), /connection reset/);
  const acceptedId = storage.value?.entries[0].id;
  assert.equal((await reader.sync([candidate]))[0].id, acceptedId);
  assert.equal(storage.value?.entries.length, 1);
});

test("corrupt shared registries stop instead of resetting or overwriting IDs", async context => {
  const dir = await mkdtemp(path.join(os.tmpdir(), "wwp-identity-corrupt-"));
  context.after(() => rm(dir, { recursive: true, force: true }));
  const storage = new SharedStorage();
  const reader = new PublicIdentityStore(path.join(dir, "ids.json"), storage);
  const candidate = { kind: "person" as const, key: "one", title: "One" };
  const first = await reader.sync([candidate]);
  storage.value!.entries.push({ ...first[0], key: "two", id: "p_other", aliases: [candidate.key] });
  const revision = storage.revision;
  await assert.rejects(reader.sync([candidate]), /Conflicting public identity/);
  assert.equal(storage.revision, revision);
});
