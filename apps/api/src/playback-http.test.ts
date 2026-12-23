import { playbackSubtitles } from "./playback-subtitles.js";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { mkdtemp, rm } from "node:fs/promises";
import http from "node:http";
import os from "node:os";
import path from "node:path";
import test, { type TestContext } from "node:test";
import { runInNewContext } from "node:vm";
import ts from "typescript";
import { HttpInputError } from "./http-input.js";
import { isFreshReady } from "@wwpdw/cache-store";
import { csrfValid, readCookie, requestOrigin, sessionCookie } from "./auth-http.js";
import { playbackRequiresLocalAdmission } from "./playback-admission.js";
import { createSessionStore } from "./session-store.js";

// Keep the real HTTP router, session/CSRF guard, and billing handler. Only the
// media storage and member debit persistence are replaced with local fixtures.
const source = ts.createSourceFile(
  "server.ts", readFileSync(new URL("./server.ts", import.meta.url), "utf8"),
  ts.ScriptTarget.Latest, true
);
const executable = ts.transpile([
  "handleRequest", "requireAccess", "identityForSession", "sendJson", "handlePlayback", "requestPlaybackLine"
].map((name) => {
  const declaration = source.statements.find((node) => ts.isFunctionDeclaration(node) && node.name?.text === name);
  assert.ok(declaration, `Missing server handler: ${name}`);
  return declaration.getText(source);
}).join("\n"), { target: ts.ScriptTarget.ES2022 });

async function fixture(t: TestContext) {
  const dir = await mkdtemp(path.join(os.tmpdir(), "wwp-playback-http-"));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const sessions = createSessionStore({ backend: "local", localDataDir: dir });
  const a = await sessions.create({ role: "member", memberId: "A", memberName: "A" });
  const b = await sessions.create({ role: "member", memberId: "B", memberName: "B" });
  const charges: Array<{ memberId: string; input: unknown }> = [];
  let mediaReads = 0;
  const asset = {
    assetKey: "film", title: "Film", status: "ready", playbackUrl: "azure://cached-videos/film.mp4",
    media: { contentLength: 1024 }
  };
  const handler = runInNewContext(`${executable}; handleRequest`, {
    HttpInputError,
    Date, URL,
    requestIdFromHeader: () => "isolated-playback-test",
    requestIdHeaderName: "x-request-id",
    applyCors: () => false,
    adminKey: "configured-local-test",
    sessionStore: sessions,
    accessStore: {
      getMemberIdentity: async (id: string) => ({ role: "member", memberId: id, memberName: id }),
      chargeMemberPlayback: async (memberId: string, input: unknown) => {
        charges.push({ memberId, input });
        return { ok: true, charged: true, charge: { credits: 1 }, code: { credits: 99 } };
      }
    },
    store: {
      getAsset: async () => asset,
      getPlayback: async () => {
        mediaReads += 1;
        return { assetKey: "film", title: "Film", playbackUrl: "https://media.example/film.mp4", media: asset.media };
      }
    },
    readCookie, csrfValid, requestOrigin, sessionCookie, playbackRequiresLocalAdmission,
    localPlaybackAdmissionEnabled: false,
    isFreshReady, creditBillingEnabled: true, playbackCreditCost: () => 1,
    creditPolicyPayload: () => ({}), playbackReplayFreeHours: 24,
    playbackSubtitles, searchSource: {},
    playbackVideoCodec: async () => "hevc",
    emailAuthPaths: new Set(["/api/auth/email-register", "/api/auth/email-login", "/api/auth/forgot-password", "/api/auth/reset-password"]), membership: { identity: async (id: string) => ({ role: "member", memberId: id, memberName: id }) }, canIdentityAccessAssetKey: async () => true,
    catalogViewers: new WeakMap(), browseOnlyResponses: new WeakSet(), publicPayload: (value: unknown) => value,
    logWarn() {}, logInfo() {}, logError() {}, durationMs: () => 0,
    errorLogFields: () => ({}), internalServerErrorPayload: () => ({ error: "Isolated handler failure" })
  });
  const server = http.createServer(handler);
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  t.after(() => new Promise<void>((resolve, reject) => server.close((error) => error ? reject(error) : resolve())));
  const address = server.address();
  assert.ok(address && typeof address !== "string");
  const url = `http://127.0.0.1:${address.port}`;
  const headers = (account: typeof a, token = account.csrfToken) => ({
    cookie: `wwpdw_session=${encodeURIComponent(account.cookieValue)}`,
    origin: url,
    "x-wwpdw-csrf-token": token
  });
  return { url: `${url}/api/playback/film?line=international`, a, b, headers, charges, mediaReads: () => mediaReads };
}

test("GET and HEAD playback navigation return 405 before resolving media or recording charges", async (t) => {
  const f = await fixture(t);
  for (const method of ["GET", "HEAD"]) {
    const response = await fetch(f.url, { method, headers: { ...f.headers(f.a), origin: "https://foreign.example", "sec-fetch-site": "cross-site" } });
    assert.equal(response.status, 405, method);
    assert.equal(response.headers.get("allow"), "POST");
  }
  assert.equal(f.mediaReads(), 0);
  assert.equal(f.charges.length, 0);
});

test("POST playback rejects missing, incorrect, and different-session CSRF before media access or billing", async (t) => {
  const f = await fixture(t);
  const cases: Record<string, string>[] = [
    { cookie: f.headers(f.a).cookie, origin: "https://foreign.example" },
    { cookie: f.headers(f.a).cookie, "x-wwpdw-csrf-token": f.a.csrfToken },
    f.headers(f.a, "incorrect"),
    f.headers(f.b, f.a.csrfToken)
  ];
  for (const headers of cases) {
    const response = await fetch(f.url, { method: "POST", headers });
    assert.equal(response.status, 403);
    assert.equal((await response.json() as { error: string }).error, "Cross-site request verification failed.");
  }
  assert.equal(f.mediaReads(), 0);
  assert.equal(f.charges.length, 0);
});

test("POST playback without a session cannot resolve media or record a charge", async (t) => {
  const f = await fixture(t);
  const response = await fetch(f.url, { method: "POST", headers: { origin: "https://web.example" } });
  assert.equal(response.status, 401);
  assert.equal(f.mediaReads(), 0);
  assert.equal(f.charges.length, 0);
});

test("POST playback with the current cookie and CSRF resolves media then charges only that member", async (t) => {
  const f = await fixture(t);
  const response = await fetch(f.url, { method: "POST", headers: f.headers(f.b) });
  assert.equal(response.status, 200);
  assert.equal((await response.json() as { playbackUrl: string }).playbackUrl, "https://media.example/film.mp4");
  assert.equal(f.mediaReads(), 1);
  assert.equal(f.charges.length, 1);
  assert.equal(f.charges[0].memberId, "B");
});
