// Run after building with VITE_API_BASE_URL="".
import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { fileURLToPath } from "node:url";
import { preview } from "vite";

const { chromium } = createRequire(import.meta.url)(process.env.WWP_PLAYWRIGHT_MODULE || "playwright");
const server = await preview({
  root: fileURLToPath(new URL("..", import.meta.url)),
  configFile: false, preview: { host: "127.0.0.1", port: 0 }
});
let browser;
try {
  browser = await chromium.launch({ executablePath: process.env.WWP_CHROMIUM });
  const page = await browser.newPage({ viewport: { width: 390, height: 844 } });
  const errors = [];
  page.on("pageerror", error => { console.error(error.stack); errors.push(error.message); });
  let member = "Alice", status = 200, probes = 0, title = "第一部电影";
  let resume;
  let blocked = new Promise(resolve => { resume = resolve; });
  let feed, health;
  await page.route("**/api/**", async route => {
    const path = new URL(route.request().url()).pathname;
    if (path === "/api/auth/check") {
      await blocked;
      return route.fulfill({ status, json: { ok: true, role: "member", member: { id: member, name: member } } });
    }
    if (path === "/api/health") { probes++; await health; }
    if (path === "/api/browse-assets") {
      await feed;
      return route.fulfill({ json: { results: [{ assetKey: "movie", title, source: "notion", summary: "", durationLabel: "", updatedAt: "2026-12-01" }] } });
    }
    return route.fulfill({ json: { requests: [], revision: "0", entries: [], items: [], results: [], notices: [], people: [], sessions: [] } });
  });
  const dialog = page.getByRole("dialog");
  const hint = page.getByText("正在连接…", { exact: true });
  const movie = page.getByText(title, { exact: true }).first();
  await page.goto(server.resolvedUrls.local[0]);
  await page.locator("main[aria-busy=true]").waitFor();
  assert.equal(await hint.count(), 0);
  await hint.waitFor({ timeout: 4500 });
  assert.equal(await dialog.count(), 0);
  await dialog.waitFor({ timeout: 6000 });
  assert.ok(await dialog.getByText("正在连接…").isVisible());
  const popcorn = dialog.locator(".cinema-popcorn");
  await popcorn.waitFor();
  assert.equal(await dialog.locator("summary").count(), 0);
  assert.ok(await popcorn.evaluate(svg => svg.getAnimations({ subtree: true }).length > 0));
  await page.emulateMedia({ reducedMotion: "reduce" });
  await page.waitForFunction(() => matchMedia("(prefers-reduced-motion: reduce)").matches &&
    document.querySelector(".cinema-popcorn").getAnimations({ subtree: true }).length === 0, null, { timeout: 2000 });
  assert.equal(await popcorn.evaluate(svg => svg.getAnimations({ subtree: true }).length), 0);
  await page.emulateMedia({ reducedMotion: "no-preference" });
  resume();
  await movie.waitFor({ timeout: 4000 });
  assert.equal(await dialog.count(), 0);
  await page.evaluate(() => window.dispatchEvent(new Event("focus")));
  await page.waitForTimeout(200);
  assert.equal(probes, 0);
  feed = new Promise(resolve => { resume = resolve; });
  await page.reload();
  await movie.waitFor({ timeout: 3000 });
  title = "第二部电影";
  resume();
  await page.getByText(title, { exact: true }).first().waitFor({ timeout: 3000 });
  status = 503;
  await page.reload();
  const retry = page.getByRole("button", { name: "重新连接" });
  await retry.waitFor({ timeout: 3000 });
  member = "Bob";
  status = 200;
  feed = new Promise(resolve => { resume = resolve; });
  await retry.click();
  await page.locator(".cinema-home").waitFor({ timeout: 3000 });
  assert.equal(await page.getByText(title, { exact: true }).count(), 0);
  title = "第三部电影";
  resume();
  await page.getByText(title, { exact: true }).first().waitFor({ timeout: 3000 });
  health = new Promise(resolve => { resume = resolve; });
  await page.evaluate(() => {
    const now = Date.now();
    Date.now = () => now + 601_000;
    window.dispatchEvent(new Event("focus"));
    document.dispatchEvent(new Event("visibilitychange"));
  });
  await page.waitForTimeout(8300);
  assert.equal(probes, 1);
  assert.equal(await dialog.count(), 0);
  assert.equal(await hint.count(), 0);
  resume();
  status = 401;
  await page.reload();
  await page.locator('input[type="email"]').first().waitFor({ timeout: 3000 });
  assert.equal(await page.evaluate(() => Object.keys(sessionStorage).some(k => k.includes(":home:"))), false);
  assert.deepEqual(errors, []);
  console.log("Connection delays, cache refresh, retry, account isolation and sign-out passed.");
} finally {
  await browser?.close();
  server.httpServer.close();
}
