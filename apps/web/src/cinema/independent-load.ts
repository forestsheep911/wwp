/** One section may fail without discarding another section's successful data. */
export async function loadIndependentSection<T>(
  read: (signal: AbortSignal) => Promise<T>,
  options: {
    signal: AbortSignal;
    isCurrent: () => boolean;
    value: (value: T) => void;
    error: (error: unknown) => void;
    finish: () => void;
  }
) {
  const current = () => !options.signal.aborted && options.isCurrent();
  try {
    if (!current()) return;
    const value = await read(options.signal);
    if (current()) options.value(value);
  } catch (error) {
    if (current()) options.error(error);
  } finally {
    if (current()) options.finish();
  }
}
