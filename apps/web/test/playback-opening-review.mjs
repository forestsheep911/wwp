// Run against a local Vite server with Playwright available via Node resolution.
// All API calls are intercepted; this does not consume real playback seats or credits.
import assert from "node:assert/strict";
import { createRequire } from "node:module";

const { chromium, expect } = createRequire(import.meta.url)("playwright/test");
const origin = process.env.WWP_REVIEW_ORIGIN ?? "http://127.0.0.1:5294";
const title = "播放线路交接测试";
const assetKey = "video-test";
const entries = [{ kind: "video", id: "v_test", key: assetKey, title, path: "/watch/v_test", aliases: [] }];
const asset = { assetKey, title, status: "ready", line: "domestic", preparedLines: ["domestic", "international"] };
const browser = await chromium.launch({ headless: true, channel: process.env.WWP_REVIEW_BROWSER ?? "chromium" });

async function scenario(name, run, { billingEnabled = false, blockPopup = false } = {}) {
  const context = await browser.newContext();
  context.setDefaultTimeout(10_000);
  const calls = [];
  const errors = [];
  context.on("page", (page) => page.on("pageerror", (error) => errors.push(error.stack)));
  // The remembered line deliberately disagrees with the explicit domestic selection.
  await context.addInitScript(() => {
    if (location.protocol === "http:") localStorage.setItem("wwpdw-playback-line", "international");
  });
  if (blockPopup) await context.addInitScript(() => { window.open = () => null; });
  await context.route("**/api/**", async (route) => {
    const request = route.request();
    const url = new URL(request.url());
    const path = url.pathname;
    calls.push({ path, line: url.searchParams.get("line"), body: request.postDataJSON() });
    let body = {};
    if (path.endsWith("/auth/check")) body = { ok: true, role: "member", member: { id: "test", name: "测试" } };
    else if (path.endsWith("/public-routes")) body = { entries };
    else if (path.endsWith("/credit-policy")) body = { billingEnabled, unitSymbol: "🍀", playbackReplayFreeHours: 168 };
    else if (path.endsWith("/credit-preview")) body = {
      action: "playback", assetKey, title, line: request.postDataJSON().line,
      credits: 0, chargeable: false, canAfford: true, freeReason: "playback_replay", unitSymbol: "🍀"
    };
    else if (path.endsWith("/cached-assets")) body = { items: [{ asset }] };
    else if (path.includes("/assets/")) body = { assetKey, asset, playable: true };
    else if (path.includes("/playback-admission/")) body = {
      assetKey, title, status: "admitted", capacity: { enabled: false, active: 0, maximum: 1, queued: 0 }
    };
    else if (path.includes("/playback/")) body = {
      assetKey, title, line: url.searchParams.get("line"), playbackUrl: "mock://playback-test",
      expiresAt: "2099-01-01T00:00:00Z"
    };
    else if (path.includes("collection")) body = { entries: [], revision: "0" };
    else if (path.includes("notices")) body = { notices: [] };
    else if (path.includes("movie-requests")) body = { requests: [] };
    else if (path.includes("browse-assets")) body = { results: [], total: 0, hasMore: false };
    await route.fulfill({ json: body });
  });
  try {
    await run({ context, page: await context.newPage(), calls });
    assert.deepEqual(errors, []);
    console.log(JSON.stringify({ scenario: name, passed: true }));
  } catch (error) {
    console.error(JSON.stringify({ scenario: name, calls, errors, pages: await Promise.all(context.pages().map(async (page) => ({ url: page.url(), text: await page.locator("body").innerText() }))) }));
    throw error;
  } finally {
    await context.close();
  }
}

async function expectPlayer(page, calls, line) {
  await expect(page.getByRole("heading", { name: title, exact: true })).toBeVisible();
  await expect(page.getByRole("dialog", { name: "选择使用方式" })).toHaveCount(0);
  assert.deepEqual(calls.filter(({ path }) => path.includes("/playback-admission/")).map((call) => call.line), [line]);
  assert.deepEqual(calls.filter(({ path }) => path.includes("/playback/")).map((call) => call.line), [line]);
}

try {
  for (const line of ["domestic", "international"]) {
    await scenario(`selected ${line} line survives new-tab login restoration`, async ({ context, page, calls }) => {
      await page.goto(`${origin}/cached`);
      await page.getByRole("button", { name: "选择线路播放", exact: true }).click();
      const popup = context.waitForEvent("page");
      await page.getByRole("button", { name: line === "domestic" ? /国内线路/ : /国际线路/ }).click();
      const player = await popup;
      await player.waitForURL(`**/watch/v_test?line=${line}`);
      await expectPlayer(player, calls, line);
      assert.equal(context.pages().length, 2);
      await player.reload();
      await expect(player.getByRole("heading", { name: title, exact: true })).toBeVisible();
      assert.deepEqual(calls.filter(({ path }) => path.includes("/playback-admission/")).map((call) => call.line), [line, line]);
      assert.deepEqual(calls.filter(({ path }) => path.includes("/playback/")).map((call) => call.line), [line, line]);
      assert.equal(context.pages().length, 2);
    });
  }
  await scenario("watch link without a line selects and plays in the same tab", async ({ context, page, calls }) => {
    await page.goto(`${origin}/watch/v_test`);
    await expect(page.getByRole("dialog", { name: "选择使用方式" })).toBeVisible();
    assert.equal(calls.filter(({ path }) => path.includes("/playback-admission/")).length, 0);
    await page.getByRole("button", { name: /国内线路/ }).click();
    await expectPlayer(page, calls, "domestic");
    assert.equal(context.pages().length, 1);
  });
  await scenario("blocked popup falls back to the chosen line in the same tab", async ({ context, page, calls }) => {
    await page.goto(`${origin}/cached`);
    await page.getByRole("button", { name: "选择线路播放", exact: true }).click();
    await page.getByRole("button", { name: /国内线路/ }).click();
    await expectPlayer(page, calls, "domestic");
    assert.equal(context.pages().length, 1);
    await page.goBack();
    await expect(page.getByRole("button", { name: "选择线路播放", exact: true })).toBeVisible();
    await page.goForward();
    await expect(page.getByRole("heading", { name: title, exact: true })).toBeVisible();
    assert.deepEqual(calls.filter(({ path }) => path.includes("/playback/")).map((call) => call.line), ["domestic", "domestic"]);
    assert.equal(context.pages().length, 1);
  }, { blockPopup: true });
  await scenario("explicit line still requires the existing credit confirmation", async ({ page, calls }) => {
    await page.goto(`${origin}/watch/v_test?line=domestic`);
    await expect(page.getByRole("dialog", { name: "确认花费" })).toBeVisible();
    assert.equal(calls.filter(({ path }) => path.includes("/playback-admission/")).length, 0);
    assert.equal(calls.find(({ path }) => path.endsWith("/credit-preview")).body.line, "domestic");
    await page.getByRole("button", { name: "继续", exact: true }).click();
    await expectPlayer(page, calls, "domestic");
  }, { billingEnabled: true });
} finally {
  await browser.close();
}
