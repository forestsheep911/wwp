import type { ReactNode } from "react";
import {
  Bell,
  BookOpen,
  ChartNoAxesCombined,
  ChevronRight,
  CircleUserRound,
  Clock3,
  Library,
  LogOut,
  MessageCircle,
  MessageSquarePlus,
  Moon,
  Settings2,
  ShieldCheck,
  Sun,
  UsersRound
} from "lucide-react";
import type { AppTheme } from "../types";
import type { AppSkin } from "../appearance";
import { SkinChoices } from "./AppearancePicker";

interface ProfilePageProps {
  vipActive?: boolean;
  onOpenVip?: () => void;
  accountLabel: string;
  accountDetail: string;
  canChangePasscode: boolean;
  canRequestMovie: boolean;
  noticeUnreadCount: number;
  showAdmin: boolean;
  theme: AppTheme;
  skin: AppSkin;
  onLock: () => void;
  onOpenAdmin: () => void;
  onOpenCached?: () => void;
  onOpenFavorites: () => void;
  onOpenPeople?: () => void;
  onOpenStatistics: () => void;
  onOpenForum: () => void;
  onOpenHelp: () => void;
  onOpenHistory: () => void;
  onOpenMovieRequest: () => void;
  onOpenNotices: () => void;
  onOpenProfile: () => void;
  onOpenTasks?: () => void;
  onToggleTheme: () => void;
  onSkinChange: (skin: AppSkin) => void;
}

export function ProfilePage({
  vipActive,
  onOpenVip,
  accountLabel,
  accountDetail,
  canChangePasscode,
  canRequestMovie,
  noticeUnreadCount,
  showAdmin,
  theme,
  skin,
  onLock,
  onOpenAdmin,
  onOpenFavorites,
  onOpenPeople,
  onOpenStatistics,
  onOpenForum,
  onOpenHelp,
  onOpenHistory,
  onOpenMovieRequest,
  onOpenNotices,
  onOpenProfile,
  onToggleTheme,
  onSkinChange
}: ProfilePageProps) {
  return (
    <section className="mx-auto grid max-w-2xl gap-5 pb-3" aria-labelledby="profile-page-title">
      <div className="relative overflow-hidden rounded-[1.75rem] border border-emerald-300/20 bg-slate-900 px-5 py-6 shadow-xl shadow-black/20">
        <div className="pointer-events-none absolute -right-16 -top-20 h-48 w-48 rounded-full bg-emerald-300/10 blur-3xl" />
        <div className="relative flex items-center gap-4">
          <div className="grid h-16 w-16 shrink-0 place-items-center rounded-2xl border border-emerald-200/25 bg-emerald-300/10 text-emerald-200">
            <CircleUserRound className="h-8 w-8" />
          </div>
          <div className="min-w-0">
            <p className="text-xs font-semibold tracking-[0.18em] text-emerald-300">我的影院</p>
            <h1 id="profile-page-title" className="mt-1 truncate text-2xl font-semibold text-slate-50">
              {accountLabel}
            </h1>
            {vipActive ? <span className="mt-1 inline-flex rounded-full bg-amber-300/10 px-2 py-0.5 text-xs font-semibold text-amber-200">VIP 会员</span>
              : <p className="mt-1 text-sm text-slate-400">{accountDetail}</p>}
          </div>
        </div>
        {onOpenVip && (
          <button type="button" onClick={onOpenVip} className="relative mt-5 flex min-h-11 w-full items-center gap-2 border-t border-emerald-300/15 pt-3 text-sm">
            <span className="font-semibold text-emerald-300">会员中心</span>
            <span className="ml-auto text-xs text-slate-400">查看权益与兑换</span>
            <ChevronRight className="size-4" />
          </button>
        )}
      </div>

      <ProfileSection title="我的片库">
        <ProfileAction icon={<Library />} label="我的片单" detail="喜欢、想看和已经看过的影片" href="/favorites" onClick={onOpenFavorites} />
        <ProfileAction icon={<Clock3 />} label="播放历史" detail="接着看" href="/history" onClick={onOpenHistory} />
      </ProfileSection>

      <ProfileSection title="观看动态">
        {onOpenPeople ? <ProfileAction icon={<UsersRound />} label="人物索引" detail="按演员或导演查找作品" href="/people" onClick={onOpenPeople} /> : null}
        <ProfileAction icon={<ChartNoAxesCombined />} label="片库统计" detail="查看片库收录情况" href="/statistics" onClick={onOpenStatistics} />
        <ProfileAction icon={<MessageCircle />} label="家庭讨论" detail="分享片单和观后感" href="/forum" onClick={onOpenForum} />
      </ProfileSection>

      <ProfileSection title="服务与账号">
        {canRequestMovie ? (
          <ProfileAction icon={<MessageSquarePlus />} label="求片" detail="提交想看的影片或剧集" href="/profile/requests" onClick={onOpenMovieRequest} />
        ) : null}
        {canChangePasscode ? (
          <>
            <ProfileAction
              badge={noticeUnreadCount > 0 ? String(noticeUnreadCount) : undefined}
              icon={<Bell />}
              label="站内信"
              detail="查看管理员通知"
              href="/profile/notices" onClick={onOpenNotices}
            />
            <ProfileAction icon={<Settings2 />} label="账号与设备" detail="显示名称和已登录设备" onClick={onOpenProfile} />
          </>
        ) : null}
        {showAdmin ? (
          <>
            <ProfileAction icon={<Settings2 />} label="登录设备" detail="查看所有账号和登录记录" onClick={onOpenProfile} />
            <ProfileAction icon={<ShieldCheck />} label="管理后台" detail="成员、资源和系统管理" href="/admin" onClick={onOpenAdmin} />
          </>
        ) : null}
        <ProfileAction icon={<BookOpen />} label="使用说明" detail="播放和使用说明" href="/help" onClick={onOpenHelp} />
        <ProfileAction
          icon={theme === "dark" ? <Sun /> : <Moon />}
          label={theme === "dark" ? "切换浅色外观" : "切换深色外观"}
          detail="只影响当前设备"
          onClick={onToggleTheme}
        />
      </ProfileSection>

      <ProfileSection title="影院皮肤">
        <div className="grid min-w-0 gap-3 p-3 sm:p-4">
          <p className="text-xs leading-5 text-slate-400">换一套喜欢的配色，深浅外观可单独切换。</p>
          <SkinChoices skin={skin} onSkinChange={onSkinChange} />
        </div>
      </ProfileSection>

      <button
        className="flex min-h-14 w-full items-center justify-center gap-2 rounded-2xl border border-rose-300/20 bg-rose-400/5 px-4 text-sm font-semibold text-rose-200 transition active:scale-[0.99] active:bg-rose-400/10"
        type="button"
        onClick={onLock}
      >
        <LogOut className="h-4 w-4" />
        退出当前账号
      </button>
    </section>
  );
}

function ProfileSection({ title, children }: { title: string; children: ReactNode }) {
  return (
    <section className="grid gap-2">
      <h2 className="px-1 text-xs font-semibold tracking-[0.16em] text-slate-300">{title}</h2>
      <div className="overflow-hidden rounded-2xl border border-slate-800 bg-slate-900/75">
        {children}
      </div>
    </section>
  );
}

function ProfileAction({
  href,
  badge,
  detail,
  icon,
  label,
  onClick
}: {
  href?: string;
  badge?: string;
  detail: string;
  icon: ReactNode;
  label: string;
  onClick: () => void;
}) {
  const Element = href ? "a" : "button";
  return (
    <Element href={href}
      className="group flex min-h-[4.5rem] w-full items-center gap-3 border-b border-slate-800/85 px-4 text-left transition last:border-b-0 active:bg-slate-800/80"
      type={href ? undefined : "button"}
      onClick={event => { if (href && (event.ctrlKey || event.metaKey || event.shiftKey || event.altKey || event.button !== 0)) return; event.preventDefault(); onClick(); }}
    >
      <span className="grid h-10 w-10 shrink-0 place-items-center rounded-xl bg-slate-800 text-emerald-300 [&>svg]:h-[1.15rem] [&>svg]:w-[1.15rem]">
        {icon}
      </span>
      <span className="min-w-0 flex-1">
        <span className="flex items-center gap-2 text-sm font-semibold text-slate-100">
          {label}
          {badge ? (
            <span className="grid min-h-5 min-w-5 place-items-center rounded-full bg-amber-300 px-1.5 text-[10px] font-bold text-slate-950">
              {badge}
            </span>
          ) : null}
        </span>
        <span className="mt-0.5 block text-[13px] leading-5 text-slate-300">{detail}</span>
      </span>
      <ChevronRight className="h-4 w-4 shrink-0 text-slate-600 transition-transform group-active:translate-x-0.5" />
    </Element>
  );
}
