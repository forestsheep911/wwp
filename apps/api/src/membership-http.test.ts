import { quoteVip } from "@wwpdw/shared";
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
    const { Membership } = await import('./apps/api/src/membership.ts');
    const store = createAccessStore();
    let now = Date.now();
    const day = 86400000;
    const service = new Membership(store, () => now);
    const expiry = new Date(now + day).toISOString();
    await store.createEmailMember('legacy', 'Legacy', 'email:legacy', {
      vipExpiresAt: { bl: expiry }, vipTypes: ['cinema']
    });
    assert.deepEqual((await service.identity('legacy')).vipTypes, ['cinema', 'bl']);
    const extension = await service.issue(['bl', 'cinema'], 2);
    assert.ok(await service.redeem('legacy', extension.code));
    now += day;
    const renewed = await service.identity('legacy');
    assert.deepEqual(renewed.vipTypes, ['cinema', 'bl']);
    assert.equal(renewed.vipExpiresAt.cinema, undefined);
    now += 2 * day;
    assert.deepEqual((await service.identity('legacy')).vipTypes, ['cinema']);
    await store.createEmailMember("old", "Old", "email:old", {
      independentVip: true, vipExpiresAt: { cinema: expiry, "short-drama": new Date(now + day).toISOString() }
    });
    const old = await service.identity("old");
    assert.deepEqual(old.vipTypes, ["cinema"]);
    assert.deepEqual(old.vipExpiresAt, { cinema: new Date(now + day).toISOString() });
    const oldCode = "2".repeat(32);
    await store.writeMembership([{key:"vip:" + createHash("sha256").update(oldCode).digest("hex"), value:{mask:3,durationDays:5}}]);
    assert.ok(await service.redeem("old", oldCode));
    assert.equal((await service.identity("old")).vipExpiresAt.cinema, new Date(now + 6 * day).toISOString());
    const reminderGrant = await service.issue("cinema", 8);
    await store.createEmailMember("reminder", "Test", "email:reminder", {});
    assert.ok(await service.redeem("reminder", reminderGrant.code));
    const reminders = async () => service.reminders(await service.identity("reminder"));
    assert.equal((await reminders()).length, 0);
    for (const [advance, remaining] of [[1,7], [4,3], [2,1]]) {
      now += advance * day;
      const notices = await reminders();
      assert.equal(notices.length, 1);
      assert.ok(notices[0].title.includes(String(remaining) + " 天"));
      assert.equal(notices[0].readAt, undefined);
      await service.reminders(await service.identity("reminder"), notices[0].id);
      assert.ok((await reminders())[0].readAt);
    }
    now += day;
    assert.equal((await reminders()).length, 0);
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
    stdio: ["ignore", "pipe", "ignore"],
    windowsHide: true
  });
  let output = "";
  child.stdout!.setEncoding("utf8").on("data", (chunk: string) => { output += chunk; });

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

    await index.upsertResult({ ...film, assetKey: "ordinary", title: "Ordinary short", variants: [{ ...film.variants[0], assetKey: "ordinary-video" }], metadata: { catalogSection: "extras" } });
    await index.upsertResult({ ...film, assetKey: "both", title: "Mixed short", variants: [{ ...film.variants[0], assetKey: "both-video" }], metadata: { catalogSection: "extras", accessGroups: ["bl","adult"] } });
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
    async function request(route: string, body?: object, session?: Session, requestId?: string) {
      return fetch(origin + "/api" + route, {
        method: body ? "POST" : "GET", signal: AbortSignal.timeout(4000),
        headers: {
          origin, "content-type": "application/json",
          "x-wwpdw-device": "android:aaaaaaaa-aaaa-4000-8000-000000000001",
          ...(requestId ? { "x-request-id": requestId } : {}),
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
    const own = await request("/auth/devices", undefined, viewer);
    assert.equal(own.headers.get("cache-control"), "no-store");
    const { devices } = await own.json();
    assert.equal(devices.length, 1);
    assert.equal(devices[0].device, "Android App");
    assert.equal(devices[0].current, true);
    assert.equal((await request("/admin/devices", undefined, viewer)).status, 403);
    const all = await (await request("/admin/devices", undefined, admin)).json();
    assert.equal(all.devices.filter((d: {activeCount: number}) => d.activeCount).length, 3);
    assert.ok(!JSON.stringify(all).includes("passwordVersion"));
    const remove = (session: Session, scope: string, csrf: string, id = devices[0].id) => fetch(origin + "/api/" + scope + "/devices/" + id, {
      method: "DELETE", headers: { origin, cookie: session.cookie, "x-wwpdw-csrf-token": csrf }
    });
    assert.equal((await remove(viewer, "auth", "bad")).status, 403);
    assert.equal((await remove(other, "auth", other.csrf)).status, 404);
    assert.equal((await remove(other, "admin", other.csrf)).status, 403);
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

    for (const types of [[], ["music"], ["comics"], ["bl", "bl"], ["adult", "unknown"], "bl"]) {
      assert.equal((await request("/admin/vip-codes", { types, durationDays: 30 }, admin)).status, 400);
    }
    const special = await sessionFrom(await request("/auth/email-register", { ...credentials, email: "special@example.test" }), 201);
    async function grant(types: string[], durationDays: number) {
      const issued = await request("/admin/vip-codes", { types, durationDays }, admin);
      assert.equal(issued.status, 201);
      const { code } = await issued.json();
      const redeemed = await request("/member/redeem-vip", { code }, special);
      assert.equal(redeemed.status, 200);
      return (await redeemed.json()).member;
    }
    const single = await grant(["bl"], 30);
    assert.deepEqual(single.vipTypes, ["bl"]);
    assert.equal((await request("/direct-download", { assetKey: film.assetKey, result: film }, special)).status, 403);
    assert.equal((await request("/playback/fixture-adult-video", {}, special)).status, 403);
    const mark = (assetKey: string, revision = "0") => request("/member/collection/mark",
      { assetKey, revision, mark: "wantToWatch", active: true }, special);
    assert.equal((await mark("fixture-adult")).status, 400);
    const savedBl = await mark("fixture-bl");
    assert.equal(savedBl.status, 200);
    assert.deepEqual((await savedBl.json()).entries.map((item: { assetKey: string }) => item.assetKey), ["fixture-bl"]);
    for (const session of [viewer, special]) {
      const ordinary = await request("/search?q=Ordinary&section=extras", undefined, session);
      const result = (await ordinary.json()).results[0];
      assert.equal(result.title, "Ordinary short");
      assert.equal(result.variants[0].sourceUrl, "");
      const detail = await request("/library-assets/ordinary", undefined, session);
      assert.equal(detail.status, 200);
      assert.doesNotMatch(await detail.text(), /media.example.test/);
      const mixedSearch = await request("/search?q=Mixed&section=extras", undefined, session);
      assert.deepEqual((await mixedSearch.json()).results, []);
      const list = await request("/browse-assets?channel=extras", undefined, session);
      assert.equal(list.status, 200);
      assert.doesNotMatch(await list.text(), /Mixed short|fixture-adult/);
      const filmDetail = await request("/library-assets/fixture-film", undefined, session);
      assert.equal(filmDetail.status, 200);
      assert.doesNotMatch(await filmDetail.text(), /media.example.test/);
      assert.equal((await request("/direct-download", {assetKey: "ordinary-video"}, session)).status, 403);
      assert.equal((await request("/library-assets/both", undefined, session)).status, 404);
      assert.equal((await request("/direct-download", {assetKey: "both-video"}, session)).status, 403);
    }
    const adultOnly = await sessionFrom(await request("/auth/email-register", { ...credentials, email: "private@example.test" }), 201);
    assert.equal((await request("/member/redeem-vip", {code: await issue("adult")}, adultOnly)).status, 200);
    assert.equal((await request("/direct-download", {assetKey: "both-video"}, adultOnly)).status, 200);
    assert.equal((await request("/direct-download", {assetKey: "fixture-bl-video"}, adultOnly)).status, 403);
    const combo = await grant(["cinema", "bl"], 10);
    assert.deepEqual(combo.vipTypes, ["cinema", "bl"]);
    assert.equal(Date.parse(combo.vipExpiresAt.bl) - Date.parse(single.vipExpiresAt.bl), 10 * 86_400_000);
    assert.ok(Date.parse(combo.vipExpiresAt.cinema) < Date.parse(combo.vipExpiresAt.bl));
    assert.equal((await request("/direct-download", { assetKey: film.assetKey, result: film }, special)).status, 200);

    const dashboard = async () => {
      const response = await request("/admin/vip", undefined, admin);
      assert.equal(response.status, 200);
      const data = await response.json() as import("@wwpdw/shared").VipDashboard;
      assert.doesNotMatch(JSON.stringify(data), /passwordHash|passwordVersion|resetToken/);
      return data;
    };
    const manage = (body: object) => request("/admin/vip", body, admin);
    assert.equal((await request("/admin/vip", undefined, viewer)).status, 403);
    assert.equal((await request("/admin/vip", { action: "cancel" }, viewer)).status, 403);
    const subject = async () => (await dashboard()).users.find(u => u.email === "special@example.test")!;
    const target = await subject();
    assert.equal(target.name, "Viewer");
    assert.equal((await manage({ id: target.id, type: "adult", action: "permanent", revision: target.revision })).status, 409);
    assert.equal((await manage({ id: target.id, type: "cinema", action: "cancel", revision: target.revision })).status, 200);
    const grantCinema = { id: target.id, type: "cinema", action: "extend", durationDays: 3, revision: (await subject()).revision };
    assert.equal((await manage(grantCinema)).status, 200);
    assert.equal((await manage(grantCinema)).status, 409);
    const inbox = async () => (await (await request("/member/notices", undefined, special)).json()).notices;
    const reminder = (await inbox())[0];
    assert.match(reminder.title, /3 天/);
    assert.equal((await request("/member/notices/" + reminder.id + "/read", {}, viewer)).status, 404);
    assert.equal((await request("/member/notices/" + reminder.id + "/read", {}, special)).status, 200);
    assert.ok((await inbox())[0].readAt);
    assert.equal((await manage({ ...grantCinema, revision: (await subject()).revision, action: "permanent" })).status, 200);
    assert.equal((await subject()).grants.cinema, "permanent");
    assert.equal((await inbox()).length, 0);
    assert.equal((await manage({ ...grantCinema, revision: (await subject()).revision, action: "cancel" })).status, 200);
    assert.equal((await subject()).grants.cinema, undefined);
    const historyPath = "/member/vip-history?id=" + target.id;
    const history = await (await request(historyPath, undefined, admin)).json();
    assert.equal(history.length, 6);
    assert.deepEqual(await (await request("/member/vip-history", undefined, special)).json(), history);
    assert.deepEqual(await (await request(historyPath, undefined, viewer)).json(), []);
    const preset = { name: "组合", types: ["cinema", "bl"], durationDays: 90 };
    assert.equal((await manage({ action: "save", preset })).status, 200);
    assert.deepEqual((await dashboard()).presets, [preset]);
    assert.equal((await manage({ action: "remove", name: preset.name })).status, 200);
    assert.deepEqual((await dashboard()).presets, []);
    assert.equal((await request("/admin/vip-codes", { ...preset, count: 51 }, admin)).status, 400);
    const batch = await (await request("/admin/vip-codes", { ...preset, count: 3 }, admin)).json();
    assert.equal(new Set(batch.codes).size, 3);
    const list = await dashboard();
    assert.ok(!JSON.stringify(list).includes(batch.code));
    const offer = list.offers.find(item => item.hint === batch.code.slice(-8))!;
    assert.equal((await manage({ action: "revoke", id: offer.id })).status, 200);
    assert.equal((await request("/member/redeem-vip", { code: batch.code }, special)).status, 400);
    assert.equal((await request("/member/redeem-vip", { code: batch.codes[1] }, special)).status, 200);
    const used = (await dashboard()).offers.find(item => item.hint === batch.codes[1].slice(-8))!;
    assert.equal(used.redeemedBy, target.id);
    assert.ok(used.redeemedAt);
    assert.equal((await manage({ action: "revoke", id: used.id })).status, 409);

    assert.equal((await manage({ action: "cancel", id: target.id, type: "bl", revision: (await subject()).revision })).status, 200);
    for (const route of ["/member/collection", "/public-routes", "/search?q=Membership&section=extras", "/library-assets/fixture-bl"]) {
      const response = await request(route, undefined, special);
      assert.ok([200, 403, 404].includes(response.status), route);
      assert.doesNotMatch(await response.text(), /fixture-bl|Membership fixture BL/i, route);
    }
    assert.equal((await request("/direct-download", { assetKey: "fixture-bl-video" }, special)).status, 403);
    assert.equal((await request("/playback/fixture-bl-video", {}, special)).status, 403);
    await grant(["bl"], 7);
    const restored = await request("/member/collection", undefined, special);
    assert.equal((await restored.json()).entries[0].assetKey, "fixture-bl");

    const cinema = legacyCinemaCode;
    const normalRedeem = await request("/member/redeem-vip", { code: cinema }, viewer);
    assert.equal(normalRedeem.status, 200);
    const normalMember = (await normalRedeem.json()).member;
    assert.deepEqual(normalMember.contentScopes, ["extras"]);
    assert.equal((await request("/direct-download", {assetKey: "ordinary-video"}, viewer)).status, 200);
    const renewal = await issue("cinema");
    const renewed = await request("/member/redeem-vip", { code: renewal }, viewer);
    assert.equal(renewed.status, 200);
    const renewedExpiry = (await renewed.json()).member.vipExpiresAt.cinema;
    assert.equal(Date.parse(renewedExpiry) - Date.parse(normalMember.vipExpiresAt.cinema), 30 * 86_400_000);
    const replay = await request("/member/redeem-vip", { code: renewal }, viewer);
    assert.equal((await replay.json()).member.vipExpiresAt.cinema, renewedExpiry);
    const unlocked = await request("/search?q=Membership%20fixture%20film", undefined, viewer);
    assert.equal((await unlocked.json()).results[0].sourceUrl, film.sourceUrl);
    const playbackSessionId = "12b1b29f-ace6-4cc2-bdbe-287d6766b0cd";
    const playbackRequestId = `wwp-playback:${playbackSessionId}:2`;
    assert.equal((await request("/direct-download", {}, undefined, playbackRequestId)).status, 401);
    const download = await request("/direct-download", {
      assetKey: film.assetKey, playbackSessionId, attempt: 2,
      result: { ...film, sourceUrl: "https://other.example.test/unrelated.mp4" }
    }, viewer, playbackRequestId);
    assert.equal(download.status, 200);
    assert.equal((await download.json()).downloadUrl, film.sourceUrl);
    const diagnostic = {
      assetKey: film.assetKey, playbackSessionId, attempt: 2, event: "stalled", sourceHttpStatus: 403,
      sourceHost: "https://media.example.test/private.mp4?token=fixture-secret",
      token: "fixture-token-value", currentTime: 125, bufferedEnd: 125
    };
    assert.equal((await request("/playback-diagnostic", diagnostic, viewer)).status, 202);
    assert.equal((await request("/playback-diagnostic", { ...diagnostic, playbackSessionId: diagnostic.sourceHost }, viewer)).status, 400);
    const correlated = output.split("\n").filter((line) => line.includes(playbackSessionId)).map((line) => JSON.parse(line));
    assert.ok(correlated.some((line) => line.event === "api.request" && line.statusCode === 401 &&
      line.playbackSessionId === playbackSessionId && line.attempt === 2));
    assert.ok(correlated.some((line) => line.event === "api.direct_download.ready" && line.attempt === 2 &&
      line.sourceHost === new URL(film.sourceUrl).hostname));
    assert.ok(correlated.some((line) => line.event === "api.playback.client_event" && line.clientEvent === "stalled" &&
      line.attempt === 2 && line.sourceHttpStatus === 403 && line.sourceHost === undefined));
    for (const line of correlated) assert.doesNotMatch(JSON.stringify(line), /https?:|fixture-secret|fixture-token-value/);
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
    const requestCode = quoteVip({ cinema: 16, bl: 5 })!.code;
    assert.equal((await request("/admin/vip-codes", { requestCode }, recreated)).status, 403);
    for (const body of [{ requestCode: requestCode + "1" }, { requestCode, types: ["adult"] }, { requestCode, count: 2 }]) {
      assert.equal((await request("/admin/vip-codes", body, admin)).status, 400);
    }
    const order = await request("/admin/vip-codes", { requestCode }, admin);
    assert.equal(order.status, 201);
    const issued = await order.json();
    assert.equal(issued.codes.length, 1);
    assert.deepEqual(issued.daysByType, { cinema: 485, bl: 150 });
    const before = Date.now();
    const result = await request("/member/redeem-vip", { code: issued.code }, recreated);
    assert.equal(result.status, 200);
    const member = (await result.json()).member;
    assert.deepEqual(member.vipTypes, ["cinema", "bl"]);
    for (const [id, days] of Object.entries({ cinema: 485, bl: 150 })) {
      const start = Date.parse(member.vipExpiresAt[id]) - days * 86400000;
      assert.ok(start >= before && start <= Date.now());
    }
    const refreshed = (await (await request("/admin/devices", undefined, admin)).json()).devices;
    assert.ok(!refreshed.some((d: {memberId: string; activeCount: number}) => d.memberId === viewer.auth.member.id && d.activeCount));
    const fresh = (await (await request("/auth/devices", undefined, recreated)).json()).devices[0];
    const signIn = (platform: string, replaceDevice?: string, password = credentials.password) => fetch(origin + "/api/auth/email-login", {
      method: "POST", headers: { origin, "content-type": "application/json",
        "x-wwpdw-device": platform + ":aaaaaaaa-aaaa-4000-8000-000000000001" },
      body: JSON.stringify({ email: credentials.email, password, replaceDevice })
    });
    const phone = await sessionFrom(await signIn("ios"), 200);
    const desktop = await sessionFrom(await signIn("windows"), 200);
    const denied = await signIn("web", undefined, "not-the-correct-password");
    assert.equal(denied.status, 401);
    assert.equal((await denied.json()).devices, undefined);
    const challenge = await signIn("web");
    assert.equal(challenge.status, 409);
    assert.equal(challenge.headers.get("set-cookie"), null);
    const prompt = await challenge.json();
    assert.equal(prompt.code, "DEVICE_LIMIT");
    assert.equal(prompt.devices.length, 3);
    assert.equal(prompt.remaining, 1);
    assert.equal((await request("/auth/check", undefined, phone)).status, 200);
    const selected = prompt.devices.find((d: { device: string }) => d.device === "iOS App");
    const web = await sessionFrom(await signIn("web", selected.replaceDevice), 200);
    assert.equal((await request("/auth/check", undefined, phone)).status, 401);
    assert.equal((await request("/auth/check", undefined, desktop)).status, 200);
    const updated = (await (await request("/auth/devices", undefined, web)).json()).devices;
    assert.equal(updated.filter((d: {activeCount: number}) => d.activeCount).length, 3);
    const windows = updated.find((d: { device: string }) => d.device === "Windows App");
    const released = await remove(web, "auth", web.csrf, windows.id);
    assert.equal(released.status, 200);
    assert.equal((await released.json()).self, false);
    assert.equal((await request("/auth/check", undefined, desktop)).status, 401);
    assert.equal((await request("/auth/check", undefined, web)).status, 200);
    await sessionFrom(await signIn("macos"), 200);
    const revoked = await remove(admin, "admin", admin.csrf, fresh.id);
    assert.equal(revoked.status, 200);
    assert.equal((await revoked.json()).self, false);
    assert.equal((await request("/auth/check", undefined, recreated)).status, 401);
    assert.equal((await request("/auth/check", undefined, admin)).status, 200);
  } finally {
    if (child.exitCode === null && child.signalCode === null) {
      const closed = once(child, "close");
      child.kill();
      await closed;
    }
    await rm(dir, { recursive: true, force: true });
  }
});
