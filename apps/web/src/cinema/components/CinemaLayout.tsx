import { useLocationRoute } from "../navigation";
import { followInternalLink } from "../internal-link";
import { useRef, useState, type ReactNode } from "react";
import { Bell, ChartNoAxesCombined, ChevronDown, Clapperboard, Compass, Flame, HelpCircle, History, House, Library, ListChecks, LogOut, MessageCircle, MessageSquarePlus, Moon, MoreHorizontal, ReceiptText, Search, ShieldCheck, SlidersHorizontal, Star, Sun, UserCircle, UsersRound } from "lucide-react";
import { Badge } from "../../components/ui/badge";
import { Button } from "../../components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle, DialogTrigger } from "../../components/ui/dialog";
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
import type { AppSkin } from "../appearance";
import type { AppTab, AppTheme } from "../types";
import { AppearancePicker } from "./AppearancePicker";

interface CinemaLayoutProps {
  activeTab: AppTab;
  accountLabel: string;
  accountDetail: string;
  onOpenVip?: () => void;
  vipLabel?: string;
  canChangePasscode: boolean;
  canRequestMovie: boolean;
  noticeUnreadCount: number;
  theme: AppTheme;
  skin: AppSkin;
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
  nowPlaying: ReactNode;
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
  onOpenPeople?: () => void;
  onOpenStatistics: () => void;
  onOpenHelp: () => void;
  onOpenForum: () => void;
  onOpenFavorites: () => void;
  onOpenHistory: () => void;
  onOpenWatchlist: () => void;
  onOpenNowPlaying: () => void;
  onOpenMovieRequest: () => void;
  onOpenNotices: () => void;
  onOpenProfile: () => void;
  onOpenSpending: () => void;
  onOpenTasks: () => void;
  onOpenSearch: () => void;
  onToggleTheme: () => void;
  onSkinChange: (skin: AppSkin) => void;
}

export function CinemaLayout({
  activeTab,
  accountLabel,
  accountDetail,
  onOpenVip,
  vipLabel,
  canChangePasscode,
  canRequestMovie,
  noticeUnreadCount,
  theme,
  skin,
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
  nowPlaying,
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
  onOpenPeople,
  onOpenStatistics,
  onOpenHelp,
  onOpenForum,
  onOpenFavorites,
  onOpenHistory,
  onOpenWatchlist,
  onOpenNowPlaying,
  onOpenMovieRequest,
  onOpenNotices,
  onOpenProfile,
  onOpenSpending,
  onOpenTasks,
  onOpenSearch,
  onToggleTheme,
  onSkinChange
}: CinemaLayoutProps) {
  const locationRoute = useLocationRoute();
  const themeToggleTitle = theme === "dark" ? copy.layout.themeToLight : copy.layout.themeToDark;
  const [accountMenuOpen, setAccountMenuOpen] = useState(false);
  const [touchMenuOpen, setTouchMenuOpen] = useState(false);
  const touchMenuAction = useRef(false);
  const primaryNavigation = [
    { label: "首页", tab: "home", href: "/", icon: House, action: onOpenHome },
    { label: "分类", tab: "library", href: "/library", icon: Library, action: onOpenCategories },
    ...(onOpenExtras ? [{ label: "短剧", tab: "extras", href: "/extras", icon: Clapperboard, action: onOpenExtras }] : []),
    { label: "发现", tab: "watchlist", href: "/watchlist", icon: Compass, action: onOpenWatchlist }
  ];
  const touchMenuGroups = [
    { title: "浏览与发现", items: [
      ...(onOpenPeople ? [{ label: "人物索引", icon: UsersRound, action: onOpenPeople }] : []),
      { label: "片库统计", icon: ChartNoAxesCombined, action: onOpenStatistics },
      { label: copy.layout.watchlist, icon: Compass, action: onOpenWatchlist },
      { label: copy.layout.forum, icon: MessageCircle, action: onOpenForum }
    ] },
    { title: "我的观影", items: [
      { label: copy.layout.favorites, icon: Star, action: onOpenFavorites },
      { label: copy.layout.history, icon: History, action: onOpenHistory },
      { label: copy.layout.tasks, icon: ListChecks, action: onOpenTasks },
      { label: copy.layout.nowPlaying, icon: Flame, action: onOpenNowPlaying }
    ] },
    { title: "服务与账户", items: [
      { label: "个人中心", icon: UserCircle, action: () => onActiveTabChange("profile") },
      ...(canChangePasscode ? [{ label: "站内信", icon: Bell, action: onOpenNotices, badge: noticeUnreadCount }] : []),
      ...(canRequestMovie ? [{ label: copy.layout.request, icon: MessageSquarePlus, action: onOpenMovieRequest }] : []),
      ...(canChangePasscode ? [{ label: copy.layout.spending, icon: ReceiptText, action: onOpenSpending }] : []),
      { label: copy.layout.help, icon: HelpCircle, action: onOpenHelp },
      { label: themeToggleTitle, icon: theme === "dark" ? Sun : Moon, action: onToggleTheme },
      ...(showAdmin ? [{ label: copy.layout.admin, icon: ShieldCheck, action: () => onActiveTabChange("admin") }] : [])
    ] }
  ];

  return (
    <main className="min-h-[100dvh]">
      <Tabs value={activeTab} onValueChange={(value) => onActiveTabChange(value as AppTab)}>
        <header className="cinema-header sticky top-0 z-[100] border-b border-slate-800 bg-slate-950/95 backdrop-blur">
          <div className="cinema-header-inner">
            <DropdownMenu>
              <DropdownMenuTrigger asChild>
                <button type="button" className="cinema-brand min-h-11 rounded-md" aria-label="WWP 主菜单">
                  <img alt="" width="32" height="32" src="/wwp-icon-64.png" />
                  <span>WWP</span><ChevronDown className="h-4 w-4 shrink-0" aria-hidden="true" />
                </button>
              </DropdownMenuTrigger>
              <DropdownMenuContent align="start">
                {primaryNavigation.map(({ label, icon: Icon, action }) => <DropdownMenuItem key={label} onSelect={action}><Icon className="h-4 w-4" />{label}</DropdownMenuItem>)}
                <DropdownMenuSeparator />
                <DropdownMenuItem onSelect={onOpenFavorites}><Star className="h-4 w-4" />我的片单</DropdownMenuItem>
                <DropdownMenuItem onSelect={onOpenTasks}><ListChecks className="h-4 w-4" />准备</DropdownMenuItem>
                <DropdownMenuItem onSelect={onOpenHistory}><History className="h-4 w-4" />观看历史</DropdownMenuItem>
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
              <Button className="cinema-theme-toggle" size="icon" variant="ghost" onClick={onToggleTheme} aria-label={themeToggleTitle}>{theme === "dark" ? <Sun className="h-5 w-5" /> : <Moon className="h-5 w-5" />}</Button>
              <Dialog open={touchMenuOpen} onOpenChange={setTouchMenuOpen}>
                <DialogTrigger asChild><Button size="icon" variant="ghost" aria-label="更多功能"><MoreHorizontal className="h-5 w-5" /></Button></DialogTrigger>
                <DialogContent className="sm:max-w-lg" onCloseAutoFocus={event => { if (touchMenuAction.current) { event.preventDefault(); touchMenuAction.current = false; } }}>
                  <DialogHeader><DialogTitle>我的影院</DialogTitle><DialogDescription>浏览、观影和账户设置</DialogDescription></DialogHeader>
                  <div className="grid gap-5">{touchMenuGroups.map(group => <section key={group.title} className="grid gap-2">
                    <h3 className="text-xs font-semibold text-slate-400">{group.title}</h3>
                    <div className="grid grid-cols-2 gap-2">{group.items.map(item => <Button key={item.label} className="min-h-11 justify-start" variant="outline" onClick={() => { touchMenuAction.current = true; setTouchMenuOpen(false); item.action(); }}><item.icon className="h-4 w-4 shrink-0" />{item.label}{"badge" in item && Number(item.badge) > 0 ? <Badge>{item.badge}</Badge> : null}</Button>)}</div>
                  </section>)}<AppearancePicker skin={skin} onSkinChange={onSkinChange} /></div>
                </DialogContent>
              </Dialog>
              <AccountMenu open={accountMenuOpen} accountLabel={accountLabel} accountDetail={accountDetail} canChangePasscode={canChangePasscode} canRequestMovie={canRequestMovie} noticeUnreadCount={noticeUnreadCount} showAdmin={showAdmin}
                onOpenAdmin={() => onActiveTabChange("admin")} onOpenFavorites={onOpenFavorites} onOpenForum={onOpenForum} onOpenHelp={onOpenHelp} onOpenHistory={onOpenHistory} onOpenWatchlist={onOpenWatchlist} onOpenNowPlaying={onOpenNowPlaying} onOpenMovieRequest={onOpenMovieRequest} onOpenNotices={onOpenNotices} onOpenProfile={onOpenProfile} onOpenSpending={onOpenSpending} onOpenTasks={onOpenTasks} onLock={onLock} onOpenChange={setAccountMenuOpen} />
            </div>
          </div>
        </header>

        <div data-page-content className="cinema-page grid w-full gap-6">
          <div className="min-w-0">
            {onOpenVip && <Button type="button" className="mb-2 w-fit px-2 text-emerald-400 underline underline-offset-4" variant="ghost" onClick={onOpenVip}>{vipLabel}</Button>}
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
            <TabsContent className="mt-0" value="nowPlaying">{nowPlaying}</TabsContent>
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
  canRequestMovie,
  noticeUnreadCount,
  showAdmin,
  onOpenAdmin,
  onOpenFavorites,
  onOpenForum,
  onOpenHelp,
  onOpenHistory,
  onOpenWatchlist,
  onOpenNowPlaying,
  onOpenMovieRequest,
  onOpenNotices,
  onOpenProfile,
  onOpenSpending,
  onOpenTasks,
  onOpenChange,
  onLock
}: {
  open: boolean;
  accountLabel: string;
  accountDetail: string;
  canChangePasscode: boolean;
  canRequestMovie: boolean;
  noticeUnreadCount: number;
  showAdmin: boolean;
  onOpenAdmin: () => void;
  onOpenFavorites: () => void;
  onOpenForum: () => void;
  onOpenHelp: () => void;
  onOpenHistory: () => void;
  onOpenWatchlist: () => void;
  onOpenNowPlaying: () => void;
  onOpenMovieRequest: () => void;
  onOpenNotices: () => void;
  onOpenProfile: () => void;
  onOpenSpending: () => void;
  onOpenTasks: () => void;
  onOpenChange: (open: boolean) => void;
  onLock: () => void;
}) {
  return (
    <DropdownMenu modal={false} open={open} onOpenChange={onOpenChange}>
      <DropdownMenuTrigger asChild>
        <Button className="px-3" type="button" variant="outline" title={copy.layout.account}>
          <UserCircle className="h-4 w-4" />
          <span className="hidden max-w-[8rem] truncate sm:inline">{accountLabel}</span>
          <ChevronDown className="h-4 w-4 transition-transform" />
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
        <DropdownMenuItem onSelect={onOpenHelp}>
          <HelpCircle className="h-4 w-4" />
          {copy.layout.help}
        </DropdownMenuItem>
        <DropdownMenuItem onSelect={onOpenTasks}>
          <ListChecks className="h-4 w-4" />
          {copy.layout.tasks}
        </DropdownMenuItem>
        <DropdownMenuItem onSelect={onOpenForum}>
          <MessageCircle className="h-4 w-4" />
          {copy.layout.forum}
        </DropdownMenuItem>
        <DropdownMenuItem onSelect={onOpenFavorites}>
          <Star className="h-4 w-4" />
          {copy.layout.favorites}
        </DropdownMenuItem>
        <DropdownMenuItem onSelect={onOpenHistory}>
          <History className="h-4 w-4" />
          {copy.layout.history}
        </DropdownMenuItem>
        <DropdownMenuItem onSelect={onOpenWatchlist}>
          <Clapperboard className="h-4 w-4" />
          {copy.layout.watchlist}
        </DropdownMenuItem>
        <DropdownMenuItem onSelect={onOpenNowPlaying}>
          <Flame className="h-4 w-4" />
          {copy.layout.nowPlaying}
        </DropdownMenuItem>
        {showAdmin ? (
          <DropdownMenuItem onSelect={onOpenAdmin}>
            <ShieldCheck className="h-4 w-4" />
            {copy.layout.admin}
          </DropdownMenuItem>
        ) : null}
        {canRequestMovie ? (
          <DropdownMenuItem onSelect={onOpenMovieRequest}>
            <MessageSquarePlus className="h-4 w-4" />
            {copy.layout.request}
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
            {copy.layout.spending}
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
