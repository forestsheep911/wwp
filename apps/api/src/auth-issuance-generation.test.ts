import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { mkdtemp, readFile, readdir, rm } from "node:fs/promises";
import http from "node:http";
import os from "node:os";
import path from "node:path";
import test, { type TestContext } from "node:test";
import { runInNewContext } from "node:vm";
import ts from "typescript";
import { createAccessStore, type AccessIdentity } from "./access-store.js";
import { csrfValid, readCookie, requestOrigin, sessionCookie } from "./auth-http.js";
import { createSessionStore, SessionGenerationChangedError, type SessionSubject } from "./session-store.js";

const source = readFileSync(new URL("./server.ts", import.meta.url), "utf8");
const parsed = ts.createSourceFile("server.ts", source, ts.ScriptTarget.Latest, true);
const names = ["requireAccess", "sendJson", "sendAuthenticatedSession", "sessionSubject", "authPayload", "handleLogin", "memberIdentityFromCode", "handleResetMemberPasscode", "handleChangeMemberPasscode", "handleUpdateMemberProfile", "handleRegisterMember"];
const executable = ts.transpile(names.map((name) => {
  const declaration = parsed.statements.find((node) => ts.isFunctionDeclaration(node) && node.name?.text === name);
  assert.ok(declaration);
  return declaration.getText(parsed);
}).join("\n"), { target: ts.ScriptTarget.ES2022 });
const gate = () => { let release!: () => void; return { promise: new Promise<void>((done) => { release = done; }), release: () => release() }; };
const credentials = { before: "Before88", after: "Changed99" };

function localAccessStore(dir: string) {
  const saved = { WWPDW_AUTH_BACKEND: process.env.WWPDW_AUTH_BACKEND, WWPDW_LOCAL_DATA_DIR: process.env.WWPDW_LOCAL_DATA_DIR };
  process.env.WWPDW_AUTH_BACKEND = "local";
  process.env.WWPDW_LOCAL_DATA_DIR = dir;
  try { return createAccessStore(); }
  finally {
    for (const [key, value] of Object.entries(saved)) {
      if (value === undefined) delete process.env[key]; else process.env[key] = value;
    }
  }
}

async function fixture(t: TestContext) {
  const dir = await mkdtemp(path.join(os.tmpdir(), "wwp-auth-generation-http-"));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const access = localAccessStore(dir);
  const findMember = access.findMemberByCode.bind(access);
  access.findMemberByCode = (code, options) => {
    assert.equal(options?.recordUsage, false, "authentication must never write a member snapshot for lastUsedAt");
    return findMember(code, options);
  };
  const sessions = createSessionStore({ backend: "local", localDataDir: dir });
  const signup = await access.createSignupInvitation({ credits: 100 });
  const registered = await access.registerMember({ inviteCode: signup.code, passcode: credentials.before, name: "Family" });
  assert.ok(registered.ok);
  const member: SessionSubject = { role: "member", memberId: registered.code.id, memberName: registered.code.name };
  const current = await sessions.create(member);
  const otherDevice = await sessions.create(member);
  const holds = new Map<string, { ready: ReturnType<typeof gate>; resume: ReturnType<typeof gate> }>();
  const allHolds: Array<{ resume: ReturnType<typeof gate> }> = [];
  t.after(() => { for (const hold of allHolds) hold.resume.release(); });
  const fn = runInNewContext(`${executable}; ({${names.join(",")}})`, {
    Date, adminKey: "isolated-configured-key", SessionGenerationChangedError,
    sessionStore: sessions, accessStore: access, readCookie, csrfValid, requestOrigin, sessionCookie,
    readBody: async (request: http.IncomingMessage) => {
      const chunks: Buffer[] = [];
      for await (const chunk of request) chunks.push(Buffer.from(chunk));
      return JSON.parse(Buffer.concat(chunks).toString("utf8") || "{}");
    },
    isAdminKey: () => false,
    recordLoginAudit: async (request: http.IncomingMessage, identity: AccessIdentity) => {
      const hold = holds.get(request.url ?? "");
      if (hold) { holds.delete(request.url ?? ""); hold.ready.release(); await hold.resume.promise; }
      await access.recordLoginAudit({ id: randomUUID(), at: new Date().toISOString(), role: identity.role, memberId: identity.memberId });
    },
    requestDevice: () => ({ device: "isolated-http-test" }), requestIp: () => "127.0.0.1",
    publicPayload: (value: unknown) => value,
    invitationCodeFromInput: (value: string) => value, passcodeValidationError: () => undefined,
    logInfo() {}, logWarn() {}, logError() {}, durationMs: () => 0,
    sendInvitationClaimError: (_reason: unknown, response: http.ServerResponse) => { response.writeHead(400); response.end(); },
    sendPasscodeUpdateError: (_reason: unknown, response: http.ServerResponse) => { response.writeHead(400); response.end(); }
  });
  const server = http.createServer(async (request, response) => {
    try {
      const context = { path: request.url ?? "", requestId: "isolated-generation-test" };
      if (context.path === "/api/auth/login") { await fn.handleLogin(request, response, context); return; }
      if (context.path === "/api/auth/reset-passcode") { await fn.handleResetMemberPasscode(request, response, context); return; }
      if (context.path === "/api/auth/register") { await fn.handleRegisterMember(request, response, context); return; }
      const identity = await fn.requireAccess(request, response, context);
      if (!identity) return;
      const handler = context.path === "/api/auth/passcode" ? fn.handleChangeMemberPasscode : fn.handleUpdateMemberProfile;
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
  const base = `http://127.0.0.1:${address.port}`;
  const request = (route: string, body: unknown, authenticated = false) => fetch(base + route, {
    method: "POST", signal: AbortSignal.timeout(10_000),
    headers: { "content-type": "application/json", origin: base, ...(authenticated ? { cookie: `wwpdw_session=${current.cookieValue}`, "x-wwpdw-csrf-token": current.csrfToken } : {}) },
    body: JSON.stringify(body)
  });
  return {
    dir, access, sessions, member, current, otherDevice, request,
    holdAudit: (route: string) => { const hold = { ready: gate(), resume: gate() }; holds.set(route, hold); allHolds.push(hold); return hold; },
    holdCapture: () => {
      const hold = { ready: gate(), resume: gate() }; allHolds.push(hold);
      const capture = sessions.captureSubjectGeneration.bind(sessions);
      sessions.captureSubjectGeneration = async (subject) => {
        sessions.captureSubjectGeneration = capture;
        hold.ready.release(); await hold.resume.promise;
        return capture(subject);
      };
      return hold;
    },
    reset: async () => {
      const invite = await access.createResetInvitation(registered.code.id);
      assert.ok(invite);
      return request("/api/auth/reset-passcode", { inviteCode: invite.code, newPasscode: credentials.after });
    }
  };
}

function cookieValue(response: Response) {
  const cookie = response.headers.getSetCookie().find((value) => value.startsWith("wwpdw_session="));
  assert.ok(cookie);
  return decodeURIComponent(cookie.split(";")[0].slice("wwpdw_session=".length));
}

test("a login validated with the old passcode cannot issue a session after a successful reset", async (t) => {
  const f = await fixture(t);
  const hold = f.holdAudit("/api/auth/login");
  const pending = f.request("/api/auth/login", { passcode: credentials.before });
  await hold.ready.promise;
  const reset = await f.reset();
  assert.equal(reset.status, 200);
  hold.resume.release();
  const late = await pending;
  assert.equal(late.status, 401);
  assert.equal(late.headers.get("set-cookie"), null);
  assert.ok(await f.sessions.authenticate(cookieValue(reset)));
  assert.equal(await f.sessions.authenticate(f.current.cookieValue), undefined);
  assert.equal((await f.request("/api/auth/login", { passcode: credentials.before })).status, 401);
  assert.equal((await f.request("/api/auth/login", { passcode: credentials.after })).status, 200);
});

test("a reset between the first credential read and generation capture cannot bless an obsolete passcode", async (t) => {
  const f = await fixture(t);
  const hold = f.holdCapture();
  const pending = f.request("/api/auth/login", { passcode: credentials.before });
  await hold.ready.promise;
  const reset = await f.reset();
  assert.equal(reset.status, 200);
  hold.resume.release();
  const late = await pending;
  assert.equal(late.status, 401);
  assert.equal(late.headers.get("set-cookie"), null);
  assert.ok(await f.sessions.authenticate(cookieValue(reset)));
});

for (const route of ["/api/auth/passcode", "/api/member/profile"]) {
  test(`${route} fences pending logins while preserving the current session and CSRF`, async (t) => {
    const f = await fixture(t);
    const hold = f.holdAudit("/api/auth/login");
    const pending = f.request("/api/auth/login", { passcode: credentials.before });
    await hold.ready.promise;
    const changed = await f.request(route, { currentPasscode: credentials.before, newPasscode: credentials.after }, true);
    assert.equal(changed.status, 200);
    assert.equal(changed.headers.get("set-cookie"), null);
    assert.equal((await changed.json()).csrfToken, f.current.csrfToken);
    hold.resume.release();
    assert.equal((await pending).status, 401);
    const restarted = createSessionStore({ backend: "local", localDataDir: f.dir });
    assert.equal((await restarted.authenticate(f.current.cookieValue))?.csrfToken, f.current.csrfToken);
    assert.equal(await restarted.authenticate(f.otherDevice.cookieValue), undefined);
    assert.equal((await f.request("/api/auth/login", { passcode: credentials.after })).status, 200);
  });
}

test("subject-wide revocation fences an older login but permits a newly verified login afterwards", async (t) => {
  const f = await fixture(t);
  const hold = f.holdAudit("/api/auth/login");
  const pending = f.request("/api/auth/login", { passcode: credentials.before });
  await hold.ready.promise;
  await f.sessions.revokeSubject(f.member, f.current.id, "logout_all");
  hold.resume.release();
  assert.equal((await pending).status, 401);
  assert.ok(await f.sessions.authenticate(f.current.cookieValue));
  assert.equal((await f.request("/api/auth/login", { passcode: credentials.before })).status, 200);
});

test("a registration response cannot issue its old session after another request resets that new member", async (t) => {
  const f = await fixture(t);
  const invite = await f.access.createSignupInvitation({ credits: 100 });
  const hold = f.holdAudit("/api/auth/register");
  const pending = f.request("/api/auth/register", { inviteCode: invite.code, name: "New member", passcode: "Signup88" });
  await hold.ready.promise;
  const registered = (await f.access.listMemberCodes()).find((code) => code.name === "New member");
  assert.ok(registered);
  const resetInvite = await f.access.createResetInvitation(registered.id);
  assert.ok(resetInvite);
  const reset = await f.request("/api/auth/reset-passcode", { inviteCode: resetInvite.code, newPasscode: "Signup99" });
  assert.equal(reset.status, 200);
  hold.resume.release();
  const late = await pending;
  assert.equal(late.status, 401);
  assert.equal(late.headers.get("set-cookie"), null);
  assert.ok(await f.sessions.authenticate(cookieValue(reset)));
});

test("read-only credential verification and delayed login auditing cannot write an obsolete password state", async (t) => {
  const f = await fixture(t);
  const statePath = path.join(f.dir, "access-state.json");
  const before = await readFile(statePath, "utf8");
  assert.ok(await f.access.findMemberByCode(credentials.before, { recordUsage: false }));
  assert.equal(await readFile(statePath, "utf8"), before);
  const internals = f.access as unknown as { writeState(state: unknown, target?: string): Promise<void> };
  const writeState = internals.writeState.bind(f.access);
  const ready = gate(); const resume = gate();
  let pause = true;
  internals.writeState = async (state, target) => {
    if (pause) { pause = false; ready.release(); await resume.promise; }
    return writeState(state, target);
  };
  t.after(() => resume.release());
  const audit = f.access.recordLoginAudit({ id: randomUUID(), at: new Date().toISOString(), role: "member", memberId: f.member.role === "member" ? f.member.memberId : undefined });
  await ready.promise;
  const invite = await f.access.createResetInvitation(f.member.role === "member" ? f.member.memberId : "");
  assert.ok(invite);
  assert.ok((await f.access.resetMemberPasscode({ inviteCode: invite.code, newPasscode: credentials.after })).ok);
  resume.release(); await audit;
  assert.equal(await f.access.findMemberByCode(credentials.before, { recordUsage: false }), undefined);
  assert.ok(await f.access.findMemberByCode(credentials.after, { recordUsage: false }));
  assert.equal((await f.access.listLoginAudit(10)).length, 1);
});

test("separate local audit writers preserve their entries without replacing member data", async (t) => {
  const f = await fixture(t);
  const other = localAccessStore(f.dir);
  const state = await readFile(path.join(f.dir, "access-state.json"), "utf8");
  await Promise.all(Array.from({ length: 30 }, (_, index) => (index % 2 ? other : f.access).recordLoginAudit({ id: `audit-${index}`, at: new Date().toISOString(), role: "member" })));
  assert.equal((await f.access.listLoginAudit(100)).length, 30);
  assert.equal(await readFile(path.join(f.dir, "access-state.json"), "utf8"), state);
  assert.deepEqual((await readdir(f.dir)).filter((name) => name.endsWith(".lock") || name.endsWith(".tmp")), []);
});
