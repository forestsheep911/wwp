import { deviceHint } from "./login-devices.js";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { mkdtemp, rm } from "node:fs/promises";
import http from "node:http";
import os from "node:os";
import path from "node:path";
import test, { type TestContext } from "node:test";
import { runInNewContext } from "node:vm";
import ts from "typescript";

import { clearSessionCookie, csrfValid, readCookie, requestOrigin, sessionCookie } from "./auth-http.js";
import { createSessionStore } from "./session-store.js";

const source = readFileSync(new URL("./server.ts", import.meta.url), "utf8");
const parsed = ts.createSourceFile("server.ts", source, ts.ScriptTarget.Latest, true);
const functions = ["requireAccess", "identityForSession", "sendJson"];
const handlerSource = functions.map((name) => {
  const declaration = parsed.statements.find((node) => ts.isFunctionDeclaration(node) && node.name?.text === name);
  assert.ok(declaration, `Missing server dependency: ${name}`);
  return declaration.getText(parsed);
}).join("\n");
const executable = ts.transpile(handlerSource, { target: ts.ScriptTarget.ES2022 });
const day = 24 * 60 * 60 * 1000;

async function fixture(t: TestContext, absoluteDays = 90, activeMember = true) {
  const dir = await mkdtemp(path.join(os.tmpdir(), "wwp-session-http-renewal-"));
  t.after(() => rm(dir, { recursive: true, force: true }));
  let currentTime = new Date("2026-07-14T00:00:00.000Z");
  const sessions = createSessionStore({ backend: "local", localDataDir: dir, now: () => currentTime, absoluteTtlMs: absoluteDays * day });
  const issued = await sessions.create({ role: "member", memberId: "isolated-member", memberName: "Family" });
  const { requireAccess, sendJson } = runInNewContext(`${executable}; ({requireAccess, sendJson})`, {
    adminKey: "configured-test-key",
    deviceHint, requestDevice: () => ({ device: "Test browser" }),
    sessionStore: sessions,
    accessStore: { getMemberIdentity: async () => activeMember ? { role: "member", memberId: "isolated-member" } : undefined },
    readCookie, csrfValid, requestOrigin, sessionCookie,
    logWarn() {}, logError() {}, membership: { identity: async () => activeMember ? { role: "member", memberId: "isolated-member" } : undefined },
    catalogViewers: new WeakMap(), browseOnlyResponses: new WeakSet(), publicPayload: (value: unknown) => value
  });
  const server = http.createServer(async (request, response) => {
    try {
      const context: { session?: { id: string }; path: string } = { path: request.url ?? "/" };
      const identity = await requireAccess(request, response, context);
      if (!identity) return;
      if (request.url === "/logout") {
        await sessions.revoke(context.session!.id, "logout");
        sendJson(response, 200, { ok: true }, { "Set-Cookie": clearSessionCookie() });
      } else sendJson(response, 200, { ok: true });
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
    url: `http://127.0.0.1:${address.port}`,
    checkUrl: `http://127.0.0.1:${address.port}/api/auth/check`,
    issued, sessions,
    cookie: `wwpdw_session=${encodeURIComponent(issued.cookieValue)}`,
    advance: (days: number) => { currentTime = new Date(new Date("2026-07-14T00:00:00.000Z").getTime() + days * day); }
  };
}

test("an active near-expiry session refreshes the browser cookie with the same opaque token", async (t) => {
  const f = await fixture(t);
  f.advance(29.5);
  const response = await fetch(f.checkUrl, { headers: { cookie: f.cookie } });
  assert.equal(response.status, 200);
  const cookies = response.headers.getSetCookie();
  assert.equal(cookies.length, 1);
  assert.equal(cookies[0], sessionCookie(f.issued.cookieValue, "2026-09-11T12:00:00.000Z"));
});

test("cookie renewal is capped by the session's absolute expiration", async (t) => {
  const f = await fixture(t, 31);
  f.advance(29.5);
  const response = await fetch(f.checkUrl, { headers: { cookie: f.cookie } });
  assert.equal(response.status, 200);
  assert.equal(response.headers.get("set-cookie"), sessionCookie(f.issued.cookieValue, "2026-08-14T00:00:00.000Z"));
});

test("fresh or unauthenticated requests do not issue renewal cookies", async (t) => {
  const f = await fixture(t);
  const fresh = await fetch(f.url, { headers: { cookie: f.cookie } });
  assert.equal(fresh.status, 200);
  assert.equal(fresh.headers.get("set-cookie"), null);
  const missing = await fetch(f.checkUrl);
  assert.equal(missing.status, 401);
  assert.equal(missing.headers.get("set-cookie"), null);
});

test("a disabled member's session cannot be renewed in the browser", async (t) => {
  const f = await fixture(t, 90, false);
  f.advance(29.5);
  const response = await fetch(f.checkUrl, { headers: { cookie: f.cookie } });
  assert.equal(response.status, 401);
  assert.equal(response.headers.get("set-cookie"), null);
  assert.equal(await f.sessions.authenticate(f.issued.cookieValue), undefined);
});

test("logout overrides a pending renewal with a single cookie deletion", async (t) => {
  const f = await fixture(t);
  f.advance(29.5);
  const response = await fetch(`${f.url}/logout`, { method: "POST", headers: { cookie: f.cookie, origin: f.url, "x-wwpdw-csrf-token": f.issued.csrfToken } });
  assert.equal(response.status, 200);
  const cookies = response.headers.getSetCookie();
  assert.equal(cookies.length, 1);
  assert.equal(cookies[0], clearSessionCookie());
  assert.equal(await f.sessions.authenticate(f.issued.cookieValue), undefined);
});

test("the explicit auth check synchronizes an expiry already renewed by a business request", async (t) => {
  const f = await fixture(t);
  f.advance(29.5);
  const business = await fetch(f.url, { headers: { cookie: f.cookie } });
  assert.equal(business.status, 200);
  assert.equal(business.headers.get("set-cookie"), null);
  const alreadyRenewed = await f.sessions.authenticate(f.issued.cookieValue);
  assert.equal(alreadyRenewed?.renewed, false);
  const check = await fetch(f.checkUrl, { headers: { cookie: f.cookie } });
  assert.equal(check.status, 200);
  assert.equal(check.headers.get("set-cookie"), sessionCookie(f.issued.cookieValue, "2026-09-11T12:00:00.000Z"));
});

test("a CSRF rejection does not change the browser cookie and the next auth check synchronizes expiry", async (t) => {
  const f = await fixture(t);
  f.advance(29.5);
  const response = await fetch(f.url, { method: "POST", headers: { cookie: f.cookie, origin: f.url, "x-wwpdw-csrf-token": "invalid" } });
  assert.equal(response.status, 403);
  assert.equal(response.headers.get("set-cookie"), null);
  const check = await fetch(f.checkUrl, { headers: { cookie: f.cookie } });
  assert.equal(check.status, 200);
  assert.equal(check.headers.get("set-cookie"), sessionCookie(f.issued.cookieValue, "2026-09-11T12:00:00.000Z"));
});
