import React, { useState } from "react";
import { createRoot } from "react-dom/client";
import { Dialog, DialogContent, DialogTitle } from "../src/components/ui/dialog";
import { ServiceWakeDialog } from "../src/cinema/components/ServiceWakeDialog";
import { PlaybackLineDialog } from "../src/cinema/components/PlaybackLineDialog";
import "../src/styles.css";

function Fixture() {
  const [count, setCount] = useState(0);
  const [open, setOpen] = useState(true);
  const mode = new URLSearchParams(location.search).get("mode");
  const increment = () => setCount(value => value + 1);
  return <>
    <output id="count">{count}</output>
    <button id="underneath" style={{ position: "fixed", inset: 0 }} onClick={increment}>Underneath</button>
    {mode === "quiz" ? <ServiceWakeDialog open onOpenChange={() => {}} /> :
      mode === "playback" ? <PlaybackLineDialog preferredLine="domestic" onClose={() => {}} onDownload={increment} onFreePlayback={increment} onSelect={increment}
        choice={{ assetKey: "fixture", title: "Fixture", canPrepare: true, canDownload: true, canFreePlay: true, loading: false }} /> :
        <Dialog open={open} onOpenChange={setOpen}>
          <DialogContent aria-describedby={undefined}>
            <DialogTitle>Pen test</DialogTitle>
            <button id="tap" onClick={increment}><span>Tap</span></button>
            <button id="disabled" disabled onClick={increment}>Disabled</button>
            <button id="aria-disabled" aria-disabled="true" onClick={increment}>Aria disabled</button>
            <button id="cancelled" onPointerUp={event => event.preventDefault()} onClick={increment}>Cancelled</button>
            <button id="close" onClick={() => { increment(); setOpen(false); }}>Close</button>
          </DialogContent>
        </Dialog>}
  </>;
}

createRoot(document.getElementById("root")!).render(<Fixture />);
