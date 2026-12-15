import { LoaderCircle, X } from "lucide-react";
import { ConnectionWait } from "./ConnectionWait";
import { Button } from "../../components/ui/button";

export function PlaybackOpening({ onCancel }: {
  onCancel?: () => void;
}) {
  return (
    <main className="grid min-h-[100dvh] place-items-center bg-slate-950 px-4 py-8">
      <section className="grid w-full max-w-lg gap-4 rounded-2xl bg-slate-900 p-6" aria-label="正在打开播放器">
        <div className="flex items-center justify-between gap-3">
          <h1 className="text-xl font-semibold text-slate-100">正在打开播放器</h1>
          {onCancel ? <Button size="icon" variant="ghost" onClick={onCancel} aria-label="取消本次打开"><X className="h-5 w-5" /></Button> : null}
        </div>
        <div className="grid gap-4" role="status" aria-live="polite">
          <LoaderCircle className="h-8 w-8 animate-spin text-emerald-300 motion-reduce:animate-none" aria-hidden="true" />
          <ConnectionWait onCancel={onCancel} />
          <p className="text-sm leading-6 text-slate-400">完成后会在本站播放器中打开。你也可以取消本次打开，返回继续浏览。</p>
        </div>
        {onCancel ? <Button className="min-h-11 w-full" variant="outline" onClick={onCancel}>取消并返回</Button> : null}
      </section>
    </main>
  );
}
