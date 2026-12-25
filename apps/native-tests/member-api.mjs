// Run with node --import tsx apps/native-tests/member-api.mjs <client> [args...]
// WWP_API_ROOT optionally points at another checkout of the API to test.
import { createRequire } from "node:module";
import { hourSample } from "./audio-fixture.mjs";
import assert from "node:assert/strict";
import { execFileSync, spawn } from "node:child_process";
import { createHash, randomUUID } from "node:crypto";
import { once } from "node:events";
import { mkdtemp, readFile, realpath, rm } from "node:fs/promises";
import { createServer } from "node:net";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { setTimeout as delay } from "node:timers/promises";

const root = resolve(process.env.WWP_API_ROOT || fileURLToPath(new URL("../../", import.meta.url)));
const passcode = process.argv.includes("--passcode");
const handoff = process.argv.includes("--handoff");
const ios = process.argv[2] === "--ios";
const bl = ios && process.argv.includes("--bl");
const isolation = process.argv.includes("--bl-isolation");
if (isolation && (!bl || process.argv.includes("--activate-bl"))) throw new Error("--bl-isolation requires preactivated --bl");
const autoBL = process.argv.includes("--bl-autoplay");
if (autoBL && !bl) throw new Error("--bl-autoplay requires --ios and --bl");
const activateBL = bl && process.argv.includes("--activate-bl");
if (bl && (passcode || process.argv.includes("--sync") || process.argv.includes("--local-only"))) {
  throw new Error("--bl requires the standalone email member scenario");
}
const nativeRoot = fileURLToPath(new URL("../../", import.meta.url));
const android = process.argv.some(arg => arg.endsWith("android_member_api.py"));
const localOnly = process.argv.includes("--local-only");
const androidSync = android && process.argv.includes("--sync");
const clearEpisode = androidSync && process.argv.includes("--clear");
const sibling = {assetKey:"fixture-film", name:"Membership fixture film", id:"fixture-sibling",
  episode:"第二集", line:"domestic", seconds:7.5, duration:24};
const iosSync = ios && process.argv.includes("--sync");
const iosHandoff = ios && handoff;
if (iosHandoff && (!iosSync || localOnly || passcode)) throw new Error("iOS handoff requires email and --sync");
const resumeCheck = ((android || ios) && localOnly) || androidSync || iosSync;
const repeatSwipe = process.argv.includes("--repeat-swipe");
if (repeatSwipe && (!ios || bl || passcode || resumeCheck || handoff)) throw new Error("--repeat-swipe requires standalone iOS cinema membership");
const progressCalls = [];
const device = ios ? {WWP_XCODE_HOME:process.env.HOME} : android ? {ANDROID_SERIAL:process.env.ANDROID_SERIAL, ADB_SERVER_SOCKET:process.env.ADB_SERVER_SOCKET} : {};
const self = fileURLToPath(import.meta.url);
if (!process.env.WWP_MEMBER_CHILD) {
  const dir = await mkdtemp(join(tmpdir(), "wwp-native-member-"));
  try {
    const child = spawn(process.execPath, ["--import", "tsx", self, ...process.argv.slice(2)], {
      cwd: root, stdio: "inherit", windowsHide: true, timeout: isolation ? 240000 : ios ? 180000 : 125000,
      env: { ...device, PATH: process.env.PATH, SystemRoot: process.env.SystemRoot, HOME: dir, TEMP: dir, TMP: dir,
        DOTNET_ROOT: process.env.DOTNET_ROOT, DOTNET_CLI_HOME: dir, DOTNET_CLI_TELEMETRY_OPTOUT: "1",
        WWP_API_ROOT: root, WWP_MEMBER_CHILD: "1", WWPDW_ADMIN_KEY: randomUUID(), WWP_CONFIG_MODE: "injected", WWPDW_LOCAL_DATA_DIR: dir,
        CACHE_BACKEND: "local", WWPDW_AUTH_BACKEND: "local", WWPDW_SESSION_BACKEND: "local",
        WWPDW_SEARCH_SOURCE: "mock", SEARCH_INDEX_BACKEND: "local", PERSON_CATALOG_BACKEND: "local",
        TSPDT_BROWSE_BACKEND: "local", WWPDW_WEBSITE_PEOPLE_ENABLED: "false" }
    });
    process.exitCode = (await once(child, "exit"))[0] ?? 1;
  } finally { await rm(dir, { recursive: true, force: true }); }
} else {
  assert.equal(process.env.WWP_CONFIG_MODE, "injected");
  assert.equal(await realpath(root), await realpath(process.cwd()), "API checkout differs from selected working directory");
  const http = (await import("node:http")).default;
  const { pathToFileURL } = await import("node:url");
  const source = name => pathToFileURL(join(root, "apps/api/src", name + ".ts")).href;
  const probe = createServer().listen(android ? 18567 : 0, "127.0.0.1");
  await once(probe, "listening");
  const port = probe.address().port;
  await new Promise(resolve => probe.close(resolve));
  const origin = "http://127.0.0.1:" + port;
  process.env.API_PORT = String(port);
  process.env.WWPDW_ALLOWED_WEB_ORIGINS = origin;
  const admin = { email: "admin@example.test", password: randomUUID() };
  const viewer = { email: "viewer@example.test", password: randomUUID(), name: "Viewer" };
  const { passwordHash } = await import(source("membership"));
  process.env.WWPDW_ADMIN_CREDENTIALS = JSON.stringify({ email: admin.email,
    passwordHash: await passwordHash(admin.password), passwordVersion: randomUUID() });
  const { LocalSearchIndexStore } = await import("@wwpdw/cache-store");
  const index = new LocalSearchIndexStore(join(process.env.WWPDW_LOCAL_DATA_DIR, "search-index.json"));
  const firstVideo = repeatSwipe ? hourSample({timecode:true}) : await readFile(new URL("../apple/WWP/scene1.mp4", import.meta.url));
  let thirdVideo;
  if (bl) {
    // Distinct timeline so AVPlayer must replace its item, even if metadata is stale.
    const sample = join(process.env.WWPDW_LOCAL_DATA_DIR, "third.mp4");
    execFileSync("ffmpeg", ["-nostdin", "-v", "error", "-i",
      fileURLToPath(new URL("../apple/WWP/scene2.mp4", import.meta.url)),
      "-t", "16.4", "-c", "copy", "-movflags", "+faststart", sample], {timeout: 15000});
    thirdVideo = await readFile(sample);
    assert.notDeepEqual(thirdVideo, firstVideo);
  }
  const url = origin + "/sample.mp4";
  const film = { assetKey: "fixture-film", title: "Membership fixture film", source: "notion",
    sourceUrl: url, summary: "", durationLabel: repeatSwipe ? "1:00:24" : "24 秒", updatedAt: "2026-10-01", metadata: { kind: "movie" },
    variants: [{ assetKey: "fixture-video", label: "HD", kind: "video", summary: "", sourceUrl: url }] };
  // Use the selected checkout's mock provider for refreshAsset. The catalog
  // cache deliberately keeps the original URL across successive grants.
  const refreshFilm = structuredClone(film);
  if (repeatSwipe) {
    const shared = createRequire(source("search-source")).resolve("@wwpdw/shared");
    const { mockSearchResults } = await import(pathToFileURL(shared).href);
    film.variants[0].sourcePageId = refreshFilm.variants[0].sourcePageId = randomUUID();
    mockSearchResults.push(refreshFilm);
  }
  await index.upsertResult(film);
  await index.upsertResult({ ...film, assetKey: "restricted-film", title: "Separate collection",
    metadata: {catalogSection: "extras", accessGroups: ["bl"]},
    variants: [{...film.variants[0], assetKey: "restricted-video", sourceUrl: origin + "/short.mp4",
      metadata: {durationSeconds: 24, chapters: [
        {episodeNumber: 1, startSeconds: 0}, {episodeNumber: 2, startSeconds: 10}
      ]}},
      {...film.variants[0], assetKey: "restricted-third", label: "第三集", sourceUrl: origin + "/third.mp4",
       metadata: {durationSeconds: 24, episodeNumber: 3}}] });
  if (isolation) await index.upsertResult({ ...film, assetKey: "another-short", title: "Another short",
    metadata: {catalogSection: "extras", accessGroups: ["bl"]},
    variants: [{...film.variants[0], assetKey: "another-video", sourceUrl: origin + "/another.mp4",
      metadata: {episodeNumber: 1}},
      {...film.variants[0], assetKey: "another-second", sourceUrl: origin + "/another-second.mp4",
      metadata: {episodeNumber: 2}}] });
  const filmPaths = repeatSwipe ? ["/sample.mp4", "/renewed.mp4", "/final.mp4"] : ["/sample.mp4"];
  const expired = new Set();
  const requestIds = [];
  const clientLogins = [];
  // Check the first byte range for each grant, even on a repeat visit to the same file.
  const firstRangeByGrant = new Map();
  const mediaPaths = new Set();
  let extrasBrowse = false, extrasSearch = false, diagnostics = 0;
  let server, ranges = 0, forbidden = 0, grants = 0, logouts = 0;
  let activate, activated = false, runPeer, replay, peer;
  async function resumeWindows(position) {
    peer = spawn("dotnet", ["apps/native-tests/bin/Debug/net10.0/CatalogChecks.dll", "--handoff"], {
      cwd:nativeRoot, timeout:30000, stdio:"inherit",
      env:{PATH:process.env.PATH, HOME:process.env.HOME, DOTNET_ROOT:process.env.DOTNET_ROOT,
        DOTNET_CLI_HOME:process.env.HOME, WWP_FIXTURE_PORT:String(port),
        WWP_TEST_PASSWORD:viewer.password, WWP_POSITION:position}
    });
    assert.equal((await once(peer,"exit"))[0], 0, "Windows client must resume and save its new position");
  }
  const activationPath = "/test/" + randomUUID();
  const create = http.createServer;
  http.createServer = handler => {
    server = create((req, res) => {
      const run = req.url === activationPath + "/handoff" ? runPeer :
        req.url === activationPath + "/replay" ? replay : undefined;
      if (iosHandoff && activated && run && req.method === "POST") {
        if (run === runPeer) runPeer = undefined;
        else replay = undefined;
        run().then(position => res.writeHead(200).end(String(position)), error => {
          log("Handoff failed", error.message);
          res.writeHead(500).end();
        });
        return;
      }
      if (ios && activate && !activated && req.method === "POST" && req.url === activationPath) {
        activated = true;
        activate().then(() => res.writeHead(204).end(), () => res.writeHead(500).end());
        return;
      }
      if ([...filmPaths, "/short.mp4", "/third.mp4", "/another.mp4", "/another-second.mp4"].includes(req.url)) {
        if (bl === filmPaths.includes(req.url)) { forbidden++; res.writeHead(403).end(); return; }
        const video = ["/third.mp4", "/another.mp4"].includes(req.url) ? thirdVideo : firstVideo;
        if (req.headers.cookie || req.headers.authorization || req.headers["x-wwpdw-csrf-token"]) { forbidden++; res.writeHead(403).end(); return; }
        const match = /^bytes=(\d+)-(\d*)$/.exec(req.headers.range ?? "");
        const start = Number(match?.[1] || 0), end = Math.min(Number(match?.[2] || video.length-1), video.length-1);
        if (start > end) return res.writeHead(416).end();
        const stage = filmPaths.indexOf(req.url);
        const cutoff = repeatSwipe && stage < 2 ? Math.floor(video.length / (stage ? 4 : 8)) : video.length;
        if (repeatSwipe && (expired.has(req.url) || start >= cutoff)) {
          if (expired.has(req.url)) return res.writeHead(403).end();
          expired.add(req.url);
          const sourceUrl = origin + filmPaths[stage + 1];
          refreshFilm.sourceUrl = refreshFilm.variants[0].sourceUrl = sourceUrl;
          return res.writeHead(403).end();
        }
        if (match) {
          ranges++;
          // Only report fixed local fixture names, never member URLs or request headers.
          if (!mediaPaths.has(req.url)) log("First media range", req.url);
          mediaPaths.add(req.url);
          if ((bl || repeatSwipe) && !firstRangeByGrant.has(grants)) firstRangeByGrant.set(grants, req.url);
        }
        res.writeHead(match ? 206 : 200, { "Content-Type": "video/mp4", "Accept-Ranges": "bytes",
          "Content-Length": end-start+1, ...(match ? {"Content-Range": `bytes ${start}-${end}/${video.length}`} : {}) });
        if (end >= cutoff) return res.write(video.subarray(start, cutoff));
        res.end(video.subarray(start, end+1));
        return;
      }
      // A diagnostic POST reports AVPlayer state and does not issue a media grant.
      if (req.method === "POST" && req.url === "/api/playback-diagnostic") {
        diagnostics++;
        res.on("finish", () => { if (res.statusCode !== 202) forbidden++; });
      } else if (/^\/api\/(credit|member\/credit|playback|assets\/|media\/|hls\/|oss-playback)/.test(req.url)) forbidden++;
      if (client && (req.url === "/api/auth/login" || req.url === "/api/auth/email-login")) {
        clientLogins.push(req.url);
      }
      res.on("finish", () => {
        if (req.url === "/api/auth/login" || req.url === "/api/auth/email-login" || req.url === "/api/auth/check") log(req.url, res.statusCode);
        if (req.url === "/api/member/progress") {
          progressCalls.push([req.method, res.statusCode]);
          log("Progress",req.method,res.statusCode);
        }
        if (bl && client && res.statusCode === 200) {
          const request = new URL(req.url, origin);
          if (request.pathname === "/api/browse-assets" && request.searchParams.get("channel") === "extras") extrasBrowse = true;
          if (request.pathname === "/api/search" && request.searchParams.get("section") === "extras" && request.searchParams.get("q") === "Separate collection") extrasSearch = true;
        }
        if (req.url === "/api/direct-download" && res.statusCode === 200) {
          if (repeatSwipe || bl) requestIds.push(req.headers["x-request-id"]);
          grants++;
          log("Playback grant", grants);
        }
        if (req.url === "/api/auth/logout" && res.statusCode === 200) logouts++;
      });
      return handler(req, res);
    });
    server.listen = (p, cb) => { server.listen = http.Server.prototype.listen; return server.listen(p, "127.0.0.1", cb); };
    return server;
  };
  const localFetch = globalThis.fetch;
  globalThis.fetch = (input, init) => {
    assert.equal(new URL(input.url ?? input).origin, origin, "Only the isolated API is available");
    return localFetch(input, {...init, redirect:"error"});
  };
  const log = console.log;
  console.log = console.info = console.warn = console.error = () => {};
  let client;
  try {
    const serverFile = fileURLToPath(source("server"));
    log("API source", serverFile, "sha256", createHash("sha256").update(await readFile(serverFile)).digest("hex"));
    await import(source("server"));
    if (!server.listening) await once(server, "listening");
    async function post(path, body, session, status = 200) {
      const response = await fetch(origin + "/api/" + path, {method:"POST", signal:AbortSignal.timeout(5000),
        headers: {origin, "Content-Type":"application/json", ...(session ? {cookie:session.cookie,
          "x-wwpdw-csrf-token":session.csrfToken} : {})}, body:JSON.stringify(body)});
      assert.equal(response.status, status, path + " status " + response.status);
      return {...await response.json(), cookie:response.headers.getSetCookie()[0]?.split(";")[0]};
    }
    let account, verifyUsage;
    if (passcode) {
      const store = (await import(source("access-store"))).createAccessStore();
      const invite = await store.createSignupInvitation({credits:0});
      const member = await store.registerMember({name:viewer.name, passcode:viewer.password, inviteCode:invite.code});
      assert.ok(member.ok && member.code.credits.remaining === 0, "Expected zero-credit passcode member");
      verifyUsage = async () => {
        const usage = await store.listMemberCreditUsage(member.code.id, 1);
        assert.equal(usage?.code.credits.remaining, 0);
        assert.equal(usage.entries.length, 0);
      };
    } else {
      const owner = await post("auth/email-login", admin);
      if (isolation) {
        const other = await post("auth/email-register", {...viewer, email:"second@example.test"}, null, 201);
        const access = await post("admin/vip-codes", {type:"bl", durationDays:1}, owner, 201);
        await post("member/redeem-vip", {code:access.code}, other);
      }
      account = await post("auth/email-register", viewer, null, 201);
      await post("direct-download", {assetKey:"fixture-video"}, account, 403);
      const issued = await post("admin/vip-codes", {type:bl ? "bl" : "cinema",durationDays:1}, owner, 201);
      activate = async () => {
        await post("member/redeem-vip", {code:issued.code}, account);
        await post("direct-download", {assetKey:bl ? "fixture-video" : "restricted-video"}, account, 403);
        if (clearEpisode) await post("member/progress", {revision:"0",entries:[sibling]}, account);
      };
    }
    if (bl && !activateBL) {
      await activate();
      activated = true;
    }
    if (iosHandoff) runPeer = async () => {
      const response = await fetch(origin + "/api/member/progress", {headers:{cookie:account.cookie}});
      assert.equal(response.status, 200);
      const {entries} = await response.json();
      assert.equal(entries.length, 1);
      const [{id, seconds}] = entries;
      assert.equal(id, "fixture-video");
      assert.ok(seconds >= 3 && seconds < 10);
      await resumeWindows(String(seconds));
      log("Windows resumed iOS position", seconds, "and saved 12.5s");
      replay = async () => {
        const current = await fetch(origin + "/api/member/progress", {headers:{cookie:account.cookie}});
        assert.equal(current.status, 200);
        const cleared = await current.json();
        assert.deepEqual(cleared.entries, []);
        const saved = await post("member/progress", {revision:cleared.revision,
          entries:[{...entries[0], seconds:8.5}]}, account);
        assert.equal(saved.entries[0].seconds, 8.5);
        log("Second session saved a new position after synchronized removal");
        return 8.5;
      };
      return seconds;
    };
    const appleArgs = ["-project","apps/apple/WWP.xcodeproj","-scheme","WWP",
      "-derivedDataPath",".local-data/apple/build","-parallel-testing-enabled","NO",
      "-collect-test-diagnostics","never","-destination",process.argv[3],
      "-only-testing:WWPUITests/OnlineTests/testMemberAPI","test"];
    client = spawn(ios ? "xcodebuild" : process.argv[2], ios ? appleArgs : process.argv.slice(3), {
      cwd:nativeRoot, windowsHide:true, timeout:isolation ? 215000 : ios ? 155000 : android || handoff ? 105000 : 45000,
      env:ios ? {PATH:process.env.PATH, HOME:process.env.WWP_XCODE_HOME,
        TEST_RUNNER_WWP_MEMBER_RELAUNCH:process.argv.includes("--email-relaunch") && !passcode ? "1" : "0",
        TEST_RUNNER_WWP_IOS_HANDOFF:iosHandoff ? "1" : "0",
        TEST_RUNNER_WWP_MEMBER_SWIPE:repeatSwipe ? "1" : "0",
        TEST_RUNNER_WWP_BL_ISOLATION:isolation ? "1" : "0",
        TEST_RUNNER_WWP_AUTO_BL:autoBL ? "1" : "0",
        TEST_RUNNER_WWP_ACTIVATE_BL:activateBL ? "1" : "0",
        TEST_RUNNER_WWP_BL_MEMBER:bl ? "1" : "0", TEST_RUNNER_WWP_FIXTURE_PORT:String(port), TEST_RUNNER_WWP_ACTIVATION:activationPath,
        TEST_RUNNER_WWP_TEST_PASSWORD:viewer.password, TEST_RUNNER_WWP_PASSCODE:passcode ? "1" : "0",
        TEST_RUNNER_WWP_RESUME_MODE:localOnly ? "local" : iosSync ? "sync" : ""} :
        {...device, PATH:process.env.PATH, SystemRoot:process.env.SystemRoot, HOME:process.env.HOME,
          DOTNET_ROOT:process.env.DOTNET_ROOT, DOTNET_CLI_HOME:process.env.HOME,
          WWP_FIXTURE_PORT:String(port), WWP_TEST_PASSWORD:viewer.password},
      stdio:["pipe","pipe","inherit"] });
    const done = once(client, "exit");
    let output = "";
    client.stdout.on("data", data => {
      output += data;
      if (ios) for (const line of String(data).split("\n"))
        if ((iosHandoff && /Tap "(clearQuery|enableProgress|开启并同步|refreshProgress|closeStream|remove-fixture-video|resume-fixture-video)"/.test(line)) || /error:|Decoded video seconds|Test Case .*testMemberAPI/.test(line)) log(line.replaceAll(viewer.password, "[test]"));
    });
    if (!ios && !passcode) {
      for (let i=0; i<(android ? 450 : 150) && !output.includes("BROWSE_ONLY") && client.exitCode === null; i++) await delay(100);
      assert.ok(output.includes("BROWSE_ONLY"), "Client must first observe browse-only access");
      await activate();
      if (!handoff) client.stdin.end("ready\n");
      else {
        client.stdin.write("ready\n");
        for (let i=0; i<200 && !output.includes("MAC_POSITION=") && client.exitCode === null; i++) await delay(100);
        const position = output.match(/MAC_POSITION=([0-9.]+)\n/)?.[1];
        assert.ok(Number(position) >= 3, "Mac must upload its actual playhead");
        await resumeWindows(position);
        client.stdin.end("updated\n");
        log("Windows resumed Mac position", position, "and saved 12.5s");
      }
    }
    assert.equal((await done)[0], 0);
    if (handoff && !ios) {
      const response = await fetch(origin + "/api/member/progress", {headers:{cookie:account.cookie}});
      assert.equal(response.status, 200);
      const snapshot = await response.json();
      assert.notEqual(snapshot.revision, "0");
      assert.deepEqual(snapshot.entries, []);
      log("Mac resumed Windows position and cleared server progress at end");
    }
    if (localOnly) assert.deepEqual(progressCalls, [["GET",404]]);
    if (iosSync) {
      if (iosHandoff) assert.ok(/testMemberAPI.*passed/.test(output) && !runPeer && !replay);
      // Re-enabling after a local-only removal must read without writing.
      const peerCalls = iosHandoff ? ["GET","GET","GET","POST","GET","GET"].map(method => [method,200]) : [];
      const replayCalls = iosHandoff ? ["GET","POST","GET","GET","POST"].map(method => [method,200]) : [];
      assert.deepEqual(progressCalls, [["GET",200],["POST",200],...peerCalls,["GET",200],["POST",200],
        ["GET",200],["GET",200],["POST",200],...replayCalls]);
      const response = await fetch(origin + "/api/member/progress", {headers:{cookie:account.cookie}});
      assert.equal(response.status, 200);
      assert.deepEqual((await response.json()).entries, []);
    }
    if (clearEpisode) {
      assert.deepEqual(progressCalls, [["POST",200], ...Array(3).fill([["GET",200],["POST",200]]).flat()]);
      const response = await fetch(origin + "/api/member/progress", {headers:{cookie:account.cookie}});
      assert.equal(response.status, 200);
      assert.deepEqual((await response.json()).entries, [sibling]);
      log("Sibling preserved");
    } else if (androidSync) {
      assert.deepEqual(progressCalls, [["GET",200],["POST",200],["GET",200],["POST",200]]);
      const response = await fetch(origin + "/api/member/progress", {headers:{cookie:account.cookie}});
      assert.equal(response.status, 200);
      const { entries } = await response.json();
      assert.equal(entries.length, 1);
      assert.equal(entries[0].id, "fixture-video");
      assert.ok(entries[0].seconds > 3);
    }
    log("API counts", {extrasBrowse, extrasSearch, ranges, grants, diagnostics, logouts, forbidden});
    if (bl) {
      const expected = ["/short.mp4", "/short.mp4", "/third.mp4"];
      if (!autoBL) expected.push("/short.mp4");
      if (isolation) expected.push("/another.mp4", "/short.mp4");
      assert.deepEqual(mediaPaths, new Set(expected));
      assert.deepEqual([...firstRangeByGrant], expected.map((path, index) => [index + 1, path]));
      // In-file chapter changes need no grant. Reopening a title or switching
      // files starts an independent playback session, never a network retry.
      assert.equal(requestIds.length, expected.length);
      assert.ok(requestIds.every(value => /^wwp-playback:[a-f0-9-]{36}:1$/.test(value)),
        "Every new BL playback must start at attempt one");
      assert.equal(new Set(requestIds).size, expected.length, "BL playback session reused");
      log("BL independent playback sessions", requestIds.length);
      log("BL media by grant", [...firstRangeByGrant.values()]);
      assert.ok(activated && extrasBrowse && extrasSearch && /testMemberAPI.*passed/.test(output), "Missing BL browse, search or playback");
    }
    if (repeatSwipe) {
      assert.deepEqual([...expired], filmPaths.slice(0, 2));
      assert.deepEqual([...firstRangeByGrant], filmPaths.map((path, i) => [i + 1, path]));
      const id = /^wwp-playback:([a-f0-9-]+):1$/.exec(requestIds[0])?.[1];
      assert.ok(id && requestIds.every((value, i) => value === `wwp-playback:${id}:${i+1}`));
      assert.ok(/testMemberAPI.*passed/.test(output));
      log("Same member playback session, three successive sources verified");
    }
    if (verifyUsage) await verifyUsage();
    const count = handoff || isolation ? 2 : 1;
    if (ios || (!handoff && !resumeCheck)) {
      assert.deepEqual(clientLogins, Array(count).fill(passcode ? "/api/auth/login" : "/api/auth/email-login"));
    }
    assert.ok((ios ? (passcode ? /testMemberAPI.*passed/.test(output) : activated) : output.includes("MEDIA_OK")) && ranges > 0 && grants === (iosHandoff || repeatSwipe || autoBL ? 3 : bl ? 4 : resumeCheck ? 2 : count) + (isolation ? 2 : 0) && logouts === count && forbidden === 0);
    log(bl ? "BL browse, search and playback passed" : passcode ? "Passcode member played with zero credits" : "Local API passed: browse only, scoped VIP, session refresh, episode grant, decoded media", {ranges, grants, logouts, forbidden});
  } catch (error) {
    log(error.name, error.message, error.stack?.split("\n").slice(1,4));
    process.exitCode = 1;
  } finally {
    if (client && client.exitCode === null && !client.signalCode) { client.kill(); await once(client,"exit"); }
    if (peer?.pid && peer.exitCode === null && !peer.signalCode) { peer.kill(); await once(peer,"exit"); }
    server?.closeAllConnections();
    server?.close();
    process.exit(process.exitCode ?? 0);
  }
}
