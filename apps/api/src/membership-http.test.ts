import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { once } from "node:events";
import { mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import net from "node:net";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import { setTimeout as delay } from "node:timers/promises";
import { LocalSearchIndexStore } from "@wwpdw/cache-store";
import { passwordHash } from "./membership.js";
import { createSessionStore } from "./session-store.js";

test("email members browse, redeem independently scoped VIPs, and recover access by email", { timeout: 30_000 }, async () => {
  const dir = await mkdtemp(path.join(os.tmpdir(), "wwp-membership-"));
  const listener = net.createServer().listen(0, "127.0.0.1");
  await once(listener, "listening");
  const address = listener.address();
  assert.ok(address && typeof address === "object");
  await new Promise<void>((resolve, reject) => listener.close((error) => error ? reject(error) : resolve()));
  const origin = `http://127.0.0.1:${address.port}`;
  const mailPath = path.join(dir, "mail.json");
  const adminKey = "local-membership-fixture";
  const adminEmail = "admin@example.test";
  const adminPassword = "Fixture moderator password 246";
  const adminCredentials = JSON.stringify({
    email: adminEmail, passwordHash: await passwordHash(adminPassword),
    passwordVersion: "c686b271-944f-4062-a934-827d5d45bc10"
  });
  const oldAdminSession = await createSessionStore({ backend: "local", localDataDir: dir })
    .create({ role: "admin", authProvider: "passcode" });
  const password = "Test password only 123";
  const credentials = { email: "viewer@example.test", name: "Viewer", password };
  const legacyCinemaCode = "11111111111111111111111111111111";
  const launch = `
    import assert from 'node:assert/strict';
    import { createHash } from 'node:crypto';
    import { writeFile } from 'node:fs/promises';
    import { createAccessStore } from './apps/api/src/access-store.ts';
    const legacyCodeHash = createHash('sha256').update('${legacyCinemaCode}').digest('hex');
    assert.ok(await createAccessStore().writeMembership([{
      key: 'vip:' + legacyCodeHash,
      value: { type: 'cinema', durationDays: 30, expiresAt: Date.now() - 86400000 }
    }]));
    const originalFetch = globalThis.fetch;
    globalThis.fetch = async (url, options) => {
      if (url !== 'https://api.resend.com/emails') return originalFetch(url, options);
      await writeFile(process.env.MAIL_FIXTURE, options.body);
      return new Response('{}');
    };
    await import('./apps/api/src/server.ts');
  `;

  const child = spawn(process.execPath, ["--import", "tsx", "--input-type=module", "--eval", launch], {
    cwd: new URL("../../../", import.meta.url),
    env: {
      PATH: process.env.PATH, SystemRoot: process.env.SystemRoot,
      WWP_CONFIG_MODE: "injected", API_PORT: String(address.port), CACHE_BACKEND: "local",
      WWPDW_AUTH_BACKEND: "local", WWPDW_SESSION_BACKEND: "local", WWPDW_SEARCH_SOURCE: "mock",
      SEARCH_INDEX_BACKEND: "local", PERSON_CATALOG_BACKEND: "local", TSPDT_BROWSE_BACKEND: "local",
      WWPDW_LOCAL_DATA_DIR: dir, WWPDW_ALLOWED_WEB_ORIGINS: origin,
      WWPDW_ADMIN_KEY: adminKey, WWPDW_WEBSITE_PEOPLE_ENABLED: "false",
      WWPDW_ADMIN_CREDENTIALS: adminCredentials,
      WWPDW_RESEND_API_KEY: "fake-mail-key", WWPDW_PASSWORD_RESET_FROM: "WWP <test@example.test>",
      WWPDW_PASSWORD_RESET_URL: "https://wwp.example.test/", MAIL_FIXTURE: mailPath
    },
    stdio: "ignore",
    windowsHide: true
  });

  try {
    const index = new LocalSearchIndexStore(path.join(dir, "search-index.json"));
    const film = {
      assetKey: "fixture-film", title: "Membership fixture film", source: "notion",
      sourceUrl: "https://media.example.test/fixture-film.mp4", summary: "", durationLabel: "",
      updatedAt: "2026-10-01", metadata: { kind: "movie" as const },
      variants: [{ assetKey: "fixture-video", label: "HD", kind: "video" as const, summary: "", sourceUrl: "https://media.example.test/fixture-film.mp4" }]
    };
    await index.upsertResult(film);
    await index.upsertResult({ ...film, assetKey: "fixture-bl", title: "Membership fixture BL", variants: [{ ...film.variants[0], assetKey: "fixture-bl-video" }], metadata: {
      catalogSection: "extras", accessGroups: ["bl"]
    } });
    await index.upsertResult({ ...film, assetKey: "fixture-adult", title: "Membership fixture adult", variants: [{ ...film.variants[0], assetKey: "fixture-adult-video" }], metadata: {
      catalogSection: "extras", accessGroups: ["adult"]
    } });

    let ready = false;
    for (let attempt = 0; attempt < 40 && child.exitCode === null; attempt += 1) {
      const response = await fetch(origin + "/health", { signal: AbortSignal.timeout(800) }).catch(() => undefined);
      if (response?.ok) {
        await response.text();
        ready = true;
        break;
      }
      await delay(200);
    }
    assert.ok(ready, "isolated API starts");

    interface Session { cookie: string; csrf: string }
    async function request(route: string, body?: object, session?: Session) {
      return fetch(origin + "/api" + route, {
        method: body ? "POST" : "GET", signal: AbortSignal.timeout(4000),
        headers: {
          origin, "content-type": "application/json",
          ...(session ? { cookie: session.cookie, "x-wwpdw-csrf-token": session.csrf } : {})
        },
        body: body ? JSON.stringify(body) : undefined
      });
    }
    async function sessionFrom(response: Response, status: number) {
      assert.equal(response.status, status);
      const cookie = response.headers.getSetCookie()[0]?.split(";")[0];
      const payload = await response.json();
      assert.ok(cookie && payload.csrfToken);
      return { cookie, csrf: payload.csrfToken, auth: payload.auth };
    }
    async function issue(type: string) {
      const response = await request("/admin/vip-codes", { type, durationDays: 30 }, admin);
      assert.equal(response.status, 201);
      const issued = await response.json();
      assert.equal(issued.durationDays, 30);
      assert.equal("expiresAt" in issued, false);
      return issued.code as string;
    }

    assert.equal((await request("/auth/login", { passcode: adminKey })).status, 401);
    assert.equal((await request("/auth/check", undefined, {
      cookie: `wwpdw_session=${oldAdminSession.cookieValue}`, csrf: oldAdminSession.csrfToken
    })).status, 401);
    assert.equal((await request("/auth/email-register", { email: adminEmail, password: adminPassword, name: "Duplicate administrator" })).status, 409);
    assert.equal((await request("/auth/email-login", { email: adminEmail, password })).status, 401);
    const admin = await sessionFrom(await request("/auth/email-login", { email: adminEmail.toUpperCase(), password: adminPassword }), 200);
    assert.equal(admin.auth.role, "admin");
    const viewer = await sessionFrom(await request("/auth/email-register", credentials), 201);
    const other = await sessionFrom(await request("/auth/email-register", { ...credentials, email: "other@example.test" }), 201);
    assert.equal(viewer.auth.member.canPlay, false);
    assert.equal((await request("/auth/email-register", { ...credentials, email: "Viewer@EXAMPLE.TEST" })).status, 409);
    assert.equal((await request("/auth/register", {})).status, 410);
    assert.equal((await request("/admin/vip-codes", { type: "bl" }, viewer)).status, 403);
    for (const durationDays of [undefined, 0, 1.5, 3651, "30"]) {
      assert.equal((await request("/admin/vip-codes", { type: "cinema", durationDays }, admin)).status, 400);
    }
    const search = await request("/search?q=Membership%20fixture%20film", undefined, viewer);
    assert.equal(search.status, 200);
    const browse = await search.json();
    assert.equal(browse.results[0].title, film.title);
    assert.equal(browse.results[0].sourceUrl, "");
    for (const route of ["/playback/fixture-film", "/direct-download", "/cache", "/credit-preview"]) {
      assert.equal((await request(route, { assetKey: film.assetKey }, viewer)).status, 403, route);
    }
    assert.equal((await request("/oss-playback/prepared/signed-url", undefined, viewer)).status, 403);
    assert.equal((await request("/media/fixture-film.mp4", undefined, viewer)).status, 403);
    assert.equal((await request("/assets/fixture-video", undefined, viewer)).status, 403);

    const cinema = legacyCinemaCode;
    const normalRedeem = await request("/member/redeem-vip", { code: cinema }, viewer);
    assert.equal(normalRedeem.status, 200);
    const normalMember = (await normalRedeem.json()).member;
    assert.deepEqual(normalMember.contentScopes, []);
    const renewal = await issue("cinema");
    const renewed = await request("/member/redeem-vip", { code: renewal }, viewer);
    assert.equal(renewed.status, 200);
    const renewedExpiry = (await renewed.json()).member.vipExpiresAt.cinema;
    assert.equal(Date.parse(renewedExpiry) - Date.parse(normalMember.vipExpiresAt.cinema), 30 * 86_400_000);
    const replay = await request("/member/redeem-vip", { code: renewal }, viewer);
    assert.equal((await replay.json()).member.vipExpiresAt.cinema, renewedExpiry);
    const unlocked = await request("/search?q=Membership%20fixture%20film", undefined, viewer);
    assert.equal((await unlocked.json()).results[0].sourceUrl, film.sourceUrl);
    const download = await request("/direct-download", {
      assetKey: film.assetKey, result: { ...film, sourceUrl: "https://other.example.test/unrelated.mp4" }
    }, viewer);
    assert.equal(download.status, 200);
    assert.equal((await download.json()).downloadUrl, film.sourceUrl);
    assert.equal((await request("/playback/fixture-bl-video", {}, viewer)).status, 403);
    assert.equal((await request("/playback/fixture-adult-video", {}, viewer)).status, 403);
    assert.equal((await request("/member/redeem-vip", { code: cinema }, other)).status, 400);

    const bl = await issue("bl");
    const redemptions = await Promise.all([viewer, other].map((session) => request("/member/redeem-vip", { code: bl }, session)));
    assert.deepEqual(redemptions.map((response) => response.status).sort(), [200, 400]);
    const winner = redemptions[0].ok ? viewer : other;
    const state = await request("/auth/check", undefined, winner);
    assert.deepEqual((await state.json()).member.contentScopes, ["extras", "bl"]);
    const scoped = await request("/search?q=Membership%20fixture&section=extras", undefined, winner);
    assert.deepEqual((await scoped.json()).results.map((item: { assetKey: string }) => item.assetKey), ["fixture-bl"]);
    const adult = await issue("adult");
    const adultRedeem = await request("/member/redeem-vip", { code: adult }, winner);
    assert.deepEqual((await adultRedeem.json()).member.contentScopes, ["extras", "bl", "adult"]);

    const forgot = await request("/auth/forgot-password", { email: credentials.email });
    assert.equal(forgot.status, 202);
    let link: URL | undefined;
    for (let attempt = 0; attempt < 40 && !link; attempt += 1) {
      const content = await readFile(mailPath, "utf8").catch(() => "");
      if (content) {
        const mail = JSON.parse(content);
        assert.deepEqual(mail.to, [credentials.email]);
        link = new URL(mail.text.split("\n")[2]);
      } else {
        await delay(25);
      }
    }
    const token = new URLSearchParams(link?.hash.slice(1)).get("passwordReset");
    assert.ok(token);
    const newPassword = "New fixture password 456";
    assert.equal((await request("/auth/reset-password", { token, password: newPassword })).status, 200);
    assert.equal((await request("/auth/reset-password", { token, password })).status, 400);
    assert.equal((await request("/auth/check", undefined, viewer)).status, 401);
    assert.equal((await request("/auth/email-login", credentials)).status, 401);
    const resumed = await sessionFrom(await request("/auth/email-login", { email: credentials.email, password: newPassword }), 200);
    assert.equal(resumed.auth.member.canPlay, true);
    assert.equal(resumed.auth.member.id, viewer.auth.member.id);
    const statePath = path.join(dir, "access-state.json");
    const stored = JSON.parse(await readFile(statePath, "utf8"));
    const scopedAccount = stored.membership[`account:${winner.auth.member.id}`].value;
    scopedAccount.vipExpiresAt.bl = "2000-01-01T00:00:00.000Z";
    await writeFile(statePath, JSON.stringify(stored));
    const activeSession = winner === viewer ? resumed : winner;
    const afterBlExpiry = await request("/auth/check", undefined, activeSession);
    assert.deepEqual((await afterBlExpiry.json()).member.contentScopes, ["extras", "adult"]);
    assert.equal((await request("/playback/fixture-bl-video", {}, activeSession)).status, 403);
    const viewerAccount = stored.membership[`account:${viewer.auth.member.id}`].value;
    for (const type of Object.keys(viewerAccount.vipExpiresAt)) {
      viewerAccount.vipExpiresAt[type] = "2000-01-01T00:00:00.000Z";
    }
    await writeFile(statePath, JSON.stringify(stored));
    const expired = await request("/auth/check", undefined, resumed);
    assert.equal((await expired.json()).member.canPlay, false);
    assert.equal((await request("/direct-download", { assetKey: film.assetKey }, resumed)).status, 403);
    assert.equal((await request(`/admin/member-codes/${viewer.auth.member.id}/delete`, {}, admin)).status, 200);
    const recreated = await sessionFrom(await request("/auth/email-register", credentials), 201);
    assert.notEqual(recreated.auth.member.id, viewer.auth.member.id);
    assert.equal(recreated.auth.member.canPlay, false);
  } finally {
    if (child.exitCode === null && child.signalCode === null) {
      const closed = once(child, "close");
      child.kill();
      await closed;
    }
    await rm(dir, { recursive: true, force: true });
  }
});
