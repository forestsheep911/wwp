// Run from repository root with node --import tsx. All state lives in an isolated temporary folder.
import { createServer } from "node:http";
import { spawn } from "node:child_process";
import { randomUUID } from "node:crypto";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { handleMemberProgress } from "../api/src/member-progress.ts";
import { LocalCollectionDocumentStore } from "../../packages/cache-store/src/member-collection-store.ts";

const root = await mkdtemp(join(tmpdir(), "wwp-devices-"));
const store = new LocalCollectionDocumentStore(root);
const sessions = new Map();
let reads = 0, writes = 0, failedOnce = false;
let origin;
const server = createServer(async (req, res) => {
  const send = (value, status = 200) => {
    res.writeHead(status, { "Content-Type": "application/json" });
    res.end(JSON.stringify(value));
  };
  if (req.method === "POST" && req.headers.origin !== origin) return send({}, 403);
  if (req.url === "/api/auth/email-login" && req.method === "POST") {
    let raw = "";
    for await (const part of req) raw += part;
    let email;
    try { email = JSON.parse(raw).email; } catch { return send({}, 400); }
    if (!["one@example.test", "two@example.test", "retry@example.test"].includes(email)) return send({}, 401);
    const cookie = "wwpdw_session=" + randomUUID();
    const csrfToken = randomUUID();
    const auth = { role: "member", member: { id: email, name: "测试会员", canPlay: true } };
    sessions.set(cookie, { ...auth, csrfToken });
    res.setHeader("Set-Cookie", cookie + "; Path=/; HttpOnly; SameSite=Lax");
    return send({ auth, csrfToken });
  }
  const key = req.headers.cookie;
  const session = sessions.get(key);
  if (!session) return send({}, 401);
  if (req.method === "POST" && req.headers["x-wwpdw-csrf-token"] !== session.csrfToken) return send({}, 403);
  if (req.url === "/api/auth/check") return send(session);
  if (req.url === "/api/auth/logout") {
    sessions.delete(key);
    return send({ ok: true });
  }
  if (req.url === "/api/member/progress") {
    if (req.method === "GET") reads++; else writes++;
    if (session.member.id === "retry@example.test" && req.method === "POST" && !failedOnce) {
      failedOnce = true;
      req.resume();
      return send({}, 503);
    }
    return handleMemberProgress(req, res, { role: session.role, memberId: session.member.id }, store);
  }
  if (decodeURIComponent(req.url) === "/api/library-assets/w_123") return send({result: {
    assetKey:"work", publicId:"w_123", title:"极夜之湖",
    variants:[{assetKey:"episode/2", label:"第二集"}, {assetKey:"episode/1", label:"第一集"}]
  }});
  if (req.url?.startsWith("/api/browse-assets")) return send({ results: [] });
  send({}, 404);
});
server.listen(0, "127.0.0.1", () => {
  const port = String(server.address().port);
  origin = "http://127.0.0.1:" + port;
  const command = process.argv.slice(2);
  const runner = spawn(command[0], command.slice(1), {
    stdio: "inherit", env: { ...process.env, WWP_FIXTURE_PORT: port, TEST_RUNNER_WWP_FIXTURE_PORT: port }
  });
  for (const signal of ["SIGINT", "SIGTERM"]) process.once(signal, () => runner.kill(signal));
  runner.on("error", error => console.error(error.message));
  runner.on("close", code => {
    server.close(async () => {
      await rm(root, { recursive: true, force: true });
      console.log({ reads, writes, activeSessions: sessions.size });
      process.exitCode = sessions.size || !reads || !writes ? 1 : (code ?? 1);
    });
  });
});
