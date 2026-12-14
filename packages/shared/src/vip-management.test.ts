import assert from "node:assert/strict";
import test from "node:test";
import { parseVipRequest, quoteVip, MAX_REQUEST_MONTHS } from "./vip-management.js";
import { VIP_MAX_DURATION_DAYS } from "./content-access.js";

test("Q1 calculates separate terms and catches invalid or mistyped requests", () => {
  const order = quoteVip({ cinema: 16, bl: 5 })!;
  assert.equal(order.total, 80);
  assert.deepEqual(order.items.map(i => [i.price, i.days]), [[66, 485], [14, 150]]);
  assert.deepEqual(parseVipRequest(" " + order.code.toLowerCase()), order);
  for (const bad of [null, {}, "", order.code.replace("16", "17"), "Q1-0-0-00000"]) {
    assert.equal(parseVipRequest(bad), undefined);
  }
  for (const n of [0, NaN, 1.5, -1, MAX_REQUEST_MONTHS + 1]) assert.equal(quoteVip({ bl: n }), undefined);
});

test("all monthly selections round-trip within the redemption limit", () => {
  for (const id of ["cinema", "bl"] as const) {
    for (let n = 1; n <= MAX_REQUEST_MONTHS; n++) {
      const quote = quoteVip({ [id]: n })!;
      assert.deepEqual(parseVipRequest(quote.code), quote);
      assert.equal(quote.items.length, 1);
      assert.equal(quote.items[0].days, n * 30 + Math.floor(n / 12) * 5);
      assert.ok(quote.items[0].days <= VIP_MAX_DURATION_DAYS);
    }
  }
});
