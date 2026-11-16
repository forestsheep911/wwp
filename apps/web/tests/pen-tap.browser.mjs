import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { fileURLToPath } from "node:url";
import { createServer } from "vite";

// Use an installed Playwright module; no browser downloads are performed.
const { chromium } = createRequire(import.meta.url)(process.env.WWP_PLAYWRIGHT_MODULE || "playwright");
const root = fileURLToPath(new URL("..", import.meta.url));
const server = await createServer({ root, server: { host: "127.0.0.1", port: 0 }, plugins: [{
  name: "pen-test-page",
  transform(code, id) {
    if (process.argv.includes("--baseline") && id.endsWith("/src/components/ui/pen-tap.ts")) {
      return "export function installPenTapCompatibility() {}";
    }
  },
  configureServer(vite) {
    vite.middlewares.use("/__pen-test", async (_req, res) => {
      res.setHeader("Content-Type", "text/html");
      res.end(await vite.transformIndexHtml("/__pen-test", '<div id="root"></div><script type="module" src="/tests/pen-tap.fixture.tsx"></script>'));
    });
  }
}] });
let browser;
try {
  await server.listen();
  browser = await chromium.launch({ headless: true, ...(process.env.WWP_CHROMIUM_EXECUTABLE_PATH ? { executablePath: process.env.WWP_CHROMIUM_EXECUTABLE_PATH } : {}) });
  const page = await browser.newPage({ viewport: { width: 1024, height: 1366 }, hasTouch: true });
  const errors = [];
  page.on("pageerror", error => errors.push(error.message));
  const url = server.resolvedUrls.local[0] + "__pen-test";
  const load = async mode => { await page.goto(`${url}?mode=${mode}`); await page.locator('[role="dialog"]').waitFor(); };
  // Recreate the reported missing-click sequence. These are synthetic pen
  // events, not a claim of live iPad/Pencil verification.
  const pen = async (selector, scenario = "tap") => page.locator(selector).first().evaluate(async (button, scenario) => {
    const rect = button.getBoundingClientRect();
    const x = rect.x + rect.width / 2, y = rect.y + rect.height / 2;
    const target = button.querySelector("span") || button;
    const send = (type, dx = 0) => target.dispatchEvent(new PointerEvent(type, {
      bubbles: true, cancelable: true, pointerId: 11, pointerType: "pen", isPrimary: true,
      button: 0, clientX: x + dx, clientY: y
    }));
    send("pointerdown");
    if (scenario === "drag") { send("pointermove", 20); send("pointermove"); }
    if (scenario === "cancel") send("pointercancel");
    if (scenario === "long") await new Promise(resolve => setTimeout(resolve, 750));
    send("pointerup");
    await Promise.resolve();
    if (scenario === "native") (document.elementFromPoint(x, y) || target).dispatchEvent(new MouseEvent("click", {
      bubbles: true, cancelable: true, detail: 1, clientX: x, clientY: y
    }));
  }, scenario);
  const count = async expected => assert.equal(await page.locator("#count").textContent(), String(expected));

  await load("quiz");
  await page.locator("summary").click();
  await pen('button[aria-pressed="false"]');
  assert.equal(await page.locator('button[aria-pressed="true"]').count(), 1);
  await load("playback");
  const domestic = 'button:has-text("国内线路")';
  await pen(domestic, "native"); await count(1);
  await pen(domestic); await count(2);
  await load("custom");
  await pen("#tap"); await count(1);
  await pen("#tap", "native"); await count(2);
  for (const scenario of ["drag", "cancel", "long"]) { await pen("#tap", scenario); await count(2); }
  for (const selector of ["#disabled", "#aria-disabled", "#cancelled"]) { await pen(selector); await count(2); }
  await page.locator("#tap").click(); await count(3);
  await page.locator("#tap").focus(); await page.keyboard.press("Enter"); await count(4);
  await page.locator("#tap").tap(); await count(5);
  const cdp = await page.context().newCDPSession(page);
  const bounds = await page.locator("#tap").boundingBox();
  const point = { x: bounds.x + bounds.width / 2, y: bounds.y + bounds.height / 2, pointerType: "pen", button: "left" };
  await cdp.send("Input.dispatchMouseEvent", { ...point, type: "mousePressed", clickCount: 1 });
  await cdp.send("Input.dispatchMouseEvent", { ...point, type: "mouseReleased", clickCount: 1 });
  await count(6);
  await pen("#close", "native"); await count(7);
  assert.equal(await page.locator('[role="dialog"]').count(), 0);
  await load("custom");
  const closePoint = await page.locator("#close").evaluate(button => { const rect = button.getBoundingClientRect(); return { clientX: rect.x + rect.width / 2, clientY: rect.y + rect.height / 2 }; });
  await pen("#close"); await count(1);
  await page.waitForTimeout(750);
  await page.locator("#underneath").dispatchEvent("click", { detail: 1, ...closePoint });
  await count(2);
  assert.deepEqual(errors, []);
  console.log("PASS: quiz, playback, single activation, drag/cancel/long press, disabled, React cancellation, mouse, keyboard, touch, browser pen, dialog close, guard expiry");
} finally {
  await browser?.close();
  await server.close();
}
