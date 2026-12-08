import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const appSource = readFileSync(new URL("../src/App.tsx", import.meta.url), "utf8");
const apiSource = readFileSync(new URL("../src/api.ts", import.meta.url), "utf8");

test("playback admission carries the selected line and the current ownership ticket", () => {
  assert.match(appSource, /requestPlaybackAdmission\(assetKey, owner\.ticketId\(token\), line\)/);
  assert.match(apiSource, /if \(line\) params\.set\("line", line\)/);
});

test("an admission failure exits the non-dismissible player-opening screen", () => {
  const executeOpenPlayer = appSource.match(
    /async function executeOpenPlayer\([\s\S]*?\n  async function enterAdmittedPlayback/,
  )?.[0];

  assert.ok(executeOpenPlayer);
  assert.match(
    executeOpenPlayer,
    /catch \(playbackError\) \{\s*if \(!owner\.isCurrent\(token\)\) return;\s*resetPlayback\(false\);\s*handleRequestError/,
  );
  const resetPlayback = appSource.match(/function resetPlayback\([\s\S]*?\n  function closePlayer/)?.[0];
  assert.ok(resetPlayback);
  assert.match(resetPlayback, /playbackOwnershipRef\.current\.invalidate\(\)/);
  assert.match(resetPlayback, /setPlaybackOpening\(false\)/);
  assert.match(resetPlayback, /setPlaybackQueue\(undefined\)/);
});

test("domestic playback does not require a service worker before opening", () => {
  const executeOpenPlayer = appSource.match(
    /async function executeOpenPlayer\([\s\S]*?\n  async function enterAdmittedPlayback/,
  )?.[0];

  assert.ok(executeOpenPlayer);
  assert.doesNotMatch(executeOpenPlayer, /ensureOssPlaybackServiceWorker/);
});

test("free Notion playback plays inside the built-in player instead of navigating a tab to a raw media URL", () => {
  const openFreePlayback = appSource.match(
    /async function openFreePlayback\([\s\S]*?\n  async function choosePlaybackLine/,
  )?.[0];

  assert.ok(openFreePlayback);
  assert.doesNotMatch(openFreePlayback, /window\.open\(/);
  assert.doesNotMatch(openFreePlayback, /\.location\.replace\(/);
  assert.match(openFreePlayback, /setPlayback\(nextPlayback\)/);
  assert.match(openFreePlayback, /playerLine:\s*"free"/);
});
