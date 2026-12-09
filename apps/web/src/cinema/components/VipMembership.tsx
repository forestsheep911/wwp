import { X } from "lucide-react";
import { type FormEvent, useId, useLayoutEffect, useRef, useState } from "react";
import { VIP_MAX_DURATION_DAYS, VIP_TYPES, type AuthCheckResponse, type VipType } from "@wwpdw/shared";
import { errorMessage, issueVipCode, redeemVipCode } from "../../api";
import { Button } from "../../components/ui/button";
import { Input } from "../../components/ui/input";
import { Label } from "../../components/ui/label";
import { installPenTapCompatibility } from "../../components/ui/pen-tap";

let activeVipDialog: HTMLDialogElement | undefined;

export function VipMembershipDialog({ open, onOpenChange, member, onRedeemed }: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  member: NonNullable<AuthCheckResponse["member"]>;
  onRedeemed: (auth: AuthCheckResponse) => void;
}) {
  const [code, setCode] = useState("");
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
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
    dialog.showModal();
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
    if (loading) return;
    setLoading(true);
    setError("");
    setNotice("");
    try {
      const auth = await redeemVipCode(code);
      onRedeemed(auth);
      setCode("");
      setNotice("VIP 观看权限已更新。");
    } catch (cause) {
      setError(errorMessage(cause, "兑换失败，请稍后重试。"));
    } finally {
      setLoading(false);
    }
  }

  const memberships = VIP_TYPES.filter((type) => member.vipTypes?.includes(type.id));
  return (
    <dialog
      ref={dialogRef}
      aria-labelledby={titleId}
      aria-describedby={descriptionId}
      className="fixed inset-x-0 top-auto bottom-0 m-0 max-h-[calc(100dvh-0.75rem)] w-full max-w-none overflow-y-auto overscroll-contain rounded-t-2xl border border-slate-800 bg-slate-950 text-slate-100 shadow-2xl backdrop:bg-black/70 backdrop:backdrop-blur-sm sm:m-auto sm:top-0 sm:w-[min(92vw,520px)] sm:rounded-lg"
      onCancel={event => { event.preventDefault(); dismiss(); }}
      onClick={event => { if (event.target === event.currentTarget) dismiss(); }}
    >
      <div className="relative grid gap-4 p-4 pb-[calc(1rem+env(safe-area-inset-bottom))] sm:p-6">
        <header className="grid gap-1.5 pr-10">
          <h2 id={titleId} className="text-lg font-semibold">{member.canPlay ? "VIP 会员" : "升级为 VIP"}</h2>
          <p id={descriptionId} className="text-sm leading-6 text-slate-400">
            {memberships.length ? "可兑换新类型或为已有的限时 VIP 续期。" : "当前账号可以浏览片库。输入运营方发放的兑换码后即可观看对应片源。"}
          </p>
        </header>
        <Button type="button" size="icon" variant="ghost" className="absolute right-3 top-3 text-slate-500 sm:right-4 sm:top-4" aria-label="关闭" onClick={dismiss}>
          <X className="h-4 w-4" />
        </Button>
        {memberships.length > 0 && (
          <ul className="grid gap-1 text-sm">
            {memberships.map(({ id, label }) => (
              <li key={id}>{label} · {member.vipExpiresAt?.[id] ? `到期 ${new Date(member.vipExpiresAt[id]!).toLocaleString()}` : "长期有效"}</li>
            ))}
          </ul>
        )}
        <form className="grid gap-3" onSubmit={redeem}>
          <Label htmlFor="vip-code">VIP 兑换码</Label>
          <Input id="vip-code" autoComplete="off" spellCheck={false} required value={code} onChange={(event) => setCode(event.target.value)} />
          {error && <p role="alert" className="text-sm text-rose-300">{error}</p>}
          {notice && <p role="status" className="text-sm text-emerald-300">{notice}</p>}
          <Button type="submit" disabled={loading}>{loading ? "正在兑换…" : "兑换"}</Button>
        </form>
      </div>
    </dialog>
  );
}

export function VipCodeIssuer() {
  const [type, setType] = useState<VipType>("cinema");
  const [durationDays, setDurationDays] = useState("30");
  const [issued, setIssued] = useState<Awaited<ReturnType<typeof issueVipCode>>>();
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState("");
  const [copied, setCopied] = useState(false);

  async function issue(event: FormEvent) {
    event.preventDefault();
    if (loading) return;
    setLoading(true);
    setCopied(false);
    setError("");
    try {
      setIssued(await issueVipCode(type, Number(durationDays)));
    } catch (cause) {
      setError(errorMessage(cause, "发码失败，请稍后重试。"));
    } finally {
      setLoading(false);
    }
  }

  async function copyCode() {
    if (!issued) return;
    try {
      await navigator.clipboard.writeText(issued.code);
      setCopied(true);
    } catch {
      setError("无法访问剪贴板，请手动复制。");
    }
  }

  return (
    <section className="grid gap-4 rounded-xl border border-slate-800 p-4">
      <h2 className="text-lg font-semibold">发行 VIP 兑换码</h2>
      <p className="text-sm text-slate-400">兑换码发出后 30 天内可使用一次。VIP 自兑换起生效，同类型续期从当前到期日算起。</p>
      <form className="grid gap-3" onSubmit={issue}>
        <Label htmlFor="vip-type">VIP 类型</Label>
        <select id="vip-type" className="h-10 rounded-md border border-input bg-background px-3" value={type} onChange={(event) => setType(event.target.value as VipType)}>
          {VIP_TYPES.map((plan) => <option key={plan.id} value={plan.id}>{plan.label}</option>)}
        </select>
        <Label htmlFor="vip-duration">会员有效期（天）</Label>
        <Input id="vip-duration" type="number" min={1} max={VIP_MAX_DURATION_DAYS} step={1} required value={durationDays} onChange={(event) => setDurationDays(event.target.value)} />
        <Button type="submit" disabled={loading}>{loading ? "正在生成…" : "生成兑换码"}</Button>
      </form>
      {issued && (
        <div className="grid gap-2">
          <Label htmlFor="issued-vip-code">兑换码</Label>
          <Input id="issued-vip-code" readOnly value={issued.code} />
          <p className="text-sm">{VIP_TYPES.find(({ id }) => id === issued.type)?.label} · {issued.durationDays} 天</p>
          <p className="text-xs text-slate-400">兑换截止 {new Date(issued.expiresAt).toLocaleString()}</p>
          <Button type="button" variant="outline" onClick={() => void copyCode()}>{copied ? "已复制" : "复制兑换码"}</Button>
        </div>
      )}
      {error && <p role="alert" className="text-sm text-rose-300">{error}</p>}
    </section>
  );
}
