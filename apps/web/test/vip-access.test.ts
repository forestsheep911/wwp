import test from "node:test";
import assert from "node:assert/strict";
import { membershipPrompt } from "../src/cinema/vip-access.js";

test("restricted playback suggests the right public grant while keeping private categories hidden", () => {
  const viewer = { emailAccount: true, canPlay: false };
  const cinema = { emailAccount: true, canPlay: true, vipTypes: ["cinema" as const] };
  const shorts = { metadata: { catalogSection: "extras" as const } };
  const special = { metadata: { ...shorts.metadata, accessGroups: ["bl"] } };
  assert.equal(membershipPrompt(undefined, {}), "");
  assert.match(membershipPrompt(viewer, {}), /电影和剧集/);
  assert.equal(membershipPrompt(cinema, {}), "");
  assert.match(membershipPrompt(cinema, shorts), /普通短剧/);
  assert.equal(membershipPrompt(cinema, special), "请兑换对应权益后再观看。");
  assert.equal(membershipPrompt({ ...cinema, vipTypes: ["bl"], contentScopes: ["extras", "bl"] }, special), "");
});
