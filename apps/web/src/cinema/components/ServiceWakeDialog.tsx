import { Dialog, DialogContent, DialogDescription, DialogTitle } from "../../components/ui/dialog";
import { copy } from "../i18n";
import { Popcorn } from "./Popcorn";

export function ServiceWakeDialog({
  open,
  onOpenChange,
  dismissible = false
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  dismissible?: boolean;
}) {
  return (
    <Dialog open={open} onOpenChange={next => { if (next || dismissible) onOpenChange(next); }}>
      <DialogContent
        className="gap-1 text-center sm:w-[min(92vw,350px)] sm:rounded-2xl sm:pt-3"
        hideCloseButton={!dismissible}
        onEscapeKeyDown={event => { if (!dismissible) event.preventDefault(); }}
        onInteractOutside={event => { if (!dismissible) event.preventDefault(); }}
        onOpenAutoFocus={event => event.preventDefault()}
      >
        <Popcorn />
        <DialogTitle>{copy.access.wake.title}</DialogTitle>
        <DialogDescription>请稍候，连接后会自动继续。</DialogDescription>
      </DialogContent>
    </Dialog>
  );
}
