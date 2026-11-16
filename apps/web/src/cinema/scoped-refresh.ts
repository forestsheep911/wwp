/** Share overlapping reads and discard/abort results from a previous session. */
export function createScopedRefresh<T>() {
  let current: AbortController | undefined;
  let pending: Promise<void> | undefined;
  return {
    run(load: (signal: AbortSignal) => Promise<T>, handlers: {
      start: () => void;
      value: (value: T) => void;
      error: (error: unknown) => void;
      finish: () => void;
    }) {
      if (pending) return pending;
      const controller = new AbortController();
      current = controller;
      handlers.start();
      pending = Promise.resolve().then(() => {
        if (!controller.signal.aborted) return load(controller.signal);
      }).then(value => {
        if (current === controller) handlers.value(value as T);
      }, error => {
        if (current === controller) handlers.error(error);
      }).finally(() => {
        if (current === controller) {
          current = undefined;
          pending = undefined;
          handlers.finish();
        }
      });
      return pending;
    },
    reset() {
      const previous = current;
      current = undefined;
      pending = undefined;
      previous?.abort();
    }
  };
}
