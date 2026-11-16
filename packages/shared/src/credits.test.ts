import assert from "node:assert/strict";
import test from "node:test";

import {
  cacheCreditCost,
  defaultCreditPolicy,
  hasBillablePlaybackSize,
  playbackCreditCost,
  type PlaybackLine
} from "./index.js";

test("both lines price playback at one credit per decimal GB", () => {
  assert.equal(defaultCreditPolicy.domesticPlaybackCreditBytes, 1_000_000_000);
  assert.equal(defaultCreditPolicy.internationalPlaybackCreditBytes, 1_000_000_000);
  assert.equal(defaultCreditPolicy.playbackReplayFreeHours, 7 * 24);
  for (const line of ["domestic", "international"] satisfies PlaybackLine[]) {
    assert.equal(playbackCreditCost(1, defaultCreditPolicy, line), 0);
    assert.equal(playbackCreditCost(1_000_000_000, defaultCreditPolicy, line), 1);
    assert.equal(playbackCreditCost(4_130_000_000, defaultCreditPolicy, line), 4.13);
    assert.equal(playbackCreditCost(4_134_999_999, defaultCreditPolicy, line), 4.13);
    assert.equal(playbackCreditCost(4_135_000_000, defaultCreditPolicy, line), 4.14);
  }
});

test("preparation is free at every size", () => {
  assert.equal(defaultCreditPolicy.cacheCredits, 0);
  assert.equal(cacheCreditCost(undefined, defaultCreditPolicy), 0);
  assert.equal(cacheCreditCost(10_000_000_000, defaultCreditPolicy), 0);
});

test("playbackCreditCost refuses missing or invalid sizes", () => {
  assert.equal(playbackCreditCost(undefined, defaultCreditPolicy), undefined);
  assert.equal(playbackCreditCost(0, defaultCreditPolicy), undefined);
  assert.equal(playbackCreditCost(-1, defaultCreditPolicy), undefined);
  assert.equal(playbackCreditCost(Number.NaN, defaultCreditPolicy), undefined);

  assert.equal(hasBillablePlaybackSize(undefined), false);
  assert.equal(hasBillablePlaybackSize(0), false);
  assert.equal(hasBillablePlaybackSize(1), true);
});

test("playbackCreditCost is zero when billing is disabled", () => {
  const freePolicy = {
    ...defaultCreditPolicy,
    billingEnabled: false
  };
  assert.equal(playbackCreditCost(undefined, freePolicy), 0);
  assert.equal(playbackCreditCost(1_000_000_000, freePolicy), 0);
  assert.equal(cacheCreditCost(undefined, freePolicy), 0);
  assert.equal(cacheCreditCost(10_000_000_000, freePolicy), 0);
});

test("playbackCreditCost defaults to the international line", () => {
  assert.equal(playbackCreditCost(200 * 1000 * 1000, defaultCreditPolicy), 0.2);
});
