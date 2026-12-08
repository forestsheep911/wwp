import assert from "node:assert/strict";
import { mkdtemp, rm } from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import { canAccessExtrasSection, canAccessResult, type SearchResult } from "@wwpdw/shared";
import { createAccessStore } from "./access-store.js";
import { searchFilms } from "./film-search.js";
import { publicExtrasResults, publicLibraryResults } from "./public-library.js";

function makeWork(overrides: Partial<SearchResult>): SearchResult {
  return {
    assetKey: "notion-page-1",
    title: "Test Movie",
    source: "Notion library",
    sourceUrl: "https://example.test/video.mp4",
    sourcePageId: "page-1",
    durationLabel: "--",
    updatedAt: "2026-12-08T00:00:00.000Z",
    summary: "Playable",
    variants: [
      {
        assetKey: "notion-page-1-v1",
        label: "1080p",
        sourceUrl: "https://example.test/video.mp4",
        kind: "file",
        summary: "Playable"
      }
    ],
    ...overrides
  };
}

test("LocalAccessStore persists normalized contentScopes and exposes them on member identity", async () => {
  const dir = await mkdtemp(path.join(os.tmpdir(), "wwp-access-scopes-"));
  const previousLocalDir = process.env.WWPDW_LOCAL_DATA_DIR;
  const previousAuthBackend = process.env.WWPDW_AUTH_BACKEND;
  process.env.WWPDW_LOCAL_DATA_DIR = dir;
  process.env.WWPDW_AUTH_BACKEND = "local";

  try {
    const store = createAccessStore();
    const invite = await store.createSignupInvitation({ credits: 100 });
    const registration = await store.registerMember({
      inviteCode: invite.code,
      name: "Family Member",
      passcode: "A7k9P2"
    });
    assert.equal(registration.ok, true);
    if (!registration.ok) return;

    const initialIdentity = await store.getMemberIdentity(registration.code.id);
    assert.deepEqual(initialIdentity?.contentScopes, []);
    assert.equal(canAccessExtrasSection(initialIdentity), false);

    const updated = await store.setMemberContentScopes(registration.code.id, ["周边入口", "BL", "bl", "全员", "妈妈专享"]);
    assert.ok(updated);
    assert.deepEqual(updated.contentScopes, ["extras", "bl", "妈妈专享"]);

    const reloadedIdentity = await store.getMemberIdentity(registration.code.id);
    assert.deepEqual(reloadedIdentity?.contentScopes, ["extras", "bl", "妈妈专享"]);
    assert.equal(canAccessExtrasSection(reloadedIdentity), true);
  } finally {
    if (previousLocalDir === undefined) delete process.env.WWPDW_LOCAL_DATA_DIR;
    else process.env.WWPDW_LOCAL_DATA_DIR = previousLocalDir;
    if (previousAuthBackend === undefined) delete process.env.WWPDW_AUTH_BACKEND;
    else process.env.WWPDW_AUTH_BACKEND = previousAuthBackend;
    await rm(dir, { recursive: true, force: true });
  }
});

test("publicLibraryResults and searchFilms isolate extras from main film library and enforce member scopes", () => {
  const movie = makeWork({
    assetKey: "notion-page-movie",
    sourcePageId: "movie-1",
    title: "黑天鹅",
    metadata: { workId: "work-movie", kind: "movie" }
  });
  const generalShort = makeWork({
    assetKey: "notion-page-short",
    sourcePageId: "short-1",
    title: "黑天鹅短剧",
    source: "Notion extras",
    metadata: {
      workId: "work-short",
      catalogSection: "extras",
      extrasCategory: "短剧",
      genres: ["悬疑"]
    }
  });
  const blShort = makeWork({
    assetKey: "notion-page-bl",
    sourcePageId: "short-2",
    title: "黑天鹅之恋",
    source: "Notion extras",
    metadata: {
      workId: "work-bl",
      catalogSection: "extras",
      extrasCategory: "短剧",
      genres: ["BL"],
      accessGroups: ["bl"]
    }
  });

  const allRows = [movie, generalShort, blShort];

  // Default library section strictly excludes extras.
  assert.deepEqual(publicLibraryResults(allRows).map((r) => r.assetKey), ["notion-page-movie"]);
  assert.deepEqual(publicExtrasResults(allRows).map((r) => r.assetKey), ["notion-page-short", "notion-page-bl"]);

  // Default search searches only library movies; includeExtras ("all") includes extras too.
  assert.deepEqual(searchFilms(allRows, "黑天鹅").map((r) => r.assetKey), ["notion-page-movie"]);
  const allMatches = searchFilms(allRows, "黑天鹅", 100, { section: "all" });
  assert.equal(allMatches.length, 3);

  // Per-member access filtering.
  const child = { role: "member" as const, contentScopes: [] };
  const extrasUser = { role: "member" as const, contentScopes: ["extras"] };
  const blUser = { role: "member" as const, contentScopes: ["extras", "bl"] };
  const admin = { role: "admin" as const };

  assert.deepEqual(allMatches.filter((r) => canAccessResult(r, child)).map((r) => r.assetKey), ["notion-page-movie"]);
  assert.deepEqual(allMatches.filter((r) => canAccessResult(r, extrasUser)).map((r) => r.assetKey), ["notion-page-movie", "notion-page-short"]);
  assert.equal(allMatches.filter((r) => canAccessResult(r, blUser)).length, 3);
  assert.equal(allMatches.filter((r) => canAccessResult(r, admin)).length, 3);
});
