import assert from "node:assert/strict";
import test from "node:test";
import { catalogSnapshot } from "../src/cinema/catalog-cache";
import type { ResultWithCache } from "../src/cinema/types";

test("catalog snapshots omit playback URLs without changing active data", () => {
  const cache = { playbackUrl: "mock://temporary", status: "ready" };
  const result = { assetKey: "film", cache, variants: [{ cache }] } as ResultWithCache;
  const saved = catalogSnapshot(result);
  assert.equal(saved.cache?.playbackUrl, undefined);
  assert.equal(saved.variants?.[0].cache?.playbackUrl, undefined);
  assert.equal(saved.cache?.status, "ready");
  assert.equal(result.cache?.playbackUrl, "mock://temporary");
});
