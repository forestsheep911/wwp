import * as ContextMenu from "@radix-ui/react-context-menu";
import { Check, CheckCircle2, ExternalLink, Eye, Film, Sparkles } from "lucide-react";
import type { ReactNode } from "react";
import type { CollectionMark, FavoriteEntry, ResultWithCache } from "../types";

const itemClass = "flex min-h-9 cursor-pointer select-none items-center gap-2 rounded px-3 py-2 text-sm text-slate-200 outline-none data-[highlighted]:bg-slate-800 data-[highlighted]:text-white";

export function MovieContextMenu({ children, result, href, collectionEntry, onOpenDetail, onUpdateCollectionMark, onSummarize }: {
  children: ReactNode;
  result: ResultWithCache;
  href: string;
  collectionEntry?: FavoriteEntry;
  onOpenDetail: (result: ResultWithCache) => void;
  onUpdateCollectionMark: (result: ResultWithCache, mark: CollectionMark) => void;
  onSummarize: (result: ResultWithCache) => void;
}) {
  return (
    <ContextMenu.Root modal={false}>
      <ContextMenu.Trigger
        asChild
        aria-haspopup="menu"
        onKeyDown={(event) => {
          if (event.key !== "ContextMenu" && !(event.shiftKey && event.key === "F10")) return;
          event.preventDefault();
          const bounds = event.currentTarget.getBoundingClientRect();
          event.currentTarget.dispatchEvent(new MouseEvent("contextmenu", {
            bubbles: true,
            cancelable: true,
            clientX: bounds.left + Math.min(24, bounds.width / 2),
            clientY: bounds.top + Math.min(24, bounds.height / 2)
          }));
        }}
      >{children}</ContextMenu.Trigger>
      <ContextMenu.Portal>
        <ContextMenu.Content
          aria-label={`${result.title}的操作`}
          collisionPadding={8}
          className="z-[110] min-w-52 max-w-[calc(100vw-16px)] rounded-lg border border-slate-700 bg-slate-950 p-1 text-slate-100 shadow-2xl shadow-black/50 outline-none"
        >
          <ContextMenu.Label className="max-w-64 truncate px-3 py-2 text-xs text-slate-400">{result.title}</ContextMenu.Label>
          <ContextMenu.Item className={itemClass} onSelect={() => onOpenDetail(result)}>
            <Film className="h-4 w-4" />查看详情
          </ContextMenu.Item>
          <ContextMenu.Item asChild className={itemClass}>
            <a href={href} target="_blank" rel="noopener noreferrer"><ExternalLink className="h-4 w-4" />在新标签页打开</a>
          </ContextMenu.Item>
          <ContextMenu.Separator className="my-1 h-px bg-slate-800" />
          <ContextMenu.CheckboxItem className={itemClass} checked={Boolean(collectionEntry?.wantToWatchAt)} onSelect={() => onUpdateCollectionMark(result, "wantToWatch")}>
            <Eye className="h-4 w-4" />{collectionEntry?.wantToWatchAt ? "取消想看" : "想看"}
            <ContextMenu.ItemIndicator className="ml-auto"><Check className="h-4 w-4 text-emerald-300" /></ContextMenu.ItemIndicator>
          </ContextMenu.CheckboxItem>
          <ContextMenu.CheckboxItem className={itemClass} checked={Boolean(collectionEntry?.watchedAt)} onSelect={() => onUpdateCollectionMark(result, "watched")}>
            <CheckCircle2 className="h-4 w-4" />{collectionEntry?.watchedAt ? "取消已看" : "已看"}
            <ContextMenu.ItemIndicator className="ml-auto"><Check className="h-4 w-4 text-emerald-300" /></ContextMenu.ItemIndicator>
          </ContextMenu.CheckboxItem>
          <ContextMenu.Separator className="my-1 h-px bg-slate-800" />
          <ContextMenu.Item className={itemClass} onSelect={() => onSummarize(result)}>
            <Sparkles className="h-4 w-4" />AI 简介
          </ContextMenu.Item>
        </ContextMenu.Content>
      </ContextMenu.Portal>
    </ContextMenu.Root>
  );
}
