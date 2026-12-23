// Run from the workspace root after a same-origin web build. All accounts and data are disposable.
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { randomUUID } from "node:crypto";
import { once } from "node:events";
import { mkdtemp, rm, readFile, writeFile, rename } from "node:fs/promises";
import { createRequire } from "node:module";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { preview } from "vite";

const require = createRequire(import.meta.url);
const { chromium, expect } = require("playwright/test");
const { createProxyHandler } = require("../../../api/proxy/proxy.js");
const dir = await mkdtemp(join(tmpdir(), "wwp-login-"));
const password = randomUUID();
let server, api, browser, proxy, closed, native, nativeClosed, origin;
const stop = () => {
  if (native?.exitCode === null && !native.signalCode) native.kill();
  if (api?.exitCode === null && !api.signalCode) api.kill();
};
process.once("exit", stop);
for (const signal of ["SIGINT", "SIGTERM"])
  process.once(signal, () => {
    stop();
    void browser?.close();
    process.exitCode = 1;
  });
try {
  server = await preview({
    root: fileURLToPath(new URL("../", import.meta.url)),
    configFile: false,
    preview: { host: "127.0.0.1", port: 0 },
    plugins: [
      {
        name: "local-device-bff",
        configurePreviewServer(vite) {
          vite.middlewares.use(async (req, res, next) => {
            if (!req.url.startsWith("/api/")) return next();
            if (!proxy) return res.writeHead(503).end();
            try {
              const url = new URL(req.url, origin);
              const chunks = [];
              for await (const chunk of req) chunks.push(chunk);
              const context = {
                bindingData: { path: url.pathname.slice(5) },
                log: Object.assign(() => {}, { error: console.error }),
              };
              await proxy(context, {
                url: url.href,
                method: req.method,
                headers: req.headers,
                rawBody: Buffer.concat(chunks),
              });
              res
                .writeHead(context.res.status, context.res.headers)
                .end(context.res.body);
            } catch (error) {
              next(error);
            }
          });
        },
      },
    ],
  });
  origin = "http://127.0.0.1:" + server.httpServer.address().port;
  // Bind the isolated API to loopback and let the OS allocate the port.
  const launch = `
    import {Server} from "node:http";
    const listen = Server.prototype.listen;
    Server.prototype.listen = function(port, callback) {
      Server.prototype.listen = listen;
      return listen.call(this, 0, "127.0.0.1", () => {
        process.send(this.address().port);
        callback();
      });
    };
    const { passwordHash } = await import("./apps/api/src/membership.ts");
    process.env.WWPDW_ADMIN_CREDENTIALS = JSON.stringify({
      email:"admin@example.test", passwordHash:await passwordHash(process.env.FIXTURE_PASSWORD),
      passwordVersion:crypto.randomUUID()
    });
    delete process.env.FIXTURE_PASSWORD;
    process.on("disconnect", () => process.exit());
    await import("./apps/api/src/server.ts");
  `;
  api = spawn(
    process.execPath,
    ["--import", "tsx", "--input-type=module", "--eval", launch],
    {
      cwd: new URL("../../../", import.meta.url),
      stdio: ["ignore", "ignore", "ignore", "ipc"],
      windowsHide: true,
      env: {
        PATH: process.env.PATH,
        SystemRoot: process.env.SystemRoot,
        WWP_CONFIG_MODE: "injected",
        CACHE_BACKEND: "local",
        WWPDW_AUTH_BACKEND: "local",
        WWPDW_SESSION_BACKEND: "local",
        WWPDW_SEARCH_SOURCE: "mock",
        SEARCH_INDEX_BACKEND: "local",
        PERSON_CATALOG_BACKEND: "local",
        TSPDT_BROWSE_BACKEND: "local",
        WWPDW_LOCAL_DATA_DIR: dir,
        WWPDW_ALLOWED_WEB_ORIGINS: origin,
        FIXTURE_PASSWORD: password,
        WWPDW_ADMIN_KEY: randomUUID(),
        WWPDW_WEBSITE_PEOPLE_ENABLED: "false",
      },
    },
  );
  closed = once(api, "close");
  const [port] = await Promise.race([
    once(api, "message", { signal: AbortSignal.timeout(12000) }),
    closed,
  ]);
  assert.ok(Number.isInteger(port) && port > 1024, "Local API startup failed");
  proxy = createProxyHandler({
    env: {
      WWPDW_PUBLIC_WEB_ORIGIN: origin,
      WWPDW_ORIGIN_API_BASE_URL: "http://127.0.0.1:" + port,
    },
  });
  browser = await chromium.launch({ executablePath: process.env.CHROME });
  const clients = [];
  const errors = [];
  const profile = (p) => p.getByRole("button", { name: /账号与设备/ });
  const email = (p) => p.getByLabel("邮箱", { exact: true });
  async function login(p, register = false, address = "viewer@example.test") {
    if (register) {
      await p.getByRole("button", { name: "注册", exact: true }).click();
      await p.getByLabel("显示名").fill("Viewer");
      await p.getByLabel("确认密码").fill(password);
    }
    await email(p).fill(address);
    await p.getByLabel("密码", { exact: true }).fill(password);
    await p.locator("button[type=submit]").click();
  }
  async function devices(p) {
    const res = await p.request.get(origin + "/api/auth/devices");
    assert.equal(res.status(), 200);
    return (await res.json()).devices.filter((d) => d.activeCount);
  }
  async function newProfile(i) {
    const p = await browser.newPage({
      viewport: { width: i === 3 ? 390 : 1280, height: 844 },
    });
    p.setDefaultTimeout(8000);
    p.on("pageerror", (e) => errors.push(e.name));

    await p.route("**/*", (route) =>
      new URL(route.request().url()).origin === origin
        ? route.continue()
        : route.abort(),
    );
    await p.goto(origin + "/profile");
    return p;
  }
  for (let i = 0; i < 4; i++) {
    const p = await newProfile(i);
    clients.push(p);
    await login(p, i === 0);
    if (i < 3) await expect(profile(p)).toBeVisible();
  }
  const [first, second, third, fourth] = clients;
  const ids = await Promise.all(
    clients
      .slice(0, 3)
      .map(async (p) => (await devices(p)).find((d) => d.current).id),
  );
  assert.equal(new Set(ids).size, 3);
  assert.equal(
    (await first.request.get(origin + "/api/admin/devices")).status(),
    403,
  );
  const confirm = fourth.getByRole("button", { name: "退出所选设备并登录" });
  await expect(confirm).toBeDisabled();
  await fourth.getByText("#" + ids[0].slice(0, 6), { exact: false }).click();
  await fourth.getByText("取消登录").click();
  assert.equal((await devices(first)).length, 3);
  await login(fourth);
  await expect(confirm).toBeDisabled();
  await fourth.getByText("#" + ids[1].slice(0, 6), { exact: false }).click();
  await confirm.click();
  await expect(profile(fourth)).toBeVisible();
  await second.reload();
  await expect(email(second)).toBeVisible();
  await expect(second.getByText(/新设备登录时替换了本设备/)).toBeVisible();
  const active = await devices(fourth);
  assert.equal(active.length, 3);
  assert.ok(
    active.some((d) => d.id === ids[0]) && active.some((d) => d.id === ids[2]),
  );
  await profile(fourth).click();
  const dialog = fourth.getByRole("dialog");
  await expect(dialog.getByText("已登录 3 台设备 · 最多 3 台")).toBeVisible();
  await expect(dialog.getByText(/^最近登录 /)).toHaveCount(3);
  await expect(dialog.getByText(/^最近活跃 /)).toHaveCount(3);
  const remove = dialog
    .getByText("#" + ids[2].slice(0, 6))
    .locator("../../..")
    .getByRole("button", { name: "移除" });
  fourth.once("dialog", (d) => d.dismiss());
  await remove.click();
  assert.equal((await devices(third)).length, 3);
  fourth.once("dialog", (d) => d.accept());
  await remove.click();
  await expect(dialog.getByText(/已登录 2 台设备/)).toBeVisible();
  await third.reload();
  await expect(email(third)).toBeVisible();
  await expect(third.getByText(/本设备已在其他设备上被移除/)).toBeVisible();
  await login(second);
  await expect(profile(second)).toBeVisible();
  assert.equal((await devices(second)).find((d) => d.current).id, ids[1]);
  assert.equal((await devices(first)).length, 3);
  console.log("PASS four member profiles through BFF and local API");
  if (process.argv.includes("--mac")) {
    assert.equal(process.platform, "darwin");
    native = spawn(".local-data/apple/MacDeviceChecks", ["-emailOnlyFixture"], {
      stdio: ["pipe", "pipe", "inherit"],
      env: {
        ...process.env,
        WWP_FIXTURE_PORT: new URL(origin).port,
        WWP_FIXTURE_PASSWORD: password,
        WWP_REPLACE_SUFFIX: ids[1].slice(0, 6),
      },
    });
    nativeClosed = once(native, "close");
    const [ready] = await Promise.race([
      once(native.stdout, "data", { signal: AbortSignal.timeout(15000) }),
      nativeClosed,
    ]);
    assert.equal(String(ready), "ready");
    await second.reload();
    await expect(email(second)).toBeVisible();
    const shared = await devices(fourth);
    assert.equal(shared.length, 3);
    assert.ok(shared.some((d) => d.device.startsWith("macOS App · ")));
  }
  let admin;
  for (let i = 0; i < 4; i++) {
    admin = await newProfile(i);
    await login(admin, false, "admin@example.test");
    await expect(
      admin.getByRole("button", { name: /^登录设备/ }),
    ).toBeVisible();
  }
  await admin.getByRole("button", { name: /^登录设备/ }).click();
  const management = admin.getByRole("dialog");
  await expect(
    management.getByText("已登录 7 台设备", { exact: true }),
  ).toBeVisible();
  await management.getByLabel("筛选登录设备").fill("Viewer");
  await expect(management.getByRole("button", { name: "移除" })).toHaveCount(3);
  await management.getByLabel("筛选登录设备").fill(ids[0].slice(0, 6));
  admin.once("dialog", (d) => d.accept());
  await management.getByRole("button", { name: "移除" }).click();
  await expect(
    management.getByText("已登录 6 台设备", { exact: true }),
  ).toBeVisible();
  await first.reload();
  await expect(email(first)).toBeVisible();
  await expect(first.getByText(/管理员已移除本设备/)).toBeVisible();
  assert.equal((await devices(fourth)).length, 2);
  if (native) {
    await fourth.reload();
    await profile(fourth).click();
    await expect(dialog.getByText(/macOS App · [A-Za-z0-9]/)).toBeVisible();
    fourth.once("dialog", (d) => d.accept());
    await dialog.getByRole("button", { name: "移除" }).click();
    await expect(dialog.getByText(/已登录 1 台设备/)).toBeVisible();
    native.stdin.end("check\n");
    assert.equal((await nativeClosed)[0], 0);
    console.log(
      "PASS macOS replaces a browser and is removed from another browser",
    );
  }
  // Seed only this fixture's disposable local store with pre-admission sessions.
  const old = await newProfile(0);
  const address = "legacy@example.test";
  await login(old, true, address);
  await expect(profile(old)).toBeVisible();
  const [original] = await devices(old);
  const file = join(dir, "session-state.json");
  const state = JSON.parse(await readFile(file, "utf8"));
  const saved = Object.values(state.sessions).find(
    (row) => row.deviceId === original.id,
  );
  assert.ok(saved);
  delete saved.deviceLimitChecked;
  delete saved.deviceId;
  for (let n = 1; n <= 4; n++) {
    const id = randomUUID();
    state.sessions[id] = { ...saved, id, device: "Legacy " + n };
  }
  await writeFile(file + ".seed", JSON.stringify(state));
  await rename(file + ".seed", file);
  await old.reload();
  const review = old.getByRole("dialog");
  await expect(review.getByText(/请移除 2 台/)).toBeVisible();
  old.once("dialog", (d) => d.accept());
  await review
    .getByText(/Legacy 1/)
    .locator("../..")
    .getByRole("button", { name: "移除" })
    .click();
  await expect(review.getByText(/请移除 1 台/)).toBeVisible();
  const incoming = await newProfile(3);
  await login(incoming, false, address);
  const replace = incoming.getByRole("button", { name: "退出所选设备并登录" });
  await incoming.getByText(/Legacy 2/).click();
  await expect(replace).toBeDisabled();
  await incoming.getByText(/Legacy 3/).click();
  await expect(replace).toBeEnabled();
  await incoming.getByText("取消登录").click();
  assert.equal((await devices(old)).length, 4);
  await login(incoming, false, address);
  await incoming.getByText(/Legacy 2/).click();
  await incoming.getByText(/Legacy 3/).click();
  await replace.click();
  await expect(profile(incoming)).toBeVisible();
  const retained = await devices(old);
  assert.equal(retained.length, 3);
  assert.ok(retained.some((d) => d.current && d.id === original.id));
  assert.ok(retained.some((d) => d.device === "Legacy 4"));
  await old.reload();
  await expect(profile(old)).toBeVisible();
  await expect(review).toHaveCount(0);
  console.log(
    "PASS upgrade of five existing sessions, cancellation and selective replacement",
  );
  assert.deepEqual(errors, []);
  console.log(
    "PASS four concurrent administrator profiles and scoped member removal",
  );
} finally {
  stop();
  await browser?.close();
  await server?.close();
  if (closed) await closed;
  if (nativeClosed) await nativeClosed;
  await rm(dir, { recursive: true, force: true });
}
