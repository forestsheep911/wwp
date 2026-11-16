import { useId } from "react";
import { Check, Palette } from "lucide-react";
import { Button } from "../../components/ui/button";
import { Dialog, DialogClose, DialogContent, DialogDescription, DialogHeader, DialogTitle, DialogTrigger } from "../../components/ui/dialog";
import { cn } from "../../lib/utils";
import { type AppSkin, skinOptions } from "../appearance";

interface SkinChoicesProps {
  skin: AppSkin;
  onSkinChange: (skin: AppSkin) => void;
}

export function SkinChoices({ skin, onSkinChange }: SkinChoicesProps) {
  const groupId = useId();

  return (
    <fieldset className="grid min-w-0 gap-2">
      <legend className="sr-only">选择皮肤</legend>
      {skinOptions.map(option => {
        const selected = option.id === skin;
        const labelId = `${groupId}-${option.id}-label`;
        const descriptionId = `${groupId}-${option.id}-description`;

        return (
          <label className="relative block min-w-0 cursor-pointer" key={option.id}>
            <input
              className="peer sr-only"
              type="radio"
              name={`${groupId}-skin`}
              value={option.id}
              checked={selected}
              aria-labelledby={labelId}
              aria-describedby={descriptionId}
              onChange={() => onSkinChange(option.id)}
            />
            <span className={cn(
              "flex min-h-20 min-w-0 items-center gap-3 rounded-xl border p-3 transition-colors peer-focus-visible:ring-2 peer-focus-visible:ring-emerald-400 peer-focus-visible:ring-offset-2 peer-focus-visible:ring-offset-slate-950",
              selected ? "border-emerald-300/55 bg-emerald-300/10" : "border-slate-800 bg-slate-900/75 hover:bg-slate-800/80"
            )}>
              <span className="flex h-12 w-16 shrink-0 overflow-hidden rounded-lg border border-slate-500/30" aria-hidden="true">
                {option.swatches.map((color, index) => (
                  <span className="min-w-0 flex-1" key={`${color}-${index}`} style={{ backgroundColor: color }} />
                ))}
              </span>
              <span className="min-w-0 flex-1 break-words">
                <span className="block text-sm font-semibold text-slate-100" id={labelId}>{option.label}</span>
                <span className="mt-1 block text-xs leading-5 text-slate-400" id={descriptionId}>{option.description}</span>
              </span>
              <span className="flex w-12 shrink-0 items-center justify-end gap-1 text-xs font-semibold text-emerald-200" aria-hidden="true">
                {selected ? <><Check className="h-4 w-4" />已选</> : <span className="h-4 w-4 rounded-full border border-slate-600" />}
              </span>
            </span>
          </label>
        );
      })}
    </fieldset>
  );
}

export function AppearancePicker({ skin, onSkinChange, compact = false }: SkinChoicesProps & { compact?: boolean }) {
  const currentSkin = skinOptions.find(option => option.id === skin);
  const triggerLabel = `选择皮肤，当前${currentSkin?.label ?? "皮肤"}`;

  return (
    <Dialog>
      <DialogTrigger asChild>
        <Button
          className="h-11 min-h-11 min-w-11 shrink-0 rounded-xl sm:rounded-md"
          type="button"
          variant="outline"
          size={compact ? "icon" : "default"}
          title={triggerLabel}
          aria-label={triggerLabel}
        >
          <Palette className="h-4 w-4" aria-hidden="true" />
          <span className={compact ? "sr-only" : undefined}>皮肤</span>
        </Button>
      </DialogTrigger>
      <DialogContent>
        <DialogHeader className="pr-12">
          <DialogTitle>选择皮肤</DialogTitle>
          <DialogDescription>选择喜欢的配色，切换后立即预览。深浅外观可单独设置。</DialogDescription>
        </DialogHeader>
        <SkinChoices skin={skin} onSkinChange={onSkinChange} />
        <div className="flex justify-end">
          <DialogClose asChild>
            <Button className="min-h-11 min-w-20" type="button">完成</Button>
          </DialogClose>
        </div>
      </DialogContent>
    </Dialog>
  );
}
