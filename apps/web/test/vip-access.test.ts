import test from "node:test";
import assert from "node:assert/strict";
import { membershipPrompt } from "../src/cinema/vip-access.js";

test("restricted playback suggests the right public grant while keeping private categories hidden", () => {
  const viewer = { emailAccount: true, canPlay: false };
  const cinema = { emailAccount: true, canPlay: true, vipTypes: ["cinema" as const] };
  const shorts = { metadata: { catalogSection: "extras" as const } };
  const special = { metadata: { ...shorts.metadata, accessGroups: ["bl"] } };
  assert.equal(membershipPrompt(undefined, {}), "");
  assert.match(membershipPrompt(viewer, {}), /普通影视/);
  assert.equal(membershipPrompt(cinema, {}), "");
  assert.match(membershipPrompt(viewer, shorts), /普通影视/);
  assert.equal(membershipPrompt({ ...cinema, contentScopes: ["extras"] }, shorts), "");
  assert.match(membershipPrompt(cinema, special), /BL 短剧/);
  assert.equal(membershipPrompt(cinema, { metadata: { accessGroups: ["adult", "bl"] } }), "请兑换对应权益后再观看。");
  assert.equal(membershipPrompt({ ...cinema, vipTypes: ["bl"], contentScopes: ["extras", "bl"] }, special), "");
});
