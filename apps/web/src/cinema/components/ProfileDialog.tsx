import { type FormEvent, useEffect, useRef, useState } from "react";
import { Loader2, LogOut, UserCircle } from "lucide-react";
import type { LoginDevice } from "../../api";
import { memberPasscodeLength, memberPasscodeStrengthHint, type AuthCheckResponse, validateMemberPasscode } from "@wwpdw/shared";
import { Button } from "../../components/ui/button";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle
} from "../../components/ui/dialog";
import { Input } from "../../components/ui/input";
import { Label } from "../../components/ui/label";
import { copy } from "../i18n";

type Member = NonNullable<AuthCheckResponse["member"]>;

interface ProfileDialogProps {
  error: string;
  loading: boolean;
  member?: Member;
  open: boolean;
  onOpenChange: (open: boolean) => void;
  onSubmit: (name: string, newPasscode?: string) => void;
  sessions?: LoginDevice[];
  sessionsLoading?: boolean;
  sessionsError: string;
  admin: boolean;
  onRefresh: () => void;
  onRevokeSession: (id: string) => Promise<void>;
}

export function ProfileDialog({
  error,
  loading,
  member,
  open,
  onOpenChange,
  onSubmit,
  sessions = [],
  sessionsLoading = false,
  sessionsError,
  admin,
  onRefresh,
  onRevokeSession
}: ProfileDialogProps) {
  const titleRef = useRef<HTMLHeadingElement>(null);
  const [filter, setFilter] = useState("");
  const [pending, setPending] = useState("");
  const [history, setHistory] = useState(false);
  const active = sessions.filter(item => item.activeCount > 0);
  const visible = sessions.filter(item => Boolean(item.activeCount) !== history &&
    [item.device, item.account, item.memberId, item.id.slice(0, 6)].join(" ").toLowerCase().includes(filter.trim().toLowerCase()));
  const [name, setName] = useState("");
  const [newPasscode, setNewPasscode] = useState("");
  const [confirmPasscode, setConfirmPasscode] = useState("");
  const [localError, setLocalError] = useState("");
  const passcodeStrengthHint = memberPasscodeStrengthHint(newPasscode.trim());

  useEffect(() => {
    if (open) {
      setFilter("");
      setHistory(false);
      setName(member?.name ?? "");
      setNewPasscode("");
      setConfirmPasscode("");
      setLocalError("");
    }
  }, [member?.name, open]);

  function submit(event: FormEvent) {
    event.preventDefault();
    const nextName = name.trim();
    const nextPasscode = newPasscode.trim();
    const confirmValue = confirmPasscode.trim();

    if (!nextName) {
      setLocalError(copy.profile.errors.nameRequired);
      return;
    }

    if (nextPasscode) {
      const passcodeError = validateMemberPasscode(nextPasscode);
      if (passcodeError) {
        setLocalError(passcodeError);
        return;
      }

      if (nextPasscode !== confirmValue) {
        setLocalError(copy.profile.errors.passcodeMismatch);
        return;
      }
    }

    setLocalError("");
    onSubmit(nextName, nextPasscode || undefined);
  }

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="sm:w-[min(92vw,520px)]" onOpenAutoFocus={(event) => {
        event.preventDefault();
        titleRef.current?.focus();
      }}>
        <DialogHeader>
          <DialogTitle ref={titleRef} tabIndex={-1}>{admin ? "登录设备" : copy.profile.title}</DialogTitle>
          <DialogDescription>{admin ? "管理所有账号的网页登录和 App 登录。" : member?.emailAccount ? "更新显示名称和管理已登录设备。" : copy.profile.description}</DialogDescription>
        </DialogHeader>

        {!admin && <form className="grid gap-4" onSubmit={submit}>
          <div className="grid gap-2">
            <Label htmlFor="profile-name">{copy.profile.displayName}</Label>
            <Input
              id="profile-name"
              autoComplete="name"
              value={name}
              onChange={(event) => {
                setName(event.target.value);
                setLocalError("");
              }}
            />
            {passcodeStrengthHint ? (
              <p className="text-xs leading-5 text-amber-600 dark:text-amber-300">{passcodeStrengthHint}</p>
            ) : null}
          </div>

          {!member?.emailAccount && <>
          <div className="grid gap-2">
            <Label htmlFor="profile-passcode">{copy.profile.newPasscode}</Label>
            <Input
              id="profile-passcode"
              autoComplete="new-password"
              maxLength={memberPasscodeLength}
              type="password"
              value={newPasscode}
              onChange={(event) => {
                setNewPasscode(event.target.value);
                setLocalError("");
              }}
            />
          </div>

          <div className="grid gap-2">
            <Label htmlFor="profile-confirm-passcode">{copy.profile.confirmNewPasscode}</Label>
            <Input
              id="profile-confirm-passcode"
              autoComplete="new-password"
              maxLength={memberPasscodeLength}
              type="password"
              value={confirmPasscode}
              onChange={(event) => {
                setConfirmPasscode(event.target.value);
                setLocalError("");
              }}
            />
          </div>
          </>}

          {localError || error ? <p className="rounded-xl border border-rose-400/30 bg-rose-400/10 px-3 py-2 text-sm font-semibold text-rose-200 sm:rounded">{localError || error}</p> : null}

          <Button className="w-full sm:w-auto" type="submit" disabled={loading}>
            {loading ? <Loader2 className="h-4 w-4 animate-spin" /> : <UserCircle className="h-4 w-4" />}
            {copy.profile.save}
          </Button>
        </form>}
        <section className="grid gap-3 border-t border-slate-700/60 pt-4">
          <div className="flex items-center justify-between">
            <h3 className="text-sm font-semibold">已登录 {active.length} 台设备{!admin && " · 最多 3 台"}</h3>
            <Button type="button" variant="ghost" size="sm" disabled={sessionsLoading || !!pending} onClick={onRefresh}>刷新</Button>
          </div>
          <p className="text-xs leading-5 text-slate-400">每个浏览器配置和 App 安装分别记录。退出后会结束该账号在此设备上的全部登录并释放名额。</p>
          {!admin && active.length > 3 && <p role="status" className="text-sm text-amber-300">此账号已有 {active.length} 台设备登录。请移除 {active.length - 3} 台，保留常用设备。下次登录时需完成选择。</p>}
          {admin && <Input aria-label="筛选登录设备" placeholder="搜索账号、设备或编号" value={filter} onChange={e => setFilter(e.target.value)} />}
          <div className="flex gap-2">
            {["已登录", "最近退出或过期"].map((label, i) => (
              <Button key={label} type="button" size="sm" variant={history === !!i ? "secondary" : "ghost"}
                aria-pressed={history === !!i} onClick={() => setHistory(!!i)}>{label}</Button>
            ))}
          </div>
          {sessionsError && (
            <div className="flex flex-wrap items-center justify-between gap-2">
              <p role="alert" className="text-sm text-rose-300">{sessionsError}</p>
              <Button type="button" variant="outline" size="sm" onClick={onRefresh}>重试</Button>
            </div>
          )}
          {sessionsLoading ? <p role="status" className="text-sm text-slate-400">正在加载设备…</p> :
            !visible.length ? !sessionsError && <p className="text-sm text-slate-400">暂无符合条件的设备</p> : visible.map(item => (
            <div className="grid gap-2 rounded-lg border border-slate-700/60 px-3 py-3 text-sm" key={item.id}>
              <div className="flex items-center justify-between gap-2">
                <div className="min-w-0 break-words">
                  {admin && <p className="text-xs text-slate-400">{item.account} {item.memberId}</p>}
                  <p className="font-medium">{item.device} <span className="font-mono text-xs text-slate-400">#{item.id.slice(0, 6)}</span></p>
                  {item.current && <span className="text-xs text-emerald-400">当前设备</span>}
                  {item.legacy && <span className="text-xs text-amber-400"> 旧版单次登录</span>}
                </div>
                {item.activeCount > 0 && <Button type="button" variant="ghost" size="sm" disabled={loading || !!pending}
                  onClick={async () => {
                    if (!window.confirm("确认退出" + (item.current ? "当前设备" : item.device) + "上「" + item.account + "」的全部登录？")) return;
                    setPending(item.id);
                    try { await onRevokeSession(item.id); } finally { setPending(""); }
                  }}><LogOut className="h-4 w-4" />{item.current ? "退出" : "移除"}</Button>}
              </div>
              <p className="text-xs text-slate-400">最近登录 {new Date(item.logins[0].createdAt).toLocaleString()}</p>
              <p className="text-xs text-slate-400">最近活跃 {new Date(item.lastSeenAt).toLocaleString()}</p>
              <details className="text-xs">
                <summary className="cursor-pointer py-1">登录记录（最近 {item.logins.length} 次）</summary>
                {item.logins.map((login, i) => (
                  <p key={i} className="py-1 leading-5 text-slate-400">{new Date(login.createdAt).toLocaleString()} · {login.provider === "password" ? "密码" : login.provider === "passcode" ? "通行码" : login.provider ?? "旧版"} · {{ active: "已登录", revoked: "已退出", expired: "已失效" }[login.status]}
                    {login.revokedAt && " " + new Date(login.revokedAt).toLocaleString()}</p>
                ))}
              </details>
            </div>
          ))}
        </section>
      </DialogContent>
    </Dialog>
  );
}
