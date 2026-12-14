import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import http from "node:http";
import test, { type TestContext } from "node:test";
import { runInNewContext } from "node:vm";
import ts from "typescript";
import { HttpInputError, maximumJsonBodyBytes, readJsonObjectBody } from "./http-input.js";

const source = ts.createSourceFile("server.ts", readFileSync(new URL("./server.ts", import.meta.url), "utf8"), ts.ScriptTarget.Latest, true);
const executable = ts.transpile(["handleRequest", "sendJson", "readBody"].map(name => {
  const declaration = source.statements.find(node => ts.isFunctionDeclaration(node) && node.name?.text === name);
  assert.ok(declaration, name);
  return declaration.getText(source);
}).join("\n"), { target: ts.ScriptTarget.ES2022 });

async function fixture(t: TestContext, fail = false) {
  let acceptedBodies = 0;
  let readBody!: (request: http.IncomingMessage) => Promise<unknown>;
  const state = {
    URL, Date, HttpInputError, readJsonObjectBody,
    requestIdFromHeader: () => "input-test",
    requestIdHeaderName: "x-request-id",
    applyCors: () => false,
    publicAuthRequestAllowed: () => true,
    emailAuthPaths: new Set(["/api/auth/email-register", "/api/auth/email-login", "/api/auth/forgot-password", "/api/auth/reset-password"]), catalogViewers: new WeakMap(), browseOnlyResponses: new WeakSet(), publicPayload: (value: unknown) => value,
    handleLogin: async (request: http.IncomingMessage, response: http.ServerResponse) => {
      const body = await readBody(request);
      if (fail) throw new Error("private storage detail");
      acceptedBodies++;
      response.setHeader("content-type", "application/json");
      response.end(JSON.stringify(body));
    },
    logError() {}, logInfo() {}, errorLogFields: () => ({}), durationMs: () => 0,
    internalServerErrorPayload: () => ({ error: "Internal server error.", requestId: "input-test" })
  };
  const runtime = runInNewContext(`${executable}; ({ handleRequest, readBody })`, state);
  readBody = runtime.readBody;
  const server = http.createServer(runtime.handleRequest);
  await new Promise<void>(resolve => server.listen(0, "127.0.0.1", resolve));
  t.after(() => new Promise<void>((resolve, reject) => {
    server.closeAllConnections();
    server.close(error => error ? reject(error) : resolve());
  }));
  const address = server.address();
  assert.ok(address && typeof address !== "string");
  const origin = `http://127.0.0.1:${address.port}`;
  return { origin, acceptedBodies: () => acceptedBodies, send: (body: string) => fetch(origin + "/api/auth/login", { method: "POST", body }) };
}

test("malformed and non-object JSON receive 400 without executing a successful write", async t => {
  const f = await fixture(t);
  for (const body of ["{", "null", "[]", "true", "1", '"text"']) {
    const response = await f.send(body);
    assert.equal(response.status, 400, body);
    assert.equal((await response.json() as { requestId: string }).requestId, "input-test");
  }
  assert.equal(f.acceptedBodies(), 0);
  const empty = await f.send("");
  assert.equal(empty.status, 200);
  assert.deepEqual(await empty.json(), {});
});

test("body size boundary returns a usable 413 and the next request still succeeds", async t => {
  const f = await fixture(t);
  const exact = JSON.stringify({ text: "x".repeat(maximumJsonBodyBytes - 11) });
  assert.equal(Buffer.byteLength(exact), maximumJsonBodyBytes);
  const accepted = await f.send(exact);
  assert.equal(accepted.status, 200);
  await accepted.text();
  const oversized = await f.send(exact + " ");
  assert.equal(oversized.status, 413);
  assert.equal(oversized.headers.get("connection"), "close");
  await oversized.text();
  assert.equal(f.acceptedBodies(), 1);
  const next = await f.send("{}");
  assert.equal(next.status, 200);
  await next.text();
});

test("malformed URL encoding returns 400 before authentication or route handlers", async t => {
  const f = await fixture(t);
  for (const path of ["/api/people/%", "/api/people/%FF", "/api/people/%E0%A4%A"]) {
    const response = await fetch(f.origin + path);
    assert.equal(response.status, 400, path);
    await response.text();
  }
  assert.equal(f.acceptedBodies(), 0);
});

test("malformed Host cannot reject the async request callback or stop later requests", async t => {
  const f = await fixture(t);
  const status = await new Promise<number>((resolve, reject) => {
    const request = http.request(f.origin + "/api/auth/login", { method: "POST", headers: { host: "[" } }, response => {
      response.resume(); response.once("end", () => resolve(response.statusCode!));
    });
    request.once("error", reject); request.end("{}");
  });
  assert.equal(status, 200);
  const next = await f.send("{}");
  assert.equal(next.status, 200); await next.text();
});

test("unexpected storage errors remain 500 without leaking internal detail", async t => {
  const f = await fixture(t, true);
  const response = await f.send("{}");
  assert.equal(response.status, 500);
  assert.doesNotMatch(await response.text(), /private storage detail/);
});
