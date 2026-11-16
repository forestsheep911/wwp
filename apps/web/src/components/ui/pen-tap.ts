// Radix modal dialogs can lose the compatibility click after an Apple Pencil
// tap: https://github.com/radix-ui/primitives/issues/3052
export function installPenTapCompatibility(surface: HTMLElement) {
  let gesture: { id: number; button: HTMLButtonElement; x: number; y: number; started: number } | undefined;
  const buttonAt = (target: EventTarget | null) => {
    const button = target instanceof Element ? target.closest("button") : null;
    return button instanceof HTMLButtonElement && surface.contains(button) ? button : undefined;
  };
  const enabled = (button: HTMLButtonElement) =>
    button.isConnected && !button.matches(":disabled, [aria-disabled='true']");

  const down = (event: PointerEvent) => {
    gesture = undefined;
    if (event.pointerType !== "pen" || !event.isPrimary || event.button !== 0 || event.defaultPrevented) return;
    const button = buttonAt(event.target);
    if (button && enabled(button)) {
      gesture = { id: event.pointerId, button, x: event.clientX, y: event.clientY, started: performance.now() };
    }
  };
  const move = (event: PointerEvent) => {
    if (gesture?.id === event.pointerId && Math.hypot(event.clientX - gesture.x, event.clientY - gesture.y) > 10) {
      gesture = undefined;
    }
  };
  const cancel = () => { gesture = undefined; };
  const up = (event: PointerEvent) => {
    const tap = gesture;
    if (!tap || tap.id !== event.pointerId) return;
    gesture = undefined;
    if (event.defaultPrevented || !enabled(tap.button) || buttonAt(event.target) !== tap.button ||
        Math.hypot(event.clientX - tap.x, event.clientY - tap.y) > 10 || performance.now() - tap.started > 700) return;
    // Let React's delegated pointerup handlers cancel activation first.
    queueMicrotask(() => {
      if (event.defaultPrevented || !enabled(tap.button) ||
          buttonAt(surface.ownerDocument.elementFromPoint(event.clientX, event.clientY)) !== tap.button) return;
      suppressCompatibilityClick(surface.ownerDocument, event.clientX, event.clientY);
      tap.button.click();
    });
  };

  surface.addEventListener("pointerdown", down);
  surface.addEventListener("pointermove", move);
  surface.addEventListener("pointerup", up);
  surface.addEventListener("pointercancel", cancel);
  surface.addEventListener("lostpointercapture", cancel);
  return () => {
    surface.removeEventListener("pointerdown", down);
    surface.removeEventListener("pointermove", move);
    surface.removeEventListener("pointerup", up);
    surface.removeEventListener("pointercancel", cancel);
    surface.removeEventListener("lostpointercapture", cancel);
    gesture = undefined;
  };
}

function suppressCompatibilityClick(ownerDocument: Document, x: number, y: number) {
  // The activation can replace the dialog. Keep this bounded guard on the
  // document so the native click cannot activate a newly exposed button.
  const cleanup = () => {
    clearTimeout(timer);
    ownerDocument.removeEventListener("click", click, true);
    ownerDocument.removeEventListener("pointerdown", cleanup, true);
  };
  const click = (event: MouseEvent) => {
    if (event.detail === 0 || Math.hypot(event.clientX - x, event.clientY - y) > 10) return;
    event.preventDefault();
    event.stopImmediatePropagation();
    cleanup();
  };
  const timer = setTimeout(cleanup, 700);
  ownerDocument.addEventListener("click", click, true);
  ownerDocument.addEventListener("pointerdown", cleanup, true);
}
