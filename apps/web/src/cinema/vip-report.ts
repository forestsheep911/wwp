import { VIP_TYPES, type VipDashboard, type VipOffer, type VipUser } from "@wwpdw/shared";

export function remainingDays(expiry: string | undefined, now: number) {
  if (expiry === "permanent") return Infinity;
  return expiry ? Math.max(0, Math.ceil((Date.parse(expiry) - now) / 86400000)) : 0;
}

export function offerStatus(offer: VipOffer) {
  return offer.redeemedBy ? "已使用" : offer.revokedAt ? "已作废" : "未使用";
}

export function expiresSoon(user: VipUser, now: number) {
  return user.active && Object.values(user.grants).some(expiry => {
    const days = remainingDays(expiry, now);
    return days > 0 && days <= 7;
  });
}

export function vipReport({ users, offers }: VipDashboard, now: number) {
  const active = users.filter(user => user.active && Object.values(user.grants).some(expiry => remainingDays(expiry, now) > 0));
  return [
    { label: "注册账号", count: users.length },
    { label: "有效会员", count: active.length },
    { label: "7 天内有权益到期", count: active.filter(user => expiresSoon(user, now)).length },
    ...VIP_TYPES.map(({ id, label }) => ({ label, count: active.filter(user => remainingDays(user.grants[id], now) > 0).length })),
    ...["未使用", "已使用", "已作废"].map(status => ({ label: status + "兑换码", count: offers.filter(o => offerStatus(o) === status).length }))
  ];
}
