import assert from "node:assert/strict";
import { mkdtemp, rm } from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import { createSessionStore } from "./session-store.js";
import { deviceHint, DeviceLimitError, replacementVictims } from "./login-devices.js";

const id = "aabcde00-0000-4000-8000-000000000001";
const member = { role: "member" as const, memberId: "one", memberName: "One" };
const other = { ...member, memberId: "two" };
const web = deviceHint("web:" + id, "Mac / Safari")!;
const ios = deviceHint("ios:" + id, "")!;

test("only supported platform and UUID hints are accepted", () => {
  for (const platform of ["ios","macos","tvos","windows","android","web"]) {
    assert.ok(deviceHint(platform + ":" + id.toUpperCase(), "Browser"));
  }
  for (const value of ["web:bad", "fake:" + id, ["web:" + id], undefined]) assert.equal(deviceHint(value, ""), undefined);
});

test("legacy binding, device history, account isolation, revocation and expiry", async t => {
  const dir = await mkdtemp(path.join(os.tmpdir(), "wwp-device-"));
  t.after(() => rm(dir, { recursive: true, force: true }));
  let time = Date.now();
  const store = createSessionStore({ backend: "local", localDataDir: dir, now: () => new Date(time), idleTtlMs: 5000 });
  const first = await store.create(member);
  const second = await store.create(member, {}, undefined, web);
  const phone = await store.create(member, {}, undefined, ios);
  const separate = await store.create(other, {}, undefined, web);
  assert.equal((await store.devices(member, first.id)).length, 3);
  await store.authenticate(first.cookieValue, web);
  await store.authenticate(first.cookieValue, ios);
  const devices = await store.devices(member, first.id);
  assert.equal(devices.length, 2);
  assert.equal(devices[0].current, true);
  assert.equal(devices[0].activeCount, 2);
  assert.equal(devices[1].device, "iOS App");
  assert.equal((await store.devices(undefined, first.id)).length, 3);
  assert.doesNotMatch(JSON.stringify(devices), /aabcde00|csrfToken|secretHash|passwordVersion/);
  assert.equal(await store.revokeDevice(other, devices[0].id, separate.id), undefined);
  assert.deepEqual(await store.revokeDevice(member, devices[0].id, first.id), { self: true });
  assert.equal(await store.authenticate(first.cookieValue), undefined);
  assert.equal(await store.authenticate(second.cookieValue), undefined);
  assert.ok(await store.authenticate(phone.cookieValue));
  assert.ok(await store.authenticate(separate.cookieValue));
  time += 5001;
  assert.deepEqual(await store.listActive(), []);
  assert.deepEqual(await store.listForSubject(member), []);
  const history = await store.devices(member, first.id);
  assert.ok(history.every(d => !d.activeCount && !d.current));
  assert.deepEqual(history.flatMap(d => d.logins.map(l => l.status)).sort(), ["expired","revoked","revoked"]);
});

test("over-limit legacy accounts require all selections before any replacement", async t => {
  const dir = await mkdtemp(path.join(os.tmpdir(), "device-upgrade-"));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const store = createSessionStore({ backend: "local", localDataDir: dir });
  const { record } = await store.create(member, {}, undefined, web);
  const old = ["a", "b", "c", "d"].map(id => ({ ...record, id, deviceId: id, device: id }));
  function challenge(choice?: string) {
    try { replacementVictims(old, record, choice); }
    catch (error) {
      assert.ok(error instanceof DeviceLimitError);
      return error;
    }
    assert.fail("Expected a replacement prompt");
  }
  const first = challenge();
  assert.equal(first.remaining, 2);
  const second = challenge(first.devices[0].replaceDevice);
  assert.equal(second.remaining, 1);
  assert.ok(second.devices.every(d => d.device !== first.devices[0].device));
  assert.ok(old.every(r => !r.revokedAt));
  const victims = replacementVictims(old, record, second.devices[0].replaceDevice);
  assert.deepEqual(victims.map(r => r.device), [first.devices[0].device, second.devices[0].device]);
});

test("model descriptions are optional and do not determine installation identity", () => {
  const hint = deviceHint("ios:" + id, "", "iPhone17,1")!;
  assert.equal(hint.installation, ios.installation);
  assert.equal(hint.device, "iOS App · iPhone17,1");
  for (const value of ["a".repeat(49), "bad\nheader", ["phone"], "<tag>", ""]) {
    assert.deepEqual(deviceHint("ios:" + id, "", value), ios);
  }
});

test("revocation details require the session secret and stop at expiry", async t => {
  const dir = await mkdtemp(path.join(os.tmpdir(), "wwp-revoked-"));
  t.after(() => rm(dir, { recursive: true, force: true }));
  let now = Date.now();
  const store = createSessionStore({ backend: "local", localDataDir: dir, now: () => new Date(now), idleTtlMs: 5000 });
  const session = await store.create(member, {}, undefined, ios);
  const newer = deviceHint("ios:" + id, "", "iPhone17,1")!;
  await store.authenticate(session.cookieValue, newer);
  const [device] = await store.devices(member, session.id);
  assert.equal(device.device, newer.device);
  assert.equal(device.activeCount, 1);
  await store.revoke(session.id, "device_replaced");
  const reasons: string[] = [];
  const read = (cookie: string) => store.authenticate(cookie, undefined, reason => reasons.push(reason));
  assert.equal(await read(session.id + "." + "a".repeat(43)), undefined);
  assert.deepEqual(reasons, []);
  assert.equal(await read(session.cookieValue), undefined);
  assert.deepEqual(reasons, ["device_replaced"]);
  now += 5001;
  assert.equal(await read(session.cookieValue), undefined);
  assert.equal(reasons.length, 1);
});
