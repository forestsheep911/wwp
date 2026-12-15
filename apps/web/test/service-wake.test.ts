import assert from "node:assert/strict";
import test from "node:test";

import {
  serviceWakeProbeEnabled,
  serviceWakeIsWarm,
  markServiceWakeWarm,
  startSharedServiceWakeProbe,
  serviceWakeWarmUntil
} from "../src/cinema/service-wake";

test("anonymous auth restoration never opens the wake probe", () => {
  assert.equal(serviceWakeProbeEnabled({ unlocked: false }), false);
  assert.equal(serviceWakeProbeEnabled({ unlocked: true }), true);
});

test("successful API calls suppress focus probes for ten minutes, then concurrent probes share one request", async () => {
  const now = 20_000;
  markServiceWakeWarm(now);
  const until = serviceWakeWarmUntil(now);
  assert.equal(serviceWakeIsWarm(until, now + 599_999), true);
  let calls = 0;
  const probe = async () => { calls++; return false; };
  assert.equal(startSharedServiceWakeProbe(probe, now + 599_999), undefined);
  const pending = startSharedServiceWakeProbe(probe, until);
  assert.equal(startSharedServiceWakeProbe(probe, until), pending);
  assert.equal(await pending, false);
  assert.equal(calls, 1);
  assert.equal(await startSharedServiceWakeProbe(probe, until + 1), false);
  assert.equal(calls, 2);
});
