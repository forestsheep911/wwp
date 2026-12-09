import { useLocationRoute } from "../navigation";
import { followInternalLink } from "../internal-link";
import { useState, type ReactNode } from "react";
import { Bell, ChevronDown, Clapperboard, Compass, House, Library, LogOut, ReceiptText, Search, ShieldCheck, SlidersHorizontal, UserCircle } from "lucide-react";
import { Badge } from "../../components/ui/badge";
import { Button } from "../../components/ui/button";
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuLabel,
  DropdownMenuSeparator,
  DropdownMenuTrigger
} from "../../components/ui/dropdown-menu";
import { Tabs, TabsContent } from "../../components/ui/tabs";
import { copy } from "../i18n";
import type { AppTab } from "../types";

interface CinemaLayoutProps {
  activeTab: AppTab;
  accountLabel: string;
  accountDetail: string;
  onOpenVip?: () => void;
  vipLabel?: string;
  canChangePasscode: boolean;
  noticeUnreadCount: number;
  home: ReactNode;
  library: ReactNode;
  extras?: ReactNode;
  people: ReactNode;
  statistics: ReactNode;
  cached: ReactNode;
  forum: ReactNode;
  history: ReactNode;
  favorites: ReactNode;
  watchlist: ReactNode;
  help: ReactNode;
  profile: ReactNode;
  tasks?: ReactNode;
  admin?: ReactNode;
  showAdmin: boolean;
  onActiveTabChange: (value: AppTab) => void;
  onLock: () => void;
  onOpenHome: () => void;
  onOpenCategories: () => void;
  onOpenExtras?: () => void;
  onOpenWatchlist: () => void;
  onOpenNotices: () => void;
  onOpenProfile: () => void;
  onOpenSpending: () => void;
  onOpenSearch: () => void;
}

export function CinemaLayout({
  activeTab,
  accountLabel,
  accountDetail,
  onOpenVip,
  vipLabel,
  canChangePasscode,
  noticeUnreadCount,
  home,
  library,
  extras,
  people,
  statistics,
  cached,
  forum,
  history,
  favorites,
  watchlist,
  help,
  profile,
  tasks,
  admin,
  showAdmin,
  onActiveTabChange,
  onLock,
  onOpenHome,
  onOpenCategories,
  onOpenExtras,
  onOpenWatchlist,
  onOpenNotices,
  onOpenProfile,
  onOpenSpending,
  onOpenSearch
}: CinemaLayoutProps) {
  const locationRoute = useLocationRoute();
  const [accountMenuOpen, setAccountMenuOpen] = useState(false);
  const primaryNavigation = [
    { label: "首页", tab: "home", href: "/", icon: House, action: onOpenHome },
    { label: "分类", tab: "library", href: "/library", icon: Library, action: onOpenCategories },
    ...(onOpenExtras ? [{ label: "短剧", tab: "extras", href: "/extras", icon: Clapperboard, action: onOpenExtras }] : []),
    { label: "发现", tab: "watchlist", href: "/watchlist", icon: Compass, action: onOpenWatchlist }
  ];

  return (
    <main className="min-h-[100dvh]">
      <Tabs value={activeTab} onValueChange={(value) => onActiveTabChange(value as AppTab)}>
        <header className="cinema-header sticky top-0 z-[100] border-b border-slate-800 bg-slate-950/95 backdrop-blur">
          <div className="cinema-header-inner">
            <DropdownMenu>
              <DropdownMenuTrigger asChild>
                <button type="button" className="cinema-brand min-h-11 rounded-md max-[380px]:[&>span]:hidden" aria-label="WWP 主菜单">
                  <img alt="" width="32" height="32" src="/wwp-icon-64.png" />
                  <span>WWP</span><ChevronDown className="h-4 w-4 shrink-0" aria-hidden="true" />
                </button>
              </DropdownMenuTrigger>
              <DropdownMenuContent align="start">
                {primaryNavigation.map(({ label, icon: Icon, action }) => <DropdownMenuItem key={label} onSelect={action}><Icon className="h-4 w-4" />{label}</DropdownMenuItem>)}
              </DropdownMenuContent>
            </DropdownMenu>
            <nav className="cinema-desktop-nav" aria-label="主导航" data-desktop-header>
              {primaryNavigation.map(item => <a key={item.tab} href={item.href} aria-current={activeTab === item.tab ? "page" : undefined} onClick={event => followInternalLink(event, item.action)}>{item.label}</a>)}
            </nav>
            <Button className="cinema-header-search" variant="outline" onClick={onOpenSearch} aria-label="搜索片名、导演或演员">
              <Search className="h-5 w-5 shrink-0" /><span>搜索片名、导演或演员</span>
            </Button>
            <div className="cinema-header-actions" data-touch-header>
              <Button className="cinema-mobile-search" size="icon" variant="ghost" onClick={onOpenSearch} aria-label="搜索影片"><Search className="h-5 w-5" /></Button>
              {onOpenVip && (
                <Button type="button" className="shrink-0 px-2 text-emerald-400" variant="ghost" aria-label={vipLabel} onClick={onOpenVip}>
                  <span className="sm:hidden">VIP</span>
                  <span className="hidden sm:inline">{vipLabel}</span>
                </Button>
              )}
              <AccountMenu open={accountMenuOpen} accountLabel={accountLabel} accountDetail={accountDetail} canChangePasscode={canChangePasscode} noticeUnreadCount={noticeUnreadCount} showAdmin={showAdmin}
                onOpenAdmin={() => onActiveTabChange("admin")} onOpenCenter={() => onActiveTabChange("profile")} onOpenNotices={onOpenNotices} onOpenProfile={onOpenProfile} onOpenSpending={onOpenSpending} onLock={onLock} onOpenChange={setAccountMenuOpen} />
            </div>
          </div>
        </header>

        <div data-page-content className="cinema-page grid w-full gap-6">
          <div className="min-w-0">
            {activeTab === "library" && locationRoute.page !== "work" && locationRoute.page !== "search" ? <Button className="cinema-library-mobile-search" variant="outline" onClick={onOpenSearch}><Search className="h-5 w-5" />搜索片名、导演或演员</Button> : null}
            <TabsContent className="mt-0" value="home">{home}</TabsContent>
            <TabsContent className="mt-0" value="library">{library}</TabsContent>
            {extras ? <TabsContent className="mt-0" value="extras">{extras}</TabsContent> : null}
            <TabsContent className="mt-0" value="people">{people}</TabsContent>
            <TabsContent className="mt-0" value="statistics">{statistics}</TabsContent>
            <TabsContent className="mt-0" value="cached">{cached}</TabsContent>
            <TabsContent className="mt-0" value="forum">{forum}</TabsContent>
            <TabsContent className="mt-0" value="history">{history}</TabsContent>
            <TabsContent className="mt-0" value="favorites">{favorites}</TabsContent>
            <TabsContent className="mt-0" value="watchlist">{watchlist}</TabsContent>
            <TabsContent className="mt-0" value="help">{help}</TabsContent>
            <TabsContent className="mt-0" value="profile">{profile}</TabsContent>
            {tasks ? <TabsContent className="mt-0" value="tasks">{tasks}</TabsContent> : null}
            {showAdmin ? <TabsContent className="mt-0" value="admin">{admin}</TabsContent> : null}
          </div>
        </div>
        <nav className="cinema-mobile-nav fixed inset-x-0 bottom-0 z-[90] w-full border-t border-slate-800 bg-slate-950/94 px-2 pb-[calc(0.375rem+env(safe-area-inset-bottom))] pt-1.5 shadow-2xl shadow-black/45 backdrop-blur lg:hidden" aria-label="手机快捷导航">
          <div className={`mx-auto grid max-w-md ${primaryNavigation.length >= 4 ? "grid-cols-4" : "grid-cols-3"} gap-0.5`}>
            {primaryNavigation.map(({ tab, href, icon: Icon, label, action }) => <MobileNavButton key={tab} active={activeTab === tab} icon={<Icon className="h-5 w-5" />} href={href} label={label} onClick={action} />)}
          </div>
        </nav>
      </Tabs>
    </main>
  );
}

function MobileNavButton({
  href,
  active,
  badge,
  icon,
  label,
  onClick
}: {
  href: string;
  active: boolean;
  badge?: number;
  icon: ReactNode;
  label: string;
  onClick: () => void;
}) {
  return (
    <a href={href}
      className={`grid min-h-12 place-items-center gap-0.5 rounded-lg px-0 text-xs font-bold leading-none transition-colors ${
        active
          ? "bg-emerald-300/12 text-emerald-100"
          : "text-slate-400 hover:bg-slate-900 hover:text-slate-100"
      }`}
      aria-current={active ? "page" : undefined}
      onClick={event => followInternalLink(event, onClick)}
    >
      <span className="relative">
        {icon}
        {badge && badge > 0 ? (
          <span className="absolute -right-2 -top-1.5 h-2.5 w-2.5 rounded-full border-2 border-slate-950 bg-amber-300" />
        ) : null}
      </span>
      <span className="max-w-full whitespace-nowrap">{label}</span>
    </a>
  );
}

function AccountMenu({
  open,
  accountLabel,
  accountDetail,
  canChangePasscode,
  noticeUnreadCount,
  showAdmin,
  onOpenAdmin,
  onOpenCenter,
  onOpenNotices,
  onOpenProfile,
  onOpenSpending,
  onOpenChange,
  onLock
}: {
  open: boolean;
  accountLabel: string;
  accountDetail: string;
  canChangePasscode: boolean;
  noticeUnreadCount: number;
  showAdmin: boolean;
  onOpenAdmin: () => void;
  onOpenCenter: () => void;
  onOpenNotices: () => void;
  onOpenProfile: () => void;
  onOpenSpending: () => void;
  onOpenChange: (open: boolean) => void;
  onLock: () => void;
}) {
  return (
    <DropdownMenu modal={false} open={open} onOpenChange={onOpenChange}>
      <DropdownMenuTrigger asChild>
        <Button className="max-sm:h-11 max-sm:w-11 max-sm:px-0 sm:px-3" type="button" variant="outline" aria-label={`${copy.layout.account} · ${accountLabel}`}>
          <UserCircle className="h-4 w-4" />
          <span className="hidden max-w-[8rem] truncate sm:inline">{accountLabel}</span>
          <ChevronDown className="hidden h-4 w-4 transition-transform sm:block" />
        </Button>
      </DropdownMenuTrigger>
      <DropdownMenuContent align="end" className="w-[min(16rem,calc(100vw-2.5rem))]">
        <DropdownMenuLabel className="flex min-w-0 items-center justify-between gap-3">
          <span className="min-w-0 truncate">{accountLabel}</span>
          <span className="shrink-0 rounded-full border border-emerald-300/25 bg-emerald-300/10 px-2 py-1 text-xs font-bold leading-none text-emerald-100">
            {accountDetail}
          </span>
        </DropdownMenuLabel>
        <DropdownMenuSeparator />
        <DropdownMenuItem onSelect={onOpenCenter}>
          <UserCircle className="h-4 w-4" />
          个人中心
        </DropdownMenuItem>
        {showAdmin ? (
          <DropdownMenuItem onSelect={onOpenAdmin}>
            <ShieldCheck className="h-4 w-4" />
            {copy.layout.admin}
          </DropdownMenuItem>
        ) : null}
        {canChangePasscode ? (
          <DropdownMenuItem className="justify-between" onSelect={onOpenNotices}>
            <span className="flex items-center gap-2">
              <Bell className="h-4 w-4" />
              站内信
            </span>
            {noticeUnreadCount > 0 ? <Badge variant="warning">{noticeUnreadCount}</Badge> : null}
          </DropdownMenuItem>
        ) : null}
        {canChangePasscode ? (
          <DropdownMenuItem onSelect={onOpenSpending}>
            <ReceiptText className="h-4 w-4" />
            历史代币记录
          </DropdownMenuItem>
        ) : null}
        {canChangePasscode ? (
          <DropdownMenuItem onSelect={onOpenProfile}>
            <SlidersHorizontal className="h-4 w-4" />
            {copy.layout.settings}
          </DropdownMenuItem>
        ) : null}
        <DropdownMenuSeparator />
        <DropdownMenuItem className="text-rose-200 hover:bg-rose-400/10 hover:text-rose-100 focus:bg-rose-400/10 focus:text-rose-100" onSelect={onLock}>
          <LogOut className="h-4 w-4" />
          {copy.layout.logout}
        </DropdownMenuItem>
      </DropdownMenuContent>
    </DropdownMenu>
  );
}
