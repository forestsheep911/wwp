import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { mkdtemp, readFile, readdir, rm } from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import { applySessionBatch } from "./session-table-fixture.js";
import type { TableClient, TableTransaction } from "@azure/data-tables";

import { createSessionStore } from "./session-store.js";

const member = { role: "member" as const, memberId: "member-1", memberName: "Family" };
const sdkFailure = (statusCode: number) => Object.assign(new Error(`Table status ${statusCode}`), { statusCode });
const gate = () => {
  let resolve!: () => void;
  return { promise: new Promise<void>((done) => { resolve = done; }), release: () => resolve() };
};

class VersionedTable {
  async submitTransaction(actions: TableTransaction["actions"]) {
    applySessionBatch(this.records, actions, false);
  }
  records = new Map<string, Record<string, unknown>>();
  updateAttempts = 0;
  beforeUpdate?: () => Promise<void>;
  async createEntity(entity: Record<string, unknown>) {
    const id = String(entity.rowKey);
    if (this.records.has(id)) throw sdkFailure(409);
    this.records.set(id, { ...entity, etag: "1" });
  }
  async getEntity(_partition: string, id: string) {
    const record = this.records.get(id);
    if (!record) throw sdkFailure(404);
    return structuredClone(record);
  }
  async updateEntity(entity: Record<string, unknown>, mode: string, options: { etag: string }) {
    this.updateAttempts += 1;
    assert.equal(mode, "Replace");
    assert.ok(options.etag && options.etag !== "*", "writes must require an explicit stored ETag");
    await this.beforeUpdate?.();
    const current = this.records.get(String(entity.rowKey));
    if (!current) throw sdkFailure(404);
    if (current.etag !== options.etag) throw sdkFailure(412);
    this.records.set(String(entity.rowKey), { ...entity, etag: String(Number(current.etag) + 1) });
  }
  async *listEntities() { for (const row of this.records.values()) yield structuredClone(row); }
}

const azureStore = (table: VersionedTable) => createSessionStore({ backend: "azure", tableClient: table as unknown as TableClient });
function ageLastSeen(table: VersionedTable, id: string) {
  const row = table.records.get(id)!;
  const record = JSON.parse(String(row.payload));
  record.lastSeenAt = new Date(Date.now() - 2 * 60_000).toISOString();
  row.payload = JSON.stringify(record);
}


test("a stale Azure authentication write cannot restore a revoked session across instances", async () => {
  const table = new VersionedTable();
  const firstInstance = azureStore(table);
  const secondInstance = azureStore(table);
  const issued = await firstInstance.create(member);
  ageLastSeen(table, issued.id);
  const authenticationReachedWrite = gate();
  const releaseAuthentication = gate();
  let pause = true;
  table.beforeUpdate = async () => {
    if (!pause) return;
    pause = false;
    authenticationReachedWrite.release();
    await releaseAuthentication.promise;
  };

  const pending = firstInstance.authenticate(issued.cookieValue);
  await authenticationReachedWrite.promise;
  assert.equal(await secondInstance.revoke(issued.id, "logout"), true);
  releaseAuthentication.release();
  assert.equal(await pending, undefined);
  assert.equal(await firstInstance.authenticate(issued.cookieValue), undefined);
  const stored = JSON.parse(String(table.records.get(issued.id)?.payload));
  assert.equal(stored.revokedReason, "logout");
  assert.ok(stored.revokedAt);
});

test("Azure revocation retries against a newer authenticated record", async () => {
  const table = new VersionedTable();
  const firstInstance = azureStore(table);
  const secondInstance = azureStore(table);
  const issued = await firstInstance.create(member);
  ageLastSeen(table, issued.id);
  const revocationReachedWrite = gate();
  const releaseRevocation = gate();
  let pause = true;
  table.beforeUpdate = async () => {
    if (!pause) return;
    pause = false;
    revocationReachedWrite.release();
    await releaseRevocation.promise;
  };

  const pending = firstInstance.revoke(issued.id, "logout_all");
  await revocationReachedWrite.promise;
  assert.ok(await secondInstance.authenticate(issued.cookieValue));
  releaseRevocation.release();
  assert.equal(await pending, true);
  assert.equal(await firstInstance.authenticate(issued.cookieValue), undefined);
  assert.equal(table.updateAttempts, 3);
});

test("Azure authentication fails closed after bounded conflicts and never ignores storage failures", async () => {
  const table = new VersionedTable();
  const sessions = azureStore(table);
  const issued = await sessions.create(member);
  ageLastSeen(table, issued.id);
  table.beforeUpdate = async () => { throw sdkFailure(412); };
  await assert.rejects(sessions.authenticate(issued.cookieValue), (error: unknown) => (error as { statusCode?: number }).statusCode === 412);
  assert.equal(table.updateAttempts, 8);

  const outage = new Error("storage unavailable");
  table.beforeUpdate = async () => { throw outage; };
  await assert.rejects(sessions.revoke(issued.id), (error: unknown) => error === outage);
  assert.equal(table.updateAttempts, 9);
});

test("Azure never uses wildcard updates when a concurrency token is absent", async () => {
  const table = new VersionedTable();
  const sessions = azureStore(table);
  const issued = await sessions.create(member);
  ageLastSeen(table, issued.id);
  delete table.records.get(issued.id)!.etag;
  await assert.rejects(sessions.authenticate(issued.cookieValue), /concurrency token/);
  assert.equal(table.updateAttempts, 0);
});

test("local authentication and revocation read and write under the same cross-instance lock", async (t) => {
  const dir = await mkdtemp(path.join(os.tmpdir(), "wwp-local-session-race-"));
  t.after(() => rm(dir, { recursive: true, force: true }));
  let now = new Date();
  const firstInstance = createSessionStore({ backend: "local", localDataDir: dir, now: () => now });
  const secondInstance = createSessionStore({ backend: "local", localDataDir: dir, now: () => now });
  const issued = await firstInstance.create(member);
  now = new Date(now.getTime() + 2 * 60_000);
  const authenticationRead = gate();
  const releaseAuthentication = gate();
  const localReader = firstInstance as unknown as { readLocal(): Promise<unknown> };
  const readLocal = localReader.readLocal.bind(firstInstance);
  let pause = true;
  localReader.readLocal = async () => {
    const state = await readLocal();
    if (pause) {
      pause = false;
      authenticationRead.release();
      await releaseAuthentication.promise;
    }
    return state;
  };

  const pendingAuthentication = firstInstance.authenticate(issued.cookieValue);
  await authenticationRead.promise;
  const pendingRevocation = secondInstance.revoke(issued.id, "logout");
  releaseAuthentication.release();
  assert.ok(await pendingAuthentication, "authentication holding the lock precedes revocation");
  assert.equal(await pendingRevocation, true);
  assert.equal(await firstInstance.authenticate(issued.cookieValue), undefined);
  assert.equal(await secondInstance.authenticate(issued.cookieValue), undefined);
  assert.deepEqual((await readdir(dir)).filter((name) => name.endsWith(".lock") || name.endsWith(".tmp")), []);
});

test("separate local processes preserve all concurrently created session records", { timeout: 15_000 }, async (t) => {
  const dir = await mkdtemp(path.join(os.tmpdir(), "wwp-local-session-process-"));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const moduleUrl = new URL("./session-store.ts", import.meta.url).href;
  const script = `
    import { createSessionStore } from ${JSON.stringify(moduleUrl)};
    const store = createSessionStore({ backend: "local", localDataDir: ${JSON.stringify(dir)} });
    await Promise.all(Array.from({length: 20}, () => store.create({role:"member",memberId:"isolated",memberName:"test"}, {}, undefined, { installation:"same-browser", device:"Browser" })));
  `;
  async function childRun() {
    const child = spawn(process.execPath, ["--import", "tsx", "--input-type=module", "--eval", script], { stdio: ["ignore", "ignore", "pipe"] });
    t.after(() => { if (child.exitCode === null) child.kill(); });
    let stderr = "";
    child.stderr.on("data", (chunk) => { stderr += chunk; });
    await new Promise<void>((resolve, reject) => {
      child.once("error", reject);
      child.once("close", (status) => status === 0 ? resolve() : reject(new Error(`Isolated session writer exited ${status}: ${stderr}`)));
    });
  }
  await Promise.all([childRun(), childRun()]);
  const state = JSON.parse(await readFile(path.join(dir, "session-state.json"), "utf8"));
  assert.equal(Object.keys(state.sessions).length, 40);
  assert.deepEqual((await readdir(dir)).filter((name) => name.endsWith(".lock") || name.endsWith(".tmp")), []);
});

test("malformed session IDs and secrets are rejected before any storage access", async () => {
  const table = new VersionedTable();
  table.getEntity = async () => assert.fail("malformed session tokens must not query storage");
  const sessions = azureStore(table);
  const id = "9fd1e355-3e91-47b2-96d9-aec82a71010e";
  const secret = "a".repeat(43);
  for (const cookie of [
    undefined, "", "__proto__.x", `constructor.${secret}`, `toString.${secret}`,
    `invalid/rowkey.${secret}`, `invalid#rowkey.${secret}`, `invalid?rowkey.${secret}`,
    `${id}.`, `${id}.${"a".repeat(42)}`, `${id}.${"a".repeat(44)}`,
    `${id}.${"/".repeat(43)}`, `${id}.${secret}.extra`
  ]) {
    assert.equal(await sessions.authenticate(cookie), undefined);
  }
  assert.equal(await sessions.revoke("__proto__"), false);
  assert.equal(await sessions.revoke("invalid/rowkey"), false);
});

test("forty concurrent authentications on one Azure session do not exhaust conflict retries", async () => {
  const table = new VersionedTable();
  const first = azureStore(table);
  const second = azureStore(table);
  const issued = await first.create(member);
  ageLastSeen(table, issued.id);
  const results = await Promise.all(Array.from({ length: 40 }, (_, index) => (index % 2 ? first : second).authenticate(issued.cookieValue)));
  assert.equal(results.filter(Boolean).length, 40);
  assert.ok(table.updateAttempts <= 40);
  const writesAfterBurst = table.updateAttempts;
  assert.ok(await first.authenticate(issued.cookieValue));
  assert.equal(table.updateAttempts, writesAfterBurst, "fresh last-seen data must not be rewritten on each request");
  await second.revoke(issued.id, "logout");
  assert.equal(await first.authenticate(issued.cookieValue), undefined, "throttled writes must still read current revocation state");
});

test("a failed local write releases the lock and leaves the mutation queue usable", async (t) => {
  const dir = await mkdtemp(path.join(os.tmpdir(), "wwp-local-session-failure-"));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const sessions = createSessionStore({ backend: "local", localDataDir: dir });
  const localWriter = sessions as unknown as { writeLocal(state: unknown): Promise<void> };
  const writeLocal = localWriter.writeLocal.bind(sessions);
  let fail = true;
  localWriter.writeLocal = async (state) => {
    if (fail) { fail = false; throw new Error("isolated write failure"); }
    return writeLocal(state);
  };
  await assert.rejects(sessions.create(member), /isolated write failure/);
  assert.deepEqual((await readdir(dir)).filter((name) => name.endsWith(".lock") || name.endsWith(".tmp")), []);
  const issued = await sessions.create(member);
  assert.ok(await sessions.authenticate(issued.cookieValue));
});
