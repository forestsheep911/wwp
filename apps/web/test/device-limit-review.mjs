// Run after building apps/web, with playwright/test available to Node.
import { createRequire } from "node:module";
import { fileURLToPath } from "node:url";
import assert from "node:assert/strict";
import { preview } from "vite";

const { chromium, expect } = createRequire(import.meta.url)("playwright/test");
const server = await preview({
  root: fileURLToPath(new URL("../", import.meta.url)),
  configFile: false,
  preview: { host: "127.0.0.1", port: 5297, strictPort: true },
});
let browser;
try {
  browser = await chromium.launch({ executablePath: process.env.CHROME });
  for (const width of [390, 1280]) {
    const page = await browser.newPage({ viewport: { width, height: 844 } });
    const requests = [];
    const errors = [];
    page.on("pageerror", (error) => errors.push(error.message));
    await page.route("**/api/**", async (route) => {
      const req = route.request(),
        path = new URL(req.url()).pathname;
      const member = {
        ok: true,
        role: "member",
        member: { id: "m1", name: "Alice" },
        csrfToken: "fixture",
      };
      if (path.endsWith("/auth/check"))
        return route.fulfill(
          requests.some((x) => x[1])
            ? { json: member }
            : { status: 401, json: { error: "未登录" } },
        );
      if (path.endsWith("/auth/email-login")) {
        const body = req.postDataJSON();
        requests.push([req.headers()["x-wwpdw-device"], body.replaceDevice]);
        if (!body.replaceDevice)
          return route.fulfill({
            status: 409,
            json: {
              code: "DEVICE_LIMIT",
              remaining: 1,
              devices: ["iOS", "Android", "Windows"].map((device, i) => ({
                device,
                suffix: "old00" + i,
                replaceDevice: "choice" + i,
                lastSeenAt: new Date().toISOString(),
              })),
            },
          });
        return route.fulfill({ json: { auth: member, csrfToken: "fixture" } });
      }
      await route.fulfill({
        json: {
          ok: true,
          entries: [],
          results: [],
          items: [],
          notices: [],
          requests: [],
          events: [],
          codes: [],
          jobs: [],
          invitations: [],
          total: 0,
        },
      });
    });
    await page.goto("http://127.0.0.1:5297/profile");
    for (const action of ["cancel", "confirm"]) {
      await page
        .getByLabel("邮箱", { exact: true })
        .fill("viewer@example.test");
      await page.getByLabel("密码", { exact: true }).fill("fixturepassword123");
      await page.locator("button[type=submit]").click();
      const submit = page.getByRole("button", { name: "退出所选设备并登录" });
      await expect(submit).toBeDisabled();
      await page.getByText(/Android #old001/).click();
      if (action === "cancel") {
        await page.getByText("取消登录").click();
        assert.equal(requests.length, 1);
      } else {
        await submit.click();
        await expect(page.getByLabel("邮箱", { exact: true })).toHaveCount(0);
        await expect(
          page.getByRole("button", { name: /账号与设备/ }),
        ).toBeVisible({ timeout: 12000 });
      }
    }
    assert.deepEqual(
      requests.map((x) => x[1]),
      [undefined, undefined, "choice1"],
    );
    assert.match(requests[0][0], /^web:/);
    assert.equal(new Set(requests.map((x) => x[0])).size, 1);
    assert.deepEqual(errors, []);
    console.log("PASS", width);
    await page.close();
  }
} finally {
  await browser?.close();
  await server.close();
}
