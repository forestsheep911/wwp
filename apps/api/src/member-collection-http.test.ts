import assert from "node:assert/strict";
import http from "node:http";
import { once } from "node:events";
import test, { type TestContext } from "node:test";
import { CollectionConflict } from "@wwpdw/cache-store";
import { handleMemberCollection } from "./member-collection-http.js";
import type { MemberCollectionService } from "./member-collection.js";

async function endpoint(t: TestContext, options: { role?: string; fail?: Error } = {}) {
  const calls: Array<{ method: string; args: unknown[] }> = [];
  const service = Object.fromEntries(["get", "preview", "commit", "undo", "mark"].map(method => [method, async (...args: unknown[]) => {
    calls.push({ method, args });
    if (options.fail) throw options.fail;
    return { entries: [], revision: "1" };
  }])) as unknown as MemberCollectionService;
  const server = http.createServer((request, response) => {
    void handleMemberCollection(request, response, request.url!, { role: options.role ?? "member", memberId: "member-test" }, service);
  });
  server.listen(0, "127.0.0.1");
  await once(server, "listening");
  t.after(() => new Promise<void>((resolve, reject) => server.close(error => error ? reject(error) : resolve())));
  const address = server.address();
  assert.ok(address && typeof address !== "string");
  const send = (path = "", body?: string, method = "POST") => fetch(`http://127.0.0.1:${address.port}/api/member/collection${path}`, {
    method, headers: { "Content-Type": "application/json" }, body
  });
  return { calls, send };
}

test("collection endpoints reject non-object and invalid JSON bodies with 400 before calling storage", async t => {
  const { send, calls } = await endpoint(t);
  for (const path of ["/preview", "/commit", "/undo", "/mark"]) {
    for (const body of ["null", "[]", "1", '"text"', "true", "{", ""]) {
      const response = await send(path, body);
      assert.equal(response.status, 400, `${path}: ${body}`);
      assert.match(response.headers.get("cache-control")!, /no-store/);
      await response.json();
    }
  }
  assert.equal(calls.length, 0);
});

test("collection mark validates required fields and scopes valid writes to the authenticated account", async t => {
  const { send, calls } = await endpoint(t);
  const invalid = await send("/mark", JSON.stringify({ assetKey: "work", mark: "watched" }));
  assert.equal(invalid.status, 400);
  await invalid.json();
  assert.equal(calls.length, 0);
  const response = await send("/mark", JSON.stringify({ assetKey: "work", mark: "watched", active: true, revision: "0" }));
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), { entries: [], revision: "1" });
  assert.deepEqual(calls, [{ method: "mark", args: ["member:member-test", "work", "watched", true, "0"] }]);
});

test("collection conflicts remain 409 and unexpected storage failures remain private 503 errors", async t => {
  for (const [fail, status] of [[new CollectionConflict(), 409], [new Error("private storage credential failure"), 503]] as const) {
    const { send } = await endpoint(t, { fail });
    const response = await send("", undefined, "GET");
    assert.equal(response.status, status);
    const body = await response.text();
    assert.doesNotMatch(body, /private storage credential/);
    assert.match(body, /error/);
  }
});

test("collection permissions and unsupported methods do not call storage", async t => {
  const guest = await endpoint(t, { role: "guest" });
  const denied = await guest.send("", undefined, "GET");
  assert.equal(denied.status, 403);
  await denied.json();
  assert.equal(guest.calls.length, 0);
  const member = await endpoint(t);
  const unsupported = await member.send("", undefined, "DELETE");
  assert.equal(unsupported.status, 405);
  await unsupported.json();
  assert.equal(member.calls.length, 0);
});
