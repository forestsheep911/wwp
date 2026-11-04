import { followInternalLink } from "../internal-link";
import { useRef, useState, type ReactNode } from "react";
import {
  Bell,
  ChartNoAxesCombined,
  ChevronDown,
  CircleUserRound,
  Clapperboard,
  Compass,
  Flame,
  HelpCircle,
  History,
  House,
  Library,
  ListChecks,
  LogOut,
  MessageCircle,
  MessageSquarePlus,
  Moon,
  MoreHorizontal,
  ReceiptText,
  Search,
  ShieldCheck,
  SlidersHorizontal,
  Star,
  Sun,
  UserCircle,
  UsersRound
} from "lucide-react";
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
import type { AppTab, AppTheme } from "../types";

interface CinemaLayoutProps {
  activeTab: AppTab;
  accountLabel: string;
  accountDetail: string;
  canChangePasscode: boolean;
  canRequestMovie: boolean;
  noticeUnreadCount: number;
  theme: AppTheme;
  library: ReactNode;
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
}

export function CinemaLayout({
  activeTab,
  accountLabel,
  accountDetail,
  canChangePasscode,
  canRequestMovie,
  noticeUnreadCount,
  theme,
  library,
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
  onToggleTheme
}: CinemaLayoutProps) {
  const themeToggleTitle = theme === "dark" ? copy.layout.themeToLight : copy.layout.themeToDark;
  const [accountMenuOpen, setAccountMenuOpen] = useState(false);
  const [touchMenuOpen, setTouchMenuOpen] = useState(false);
  const touchMenuAction = useRef(false);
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
        <header className="sticky top-0 z-[100] border-b border-slate-800 bg-slate-950/90 backdrop-blur">
          <div className="grid w-full grid-cols-[minmax(0,1fr)_auto] items-center gap-2 px-3 pb-2 pt-[calc(0.5rem+env(safe-area-inset-top))] sm:gap-3 sm:px-4 sm:py-3 xl:px-6">
            <a href="/"
              className="group flex min-h-11 min-w-0 items-center gap-3 rounded-md text-left transition-colors hover:text-emerald-100 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400"
              onClick={event => followInternalLink(event, onOpenHome)}
              title={copy.layout.homeTitle}
              aria-label="返回首页"
            >
              <img alt="" className="h-9 w-9 shrink-0 rounded-md sm:h-10 sm:w-10" src="/wwp-icon-64.png" />
              <span className="hidden min-w-0 sm:block">
                <h1 className="truncate text-lg font-semibold text-slate-50 sm:text-xl">{copy.app.name}</h1>
              </span>
            </a>

            <div className="order-2 flex min-w-0 items-center justify-end gap-2">
              <div className="flex min-w-0 items-center gap-2 xl:hidden" data-touch-header>
                <Button className="min-h-11 gap-2 rounded-xl border-emerald-300/25 bg-emerald-300/10 px-4 text-emerald-100 sm:min-w-40 sm:justify-start" variant="outline" onClick={onOpenSearch} aria-label="搜索影片">
                  <Search className="h-4 w-4" />
                  <span>搜索影片</span>
                </Button>
                <Button className="hidden min-h-11 sm:inline-flex" variant="ghost" asChild><a href="/favorites" onClick={event => followInternalLink(event, onOpenFavorites)}>
                  <Library className="h-4 w-4" />片单
                </a></Button>
                <Button className="hidden min-h-11 sm:inline-flex" variant="ghost" asChild><a href="/tasks" onClick={event => followInternalLink(event, onOpenTasks)}>
                  <ListChecks className="h-4 w-4" />准备
                </a></Button>
                <Dialog open={touchMenuOpen} onOpenChange={setTouchMenuOpen}>
                  <DialogTrigger asChild>
                    <Button className="relative min-h-11 rounded-xl px-3" variant="ghost" aria-label="更多功能">
                      <MoreHorizontal className="h-5 w-5" />更多
                      {canChangePasscode && noticeUnreadCount > 0 ? <span className="absolute right-1 top-1 h-2 w-2 rounded-full bg-amber-300"><span className="sr-only">有未读站内信</span></span> : null}
                    </Button>
                  </DialogTrigger>
                  <DialogContent className="gap-5 sm:max-h-[min(85dvh,760px)]" onCloseAutoFocus={(event) => {
                    // Do not steal focus from a destination dialog opened by a menu action.
                    if (touchMenuAction.current && document.activeElement?.closest('[role="dialog"]')) {
                      event.preventDefault();
                    }
                    touchMenuAction.current = false;
                  }}>
                    <DialogHeader className="pr-12">
                      <DialogTitle>更多功能</DialogTitle>
                      <DialogDescription>{accountLabel} · {accountDetail}</DialogDescription>
                    </DialogHeader>
                    {touchMenuGroups.map(group => <section key={group.title} className="grid gap-2" aria-label={group.title}>
                      <h3 className="text-xs font-semibold text-slate-500">{group.title}</h3>
                      <div className="grid grid-cols-2 gap-2">
                        {group.items.map(item => <Button key={item.label} className="min-h-12 justify-start rounded-xl border-slate-800 px-3 text-sm" variant="outline" onClick={() => {
                          touchMenuAction.current = true;
                          setTouchMenuOpen(false);
                          item.action();
                        }}>
                          <item.icon className="h-4 w-4 shrink-0 text-slate-400" />
                          <span>{item.label}</span>
                          {"badge" in item && Number(item.badge) > 0 ? <Badge className="ml-auto" variant="warning">{Number(item.badge)}</Badge> : null}
                        </Button>)}
                      </div>
                    </section>)}
                  </DialogContent>
                </Dialog>
              </div>
              <div className="hidden items-center gap-2 xl:flex" data-desktop-header>
              {onOpenPeople ? <Button variant="outline" size="icon" asChild title="人物索引"><a href="/people" onClick={event => followInternalLink(event, onOpenPeople)}>
                <UsersRound className="h-4 w-4" />
                <span className="sr-only">人物索引</span>
              </a></Button> : null}
              <Button variant="outline" size="icon" asChild title="片库统计"><a href="/statistics" onClick={event => followInternalLink(event, onOpenStatistics)}>
                <ChartNoAxesCombined className="h-4 w-4" />
                <span className="sr-only">片库统计</span>
              </a></Button>
              <Button className="hidden sm:inline-flex" variant="outline" size="icon" asChild title={copy.layout.help}><a href="/help" onClick={event => followInternalLink(event, onOpenHelp)}>
                <HelpCircle className="h-4 w-4" />
                <span className="sr-only">{copy.layout.help}</span>
              </a></Button>
              <Button className="hidden sm:inline-flex" variant="outline" size="icon" asChild title={copy.layout.forum}><a href="/forum" onClick={event => followInternalLink(event, onOpenForum)}>
                <MessageCircle className="h-4 w-4" />
                <span className="sr-only">{copy.layout.forum}</span>
              </a></Button>
              <Button className="hidden sm:inline-flex" variant="outline" size="icon" asChild title={copy.layout.favorites}><a href="/favorites" onClick={event => followInternalLink(event, onOpenFavorites)}>
                <Star className="h-4 w-4" />
                <span className="sr-only">{copy.layout.favorites}</span>
              </a></Button>
              <Button className="hidden sm:inline-flex" variant="outline" size="icon" asChild title={copy.layout.watchlist}><a href="/watchlist" onClick={event => followInternalLink(event, onOpenWatchlist)}>
                <Clapperboard className="h-4 w-4" />
                <span className="sr-only">{copy.layout.watchlist}</span>
              </a></Button>
              <Button className="hidden sm:inline-flex" variant="outline" size="icon" asChild title={copy.layout.nowPlaying}><a href="/now-playing" onClick={event => followInternalLink(event, onOpenNowPlaying)}>
                <Flame className="h-4 w-4" />
                <span className="sr-only">{copy.layout.nowPlaying}</span>
              </a></Button>
              <Button type="button" variant="outline" size="icon" onClick={onOpenSearch} title={copy.common.search}>
                <Search className="h-4 w-4" />
                <span className="sr-only">{copy.common.search}</span>
              </Button>
              <Button className="hidden sm:inline-flex" type="button" variant="outline" size="icon" onClick={onToggleTheme} title={themeToggleTitle}>
                {theme === "dark" ? <Sun className="h-4 w-4" /> : <Moon className="h-4 w-4" />}
                <span className="sr-only">{themeToggleTitle}</span>
              </Button>
              {canChangePasscode ? (
                <Button className="relative hidden sm:inline-flex" variant="outline" size="icon" asChild title="站内信"><a href="/profile/notices" onClick={event => followInternalLink(event, onOpenNotices)}>
                  <Bell className="h-4 w-4" />
                  {noticeUnreadCount > 0 ? (
                    <span className="absolute -right-1 -top-1 grid min-h-4 min-w-4 place-items-center rounded-full bg-amber-400 px-1 text-[10px] font-bold text-slate-950">
                      {noticeUnreadCount}
                    </span>
                  ) : null}
                  <span className="sr-only">站内信</span>
                </a></Button>
              ) : null}
              {canChangePasscode ? (
                <Button className="hidden sm:inline-flex" variant="outline" size="icon" asChild title={copy.layout.spending}><a href="/profile/usage" onClick={event => followInternalLink(event, onOpenSpending)}>
                  <ReceiptText className="h-4 w-4" />
                  <span className="sr-only">{copy.layout.spending}</span>
                </a></Button>
              ) : null}
              <div className="hidden sm:block">
                <AccountMenu
                  open={accountMenuOpen}
                  accountDetail={accountDetail}
                  accountLabel={accountLabel}
                  canChangePasscode={canChangePasscode}
                  canRequestMovie={canRequestMovie}
                  noticeUnreadCount={noticeUnreadCount}
                  showAdmin={showAdmin}
                  onOpenAdmin={() => onActiveTabChange("admin")}
                  onOpenFavorites={onOpenFavorites}
                  onOpenForum={onOpenForum}
                  onOpenHelp={onOpenHelp}
                  onOpenHistory={onOpenHistory}
                  onOpenWatchlist={onOpenWatchlist}
                  onOpenNowPlaying={onOpenNowPlaying}
                  onOpenMovieRequest={onOpenMovieRequest}
                  onOpenNotices={onOpenNotices}
                  onOpenProfile={onOpenProfile}
                  onOpenSpending={onOpenSpending}
                  onOpenTasks={onOpenTasks}
                  onLock={onLock}
                  onOpenChange={setAccountMenuOpen}
                />
              </div>
              </div>
            </div>
          </div>
        </header>

        <div data-page-content className="grid w-full gap-6 px-3 pb-[calc(var(--mobile-nav-height)+env(safe-area-inset-bottom)+1rem)] pt-3 sm:px-4 sm:pb-5 sm:pt-4 xl:px-6">
          <div className="min-w-0 overflow-x-clip">
            <TabsContent className="mt-0" value="library">{library}</TabsContent>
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
        <nav className="fixed inset-x-0 bottom-0 z-[90] w-full border-t border-slate-800 bg-slate-950/94 px-2 pb-[calc(0.375rem+env(safe-area-inset-bottom))] pt-1.5 shadow-2xl shadow-black/45 backdrop-blur sm:hidden" aria-label="手机快捷导航">
          <div className="mx-auto grid max-w-md grid-cols-5 gap-0.5">
            <MobileNavButton active={activeTab === "library"} icon={<House className="h-5 w-5" />} href="/" label="首页" onClick={onOpenHome} />
            <MobileNavButton active={activeTab === "watchlist"} icon={<Compass className="h-5 w-5" />} href="/watchlist" label="发现" onClick={onOpenWatchlist} />
            <MobileNavButton active={activeTab === "favorites"} icon={<Library className="h-5 w-5" />} href="/favorites" label="片单" onClick={onOpenFavorites} />
            <MobileNavButton active={activeTab === "tasks"} icon={<ListChecks className="h-5 w-5" />} href="/tasks" label="准备" onClick={onOpenTasks} />
            <MobileNavButton
              active={activeTab === "profile"}
              badge={noticeUnreadCount}
              icon={<CircleUserRound className="h-5 w-5" />}
              href="/profile" label="我的"
              onClick={() => onActiveTabChange("profile")}
            />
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
      className={`grid min-h-12 place-items-center gap-0.5 rounded-xl px-0 text-[10px] font-bold leading-none transition-colors ${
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
