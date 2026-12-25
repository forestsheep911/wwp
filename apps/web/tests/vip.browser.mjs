// Build the web app with an empty VITE_API_BASE_URL, then run node --import tsx apps/web/tests/vip.browser.mjs.
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { randomUUID } from "node:crypto";
import { once } from "node:events";
import { mkdtemp, rm } from "node:fs/promises";
import { createRequire } from "node:module";
import net from "node:net";
import { tmpdir } from "node:os";
import path from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { fileURLToPath } from "node:url";
import { LocalSearchIndexStore } from "../../../packages/cache-store/src/index.ts";
import { preview } from "vite";
import { passwordHash } from "../../api/src/membership.ts";

const { chromium } = createRequire(import.meta.url)(process.env.WWP_PLAYWRIGHT_MODULE || "playwright");
const listener = net.createServer().listen(0, "127.0.0.1");
await once(listener, "listening");
const port = listener.address().port;
await new Promise(resolve => listener.close(resolve));
const api = `http://127.0.0.1:${port}`;
const dir = await mkdtemp(path.join(tmpdir(), "wwp-vip-browser-"));
const email = "operator@example.test";
const password = randomUUID();
let server, child, browser;
try {
  const index = new LocalSearchIndexStore(path.join(dir, "search-index.json"));
  for (const key of ["film", "short"]) {
    const sourceUrl = "https://media.example.test/" + key;
    await index.upsertResult({
      assetKey: key, title: key, source: "notion", sourceUrl, summary: "", durationLabel: "",
      updatedAt: "2026-10-01", metadata: key === "film" ? { kind: "movie" } : { catalogSection: "extras", accessGroups: ["bl"] },
      variants: [{ assetKey: key + "-video", label: "HD", kind: "video", summary: "", sourceUrl }]
    });
  }
  server = await preview({ root: fileURLToPath(new URL("..", import.meta.url)),
    preview: { host: "127.0.0.1", port: 0, proxy: { "/api": api, "/health": api } } });
  const origin = "http://127.0.0.1:" + server.httpServer.address().port;
  child = spawn(process.execPath, ["--import", "tsx", "apps/api/src/server.ts"], {
    cwd: new URL("../../../", import.meta.url), stdio: "ignore", windowsHide: true,
    env: {
      PATH: process.env.PATH, SystemRoot: process.env.SystemRoot,
      WWP_CONFIG_MODE: "injected", API_PORT: String(port), CACHE_BACKEND: "local",
      WWPDW_AUTH_BACKEND: "local", WWPDW_SESSION_BACKEND: "local", WWPDW_SEARCH_SOURCE: "mock",
      SEARCH_INDEX_BACKEND: "local", PERSON_CATALOG_BACKEND: "local", TSPDT_BROWSE_BACKEND: "local",
      WWPDW_LOCAL_DATA_DIR: dir, WWPDW_ALLOWED_WEB_ORIGINS: origin, WWPDW_WEBSITE_PEOPLE_ENABLED: "false",
      WWPDW_ADMIN_KEY: randomUUID(), WWPDW_ADMIN_CREDENTIALS: JSON.stringify({ email, passwordHash: await passwordHash(password), passwordVersion: randomUUID() })
    }
  });
  for (let i = 0; i < 50; i++) {
    if ((await fetch(api + "/health").catch(() => null))?.ok) break;
    await delay(150);
  }
  browser = await chromium.launch({ executablePath: process.env.WWP_CHROMIUM_EXECUTABLE_PATH });
  const admin = await browser.newPage({ viewport: { width: 1280, height: 900 } });
  const member = await browser.newPage({ viewport: { width: 360, height: 800 } });
  const failures = [];
  for (const page of [admin, member]) {
    page.setDefaultTimeout(5000);
    page.on("pageerror", e => failures.push(e.message));
    page.on("dialog", dialog => dialog.accept());
  }
  const signIn = async (page, action, data) => {
    const res = await page.request.post(origin + "/api/auth/email-" + action, { data, headers: { origin } });
    assert.ok(res.ok(), String(res.status()));
    return (await res.json()).auth.member?.id;
  };
  await signIn(admin, "login", { email, password });
  const memberId = await signIn(member, "register", { email: "test@example.test", name: "测试会员", password: randomUUID() });
  const click = (page, name) => page.getByRole("button", { name, exact: true }).click();
  await admin.goto(origin + "/admin/vip");
  const checkPanel = async () => {
    await admin.waitForFunction(() => {
      const selected = [...document.querySelectorAll('[role="tab"][aria-selected="true"]')].find(el => /会员管理|兑换码与重置/.test(el.innerText));
      if (!selected) return false;
      const bounds = selected.getBoundingClientRect();
      const panel = document.getElementById(selected.getAttribute("aria-controls"));
      return bounds.left >= 0 && bounds.right <= innerWidth && panel && panel.getBoundingClientRect().right <= innerWidth;
    });
  };
  await checkPanel();
  await admin.getByLabel("搜索邮箱或昵称").fill("测试会员");
  await admin.getByText("test@example.test", { exact: true }).click();
  await admin.getByLabel("增加天数").fill("2");
  await click(admin, "开通权益");
  await admin.getByText(/剩 2 天/).waitFor();
  await admin.getByLabel("增加天数").fill("1");
  await click(admin, "延长权益");
  await admin.getByText(/剩 3 天/).waitFor();
  await member.goto(origin + "/profile");
  await member.getByText("VIP 会员", { exact: true }).waitFor();
  await member.getByText("查看权益与兑换").click();

  await member.getByRole("dialog").getByText("即将到期", { exact: true }).waitFor();
  const center = member.getByRole("dialog");
  assert.doesNotMatch(await center.innerText(), /成人/);
  const cinema = center.getByLabel("选择普通影视");
  const bl = center.getByLabel("选择BL 短剧");
  const months = center.getByLabel("普通影视月数", { exact: true });
  const layout = () => Promise.all([center, center.getByLabel("关闭"), cinema, bl].map(el => el.boundingBox()));
  for (const [width, height] of [[320, 568], [390, 844], [1280, 960]]) {
    await member.setViewportSize({ width, height });
    const initial = await layout();
    if (width === 390 && process.env.WWP_VIP_SCREENSHOTS) {
      await center.screenshot({ path: path.join(process.env.WWP_VIP_SCREENSHOTS, "empty.png") });
    }
    assert.ok(await months.isDisabled());
    await cinema.check();
    if (width === 390 && process.env.WWP_VIP_SCREENSHOTS) {
      await center.screenshot({ path: path.join(process.env.WWP_VIP_SCREENSHOTS, "selected.png") });
    }
    assert.ok(await months.isEnabled());
    assert.deepEqual(await layout(), initial);
    await bl.check();
    assert.deepEqual(await layout(), initial);
    await cinema.uncheck();
    await bl.uncheck();
    assert.deepEqual(await layout(), initial);
  }
  await cinema.check();
  await center.getByLabel("选择BL 短剧").check();
  await center.getByLabel("普通影视月数", { exact: true }).fill("16");
  await center.getByLabel("BL 短剧月数", { exact: true }).fill("5");
  const slip = center.getByRole("region", { name: "开通清单" });
  await slip.getByText("¥80").waitFor();
  const requestCode = await slip.locator("code").innerText();
  for (const [width, height] of [[320,568],[375,667],[390,844],[360,800],[412,915],[1280,720],[1200,960],[640,600],[390,740],[390,820],[844,390],[568,320],[740,536]]) {
    await member.setViewportSize({ width, height });
    const measure = () => center.locator(".vip-content").evaluate(el => [el.scrollHeight-el.clientHeight, el.scrollWidth-el.clientWidth]);
    assert.deepEqual(await measure(), [0, 0], `Plan overflow at ${width}x${height}`);
    await center.getByText("兑换与记录").click();
    await center.getByPlaceholder("输入 VIP 兑换码").fill("TEST");
    assert.deepEqual(await measure(), [0, 0], `Redemption overflow at ${width}x${height}`);
    await center.getByPlaceholder("输入 VIP 兑换码").clear();
    await center.getByText("开通与续期").click();
    assert.equal(await slip.locator("code").innerText(), requestCode);
    assert.ok(await center.evaluate(el => el.scrollWidth <= el.clientWidth));
    for (const [plan, prices] of [["普通影视", [5, 13, 48]], ["BL 短剧", [3, 8, 28]]]) {
      const fees = await center.getByRole("region", { name: plan }).locator("dd").allTextContents();
      assert.deepEqual(fees.map(value => Number(value.match(/¥([0-9]+)/)?.[1])), prices);
    }
    if (process.env.WWP_VIP_SCREENSHOTS) {
      await center.screenshot({ path: path.join(process.env.WWP_VIP_SCREENSHOTS, "vip-" + width + ".png") });
    }
  }
  await member.setViewportSize({ width: 360, height: 800 });
  await admin.goto(origin + "/admin/invites");
  await admin.getByLabel("按需求码发放").fill(requestCode + "9");
  await admin.getByText(/需求码无效/).waitFor();
  await admin.getByLabel("按需求码发放").fill(requestCode);
  await admin.getByText("¥80", { exact: true }).waitFor();
  await click(admin, "已收款，生成一张兑换码");
  await admin.locator("#issued-vip-code").waitFor();
  await admin.getByText(/普通影视 VIP · 485 天、BL 短剧 VIP · 150 天/).first().waitFor();
  await admin.reload();
  await admin.getByLabel("BL 短剧 VIP").check();
  await admin.getByLabel("套餐名称").fill("双权益");
  await click(admin, "保存套餐");
  await admin.getByText("双权益 · 30 天").waitFor();
  await admin.reload();
  await admin.getByText("双权益 · 30 天").click();
  await admin.getByLabel(/生成数量/).fill("2");
  await click(admin, "生成兑换码");
  const codes = (await admin.locator("#issued-vip-code").inputValue()).split("\n");
  assert.equal(codes.length, 2);
  for (const width of [320, 390, 768, 1280]) {
    await admin.setViewportSize({ width, height: 800 });
    await checkPanel();
    assert.ok(await admin.locator("#issued-vip-code").evaluate(el => el.scrollWidth <= el.clientWidth));
  }
  await center.getByText("兑换与记录").click();
  await member.getByRole("dialog").getByPlaceholder("输入 VIP 兑换码").fill(codes[0]);
  await click(member, "兑换");
  await member.getByRole("dialog").getByText(/兑换成功/).waitFor();
  await member.getByRole("dialog").getByText("兑换与权益变更记录").waitFor();
  await member.getByRole("dialog").getByText(new RegExp(codes[0].slice(-8))).waitFor();
  for (const [width, height] of [[320, 568], [568, 320], [1280, 720]]) {
    await member.setViewportSize({ width, height });
    assert.ok(await center.locator(".vip-content").evaluate(el => el.scrollHeight <= el.clientHeight && el.scrollWidth <= el.clientWidth), `History overflow at ${width}x${height}`);
  }
  await click(admin, "刷新");
  await admin.getByText(/兑换于/).waitFor();
  await admin.locator("li").filter({ hasText: codes[1].slice(-8) }).getByRole("button", { name: "作废" }).click();
  await admin.getByText(/作废于/).waitFor();
  await admin.setViewportSize({ width: 360, height: 800 });
  await admin.goto(origin + "/admin/vip");
  await admin.getByText("test@example.test", { exact: true }).click();
  await click(admin, "设为永久");
  await admin.getByText("永久", { exact: true }).waitFor();
  await click(admin, "取消权益");
  await admin.getByText(/取消 · 普通影视/).waitFor();
  await member.getByRole("dialog").getByLabel("关闭").click();
  await member.getByText("查看权益与兑换").click();
  await member.getByRole("dialog").getByText(/已开通 1 项权益/).waitFor();
  await member.getByRole("dialog").getByText("未开通", { exact: true }).waitFor();
  for (const page of [admin, member]) {
    assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), "mobile layout overflow");
  }
  await member.evaluate(id => {
    const entry = (key, title) => ({ assetKey: key + "-video", playedAt: new Date().toISOString(), title });
    localStorage.setItem("wwpdw-playback-history", JSON.stringify([entry("short", "共享旧记录")]));
    localStorage.setItem("wwpdw-playback-history:" + id, JSON.stringify([
      entry("short", "本人可见记录"), entry("film", "已撤销权益记录")
    ]));
  }, memberId);
  await member.goto(origin + "/history");
  await member.getByText("本人可见记录").waitFor();
  assert.equal(await member.getByText(/已撤销权益记录|共享旧记录/).count(), 0);
  await member.context().clearCookies();
  await signIn(member, "register", { email: "next@example.test", name: "第二账号", password: randomUUID() });
  await member.goto(origin + "/history");
  await member.getByRole("button", { name: /第二账号/ }).waitFor();
  assert.equal(await member.getByText(/本人可见记录|已撤销权益记录|共享旧记录/).count(), 0);
  assert.deepEqual(failures, []);
  console.log("VIP admin and member browser flows passed");
} finally {
  await browser?.close();
  if (child && child.exitCode === null && !child.signalCode) {
    const stopped = once(child, "exit");
    child.kill();
    await stopped;
  }
  await server?.close();
  await rm(dir, { recursive: true, force: true });
}
