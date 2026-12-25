// Run against a local Vite server with Playwright available via Node resolution.
// All API calls are intercepted; this does not consume real playback seats or credits.
import assert from "node:assert/strict";
import { createRequire } from "node:module";

const { chromium, expect } = createRequire(import.meta.url)("playwright/test");
const origin = process.env.WWP_REVIEW_ORIGIN ?? "http://127.0.0.1:5294";
const title = "播放线路交接测试";
const assetKey = "video-test";
const workKey = "work-test";
const entries = [
  { kind: "video", id: "v_test", key: assetKey, title, path: "/watch/v_test", aliases: [] },
  { kind: "work", id: "w_test", key: workKey, title, path: "/works/w_test", aliases: [] }
];
const work = {
  assetKey: workKey, title, source: "notion", summary: "", durationLabel: "", updatedAt: "2026-12-09",
  metadata: { kind: "tv" },
  variants: [{
    assetKey, title, label: "第 1–2 集", kind: "video", summary: "",
    metadata: { chapters: [{ episodeNumber: 1, startSeconds: 0 }, { episodeNumber: 2, startSeconds: 42 }] }
  }]
};
const asset = { assetKey, title, status: "ready", line: "domestic", preparedLines: ["domestic", "international"] };
const browser = await chromium.launch({ headless: true, channel: process.env.WWP_REVIEW_BROWSER ?? "chromium" });

async function scenario(name, run, { billingEnabled = false, blockPopup = false, adminLogin = false } = {}) {
  const context = await browser.newContext({ timezoneId: "Asia/Shanghai" });
  context.setDefaultTimeout(10_000);
  const calls = [];
  const errors = [];
  let adminSignedIn = false;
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
    if (path.endsWith("/auth/check") && adminLogin) {
      await route.fulfill({
        status: adminSignedIn ? 200 : 401,
        json: adminSignedIn ? { ok: true, role: "admin", csrfToken: "fixture" } : { error: "未登录" }
      });
      return;
    }
    if (path.endsWith("/auth/email-login") && adminLogin) {
      adminSignedIn = true;
      body = { auth: { ok: true, role: "admin" }, csrfToken: "fixture" };
    } else if (path.endsWith("/auth/check")) body = { ok: true, role: "member", csrfToken: "fixture", member: { id: "test", name: "测试" } };
    else if (path.endsWith("/auth/devices")) body = { devices: [] };
    else if (path.endsWith("/public-routes")) body = { entries };
    else if (path === `/api/library-assets/${workKey}`) body = { result: work };
    else if (path.endsWith("/credit-policy")) body = { billingEnabled, unitSymbol: "🍀", playbackReplayFreeHours: 168 };
    else if (path.endsWith("/credit-preview")) body = {
      action: "playback", assetKey, title, line: request.postDataJSON().line,
      credits: 0, chargeable: false, canAfford: true, freeReason: "playback_replay", unitSymbol: "🍀"
    };
    else if (path.endsWith("/cached-assets")) body = { items: [{ asset }] };
    else if (path.endsWith("/admin/member-codes")) body = { codes: [], availableAccessGroups: [] };
    else if (path.endsWith("/admin/member-invitations")) body = { invitations: [] };
    else if (path.endsWith("/admin/cache-jobs")) body = { jobs: [] };
    else if (path.endsWith("/admin/login-audit")) body = { events: [] };
    else if (path.includes("/assets/")) body = { assetKey, asset, playable: true };
    else if (path.includes("/playback-admission/")) body = {
      assetKey, title, status: "admitted", capacity: { enabled: false, active: 0, maximum: 1, queued: 0 }
    };
    else if (path.endsWith("/direct-download")) body = {
      assetKey, title,
      downloadUrl: "https://file.notion.so/movie.mp4",
      expiresAt: "2099-01-01T00:17:00.000Z"
    };
    else if (path.includes("/playback/")) body = {
      assetKey, title, line: url.searchParams.get("line"), playbackUrl: "mock://playback-test",
      expiresAt: "2099-01-01T00:00:00Z"
    };
    else if (path.includes("collection")) body = {
      entries: [{ assetKey: workKey, title, addedAt: work.updatedAt, wantToWatchAt: work.updatedAt, result: work }],
      revision: "0"
    };
    else if (path.includes("notices")) body = { notices: [] };
    else if (path.includes("movie-requests")) body = { requests: [] };
    else if (path === "/api/people") body = { people: [], total: 0 };
    else if (path.includes("browse-assets") || path === "/api/search") body = { results: [work], total: 1, hasMore: false };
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

async function expectDirectPlayer(page, calls) {
  await expect(page.getByRole("heading", { name: title, exact: true })).toBeVisible();
  await expect(page.getByText("正在播放 · 站内播放", { exact: true })).toHaveCount(0);
  await expect(page.getByText(/播放链接有效期至|08:17/)).toHaveCount(0);
  await expect(page.getByRole("dialog")).toHaveCount(0);
  assert.equal(calls.filter(({ path }) => path.includes("/playback-admission/")).length, 0);
  assert.equal(calls.filter(({ path }) => path.endsWith("/direct-download")).length > 0, true);
  await page.waitForURL("**/watch/v_test?line=free");
}

try {
  await scenario("administrator can sign in and open search with short dramas available", async ({ page }) => {
    await page.goto(`${origin}/admin`);
    await page.getByLabel("邮箱", { exact: true }).fill("admin@example.test");
    await page.getByLabel("密码", { exact: true }).fill("fixturepassword123");
    await page.locator('form button[type="submit"]').click();
    await expect(page.getByRole("button", { name: /账号 · 管理员/ })).toBeVisible();
    await page.getByRole("button", { name: "搜索片名、导演或演员", exact: true }).click();
    await expect(page.getByRole("dialog").getByRole("button", { name: "短剧", exact: true })).toBeVisible();
  }, { adminLogin: true });
  await scenario("retired now-playing page returns home and menus keep distinct actions", async ({ page, calls }) => {
    await page.goto(`${origin}/now-playing`);
    await page.waitForURL(`${origin}/`);
    await page.getByRole("button", { name: "WWP 主菜单" }).click();
    await expect(page.getByRole("menuitem", { name: "首页" })).toBeVisible();
    await expect(page.getByRole("menuitem", { name: /我的片单|观看历史/ })).toHaveCount(0);
    await page.keyboard.press("Escape");
    await expect(page.getByRole("button", { name: "更多功能" })).toHaveCount(0);
    await page.getByRole("button", { name: /账号 ·/ }).click();
    await expect(page.getByRole("menuitem", { name: /账号设置|账号与设备|历史代币记录/ })).toHaveCount(0);
    await page.getByRole("menuitem", { name: "个人中心" }).click();
    await page.waitForURL(`${origin}/profile`);
    await expect(page.getByRole("link", { name: /我的片单/ })).toBeVisible();
    await expect(page.getByRole("link", { name: /播放历史/ })).toBeVisible();
    await expect(page.getByRole("link", { name: /片库统计/ })).toBeVisible();
    await expect(page.locator('a[href="/now-playing"]')).toHaveCount(0);
    await expect(page.locator('a[href="/profile/usage"]')).toHaveCount(0);
    await page.route("**/api/auth/devices", route => route.fulfill({
      status: 503, json: { error: "设备服务暂时不可用" }
    }), { times: 1 });
    await page.getByRole("button", { name: /^账号与设备/ }).click();
    const accountSettings = page.getByRole("dialog", { name: "账号与设备" });
    await expect(accountSettings.getByRole("alert")).toHaveText(/^设备服务暂时不可用/);
    await accountSettings.getByRole("button", { name: "重试" }).click();
    await expect(accountSettings.getByText("暂无符合条件的设备", { exact: true })).toBeVisible();
    await page.keyboard.press("Escape");
    await expect(accountSettings).toHaveCount(0);
    await page.getByRole("link", { name: /^求片/ }).click();
    await expect(page.getByRole("dialog", { name: "求片" }).getByText("告诉 WWP 你想看什么。")).toBeVisible();
    await page.setViewportSize({ width: 390, height: 844 });
    await page.goto(`${origin}/`);
    const account = page.getByRole("button", { name: /账号 ·/ });
    await expect(account).toBeVisible();
    await expect(page.getByRole("button", { name: "更多功能" })).toHaveCount(0);
    await account.click();
    await page.getByRole("menuitem", { name: "个人中心" }).click();
    await expect(page.getByRole("link", { name: /我的片单/ })).toBeVisible();
    assert.equal(calls.some(({ path }) => path === "/api/now-playing"), false);
  });
  await scenario("discovery offers play for titles without an old cache", async ({ page, calls }) => {
    await page.goto(`${origin}/watchlist`);
    await expect(page.getByRole("heading", { name: title, exact: true })).toBeVisible();
    await expect(page.getByRole("button", { name: "播放", exact: true })).toBeVisible();
    await expect(page.getByText(/免费播放时间内|最近准备|资费|部已准备/)).toHaveCount(0);
    assert.equal(calls.some(({ path }) => path === "/api/cached-assets"), false);
  });
  await scenario("old cache-filtered search links show the normal catalog results", async ({ page, calls }) => {
    await page.goto(`${origin}/search?q=${encodeURIComponent(title)}&scope=ready`);
    await expect(page.getByRole("link", { name: `${title}，查看详情` })).toBeVisible();
    await expect(page.getByText("已可播放", { exact: true })).toHaveCount(0);
    assert.equal(calls.some(({ path }) => path === "/api/cached-assets"), false);
  });
  await scenario("a restored session retains links when its public routes arrive after search results", async ({ page }) => {
    const { promise: routesReady, resolve: releaseRoutes } = Promise.withResolvers();
    await page.route("**/api/public-routes", async route => {
      await routesReady;
      await route.fulfill({ json: { entries } });
    });
    try {
      await page.goto(`${origin}/search?q=${encodeURIComponent(title)}`);
      const result = page.getByRole("link", { name: `${title}，查看详情` });
      await expect(result).toHaveAttribute("href", `/movie/${workKey}`);
      const received = page.waitForResponse(response => new URL(response.url()).pathname === "/api/public-routes");
      releaseRoutes();
      await received;
      await result.click();
      await expect(page).toHaveURL(url => url.pathname === "/works/w_test");
      await expect(page.getByRole("heading", { name: title, exact: true })).toBeVisible();
    } finally {
      releaseRoutes();
    }
  });
  await scenario("landscape search shows a whole result and returns to its entry point", async ({ page }) => {
    await page.setViewportSize({ width: 844, height: 390 });
    const result = page.getByRole("link", { name: `${title}，查看详情` });
    async function expectFirstResultInView() {
      await expect(result).toBeVisible();
      await expect.poll(() => result.evaluate(element => {
        const { left, top, width, bottom } = element.getBoundingClientRect();
        return [top + 2, bottom - 2].every(y => element.contains(document.elementFromPoint(left + width / 2, y)));
      })).toBe(true);
    }

    await page.goto(`${origin}/search?q=${encodeURIComponent(title)}`);
    await expectFirstResultInView();
    await page.getByRole("button", { name: "返回", exact: true }).click();
    await expect(page).toHaveURL(url => url.pathname === "/library");

    const searchTrigger = page.getByRole("button", { name: "搜索影片", exact: true });
    await searchTrigger.click();
    const dialog = page.getByRole("dialog");
    await dialog.getByRole("textbox", { name: "搜索片名、导演或演员" }).fill(title);
    await dialog.getByRole("button", { name: "搜索", exact: true }).click();
    await expectFirstResultInView();
    await dialog.getByRole("button", { name: "返回", exact: true }).click();
    await expect(dialog).toHaveCount(0);
    await expect(page).toHaveURL(url => url.pathname === "/library");
    await expect(searchTrigger).toBeFocused();
  });
  await scenario("saved titles without an old cache show a play button", async ({ page, calls }) => {
    await page.goto(`${origin}/favorites`);
    await expect(page.getByRole("heading", { name: title, exact: true })).toBeVisible();
    await expect(page.getByRole("button", { name: "播放", exact: true })).toBeVisible();
    await expect(page.getByRole("button", { name: "准备", exact: true })).toHaveCount(0);
    assert.equal(calls.some(({ path }) => path === "/api/cached-assets"), false);
  });
  await scenario("play opens the site player in a new tab", async ({ context, page, calls }) => {
    await page.goto(`${origin}/cached`);
    const playerPage = context.waitForEvent("page");
    await page.getByRole("button", { name: "播放", exact: true }).click();
    await expectDirectPlayer(await playerPage, calls);
    assert.equal(context.pages().length, 2);
    assert.equal(new URL(page.url()).pathname, "/cached");
  });
  await scenario("play falls back to the current tab when popups are blocked", async ({ context, page, calls }) => {
    await page.goto(`${origin}/cached`);
    await page.getByRole("button", { name: "播放", exact: true }).click();
    await expectDirectPlayer(page, calls);
    assert.equal(context.pages().length, 1);
  }, { blockPopup: true });
  await scenario("work playback opens a new tab and preserves the episode list", async ({ context, page }) => {
    await page.goto(`${origin}/works/w_test`);
    const play = page.getByRole("button", { name: "播放 · 默认规格 · 第1集", exact: true });
    await expect(play).toBeVisible();
    const [player] = await Promise.all([context.waitForEvent("page"), play.click()]);
    await player.waitForURL("**/watch/v_test?line=free&detail=w_test&t=0");
    const sidebar = player.getByRole("complementary", { name: "选集" });
    await expect(sidebar.getByText("选集 · 第 1 / 2 集", { exact: true })).toBeVisible();
    assert.equal(new URL(page.url()).pathname, "/works/w_test");
    await player.setViewportSize({ width: 390, height: 844 });
    await player.goto(`${origin}/watch/v_test?line=free&detail=w_test&t=42`);
    await expect(sidebar).toBeHidden();
    await expect(player.getByText("选集 · 第 2 / 2 集", { exact: true }).filter({ visible: true })).toBeVisible();
  });
  await scenario("episode pages preserve the selected range when switching to downloads", async ({ page }) => {
    const variants = Array.from({ length: 52 }, (_, index) => ({
      ...work.variants[0], assetKey: "ep-" + (index + 1), label: "第" + (index + 1) + "集",
      metadata: { episodeNumber: index + 1, resolution: "1080p", approximateSizeGb: 1.2 }
    }));
    await page.route("**/api/library-assets/**", route => route.fulfill({ json: { result: { ...work, variants } } }));
    await page.setViewportSize({ width: 390, height: 844 });
    await page.goto(`${origin}/works/w_test`);
    const tiles = page.locator("[data-episode-tile]");
    await expect(tiles).toHaveCount(50);
    await page.getByRole("tab", { name: "51-52" }).click();
    await expect(tiles).toHaveCount(2);
    await page.getByRole("button", { name: "下载选集" }).click();
    await expect(tiles.first()).toHaveAccessibleName(/下载原始文件.*第51集/);
    await page.getByRole("button", { name: "返回播放" }).click();
    await expect(tiles.last()).toHaveAccessibleName(/播放.*第52集/);
  });
  await scenario("a chapter bundle opens the selected timestamp and offers one original download", async ({ page, context }) => {
    const bundle = { ...work.variants[0], metadata: {
      ...work.variants[0].metadata, episodeNumber: 1, episodeEndNumber: 2, resolution: "1080p"
    } };
    await page.route("**/api/library-assets/**", route => route.fulfill({ json: { result: { ...work, variants: [bundle] } } }));
    await page.goto(`${origin}/works/w_test`);
    await expect(page.getByRole("button", { name: /下载原始文件/ })).toHaveCount(1);
    const [player] = await Promise.all([
      context.waitForEvent("page"), page.getByRole("button", { name: /播放.*第2集/ }).click()
    ]);
    await player.waitForURL("**/watch/v_test?line=free&detail=w_test&t=42");
  });
  await scenario("download dialog shows the local expiry time to the minute", async ({ page }) => {
    await page.goto(`${origin}/works/w_test`);
    await page.getByRole("button", { name: "下载原始文件 · 默认规格 · 第1-2集", exact: true }).click();
    const dialog = page.getByRole("dialog", { name: "下载已准备好" });
    await expect(dialog.getByText(/临时地址有效期至.*08:17/)).toBeVisible();
  }, { blockPopup: true });
  await scenario("a network interruption shows a single reconnect message", async ({ page, calls }) => {
    // Keep the media load pending so that only the simulated network error fires.
    await page.route("https://file.notion.so/**", () => {});
    await page.goto(`${origin}/watch/v_test`);
    await expectDirectPlayer(page, calls);
    const video = page.locator("video").first();
    await video.evaluate(element => {
      Object.defineProperty(element, "error", { configurable: true, value: { code: MediaError.MEDIA_ERR_NETWORK } });
      element.dispatchEvent(new Event("error"));
    });
    await expect(page.getByText("连接中断，正在重新连接…", { exact: true })).toBeVisible();
  });
  await scenario("watch link plays in the same tab", async ({ context, page, calls }) => {
    await page.goto(`${origin}/watch/v_test`);
    await expectDirectPlayer(page, calls);
    assert.equal(context.pages().length, 1);
  });
  await scenario("old paid watch links play free without a credit confirmation", async ({ page, calls }) => {
    await page.goto(`${origin}/watch/v_test?line=domestic`);
    await expect(page.getByRole("dialog", { name: "确认花费" })).toHaveCount(0);
    await expectDirectPlayer(page, calls);
    assert.equal(calls.filter(({ path }) => path.endsWith("/credit-preview")).length, 0);
  }, { billingEnabled: true });
} finally {
  await browser.close();
}
