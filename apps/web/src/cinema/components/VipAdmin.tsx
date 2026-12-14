import { useCallback, useEffect, useRef, useState } from "react";
import { VIP_MAX_DURATION_DAYS, VIP_TYPES, type VipCommand, type VipDashboard, type VipType, type VipUser } from "@wwpdw/shared";
import { errorMessage, getVipDashboard, manageVip } from "../../api";
import { Button } from "../../components/ui/button";
import { Input } from "../../components/ui/input";
import { expiresSoon, offerStatus, remainingDays, vipReport } from "../vip-report";
import { VipCodeIssuer, VipHistory } from "./VipMembership";

type Change = (command: VipCommand) => Promise<boolean>;
const selectStyle = "min-h-11 rounded-md border border-input bg-background px-3 text-sm";
const date = (at?: string) => at ? new Date(at).toLocaleString() : "时间未记录";

function MemberEditor({ user, now, change }: { user: VipUser; now: number; change: Change }) {
  const [type, setType] = useState<VipType>("cinema");
  const [duration, setDuration] = useState("30");
  const days = remainingDays(user.grants[type], now);
  const label = VIP_TYPES.find(p => p.id === type)!.label;
  function apply(action: "extend" | "cancel" | "permanent") {
    const operation = action === "cancel" ? "取消" : action === "permanent" ? "设为永久" : `增加 ${duration} 天`;
    if (!confirm(`${user.email} · ${label} · ${operation}？`)) return;
    void change({ id: user.id, revision: user.revision, action, type, durationDays: Number(duration) });
  }
  return (
    <section className="grid min-w-0 gap-4 rounded-xl border border-slate-800 p-4">
      <div className="break-all">
        <h3 className="font-semibold">{user.name} · {user.email}</h3>
        <p className="text-xs text-slate-400">注册于 {date(user.createdAt)}{!user.active && " · 账号已停用"}</p>
      </div>
      <ul className="grid gap-2 text-sm">
        {VIP_TYPES.map(plan => {
          const expiry = user.grants[plan.id];
          const left = remainingDays(expiry, now);
          return (
            <li key={plan.id} className="flex flex-wrap justify-between gap-1">
              {plan.label}
              <span className={left > 0 && left <= 7 ? "text-amber-200" : "text-slate-400"}>
                {left === Infinity ? "永久" : left ? `${date(expiry)} · 剩 ${left} 天` : expiry ? "已到期" : "未开通"}
              </span>
            </li>
          );
        })}
      </ul>
      {user.active && (
        <form className="grid gap-3" onSubmit={e => { e.preventDefault(); apply("extend"); }}>
          <select className={selectStyle} aria-label="调整权益" value={type} onChange={e => setType(e.target.value as VipType)}>
            {VIP_TYPES.map(p => <option key={p.id} value={p.id}>{p.label}</option>)}
          </select>
          {type === "adult" && <p className="text-xs text-slate-400">成人权益仅通过管理员发放的兑换码开通或续期。</p>}
          <label className="grid gap-2 text-sm">增加天数
            <Input type="number" min={1} max={VIP_MAX_DURATION_DAYS} required value={duration} disabled={type === "adult" || days === Infinity} onChange={e => setDuration(e.target.value)} />
          </label>
          <div className="grid grid-cols-2 gap-2 lg:flex lg:flex-wrap [&>button]:min-h-11">
            <Button type="submit" disabled={type === "adult" || days === Infinity}>{days ? "延长权益" : "开通权益"}</Button>
            <Button type="button" disabled={type === "adult" || days === Infinity} variant="outline" onClick={() => apply("permanent")}>设为永久</Button>
            <Button type="button" disabled={!days} variant="ghost" className="col-span-2 text-rose-200" onClick={() => apply("cancel")}>取消权益</Button>
          </div>
        </form>
      )}
      <h4 className="text-sm font-semibold">权益变更记录</h4>
      <VipHistory id={user.id} key={user.revision} />
    </section>
  );
}

function Members({ data, now, change }: { data: VipDashboard; now: number; change: Change }) {
  const [query, setQuery] = useState("");
  const [soon, setSoon] = useState(false);
  const [selected, setSelected] = useState("");
  const matches = data.users.filter(user => (!soon || expiresSoon(user, now)) &&
    [user.name, user.email].some(value => value.toLowerCase().includes(query.trim().toLowerCase())));
  const user = matches.find(item => item.id === selected);
  return (
    <div className="grid min-w-0 items-start gap-4 md:grid-cols-2">
      <div className="grid min-w-0 gap-3">
        <Input type="search" placeholder="搜索邮箱或昵称" aria-label="搜索邮箱或昵称" value={query} onChange={e => setQuery(e.target.value)} />
        <label className="flex items-center gap-2 text-sm">
          <input type="checkbox" checked={soon} onChange={e => setSoon(e.target.checked)} />只看 7 天内到期 · 共 {matches.length} 人
        </label>
        <div className="grid max-h-48 min-w-0 gap-2 overflow-auto md:max-h-[32rem]">
          {matches.map(item => (
            <button key={item.id} aria-pressed={item.id === selected} onClick={() => setSelected(item.id)}
              className="grid min-w-0 rounded-lg border border-slate-800 p-3 text-left text-sm aria-pressed:border-emerald-400 aria-pressed:bg-emerald-400/10">
              <span className="truncate">{item.name} · {!item.active ? "已停用" : Object.values(item.grants).some(x => remainingDays(x, now)) ? "VIP" : "浏览会员"}</span>
              <span className="truncate text-xs text-slate-400">{item.email}</span>
            </button>
          ))}
        </div>
      </div>
      {user ? <MemberEditor key={user.id} user={user} now={now} change={change} /> :
        <p className="p-4 text-sm text-slate-400">{matches.length ? "选择账号查看和调整权益" : "没有匹配的账号"}</p>}
    </div>
  );
}

function Offers({ data, change }: { data: VipDashboard; change: Change }) {
  const [status, setStatus] = useState("");
  const [query, setQuery] = useState("");
  const emails = new Map(data.users.map(u => [u.id, u.email]));
  const offers = data.offers.filter(o => (!status || status === offerStatus(o)) &&
    [o.hint, emails.get(o.redeemedBy ?? "") ?? ""].some(text => text.toLowerCase().includes(query.trim().toLowerCase())));
  return (
    <section className="grid min-w-0 content-start gap-3">
      <h3 className="font-semibold">兑换码记录 · {offers.length}</h3>
      <div className="flex gap-2">
        <Input className="min-w-0" aria-label="查找兑换码" placeholder="尾号或兑换邮箱" value={query} onChange={e => setQuery(e.target.value)} />
        <select className={selectStyle} aria-label="兑换状态" value={status} onChange={e => setStatus(e.target.value)}>
          <option value="">全部状态</option>
          {["未使用", "已使用", "已作废"].map(item => <option key={item}>{item}</option>)}
        </select>
      </div>
      <ul className="grid max-h-[34rem] min-w-0 gap-2 overflow-auto text-sm">
        {offers.map(o => (
          <li className="grid gap-1 rounded-lg border border-slate-800 p-3" key={o.id}>
            <div className="flex flex-wrap items-center justify-between gap-1">
              <span className="font-mono">{o.issuedAt ? "尾号" : "旧码编号"} {o.hint} · {offerStatus(o)}</span>
              {!o.redeemedBy && !o.revokedAt && <Button variant="outline" type="button" onClick={() => {
                if (confirm(`确认作废 ${o.hint}？此操作不可撤销。`)) void change({ action: "revoke", id: o.id });
              }}>作废</Button>}
            </div>
            <p>{VIP_TYPES.filter(p => o.types.includes(p.id)).map(p => p.label).join("、")} · {o.durationDays ? o.durationDays + " 天" : "永久"}</p>
            <p className="text-xs text-slate-400">生成于 {date(o.issuedAt)}</p>
            {o.redeemedBy && <p className="break-all text-emerald-300">{emails.get(o.redeemedBy) ?? o.redeemedBy} · 兑换于 {date(o.redeemedAt)}</p>}
            {o.revokedAt && <p className="text-slate-400">作废于 {date(o.revokedAt)}</p>}
          </li>
        ))}
      </ul>
    </section>
  );
}

export function VipAdmin({ codesOnly = false }: { codesOnly?: boolean }) {
  const [data, setData] = useState<VipDashboard>();
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const seq = useRef(0);
  const refresh = useCallback(async () => {
    const ticket = ++seq.current;
    setBusy(true);
    setError("");
    try {
      const next = await getVipDashboard();
      if (seq.current === ticket) setData(next);
    } catch (e) {
      if (seq.current === ticket) setError(errorMessage(e, "加载失败，请刷新。"));
    } finally {
      if (seq.current === ticket) setBusy(false);
    }
  }, []);
  useEffect(() => { void refresh(); return () => { seq.current++; }; }, [refresh]);
  async function change(command: VipCommand) {
    if (busy) return false;
    setBusy(true);
    try {
      await manageVip(command);
      await refresh();
      return true;
    } catch (e) {
      setError(errorMessage(e, "操作失败，请刷新。"));
      setBusy(false);
      return false;
    }
  }
  const now = Date.now();
  return (
    <div data-vip-panel="" className="grid min-w-0 gap-4">
      <div className="flex items-center justify-between">
        <h2 className="text-lg font-semibold">{codesOnly ? "兑换码管理" : "会员概览"}</h2>
        <Button variant="outline" disabled={busy} onClick={() => void refresh()}>{busy ? "加载中…" : "刷新"}</Button>
      </div>
      {error && <p role="alert" className="text-rose-200">{error}</p>}
      {data && <fieldset className="grid min-w-0 gap-5" disabled={busy}>
        {codesOnly ? (
          <div className="grid min-w-0 items-start gap-4 lg:grid-cols-[380px_minmax(0,1fr)]">
            <VipCodeIssuer presets={data.presets} change={change} refresh={refresh} />
            <Offers data={data} change={change} />
          </div>
        ) : (
          <>
            <dl className="grid grid-cols-2 gap-2 sm:grid-cols-3 max-sm:[&>div]:flex max-sm:[&>div]:items-center max-sm:[&>div]:justify-between max-sm:[&>div]:gap-1 max-sm:[&>div]:p-2">
              {vipReport(data, now).map(({ label, count }) => (
                <div key={label} className="rounded-lg border border-slate-800 p-3">
                  <dt className="text-xs text-slate-400">{label}</dt>
                  <dd className="text-lg font-semibold tabular-nums text-emerald-300 sm:text-xl">{count}</dd>
                </div>
              ))}
            </dl>
            <Members data={data} now={now} change={change} />
          </>
        )}
      </fieldset>}
    </div>
  );
}
