import test from "node:test";
import assert from "node:assert/strict";
import type { VipUser } from "@wwpdw/shared";
import { vipReport } from "../src/cinema/vip-report.js";

test("VIP report counts people once and separately counts each active entitlement and code status", () => {
  const now = Date.UTC(2026, 11, 14);
  const end = new Date(now + 7 * 86400000).toISOString();
  const user = (id: string, grants: VipUser["grants"], active = true) => ({
    id, grants, active, name: id, email: "", revision: "1", createdAt: new Date(now).toISOString()
  });
  const offer = { types: ["cinema" as const], hint: "" };
  const report = vipReport({
    users: [
      user("a", { cinema: end, bl: end }),
      user("b", { cinema: "permanent" }),
      user("c", { adult: new Date(now).toISOString() }),
      user("d", { "short-drama": end }, false),
      user("e", {})
    ],
    offers: [{ ...offer, id: "1" }, { ...offer, id: "2", redeemedBy: "a" }, { ...offer, id: "3", revokedAt: end }],
    presets: []
  }, now);
  assert.deepEqual(Object.fromEntries(report.map(row => [row.label, row.count])), {
    "注册账号": 5, "有效会员": 2, "7 天内有权益到期": 1, "电影和剧集 VIP": 2,
    "普通短剧 VIP": 0, "BL 短剧 VIP": 1, "成人向 VIP": 0,
    "未使用兑换码": 1, "已使用兑换码": 1, "已作废兑换码": 1
  });
});
