import { DeviceLimitError } from "./login-devices.js";
import assert from "node:assert/strict";
import { createHash, randomUUID } from "node:crypto";
import { mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import test, { type TestContext } from "node:test";
import { applySessionBatch } from "./session-table-fixture.js";
import type { TableClient, TableTransaction } from "@azure/data-tables";
import { createSessionStore, SessionGenerationChangedError, type SessionRecord } from "./session-store.js";

const member = { role: "member" as const, memberId: "isolated-member", memberName: "Family" };
const failure = (statusCode: number) => Object.assign(new Error(`Table status ${statusCode}`), { statusCode });
const gate = () => { let release!: () => void; return { promise: new Promise<void>((done) => { release = done; }), release: () => release() }; };

class VersionedTable {
  async submitTransaction(actions: TableTransaction["actions"]) {
    await this.beforeCreate?.(actions[actions.length - 1][1]);
    applySessionBatch(this.records, actions);
  }
  records = new Map<string, Record<string, unknown>>();
  beforeCreate?: (entity: Record<string, unknown>) => Promise<void>;
  beforeUpdate?: (entity: Record<string, unknown>) => Promise<void>;
  async createEntity(entity: Record<string, unknown>) {
    await this.beforeCreate?.(entity);
    const key = `${entity.partitionKey}/${entity.rowKey}`;
    if (this.records.has(key)) throw failure(409);
    this.records.set(key, { ...entity, etag: "1" });
  }
  async getEntity(partition: string, id: string) {
    const record = this.records.get(`${partition}/${id}`);
    if (!record) throw failure(404);
    return structuredClone(record);
  }
  async updateEntity(entity: Record<string, unknown>, mode: string, options: { etag: string }) {
    assert.equal(mode, "Replace");
    assert.ok(options.etag && options.etag !== "*");
    await this.beforeUpdate?.(entity);
    const key = `${entity.partitionKey}/${entity.rowKey}`;
    const previous = this.records.get(key);
    if (!previous) throw failure(404);
    if (previous.etag !== options.etag) throw failure(412);
    this.records.set(key, { ...entity, etag: String(Number(previous.etag) + 1) });
  }
  async *listEntities(options: { queryOptions: { filter: string } }) {
    const partition = options.queryOptions.filter.match(/PartitionKey eq '([^']+)'/)?.[1];
    for (const record of this.records.values()) if (record.partitionKey === partition) yield structuredClone(record);
  }
}

async function fixture(t: TestContext, backend: "local" | "azure") {
  const dir = await mkdtemp(path.join(os.tmpdir(), "wwp-subject-generation-"));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const table = new VersionedTable();
  const fresh = () => createSessionStore({ backend, localDataDir: dir, tableClient: table as unknown as TableClient });
  return { dir, table, fresh, first: fresh(), second: fresh() };
}

for (const backend of ["local", "azure"] as const) {
  test(`${backend}: revocation rejects an issuance ticket captured before the subject generation advanced`, async (t) => {
    const f = await fixture(t, backend);
    const ticket = await f.first.captureSubjectGeneration(member);
    const next = await f.second.revokeSubject(member);
    assert.equal(next.generation, ticket.generation + 1);
    await assert.rejects(f.first.create(member, {}, ticket), SessionGenerationChangedError);
    const issued = await f.first.create(member, {}, next);
    assert.ok(await f.second.authenticate(issued.cookieValue));
  });

  test(`${backend}: preserving the current session survives a new store instance without reviving revoked sessions`, async (t) => {
    const f = await fixture(t, backend);
    const current = await f.first.create(member);
    const otherDevice = await f.first.create(member);
    const unrelated = await f.first.create({ ...member, memberId: "another-member" });
    await f.first.revokeSubject(member, current.id, "passcode_changed");
    const restarted = f.fresh();
    assert.equal((await restarted.authenticate(current.cookieValue))?.csrfToken, current.csrfToken);
    assert.equal(await restarted.authenticate(otherDevice.cookieValue), undefined);
    assert.ok(await restarted.authenticate(unrelated.cookieValue));
    await restarted.revokeSubject(member, otherDevice.id, "cannot_preserve_revoked");
    assert.equal(await f.first.authenticate(current.cookieValue), undefined);
    assert.equal(await f.first.authenticate(otherDevice.cookieValue), undefined);
  });

  test(`${backend}: a cleanup failure cannot undo the durable subject fence or its preserved session`, async (t) => {
    const f = await fixture(t, backend);
    const current = await f.first.create(member);
    const otherDevice = await f.first.create(member);
    f.first.revoke = async () => { throw new Error("isolated cleanup failure"); };
    await assert.rejects(f.first.revokeSubject(member, current.id), /isolated cleanup failure/);
    assert.ok(await f.second.authenticate(current.cookieValue));
    assert.equal(await f.second.authenticate(otherDevice.cookieValue), undefined);
    assert.deepEqual((await f.second.listForSubject(member)).map((record) => record.id), [current.id]);
  });

  test(`${backend}: an older revocation's cleanup cannot revoke a session issued under a newer generation`, async (t) => {
    const f = await fixture(t, backend);
    const current = await f.first.create(member);
    const reachedCleanup = gate();
    const releaseCleanup = gate();
    const internals = f.first as unknown as { list(): Promise<SessionRecord[]> };
    const list = internals.list.bind(f.first);
    internals.list = async () => { reachedCleanup.release(); await releaseCleanup.promise; return list(); };
    const pending = f.first.revokeSubject(member, current.id, "first");
    await reachedCleanup.promise;
    const later = await f.second.revokeSubject(member, current.id, "second");
    const freshSession = await f.second.create(member, {}, later);
    releaseCleanup.release();
    await pending;
    assert.ok(await f.second.authenticate(current.cookieValue));
    assert.ok(await f.second.authenticate(freshSession.cookieValue));
  });
}

test("Azure's subject fence rejects an issuance when revocation lands between the generation read and session insert", async (t) => {
  const f = await fixture(t, "azure");
  const ticket = await f.first.captureSubjectGeneration(member);
  const reachedInsert = gate();
  const releaseInsert = gate();
  f.table.beforeCreate = async (entity) => {
    if (entity.partitionKey !== "session") return;
    f.table.beforeCreate = undefined;
    reachedInsert.release();
    await releaseInsert.promise;
  };
  const pending = f.first.create(member, {}, ticket);
  const rejected = assert.rejects(pending, SessionGenerationChangedError);
  await reachedInsert.promise;
  await f.second.revokeSubject(member);
  releaseInsert.release();
  await rejected;
  assert.deepEqual(await f.second.listForSubject(member), []);
});

test("authentication rejects an old-generation Azure row even before per-session cleanup has marked it revoked", async (t) => {
  const f = await fixture(t, "azure");
  await f.first.revokeSubject(member);
  const secret = "a".repeat(43);
  const id = randomUUID();
  const record: SessionRecord = {
    id, secretHash: createHash("sha256").update(secret).digest("hex"), csrfToken: "isolated-csrf", subject: member, subjectGeneration: 0,
    createdAt: new Date().toISOString(), lastSeenAt: new Date().toISOString(), idleExpiresAt: "2099-01-01T00:00:00.000Z", absoluteExpiresAt: "2099-01-01T00:00:00.000Z"
  };
  await f.table.createEntity({ partitionKey: "session", rowKey: id, payload: JSON.stringify(record) });
  assert.equal(await f.second.authenticate(`${id}.${secret}`), undefined);
  assert.equal(JSON.parse(String((await f.table.getEntity("session", id)).payload)).revokedAt, undefined);
});

test("legacy local sessions remain valid until their first subject-wide revocation", async (t) => {
  const f = await fixture(t, "local");
  const issued = await f.first.create(member);
  const target = path.join(f.dir, "session-state.json");
  const state = JSON.parse(await readFile(target, "utf8"));
  delete state.sessions[issued.id].subjectGeneration;
  await writeFile(target, JSON.stringify(state));
  assert.ok(await f.second.authenticate(issued.cookieValue));
  await f.second.revokeSubject(member);
  assert.equal(await f.first.authenticate(issued.cookieValue), undefined);
});

test("concurrent Azure subject revocations advance through conditional creation/update without losing the preserved session", async (t) => {
  const f = await fixture(t, "azure");
  const current = await f.first.create(member);
  const tickets = await Promise.all([
    f.first.revokeSubject(member, current.id, "first"),
    f.second.revokeSubject(member, current.id, "second")
  ]);
  assert.deepEqual(tickets.map((ticket) => ticket.generation).sort(), [1, 2]);
  assert.ok(await f.fresh().authenticate(current.cookieValue));
});

test("Azure subject conflicts are bounded and a failed advance never issues a new generation", async (t) => {
  const f = await fixture(t, "azure");
  const current = await f.first.create(member);
  await f.first.revokeSubject(member, current.id);
  let attempts = 0;
  f.table.beforeUpdate = async (entity) => {
    if (entity.partitionKey === "session-subject") { attempts++; throw failure(412); }
  };
  await assert.rejects(f.second.revokeSubject(member, current.id), (error: unknown) => (error as { statusCode?: number }).statusCode === 412);
  assert.equal(attempts, 8);
  assert.equal((await f.first.captureSubjectGeneration(member)).generation, 1);
  assert.ok(await f.first.authenticate(current.cookieValue));
});

for (const backend of ["local", "azure"] as const) {
  test(backend + ": two new devices cannot both replace the same old device", async t => {
    const { first, second } = await fixture(t, backend);
    const login = (store: typeof first, device: string, choice?: string) =>
      store.create(member, {}, undefined, { device, installation: device }, choice);
    const phone = await login(first, "phone");
    const laptop = await login(first, "laptop");
    const tv = await login(first, "tv");
    async function choiceFor(store: typeof first, device: string) {
      try { await login(store, device); }
      catch (error) {
        assert.ok(error instanceof DeviceLimitError);
        return error.devices.find(d => d.device === "phone")!.replaceDevice;
      }
      assert.fail("Expected three occupied slots");
    }
    const a = await choiceFor(first, "tablet");
    const b = await choiceFor(second, "desktop");
    const results = await Promise.allSettled([login(first, "tablet", a), login(second, "desktop", b)]);
    const winner = results.find(r => r.status === "fulfilled");
    const loser = results.find(r => r.status === "rejected");
    assert.ok(winner && loser && loser.reason instanceof DeviceLimitError);
    assert.equal(await first.authenticate(phone.cookieValue), undefined);
    assert.ok(await first.authenticate(laptop.cookieValue));
    assert.ok(await second.authenticate(tv.cookieValue));
    assert.ok(await second.authenticate(winner.value.cookieValue));
    assert.equal(loser.reason.devices.length, 3);
    assert.ok(loser.reason.devices.some(d => d.device === winner.value.record.device));
    assert.ok(loser.reason.devices.every(d => d.device !== "phone"));
  });

  test(backend + ": one final slot, explicit replacement, stale choices and slot release", async t => {
    const f = await fixture(t, backend);
    const login = (installation: string, token?: string, store = f.first) =>
      store.create(member, {}, undefined, { installation, device: installation }, token);
    const first = await login("phone");
    const again = await login("phone");
    const laptop = await login("laptop");
    const results = await Promise.allSettled([login("tv"), login("tablet", undefined, f.second)]);
    assert.equal(results.filter(r => r.status === "fulfilled").length, 1);
    const blocked = results.find(r => r.status === "rejected");
    assert.ok(blocked && blocked.reason instanceof DeviceLimitError);
    assert.equal(blocked.reason.devices.length, 3);
    assert.ok(await f.second.authenticate(first.cookieValue));
    const token = (error: DeviceLimitError) => error.devices.find(d => d.device === "phone")!.replaceDevice;
    const originalChoice = token(blocked.reason);
    await assert.rejects(login("new", originalChoice), DeviceLimitError);
    const incoming = results[0].status === "rejected" ? "tv" : "tablet";
    await login("phone");
    let updated = "";
    await assert.rejects(login(incoming, originalChoice), (error: unknown) => {
      assert.ok(error instanceof DeviceLimitError);
      updated = token(error);
      return true;
    });
    const replacement = await login(incoming, updated);
    assert.equal(await f.first.authenticate(first.cookieValue), undefined);
    assert.equal(await f.first.authenticate(again.cookieValue), undefined);
    assert.ok(await f.first.authenticate(laptop.cookieValue));
    assert.ok(await f.first.authenticate(replacement.cookieValue));
    assert.equal((await f.first.devices(member, laptop.id)).filter(d => d.activeCount).length, 3);
    await f.second.revokeDevice(member, laptop.record.deviceId!, replacement.id);
    await login("free-slot");
    for (let i = 0; i < 5; i++) await f.first.create({ role: "admin" });
  });
}
