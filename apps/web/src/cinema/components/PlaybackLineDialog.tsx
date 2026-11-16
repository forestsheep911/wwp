import { CheckCircle2, Download, ExternalLink, Globe2, Loader2, MapPin, Play } from "lucide-react";
import type { CacheAssetLookupResponse, PlaybackLine } from "@wwpdw/shared";
import { Badge } from "../../components/ui/badge";
import { Button } from "../../components/ui/button";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle
} from "../../components/ui/dialog";

const lineDetails: Record<PlaybackLine, {
  label: string;
  description: string;
  icon: typeof MapPin;
  accent: string;
}> = {
  domestic: {
    label: "收费国内线路",
    description: "通常更适合中国大陆网络",
    icon: MapPin,
    accent: "border-emerald-300/45 bg-emerald-300/[0.07] hover:bg-emerald-300/[0.12]"
  },
  international: {
    label: "收费国际线路",
    description: "通常更适合境外及跨境网络",
    icon: Globe2,
    accent: "border-sky-300/40 bg-sky-300/[0.06] hover:bg-sky-300/[0.11]"
  }
};

export type PlaybackLinePrice = { credits: number; estimated?: boolean };

const optionClass = "cinema-line-option rounded-xl border text-left transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-300 disabled:opacity-55";

function priceLabel(price?: PlaybackLinePrice) {
  if (!price) return "暂无法报价";
  return `${price.estimated ? "约 " : ""}${price.credits.toLocaleString("zh-CN", { maximumFractionDigits: 2 })} 代币`;
}

export interface PlaybackLineChoice {
  assetKey: string;
  title: string;
  canPrepare: boolean;
  canDownload: boolean;
  canFreePlay: boolean;
  openingFreePlayback?: boolean;
  prices?: Partial<Record<PlaybackLine, PlaybackLinePrice>>;
  loading: boolean;
  error?: string;
  availability?: Partial<Record<PlaybackLine, CacheAssetLookupResponse>>;
}

export function PlaybackLineDialog({
  choice,
  preferredLine,
  onClose,
  onDownload,
  onFreePlayback,
  onSelect
}: {
  choice?: PlaybackLineChoice;
  preferredLine: PlaybackLine;
  onClose: () => void;
  onDownload: () => void;
  onFreePlayback: () => void;
  onSelect: (line: PlaybackLine) => void;
}) {
  return (
    <Dialog open={Boolean(choice)} onOpenChange={(open) => {
      if (!open) onClose();
    }}>
      <DialogContent className="cinema-line-dialog sm:w-[min(94vw,560px)]">
        <DialogHeader>
          <div className="mb-1 flex items-center gap-2 text-emerald-300">
            <Play className="h-4 w-4 fill-current" />
            <span className="text-xs font-black tracking-[0.18em]">播放与下载</span>
          </div>
          <DialogTitle>选择播放或下载方式</DialogTitle>
          <DialogDescription>
            付费线路按 1 G = 1 代币计费，准备文件免费。
          </DialogDescription>
        </DialogHeader>

        <div className="rounded-lg border border-slate-800 bg-slate-900/65 px-3 py-2.5">
          <p className="line-clamp-2 text-sm font-semibold leading-5 text-slate-100">{choice?.title}</p>
        </div>

        <div className="cinema-line-options grid gap-3">
          <button
            className={`${optionClass} border-emerald-300/45 bg-emerald-300/10 hover:bg-emerald-300/20`}
            disabled={!choice?.canFreePlay || choice.openingFreePlayback}
            type="button"
            onClick={onFreePlayback}
          >
            <span className="cinema-line-icon text-emerald-300">
              {choice?.openingFreePlayback ? <Loader2 className="h-5 w-5 animate-spin" /> : <Play className="h-5 w-5" />}
            </span>
            <span className="grid min-w-0 gap-1">
              <span className="flex flex-wrap items-center justify-between gap-2">
                <strong className="text-base font-semibold text-slate-100">免费在线播放</strong>
                <ExternalLink className="h-4 w-4 text-emerald-300" aria-hidden="true" />
              </span>
              <span className="text-xs text-slate-400">
                {choice?.openingFreePlayback ? "正在获取播放地址…" : choice?.canFreePlay ? "通过 Notion 在新标签页打开" : "此规格暂无 Notion 播放地址"}
              </span>
            </span>
          </button>
          {(["domestic", "international"] as const).map((line) => {
            const detail = lineDetails[line];
            const Icon = detail.icon;
            const status = choice?.availability?.[line];
            const playable = Boolean(status?.playable);
            const enabled = !choice?.loading && !choice?.openingFreePlayback && (playable || Boolean(choice?.canPrepare));
            const isPreferred = preferredLine === line;
            return (
              <button className={`${optionClass} ${detail.accent}`} disabled={!enabled} key={line} type="button" onClick={() => onSelect(line)}>
                <span className="cinema-line-icon">
                  <Icon className={`h-5 w-5 ${line === "domestic" ? "text-emerald-300" : "text-sky-300"}`} />
                </span>
                <span className="grid min-w-0 gap-1">
                  <span className="flex flex-wrap items-center justify-between gap-2">
                    <strong className="text-base font-semibold text-slate-100">{detail.label}</strong>
                    <Badge variant="warning">{choice?.loading ? "正在报价…" : priceLabel(choice?.prices?.[line])}</Badge>
                  </span>
                  <span className="text-xs text-slate-400">{detail.description}</span>
                  <span className="flex flex-wrap items-center gap-x-2 gap-y-1 text-xs">
                    <span className={`flex items-center gap-1.5 ${playable ? "text-emerald-200" : "text-amber-200"}`}>
                      {choice?.loading ? <Loader2 className="h-3.5 w-3.5 animate-spin" /> : playable ? <CheckCircle2 className="h-3.5 w-3.5" /> : null}
                      {choice?.loading ? "正在检查" : playable ? "已准备" : choice?.canPrepare ? "可免费准备" : "当前线路暂无可用资源"}
                    </span>
                    {isPreferred && <span className="text-slate-400">· 上次使用</span>}
                  </span>
                </span>
              </button>
            );
          })}
          <button
            className={`${optionClass} border-slate-700 bg-slate-900/55 hover:bg-slate-800`}
            disabled={!choice?.canDownload || choice.openingFreePlayback}
            type="button"
            onClick={onDownload}
          >
            <span className="cinema-line-icon text-slate-300"><Download className="h-5 w-5" /></span>
            <span className="grid min-w-0 gap-1">
              <span className="flex flex-wrap items-center justify-between gap-2">
                <strong className="text-base font-semibold text-slate-100">下载原始文件</strong>
                <Badge variant="muted">免费</Badge>
              </span>
              <span className="text-xs text-slate-400">保存所选规格的原始文件</span>
            </span>
          </button>
        </div>

        {choice?.error ? (
          <p className="rounded-lg border border-rose-400/25 bg-rose-400/10 px-3 py-2 text-sm font-semibold text-rose-200">
            {choice.error}
          </p>
        ) : null}

        <div className="flex flex-col-reverse gap-2 border-t border-slate-800 pt-3 sm:flex-row sm:items-center sm:justify-between">
          <p className="text-xs leading-5 text-slate-500">价格以播放确认时的报价为准。</p>
          <Button className="w-full sm:w-auto" type="button" variant="outline" onClick={onClose}>
            取消
          </Button>
        </div>
      </DialogContent>
    </Dialog>
  );
}
