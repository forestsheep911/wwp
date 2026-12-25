// Offline-testable playback decisions. All I/O belongs to the shared transport.
export function shouldYield({received, remaining, elapsedMs, rotations}, {distance, ahead, sinceLast}) {
  const urgent = distance <= 2 && ahead < 75;
  const threshold = urgent ? 160 : ahead < 120 ? 96 : 48;
  const speed = received * 1000 / Math.max(1,elapsedMs);
  // Increase the observation period after repeated poor connections. A blocked
  // prefix can still be rescued after the third attempt.
  const window = (urgent ? 3200 : 5500) + Math.min(4,rotations)*650;
  return sinceLast >= (urgent ? 300 : 700) && elapsedMs >= window &&
    speed < threshold*1024 && remaining > Math.max(49152, speed*2.5) &&
    (urgent || rotations < 3);
}
export function desiredLanes(current, ahead) {
  if (ahead < 100) return Math.min(8,current*2);
  if (ahead > 165) return Math.max(1,current-1);
  return current;
}
