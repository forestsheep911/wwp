import assert from "node:assert/strict";
import { spawn, type ChildProcess } from "node:child_process";
import { once } from "node:events";
import { mkdtemp, rm, writeFile } from "node:fs/promises";
import net from "node:net";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import { setTimeout as delay } from "node:timers/promises";
import { LocalSearchIndexStore } from "@wwpdw/cache-store";

test("films remain accessible when the disabled People catalog cannot be read", { timeout: 15000 }, async () => {
  const dir = await mkdtemp(path.join(os.tmpdir(), "wwp-people-disabled-"));
  const listener = net.createServer().listen(0, "127.0.0.1");
  await once(listener, "listening");
  const address = listener.address();
  assert.ok(address && typeof address === "object");
  await new Promise<void>((resolve, reject) => listener.close(error => error ? reject(error) : resolve()));

  const passcode = "local-fixture-only";
  let child: ChildProcess | undefined;
  try {
    await writeFile(path.join(dir, "person-catalog.json"), "{unreadable catalog");
    await new LocalSearchIndexStore(path.join(dir, "search-index.json")).upsertResult({
      assetKey: "fixture-film", title: "Film fixture", source: "notion", sourceUrl: "",
      summary: "", durationLabel: "", updatedAt: "2026-10-01",
      metadata: {
        directors: ["Fixture Director"],
        credits: [{ personId: "fixture-person", name: "Fixture Director", department: "directing" }]
      },
      variants: [{ assetKey: "fixture-video", label: "HD", kind: "video", summary: "", sourceUrl: "https://example.test/video.mp4" }]
    });
    child = spawn(process.execPath, ["--import", "tsx", "apps/api/src/server.ts"], {
      cwd: new URL("../../../", import.meta.url),
      env: {
        PATH: process.env.PATH, SystemRoot: process.env.SystemRoot,
        WWP_CONFIG_MODE: "injected", API_PORT: String(address.port), CACHE_BACKEND: "local",
        WWPDW_AUTH_BACKEND: "local", WWPDW_SESSION_BACKEND: "local", WWPDW_SEARCH_SOURCE: "mock",
        SEARCH_INDEX_BACKEND: "local", PERSON_CATALOG_BACKEND: "local", TSPDT_BROWSE_BACKEND: "local",
        WWPDW_LOCAL_DATA_DIR: dir, WWPDW_ADMIN_KEY: passcode, WWPDW_WEBSITE_PEOPLE_ENABLED: "false"
      },
      stdio: "ignore",
      windowsHide: true
    });
    const base = `http://127.0.0.1:${address.port}`;
    let ready = false;
    for (let attempt = 0; attempt < 30 && child.exitCode === null; attempt++) {
      const health = await fetch(base + "/health", { signal: AbortSignal.timeout(1000) }).catch(() => undefined);
      if (health?.ok) {
        await health.text();
        ready = true;
        break;
      }
      await delay(200);
    }
    assert.ok(ready, "isolated API starts");
    const login = await fetch(base + "/api/auth/login", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ passcode })
    });
    assert.equal(login.status, 200);
    await login.text();
    const cookie = login.headers.getSetCookie().map(value => value.split(";")[0]).join("; ");
    const get = (route: string) => fetch(base + route, { headers: { cookie }, signal: AbortSignal.timeout(3000) });
    const publicRoutes = await get("/api/public-routes");
    assert.equal(publicRoutes.status, 200);
    const { entries, peopleEnabled } = await publicRoutes.json();
    assert.equal(peopleEnabled, false);
    const work = entries.find((entry: { kind: string }) => entry.kind === "work");
    const video = entries.find((entry: { kind: string; key: string }) => entry.kind === "video" && entry.key === "fixture-video");
    assert.ok(work?.id);
    assert.ok(video?.id);
    const search = await get("/api/search?q=Fixture%20Director");
    assert.equal(search.status, 200);
    const [film] = (await search.json()).results;
    assert.equal(film?.title, "Film fixture");
    assert.equal(film.metadata.credits[0].name, "Fixture Director");
    assert.equal(film.metadata.credits[0].personId, undefined);
    for (const route of ["/api/browse-assets", "/api/browse-assets?channel=movie&view=tspdtRank", "/api/site-statistics", `/api/library-assets/${work.id}`, `/api/public-resolve/video/${video.id}`]) {
      const response = await get(route);
      assert.equal(response.status, 200, route);
      await response.text();
    }
    assert.deepEqual((await (await get("/api/people")).json()).people, []);
    const person = await get("/api/people/fixture-person");
    assert.equal(person.status, 404);
    await person.text();
  } finally {
    if (child && child.exitCode === null && child.signalCode === null) {
      const closed = once(child, "close");
      child.kill();
      await closed;
    }
    await rm(dir, { recursive: true, force: true });
  }
});
