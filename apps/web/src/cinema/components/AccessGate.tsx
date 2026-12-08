import { type FormEvent, useState } from "react";
import { Loader2, Moon, Sun } from "lucide-react";
import { invitationCodeFromInput, type AuthCheckResponse, validateMemberPasscode } from "@wwpdw/shared";
import {
  login,
  clearAccessKey,
  errorMessage,
  isUnauthorizedError,
  loginWithEmail,
  registerWithEmail,
  requestPasswordReset,
  resetPassword,
  resetMemberPasscode,
} from "../../api";
import { Button } from "../../components/ui/button";
import { Card, CardContent, CardHeader, CardTitle } from "../../components/ui/card";
import { Input } from "../../components/ui/input";
import { Label } from "../../components/ui/label";
import { copy } from "../i18n";
import type { AppSkin } from "../appearance";
import type { AppTheme } from "../types";
import { useColdStartWakeDialog } from "../use-service-wake";
import { AppearancePicker } from "./AppearancePicker";
import { ServiceWakeDialog } from "./ServiceWakeDialog";

type AccessMode = "login" | "register" | "forgot" | "password-reset" | "passcode" | "reset";

export function AccessGate({
  theme,
  skin,
  onToggleTheme,
  onSkinChange,
  onUnlock,
  passwordResetToken,
  onPasswordResetExit
}: {
  theme: AppTheme;
  skin: AppSkin;
  onToggleTheme: () => void;
  onSkinChange: (skin: AppSkin) => void;
  passwordResetToken?: string;
  onPasswordResetExit: (reset: boolean) => void;
  onUnlock: (auth: AuthCheckResponse, options?: { openProfile?: boolean }) => void;
}) {
  const [inviteCode, setInviteCode] = useState(() => {
    const params = new URLSearchParams(window.location.search);
    return (params.get("reset") ?? params.get("resetInvite") ?? "").trim();
  });
  const [mode, setMode] = useState<AccessMode>(passwordResetToken ? "password-reset" : inviteCode ? "reset" : "login");
  const [email, setEmail] = useState("");
  const [name, setName] = useState("");
  const [value, setValue] = useState("");
  const [confirmValue, setConfirmValue] = useState("");
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const [loading, setLoading] = useState(false);
  const coldStartWakeDialog = useColdStartWakeDialog({ enabled: loading });
  const themeToggleTitle = theme === "dark" ? copy.layout.themeToLight : copy.layout.themeToDark;
  const legacy = mode === "passcode" || mode === "reset";
  const confirming = mode === "register" || mode === "password-reset" || mode === "reset";
  const actionLabel = {
    login: "邮箱登录", register: "注册", forgot: "发送重设链接",
    "password-reset": "保存新密码", passcode: "通行码登录", reset: "重置通行码"
  }[mode];

  function switchMode(next: AccessMode) {
    setMode(next);
    setValue("");
    setConfirmValue("");
    setError("");
    setNotice("");
    if (mode === "password-reset") onPasswordResetExit(false);
  }

  async function submit(event: FormEvent) {
    event.preventDefault();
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
          onUnlock(await loginWithEmail(email, value));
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
        case "passcode":
          onUnlock(await login(value.trim()));
          break;
        case "reset": {
          const newPasscode = value.trim();
          const passcodeError = validateMemberPasscode(newPasscode);
          if (passcodeError) {
            setError(passcodeError);
            break;
          }
          const invitation = invitationCodeFromInput(inviteCode, "reset");
          if (!invitation) {
            setError(copy.access.errors.enterResetInvite);
            break;
          }
          const response = await resetMemberPasscode({ inviteCode: invitation, newPasscode });
          onUnlock({
            ok: true,
            role: "member",
            member: { id: response.code.id, name: response.code.name, credits: response.code.credits, contentScopes: response.code.contentScopes }
          });
          break;
        }
      }
    } catch (accessError) {
      if (isUnauthorizedError(accessError)) clearAccessKey();
      setError(errorMessage(accessError, "操作失败，请稍后重试。"));
    } finally {
      setLoading(false);
    }
  }
  return (
    <main className="relative grid min-h-[100dvh] place-items-end px-3 pb-0 pt-16 sm:place-items-center sm:px-5 sm:py-10">
      <ServiceWakeDialog open={coldStartWakeDialog.open && loading} onOpenChange={coldStartWakeDialog.setOpen} />
      <div className="absolute right-3 top-3 flex items-center gap-2 sm:right-5 sm:top-5">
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
      <Card className="w-full max-w-md rounded-t-3xl border-b-0 bg-slate-950/88 sm:rounded-lg sm:border-b">
        <CardHeader className="p-5 pb-4 sm:p-5">
          <img alt="" className="mb-4 h-14 w-14 rounded-xl" src="/wwp-icon-192.png" />
          <CardTitle className="text-4xl sm:text-3xl">{copy.app.name}</CardTitle>
        </CardHeader>
        <CardContent className="p-5 pt-0">
          <div className="mb-4 flex flex-wrap gap-2">
            <Button type="button" size="sm" disabled={loading} variant={mode === "login" ? "secondary" : "ghost"} onClick={() => switchMode("login")}>邮箱登录</Button>
            <Button type="button" size="sm" disabled={loading} variant={mode === "register" ? "secondary" : "ghost"} onClick={() => switchMode("register")}>注册</Button>
            <Button type="button" size="sm" disabled={loading} variant={legacy ? "secondary" : "ghost"} onClick={() => switchMode("passcode")}>通行码登录</Button>
          </div>
          <form className="grid gap-4" onSubmit={submit}>
            {mode === "register" && (
              <div className="grid gap-2">
                <Label htmlFor="member-name">显示名</Label>
                <Input id="member-name" autoComplete="nickname" required maxLength={80} value={name} onChange={(event) => setName(event.target.value)} />
              </div>
            )}
            {!legacy && mode !== "password-reset" && (
              <div className="grid gap-2">
                <Label htmlFor="member-email">邮箱</Label>
                <Input id="member-email" type="email" autoComplete="username" required maxLength={254} value={email} onChange={(event) => setEmail(event.target.value)} />
              </div>
            )}
            {mode === "reset" && (
              <div className="grid gap-2">
                <Label htmlFor="reset-invite">{copy.access.resetInvitation}</Label>
                <Input id="reset-invite" autoComplete="one-time-code" required value={inviteCode} onChange={(event) => setInviteCode(event.target.value)} />
              </div>
            )}
            {mode !== "forgot" && (
              <div className="grid gap-2">
                <Label htmlFor="access-key">{legacy ? "通行码" : mode === "password-reset" ? "新密码" : "密码"}</Label>
                <Input
                  id="access-key"
                  type="password"
                  autoComplete={confirming ? "new-password" : "current-password"}
                  required
                  minLength={confirming ? (legacy ? 6 : 12) : undefined}
                  maxLength={mode === "reset" ? 6 : legacy ? undefined : 128}
                  value={value}
                  onChange={(event) => setValue(event.target.value)}
                />
                {confirming && !legacy && <p className="text-xs text-slate-400">密码至少 12 个字符。</p>}
              </div>
            )}
            {confirming && (
              <div className="grid gap-2">
                <Label htmlFor="confirm-access-key">{legacy ? "确认通行码" : "确认密码"}</Label>
                <Input id="confirm-access-key" type="password" autoComplete="new-password" required value={confirmValue} onChange={(event) => setConfirmValue(event.target.value)} />
              </div>
            )}
            {mode === "login" && <Button type="button" variant="ghost" className="h-auto w-fit px-2 text-emerald-400 underline underline-offset-4" disabled={loading} onClick={() => switchMode("forgot")}>忘记密码？</Button>}
            {mode === "passcode" && <Button type="button" variant="ghost" className="h-auto w-fit px-2 text-emerald-400 underline underline-offset-4" disabled={loading} onClick={() => switchMode("reset")}>重置通行码</Button>}
            {error && <p role="alert" className="text-sm font-semibold text-rose-300">{error}</p>}
            {notice && <p role="status" className="text-sm text-emerald-300">{notice}</p>}
            <Button type="submit" disabled={loading}>{loading && <Loader2 className="h-4 w-4 animate-spin" />}{actionLabel}</Button>
          </form>
        </CardContent>
      </Card>
    </main>
  );
}
