import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { mkdtemp, readFile, rm } from "node:fs/promises";
import http from "node:http";
import os from "node:os";
import path from "node:path";
import test, { type TestContext } from "node:test";
import { runInNewContext } from "node:vm";
import ts from "typescript";

import { csrfValid, readCookie, requestOrigin, sessionCookie } from "./auth-http.js";
import { createSessionStore } from "./session-store.js";

const source = readFileSync(new URL("./server.ts", import.meta.url), "utf8");
const parsed = ts.createSourceFile("server.ts", source, ts.ScriptTarget.Latest, true);
const functions = ["requireAccess", "identityForSession", "handleUpdateMemberProfile", "handleChangeMemberPasscode", "memberIdentityFromCode", "sessionSubject", "authPayload", "sendJson"];
const executable = ts.transpile(functions.map((name) => {
  const declaration = parsed.statements.find((node) => ts.isFunctionDeclaration(node) && node.name?.text === name);
  assert.ok(declaration, `Missing server dependency: ${name}`);
  return declaration.getText(parsed);
}).join("\n"), { target: ts.ScriptTarget.ES2022 });

const member = { role: "member" as const, memberId: "isolated-member", memberName: "Before" };
const updated = { id: member.memberId, name: "Updated", credits: { remaining: 123 } };

async function fixture(t: TestContext) {
  const dir = await mkdtemp(path.join(os.tmpdir(), "wwp-profile-session-"));
  t.after(() => rm(dir, { recursive: true, force: true }));
  let now = new Date("2026-07-14T00:00:00.000Z");
  const sessions = createSessionStore({ backend: "local", localDataDir: dir, now: () => now });
  const current = await sessions.create(member);
  const otherDevice = await sessions.create(member);
  const otherMember = await sessions.create({ ...member, memberId: "different-member" });
  const calls: unknown[][] = [];
  const handlers = runInNewContext(`${executable}; ({requireAccess, handleUpdateMemberProfile, handleChangeMemberPasscode, sendJson})`, {
    Date, adminKey: "configured-test-key", readCookie, csrfValid, requestOrigin, sessionCookie,
    readBody: async (request: http.IncomingMessage) => {
      const chunks: Buffer[] = [];
      for await (const chunk of request) chunks.push(Buffer.from(chunk));
      return JSON.parse(Buffer.concat(chunks).toString("utf8"));
    },
    accessStore: {
      getMemberIdentity: async () => member,
      updateMemberProfile: async (...args: unknown[]) => { calls.push(args); return { ok: true, code: updated }; },
      changeMemberPasscode: async (...args: unknown[]) => { calls.push(args); return { ok: true, code: updated }; }
    },
    sessionStore: sessions,
    passcodeValidationError: () => undefined,
    membership: { identity: async () => member },
    catalogViewers: new WeakMap(), browseOnlyResponses: new WeakSet(), publicPayload: (value: unknown) => value,
    logInfo() {}, logWarn() {}, logError() {}, durationMs: () => 0,
    sendAuthenticatedSession: () => assert.fail("an authenticated profile mutation must preserve the current session")
  });
  const server = http.createServer(async (request, response) => {
    try {
      const context = { requestId: "isolated-profile-test", path: request.url ?? "/" };
      const identity = await handlers.requireAccess(request, response, context);
      if (!identity) return;
      const handler = request.url === "/api/member/profile" ? handlers.handleUpdateMemberProfile : handlers.handleChangeMemberPasscode;
      await handler(request, response, context, identity);
    } catch {
      response.writeHead(500);
      response.end();
    }
  });
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  t.after(() => new Promise<void>((resolve, reject) => server.close((error) => error ? reject(error) : resolve())));
  const address = server.address();
  assert.ok(address && typeof address !== "string");
  return {
    sessions, current, otherDevice, otherMember, calls,
    advance: (days: number) => { now = new Date(new Date("2026-07-14T00:00:00.000Z").getTime() + days * 24 * 60 * 60 * 1000); },
    request: (route: string, body: unknown) => fetch(`http://127.0.0.1:${address.port}${route === "profile" ? "/api/member/profile" : "/api/auth/passcode"}`, {
      method: "POST", headers: { cookie: `wwpdw_session=${current.cookieValue}`, origin: `http://127.0.0.1:${address.port}`, "x-wwpdw-csrf-token": current.csrfToken, "content-type": "application/json" }, body: JSON.stringify(body)
    }),
    countSessions: async () => Object.keys(JSON.parse(await readFile(path.join(dir, "session-state.json"), "utf8")).sessions).length
  };
}

test("renaming a member returns fresh profile data without replacing the cookie or CSRF token", async (t) => {
  const f = await fixture(t);
  const response = await f.request("profile", { name: "Updated" });
  assert.equal(response.status, 200);
  assert.equal(response.headers.get("set-cookie"), null);
  const body = await response.json();
  assert.equal(body.code.name, "Updated");
  assert.equal(body.auth.member.name, "Updated");
  assert.equal(body.auth.member.credits.remaining, 123);
  assert.equal(body.csrfToken, f.current.csrfToken);
  assert.equal(await f.countSessions(), 3);
  assert.ok(await f.sessions.authenticate(f.current.cookieValue));
  assert.ok(await f.sessions.authenticate(f.otherDevice.cookieValue), "a name change must not revoke other devices");
});

for (const [route, body] of [
  ["profile", { newPasscode: "new-passcode" }],
  ["passcode", { currentPasscode: "old-passcode", newPasscode: "new-passcode" }]
] as const) {
  test(`${route} passcode changes retain the current session and revoke only other devices`, async (t) => {
    const f = await fixture(t);
    f.advance(29.5);
    const response = await f.request(route, body);
    assert.equal(response.status, 200);
    assert.equal(response.headers.get("set-cookie"), null);
    const payload = await response.json();
    assert.equal(payload.csrfToken, f.current.csrfToken);
    assert.equal(payload.auth.member.name, "Updated");
    assert.equal(await f.countSessions(), 3);
    assert.ok(await f.sessions.authenticate(f.current.cookieValue));
    assert.equal(await f.sessions.authenticate(f.otherDevice.cookieValue), undefined);
    assert.ok(await f.sessions.authenticate(f.otherMember.cookieValue));
    assert.equal(f.calls.length, 1);
  });
}

test("a profile change close to idle expiration still emits no replacement cookie", async (t) => {
  const f = await fixture(t);
  f.advance(29.5);
  const response = await f.request("profile", { name: "Updated" });
  assert.equal(response.status, 200);
  assert.equal(response.headers.get("set-cookie"), null);
  assert.equal((await response.json()).csrfToken, f.current.csrfToken);
  assert.equal(await f.countSessions(), 3);
  assert.equal((await f.sessions.authenticate(f.current.cookieValue))?.idleExpiresAt, "2026-09-11T12:00:00.000Z");
});
