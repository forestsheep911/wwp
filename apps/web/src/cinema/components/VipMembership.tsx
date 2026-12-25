import { Clapperboard, Film, X } from "lucide-react";
import { type FormEvent, useEffect, useId, useLayoutEffect, useRef, useState } from "react";
import { quoteVip, parseVipRequest, vipDurationText, MAX_REQUEST_MONTHS, type PublicPlanId, PUBLIC_PLANS, VIP_TERMS, VIP_MAX_DURATION_DAYS, VIP_TYPES, type VipChange, type VipPreset, type VipCommand, type AuthCheckResponse, type VipType } from "@wwpdw/shared";
import { errorMessage, getVipHistory, issueVipCode, redeemVipCode } from "../../api";
import { Button } from "../../components/ui/button";
import { Input } from "../../components/ui/input";
import { Label } from "../../components/ui/label";
import { installPenTapCompatibility } from "../../components/ui/pen-tap";

let activeVipDialog: HTMLDialogElement | undefined;

type Quote = NonNullable<ReturnType<typeof quoteVip>>;

function RequestSummary({ quote }: { quote: Quote }) {
  return <div className="vip-summary grid gap-2 text-sm tabular-nums" aria-live="polite">
    {quote.items.map(item => <div key={item.id} className="flex items-center justify-between gap-2">
      <div>{item.title}<p className="text-xs text-slate-400">{item.label}（{item.days} 天）</p></div>
      <span>¥{item.price}</span>
    </div>)}
    <div className="flex items-center justify-between border-t border-slate-500/30 pt-2">
      <span>合计</span><strong className="text-xl text-emerald-300">¥{quote.total}</strong>
    </div>
  </div>;
}

function RequestSlip({ quote }: { quote: Quote }) {
  const [status, setStatus] = useState("");
  async function copy() {
    try {
      await navigator.clipboard.writeText(quote.code);
      setStatus("需求码已复制");
    } catch { setStatus("请长按或选中上方需求码，手动复制。"); }
  }
  return <section aria-label="开通清单" className="vip-slip grid gap-3 rounded-xl border border-emerald-400/30 bg-emerald-400/5 p-3">
    <RequestSummary quote={quote} />
    <div className="flex flex-wrap items-center justify-between gap-2">
      <code className="select-all font-mono text-base font-semibold">{quote.code}</code>
      <Button type="button" onClick={copy}>复制需求码</Button>
    </div>
    <p role="status" className="text-xs text-slate-400">{status || "需求码发给管理员，线下付款后领取兑换码。"}</p>
  </section>;
}

export function VipMembershipDialog({ prompt, open, onOpenChange, member, onRedeemed }: {
  prompt?: string;
  open: boolean;
  onOpenChange: (open: boolean) => void;
  member: NonNullable<AuthCheckResponse["member"]>;
  onRedeemed: (auth: AuthCheckResponse) => void;
}) {
  const [success, setSuccess] = useState("");
  const [code, setCode] = useState("");
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState("");
  const [redeeming, setRedeeming] = useState(false);
  const dialogRef = useRef<HTMLDialogElement>(null);
  const titleId = useId();
  const descriptionId = useId();

  function dismiss() {
    dialogRef.current?.close();
    onOpenChange(false);
  }

  useLayoutEffect(() => {
    const dialog = dialogRef.current;
    if (!open || !dialog) return;
    if (activeVipDialog !== dialog) activeVipDialog?.close();
    setSuccess("");
    setError("");
    setCode("");
    dialog.showModal();
    setRedeeming(false);
    activeVipDialog = dialog;
    const removePenTap = installPenTapCompatibility(dialog);
    return () => {
      removePenTap();
      dialog.close();
      if (activeVipDialog === dialog) activeVipDialog = undefined;
    };
  }, [open]);

  async function redeem(event: FormEvent) {
    event.preventDefault();
    if (loading || !code.trim()) return;
    setSuccess("");
    setLoading(true);
    setError("");
    try {
      const auth = await redeemVipCode(code);
      setCode("");
      const updated = auth.member;
      const changed = VIP_TYPES.filter(({ id }) => updated?.vipTypes?.includes(id) &&
        (!member.vipTypes?.includes(id) || updated.vipExpiresAt?.[id] !== member.vipExpiresAt?.[id]));
      setSuccess(changed.length ? `兑换成功，已更新${changed.map(item => item.label).join("、")}` : "此兑换码已在当前账号生效。");
      setChoices({});
      onRedeemed(auth);
    } catch (cause) {
      setError(errorMessage(cause, "兑换失败，请稍后重试。"));
    } finally {
      setLoading(false);
    }
  }

  const [choices, setChoices] = useState<Partial<Record<PublicPlanId, string>>>({});
  const quote = Object.values(choices).every(value => Number(value) > 0)
    ? quoteVip(Object.fromEntries(Object.entries(choices).map(([id, value]) => [id, Number(value)])))
    : undefined;
  const now = Date.now();
  const memberships = VIP_TYPES.filter(({ id }) => {
    const expiry = member.vipExpiresAt?.[id];
    return member.vipTypes?.includes(id) && (!expiry || Date.parse(expiry) > now);
  });
  return (
    <dialog
      data-vip-panel=""
      ref={dialogRef}
      aria-labelledby={titleId}
      aria-describedby={descriptionId}
      className="fixed inset-x-0 top-auto bottom-0 m-0 vip-window max-h-none w-full max-w-none overflow-hidden rounded-t-2xl border border-slate-800 bg-slate-950 text-slate-100 shadow-2xl backdrop:bg-black/70 backdrop:backdrop-blur-sm sm:m-auto sm:top-0 sm:w-[min(96vw,760px)] sm:rounded-2xl"
      onCancel={event => { event.preventDefault(); dismiss(); }}
      onClick={event => { if (event.target === event.currentTarget) dismiss(); }}
    >
      <div className="vip-center relative flex h-full flex-col">
        <header className="grid shrink-0 gap-1.5 p-4 pr-14 sm:px-6 sm:pt-6 sm:pr-16">
          <h2 id={titleId} className="text-2xl font-semibold">会员中心</h2>
          <p id={descriptionId} className="truncate text-sm text-slate-400">
            {member.name} · {memberships.length ? `已开通 ${memberships.length} 项权益` : "浏览会员"}
          </p>
        </header>
        <Button type="button" size="icon" variant="ghost" className="absolute right-3 top-3 text-slate-500 sm:right-4 sm:top-4" aria-label="关闭" onClick={dismiss}>
          <X className="h-4 w-4" />
        </Button>
        <div className="vip-content">
          <nav aria-label="会员服务" className="grid grid-cols-2 rounded-xl bg-slate-500/10 p-1 text-sm">
            {["开通与续期", "兑换与记录"].map((title, i) =>
              <button type="button" key={title} aria-pressed={redeeming === Boolean(i)}
                className="rounded-lg py-2 text-slate-400 aria-pressed:bg-emerald-400/15 aria-pressed:text-emerald-300"
                onClick={() => setRedeeming(Boolean(i))}>{title}</button>)}
          </nav>
          <div hidden={redeeming} className="vip-shop">
            {prompt && !quote && <p className="text-sm text-amber-200">{prompt}</p>}
            <div className="vip-options grid min-w-0 gap-3 sm:grid-cols-2" aria-label="会员资费">
              {PUBLIC_PLANS.map(plan => {
                const enabled = memberships.some(item => item.id === plan.id);
                const expiry = member.vipExpiresAt?.[plan.id];
                const soon = enabled && expiry && Date.parse(expiry) - now <= 7 * 86400000;
                const months = choices[plan.id];
                const update = (value: string | undefined) => setChoices(previous => {
                  const next = { ...previous };
                  if (value === undefined) delete next[plan.id];
                  else next[plan.id] = value;
                  return next;
                });
                const Icon = plan.id === "cinema" ? Film : Clapperboard;
                return (
                  <section key={plan.id} className="vip-plan has-[:checked]:ring-1 has-[:checked]:ring-emerald-400" aria-label={plan.title}>
                    <label className="flex cursor-pointer items-center gap-2.5">
                      <input type="checkbox" className="size-5 shrink-0 accent-emerald-400" aria-label={"选择" + plan.title}
                        disabled={enabled && !expiry} checked={months !== undefined}
                        onChange={e => update(e.target.checked ? "1" : undefined)} />
                      <span className="vip-plan-icon"><Icon size={19} aria-hidden /></span>
                      <div className="min-w-0 flex-1">
                        <div className="flex items-center justify-between gap-1">
                          <h3 className="font-semibold">{plan.title}</h3>
                          <span className={soon ? "text-xs text-amber-200" : enabled ? "text-xs text-emerald-300" : "text-xs text-slate-400"}>
                            {soon ? "即将到期" : enabled ? "已开通" : expiry ? "已到期" : "未开通"}
                          </span>
                        </div>
                        <p className="mt-0.5 text-xs leading-5 text-slate-400">{plan.description}</p>
                      </div>
                    </label>
                    {enabled && <p className="mt-2 text-xs tabular-nums text-emerald-300">
                      {expiry ? `${new Date(expiry).toLocaleString("zh-CN", { dateStyle: "medium", timeStyle: "short" })} 到期` : "长期有效"}
                    </p>}
                    <dl className="vip-prices">
                      {VIP_TERMS.map(({ title, days, months }, i) => {
                        const saved = plan.prices[0] * months - plan.prices[i];
                        return (
                          <div key={days}>
                            <dt>{title[0]}<span>{title.slice(1)} · {days} 天</span></dt>
                            <dd><span>¥</span>{plan.prices[i]}
                              {saved > 0 && <small>省 {saved} 元</small>}
                            </dd>
                          </div>
                        );
                      })}
                    </dl>
                    <fieldset disabled={months === undefined} className="mt-3 flex min-w-0 flex-wrap disabled:text-slate-400 items-center justify-between gap-2 border-t border-slate-500/25 pt-3 text-sm">
                      <span>开通月数</span>
                      <div className="flex items-center gap-1">
                        <Button type="button" variant="outline" aria-label={"减少" + plan.title + "月数"} disabled={Number(months) <= 1}
                          onClick={() => update(String(Number(months) - 1))}>−</Button>
                        <Input className="w-16 px-1 text-center" inputMode="numeric" aria-label={plan.title + "月数"} value={months ?? "1"}
                          onChange={e => { if (/^\d{0,3}$/.test(e.target.value)) update(e.target.value); }} />
                        <Button type="button" variant="outline" aria-label={"增加" + plan.title + "月数"} disabled={Number(months) >= MAX_REQUEST_MONTHS}
                          onClick={() => update(String(Number(months) + 1))}>+</Button>
                      </div>
                      {months !== undefined && (!Number(months) || Number(months) > MAX_REQUEST_MONTHS) && <p role="alert" className="w-full text-rose-300">请输入 1 至 {MAX_REQUEST_MONTHS} 个月</p>}
                    </fieldset>
                  </section>
                );
              })}
              {memberships.some(item => item.id === "adult") && (
                <p className="col-span-full flex flex-wrap justify-between gap-1 px-1 text-xs">
                  <span>成人权益</span>
                  <span className="text-slate-400">{member.vipExpiresAt?.adult
                    ? `${new Date(member.vipExpiresAt.adult).toLocaleString("zh-CN")} 到期` : "长期有效"}</span>
                </p>
              )}
            </div>
            {quote ? <RequestSlip key={quote.code} quote={quote} /> :
              <p className="rounded-xl bg-slate-500/10 p-3 text-center text-sm text-slate-400">勾选权益并设置月数，即可查看总价和需求码。</p>}
          </div>
          {redeeming && <div className="vip-redeem grid gap-4">
            <form className="grid min-w-0 gap-2.5" onSubmit={redeem}>
              {success && <p role="status" className="text-sm text-emerald-300">{success}</p>}
              <Label htmlFor="vip-code">使用兑换码</Label>
              <p className="text-sm leading-5 text-slate-400">请联系管理员获取兑换码，本站不在线收款。</p>
              <div className="flex min-w-0 items-stretch gap-2">
                <Input className="min-w-0 flex-1" id="vip-code" placeholder="输入 VIP 兑换码" disabled={loading} autoComplete="off" spellCheck={false} required value={code} onChange={event => setCode(event.target.value)} />
                <Button type="submit" className="h-auto shrink-0 sm:h-auto" disabled={loading || !code.trim()}>{loading ? "正在兑换…" : "兑换"}</Button>
              </div>
              {error && <p role="alert" className="text-sm text-rose-200">{error}</p>}
            </form>
            <h3 className="text-sm font-semibold">兑换与权益变更记录</h3>
            <VipHistory key={success} paged />
          </div>}
        </div>
      </div>
    </dialog>
  );
}

export function VipHistory({ id, paged }: { id?: string; paged?: boolean }) {
  const [page, setPage] = useState(0);
  const [entries, setEntries] = useState<VipChange[]>();
  const [error, setError] = useState("");
  useEffect(() => {
    let current = true;
    getVipHistory(id).then(data => {
      if (current) setEntries(data);
    }).catch(e => {
      if (current) setError(errorMessage(e, "无法加载记录"));
    });
    return () => { current = false; };
  }, [id]);
  if (!entries?.length) return <p className="text-sm text-slate-400">{error || (entries ? "暂无变更记录" : "正在加载…")}</p>;
  const actions = { redeem: "兑换", extend: "开通或续期", permanent: "设为永久", cancel: "取消" };
  const size = 3;
  const pages = Math.ceil(entries.length / size);
  const visible = paged ? entries.slice(page * size, (page + 1) * size) : entries;
  return (<>
    <ol className={paged ? "grid gap-3 text-sm" : "grid max-h-60 gap-3 overflow-y-auto text-sm"}>
      {visible.map((entry, i) => (
        <li key={i}>
          {actions[entry.action]} · {vipDurationText(entry)}
          <p className="text-xs text-slate-400">{new Date(entry.at).toLocaleString()}{entry.codeHint && ` · 尾号 ${entry.codeHint}`}</p>
        </li>
      ))}
    </ol>
    {paged && pages > 1 && <div className="flex items-center justify-between text-sm">
      <Button variant="outline" disabled={!page} onClick={() => setPage(page - 1)}>上一页</Button>
      {page + 1} / {pages}
      <Button variant="outline" disabled={page + 1 >= pages} onClick={() => setPage(page + 1)}>下一页</Button>
    </div>}
  </>);
}

export function VipCodeIssuer({ presets, change, refresh }: {
  presets: VipPreset[];
  change: (command: VipCommand) => Promise<boolean>;
  refresh: () => void;
}) {
  const [count, setCount] = useState("1");
  const [types, setTypes] = useState<VipType[]>(["cinema"]);
  const [name, setName] = useState("");
  const [durationDays, setDurationDays] = useState("30");
  const [issued, setIssued] = useState<Awaited<ReturnType<typeof issueVipCode>>>();
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState("");
  const [copied, setCopied] = useState(false);

  const [requestCode, setRequestCode] = useState("");
  const order = parseVipRequest(requestCode);
  async function issue(event: FormEvent) {
    event.preventDefault();
    if (loading || (requestCode.trim() && !order)) return;
    setLoading(true);
    setCopied(false);
    setError("");
    try {
      setIssued(await issueVipCode(order ? { requestCode: order.code } : { types, durationDays: Number(durationDays), count: Number(count) }));
      setRequestCode("");
      refresh();
    } catch (cause) {
      setError(errorMessage(cause, "发码失败，请稍后重试。"));
    } finally {
      setLoading(false);
    }
  }

  async function copyCode() {
    if (!issued) return;
    try {
      await navigator.clipboard.writeText(issued.codes.join("\n"));
      setCopied(true);
    } catch {
      setError("无法访问剪贴板，请手动复制。");
    }
  }

  return (
    <section className="grid min-w-0 grid-cols-1 gap-4 rounded-xl border border-slate-800 p-4">
      <h2 className="text-lg font-semibold">发行 VIP 兑换码</h2>
      <p className="text-sm text-slate-400">兑换码可随时使用一次。VIP 自兑换起生效，各项权益独立续期，已永久拥有的权益会跳过。</p>
      <form className="grid min-w-0 grid-cols-1 gap-3" onSubmit={issue}>
        {issued?.daysByType && !requestCode ? <Button type="button" variant="outline"
          onClick={() => setIssued(undefined)}>已保存兑换码，继续发放</Button> : <>
        <Label htmlFor="vip-request">按需求码发放</Label>
        <Input id="vip-request" placeholder="粘贴需求码，留空可手动发码" autoComplete="off" disabled={loading} value={requestCode}
          onKeyDown={event => { if (event.key === "Enter") event.preventDefault(); }}
          onChange={event => { setRequestCode(event.target.value); setError(""); }} />
        {requestCode.trim() ? order ? <>
          <RequestSummary quote={order} />
          <Button type="submit" disabled={loading}>已收款，生成一张兑换码</Button>
        </> : <p role="alert" className="text-sm text-rose-300">需求码无效或资费已变更，请核对完整需求码。</p> : <>
        <fieldset disabled={loading} className="grid min-w-0 grid-cols-1 gap-3">
          <legend className="mb-2 text-sm font-medium">会员权益（可多选）</legend>
          <div className="grid gap-2 sm:grid-cols-2">
            {VIP_TYPES.map(({ id, label }) => (
              <label key={id} className="flex min-h-11 cursor-pointer items-center gap-3 rounded-lg border border-input px-3 text-sm has-[:checked]:border-emerald-400 has-[:checked]:bg-emerald-400/10">
                <input type="checkbox" className="size-4 accent-emerald-400" checked={types.includes(id)}
                  onChange={event => setTypes(event.target.checked ? [...types, id] : types.filter(type => type !== id))} />
                {label}
              </label>
            ))}
          </div>
          {presets.map(item => (
            <div key={item.name} className="flex gap-2">
              <Button type="button" variant="outline" className="min-w-0 flex-1" onClick={() => { setTypes(item.types); setDurationDays(String(item.durationDays)); }}>
                <span className="truncate">{item.name} · {item.durationDays} 天</span>
              </Button>
              <Button type="button" variant="ghost" aria-label={`删除套餐${item.name}`}
                onClick={() => { if (confirm(`删除套餐「${item.name}」？`)) void change({ action: "remove", name: item.name }); }}>删除</Button>
            </div>
          ))}
          <div className="flex gap-2">
            <Input className="min-w-0" aria-label="套餐名称" placeholder="套餐名称" maxLength={24}
              value={name} onChange={event => setName(event.target.value)} />
            <Button type="button" variant="outline" disabled={!types.length || !name.trim() || presets.some(p => p.name === name.trim())}
              onClick={async () => {
                if (await change({ action: "save", preset: { name: name.trim(), types, durationDays: Number(durationDays) } })) setName("");
              }}>保存套餐</Button>
          </div>
        </fieldset>
        <Label htmlFor="vip-duration">会员有效期（天）</Label>
        <div className="grid grid-cols-3 gap-2">
          {VIP_TERMS.map(({ title, days }) => <Button key={days} type="button" variant="outline"
            aria-pressed={durationDays === String(days)} className="px-1 text-xs aria-pressed:ring-1 aria-pressed:ring-emerald-400"
            onClick={() => setDurationDays(String(days))}>{title} · {days} 天</Button>)}
        </div>
        <Input id="vip-duration" type="number" min={1} max={VIP_MAX_DURATION_DAYS} step={1} required value={durationDays} onChange={(event) => setDurationDays(event.target.value)} />
        <Label htmlFor="vip-count">生成数量（最多 50 个）</Label>
        <Input id="vip-count" type="number" min={1} max={50} required value={count} onChange={e => setCount(e.target.value)} />
        <Button type="submit" disabled={loading || !types.length}>{loading ? "正在生成…" : "生成兑换码"}</Button>
        </>}
        </>}
      </form>
      {issued && !requestCode.trim() && (
        <div className="grid min-w-0 grid-cols-1 gap-2">
          <Label htmlFor="issued-vip-code">共 {issued.codes.length} 个，离开前请复制保存完整码</Label>
          <textarea wrap="off" className="min-w-0 w-full rounded-md bg-slate-950 p-2 font-mono text-[11px] sm:text-xs" id="issued-vip-code" readOnly rows={Math.min(8, issued.codes.length + 1)} value={issued.codes.join("\n")} />
          <p className="text-sm">{vipDurationText(issued)}</p>
          <Button type="button" variant="outline" onClick={() => void copyCode()}>{copied ? "已复制" : "复制兑换码"}</Button>
        </div>
      )}
      {error && <p role="alert" className="text-sm text-rose-200">{error}</p>}
    </section>
  );
}
