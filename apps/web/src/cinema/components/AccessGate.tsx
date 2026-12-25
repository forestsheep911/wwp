import { type FormEvent, useState } from "react";
import { Loader2, Moon, Sun } from "lucide-react";
import type { AuthCheckResponse } from "@wwpdw/shared";
import {
  clearAccessKey,
  DeviceLimitError,
  errorMessage,
  isUnauthorizedError,
  transientFailure,
  loginWithEmail,
  registerWithEmail,
  requestPasswordReset,
  resetPassword,
} from "../../api";
import { Button } from "../../components/ui/button";
import { Card, CardContent, CardHeader, CardTitle } from "../../components/ui/card";
import { Input } from "../../components/ui/input";
import { Label } from "../../components/ui/label";
import { copy } from "../i18n";
import type { AppSkin } from "../appearance";
import type { AppTheme } from "../types";

import { AppearancePicker } from "./AppearancePicker";
import { ConnectionWait } from "./ConnectionWait";

type AccessMode = "login" | "register" | "forgot" | "password-reset";

export function AccessGate({
  sessionNotice,
  theme,
  skin,
  onToggleTheme,
  onSkinChange,
  onUnlock,
  passwordResetToken,
  onPasswordResetExit
}: {
  sessionNotice?: string;
  theme: AppTheme;
  skin: AppSkin;
  onToggleTheme: () => void;
  onSkinChange: (skin: AppSkin) => void;
  passwordResetToken?: string;
  onPasswordResetExit: (reset: boolean) => void;
  onUnlock: (auth: AuthCheckResponse, options?: { openProfile?: boolean }) => void;
}) {
  const [mode, setMode] = useState<AccessMode>(passwordResetToken ? "password-reset" : "login");
  const [email, setEmail] = useState("");
  const [name, setName] = useState("");
  const [value, setValue] = useState("");
  const [confirmValue, setConfirmValue] = useState("");
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const [limit, setLimit] = useState<DeviceLimitError>();
  const [selected, setSelected] = useState<string[]>([]);
  const [loading, setLoading] = useState(false);
  const themeToggleTitle = theme === "dark" ? copy.layout.themeToLight : copy.layout.themeToDark;
  const confirming = mode === "register" || mode === "password-reset";
  const actionLabel = {
    login: "邮箱登录", register: "注册", forgot: "发送重设链接",
    "password-reset": "保存新密码"
  }[mode];

  function switchMode(next: AccessMode) {
    setMode(next);
    setValue("");
    setConfirmValue("");
    setError("");
    setNotice("");
    if (mode === "password-reset") onPasswordResetExit(false);
  }

  async function submit(event: FormEvent, choice?: string) {
    event.preventDefault();
    if (limit && (!choice || selected.length !== limit.remaining)) return;
    if (loading) return;
    if (confirming && value !== confirmValue) {
      setError("两次输入不一致，请再确认。");
      return;
    }
    setLoading(true);
    setError("");
    setNotice("");
    try {
      switch (mode) {
        case "register":
          onUnlock(await registerWithEmail(email, value, name));
          break;
        case "login":
          onUnlock(await loginWithEmail(email, value, choice));
          break;
        case "forgot":
          await requestPasswordReset(email);
          setNotice("如果这个邮箱已注册，你会收到一封密码重设邮件。");
          break;
        case "password-reset":
          if (!passwordResetToken) return;
          await resetPassword(passwordResetToken, value);
          setMode("login");
          setValue("");
          setConfirmValue("");
          setNotice("密码已更新，请使用新密码登录。");
          onPasswordResetExit(true);
          break;
      }
    } catch (accessError) {
      setSelected([]);
      if (accessError instanceof DeviceLimitError) {
        setLimit(accessError);
        return;
      }
      setLimit(undefined);
      if (isUnauthorizedError(accessError)) clearAccessKey();
      setError(transientFailure(accessError) ? "连接失败，请检查网络后重试。" : errorMessage(accessError, "操作失败，请稍后重试。"));
    } finally {
      setLoading(false);
    }
  }
  return (
    <main className="relative grid min-h-[100dvh] content-start justify-items-center gap-3 px-3 pb-[max(1rem,env(safe-area-inset-bottom))] pt-[max(.75rem,env(safe-area-inset-top))] sm:content-center sm:px-5 sm:py-20">
      {loading && <ConnectionWait />}
      <div className="flex items-center justify-self-end gap-2 sm:absolute sm:right-5 sm:top-5">
        <AppearancePicker skin={skin} onSkinChange={onSkinChange} />
        <Button
          className="min-h-11 min-w-11"
          type="button"
          variant="outline"
          size="icon"
          onClick={onToggleTheme}
          title={themeToggleTitle}
        >
          {theme === "dark" ? <Sun className="h-4 w-4" /> : <Moon className="h-4 w-4" />}
          <span className="sr-only">{themeToggleTitle}</span>
        </Button>
      </div>
      <Card className="w-full max-w-md rounded-2xl bg-slate-950/88 sm:rounded-lg">
        <CardHeader className="p-5 pb-4 sm:p-5">
          <img alt="" className="mb-4 h-14 w-14 rounded-xl" src="/wwp-icon-192.png" />
          <CardTitle className="text-4xl sm:text-3xl">{copy.app.name}</CardTitle>
        </CardHeader>
        <CardContent className="p-5 pt-0">
          {!limit && mode === "login" && sessionNotice && !error && (
            <p role="status" className="mb-3 text-sm text-amber-300">{sessionNotice}</p>
          )}
          {limit ? (
            <form className="grid gap-3" onSubmit={e => void submit(e, selected.join(","))}>
              <h2 className="text-lg font-semibold">已达到 3 台设备上限</h2>
              <p className="text-sm leading-6 text-slate-300">
                {limit.remaining > 1 ? `请选出 ${limit.remaining} 台旧设备，确认后一起退出。已选 ${selected.length} 台。` : "选择一台旧设备退出，腾出名额登录本机。"}
              </p>
              <div className="grid max-h-[45dvh] gap-2 overflow-y-auto">
                {limit.devices.map(item => (
                  <label key={item.replaceDevice} className="flex cursor-pointer items-center gap-3 rounded-lg border border-slate-700 p-3 has-[:checked]:border-emerald-400">
                    <input type={limit.remaining > 1 ? "checkbox" : "radio"} name="device" className="accent-emerald-400"
                      disabled={loading || (limit.remaining > 1 && selected.length >= limit.remaining && !selected.includes(item.replaceDevice))}
                      checked={selected.includes(item.replaceDevice)}
                      onChange={event => setSelected(limit.remaining === 1 ? [item.replaceDevice] : event.target.checked
                        ? [...selected, item.replaceDevice] : selected.filter(value => value !== item.replaceDevice))} />
                    <span className="grid gap-1 text-sm">{item.device} #{item.suffix}
                      <span className="text-xs text-slate-400">最近活跃 {new Date(item.lastSeenAt).toLocaleString()}</span>
                    </span>
                  </label>
                ))}
              </div>
              <Button type="submit" disabled={loading || selected.length !== limit.remaining}>退出所选设备并登录</Button>
              <Button type="button" variant="ghost" disabled={loading} onClick={() => {
                setLimit(undefined); setSelected([]); setValue("");
              }}>取消登录</Button>
            </form>
          ) : <>
          <div className="mb-4 flex flex-wrap gap-2">
            <Button type="button" size="sm" disabled={loading} variant={mode === "login" ? "secondary" : "ghost"} onClick={() => switchMode("login")}>邮箱登录</Button>
            <Button type="button" size="sm" disabled={loading} variant={mode === "register" ? "secondary" : "ghost"} onClick={() => switchMode("register")}>注册</Button>
          </div>
          <form className="grid gap-4" onSubmit={submit}>
            {mode === "register" && (
              <div className="grid gap-2">
                <Label htmlFor="member-name">显示名</Label>
                <Input id="member-name" autoComplete="nickname" required maxLength={80} value={name} onChange={(event) => setName(event.target.value)} />
              </div>
            )}
            {mode !== "password-reset" && (
              <div className="grid gap-2">
                <Label htmlFor="member-email">邮箱</Label>
                <Input id="member-email" type="email" autoComplete="username" required maxLength={254} value={email} onChange={(event) => setEmail(event.target.value)} />
              </div>
            )}
            {mode !== "forgot" && (
              <div className="grid gap-2">
                <Label htmlFor="access-key">{mode === "password-reset" ? "新密码" : "密码"}</Label>
                <Input
                  id="access-key"
                  type="password"
                  autoComplete={confirming ? "new-password" : "current-password"}
                  required
                  minLength={confirming ? 12 : undefined}
                  maxLength={128}
                  value={value}
                  onChange={(event) => setValue(event.target.value)}
                />
                {confirming && <p className="text-xs text-slate-400">密码至少 12 个字符。</p>}
              </div>
            )}
            {confirming && (
              <div className="grid gap-2">
                <Label htmlFor="confirm-access-key">确认密码</Label>
                <Input id="confirm-access-key" type="password" autoComplete="new-password" required value={confirmValue} onChange={(event) => setConfirmValue(event.target.value)} />
              </div>
            )}
            {mode === "login" && <Button type="button" variant="ghost" className="h-auto w-fit px-2 text-emerald-400 underline underline-offset-4" disabled={loading} onClick={() => switchMode("forgot")}>忘记密码？</Button>}
            {error && <p role="alert" className="text-sm font-semibold text-rose-300">{error}</p>}
            {notice && <p role="status" className="text-sm text-emerald-300">{notice}</p>}
            <Button type="submit" disabled={loading}>{loading && <Loader2 className="h-4 w-4 animate-spin" />}{actionLabel}</Button>
          </form>
          </>}
        </CardContent>
      </Card>
    </main>
  );
}
