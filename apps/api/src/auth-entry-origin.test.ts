import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import http from "node:http";
import { createRequire } from "node:module";
import test, { type TestContext } from "node:test";
import { runInNewContext } from "node:vm";
import ts from "typescript";
import { HttpInputError } from "./http-input.js";
import { publicAuthRequestAllowed } from "./auth-http.js";

const { createProxyHandler } = createRequire(import.meta.url)("../../../api/proxy/proxy.js");

const source = readFileSync(new URL("./server.ts", import.meta.url), "utf8");
const parsed = ts.createSourceFile("server.ts", source, ts.ScriptTarget.Latest, true);
const executable = ts.transpile(["handleRequest", "sendJson"].map((name) => {
  const declaration = parsed.statements.find((node) => ts.isFunctionDeclaration(node) && node.name?.text === name);
  assert.ok(declaration);
  return declaration.getText(parsed);
}).join("\n"), { target: ts.ScriptTarget.ES2022 });
const origins = new Set(["https://web.example", "http://localhost:43187", "http://127.0.0.1:43187", "https://home.example"]);

async function fixture(t: TestContext) {
  const calls: string[] = [];
  const authHandler = async (request: http.IncomingMessage, response: http.ServerResponse) => {
    calls.push(request.url ?? "");
    response.writeHead(200, { "content-type": "application/json", "set-cookie": "wwpdw_session=isolated-test; HttpOnly; SameSite=None; Secure" });
    response.end('{"ok":true}');
  };
  const handler = runInNewContext(`${executable}; handleRequest`, {
    HttpInputError,
    Date, URL,
    requestIdHeaderName: "x-request-id",
    requestIdFromHeader: () => "isolated-origin-test",
    applyCors: () => false,
    publicAuthRequestAllowed: (request: http.IncomingMessage) => publicAuthRequestAllowed(request, origins),
    handleLogin: authHandler,
    handleEmailAuth: authHandler,
    handleResetMemberPasscode: authHandler,
    emailAuthPaths: new Set(["/api/auth/email-register", "/api/auth/email-login", "/api/auth/forgot-password", "/api/auth/reset-password"]), catalogViewers: new WeakMap(), browseOnlyResponses: new WeakSet(), publicPayload: (value: unknown) => value,
    logInfo() {}, logError() {}, durationMs: () => 0,
    errorLogFields: () => ({}), internalServerErrorPayload: () => ({ error: "isolated failure" })
  });
  const server = http.createServer(handler);
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  t.after(() => new Promise<void>((resolve, reject) => server.close((error) => error ? reject(error) : resolve())));
  const address = server.address();
  assert.ok(address && typeof address !== "string");
  return { calls, url: `http://127.0.0.1:${address.port}` };
}

test("public authentication entrypoints reject foreign and opaque browser origins before issuing cookies", async (t) => {
  const f = await fixture(t);
  for (const route of ["login", "email-register", "email-login", "forgot-password", "reset-password", "reset-passcode"]) {
    for (const headers of [
      { origin: "https://attacker.example", "sec-fetch-site": "cross-site" },
      { origin: "https://attacker.example", "sec-fetch-site": "same-origin" },
      { origin: "null" },
      { origin: "https://attacker.example", "x-forwarded-host": "web.example", "x-forwarded-proto": "https" },
      { "sec-fetch-site": "cross-site" }
    ] as Record<string, string>[]) {
      const response = await fetch(`${f.url}/api/auth/${route}`, { method: "POST", headers: { "content-type": "text/plain", ...headers }, body: '{"passcode":"isolated-test","padding":"=value"}' });
      assert.equal(response.status, 403, `${route}: ${JSON.stringify(headers)}`);
      assert.equal(response.headers.get("set-cookie"), null);
      assert.equal(f.calls.length, 0);
    }
  }
});

test("configured production and home origins plus originless CLI authentication remain accepted", async (t) => {
  const f = await fixture(t);
  for (const route of ["login", "email-register", "email-login", "forgot-password", "reset-password", "reset-passcode"]) {
    for (const headers of [
      { origin: "https://web.example", "sec-fetch-site": "cross-site" },
      { origin: "http://localhost:43187", "sec-fetch-site": "same-origin" },
      { origin: "http://127.0.0.1:43187", "sec-fetch-site": "same-origin" },
      { origin: "https://home.example", "sec-fetch-site": "cross-site" },
      {}
    ] as Record<string, string>[]) {
      const response = await fetch(`${f.url}/api/auth/${route}`, { method: "POST", headers: { "content-type": "application/json", ...headers }, body: "{}" });
      assert.equal(response.status, 200, `${route}: ${JSON.stringify(headers)}`);
      assert.match(response.headers.get("set-cookie") ?? "", /wwpdw_session=/);
    }
  }
  assert.equal(f.calls.length, 30);
});

test("the BFF and API boundary accept the existing CLI login but reject a cross-site cookie-setting request", async (t) => {
  const f = await fixture(t);
  const proxy = createProxyHandler({ env: { WWPDW_ORIGIN_API_BASE_URL: f.url, WWPDW_PUBLIC_WEB_ORIGIN: "https://web.example" } });
  for (const [headers, expectedStatus] of [
    [{}, 200],
    [{ origin: "https://web.example", "sec-fetch-site": "cross-site" }, 200],
    [{ origin: "https://attacker.example", "sec-fetch-site": "same-origin" }, 403],
    [{ "sec-fetch-site": "cross-site" }, 403]
  ] as const) {
    const log = Object.assign(() => {}, { error() {} });
    const context = { bindingData: { path: "auth/login" }, log } as { bindingData: { path: string }; log: typeof log; res?: { status: number; headers: Record<string, string> } };
    const previousCalls = f.calls.length;
    await proxy(context, {
      url: "https://web.example/api/auth/login", method: "POST", headers: { "content-type": "text/plain", ...headers }, rawBody: '{"passcode":"isolated-test","padding":"=value"}'
    });
    assert.equal(context.res?.status, expectedStatus);
    if (expectedStatus === 200) {
      assert.equal(f.calls.length, previousCalls + 1);
      assert.match(context.res!.headers["Set-Cookie"], /SameSite=Lax/);
    } else {
      assert.equal(f.calls.length, previousCalls);
      assert.equal(context.res!.headers["Set-Cookie"], undefined);
    }
  }
});
