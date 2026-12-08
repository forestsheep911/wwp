import type { PlaybackLine } from "@wwpdw/shared";

export type PlaybackOwnershipLine = PlaybackLine | "free";

export interface PlaybackOwnershipToken {
  readonly id: number;
  readonly assetKey: string;
  readonly line: PlaybackOwnershipLine;
}

export function createPlaybackOwnership(releaseTicket: (id: string) => Promise<void> | void) {
  let sequence = 0;
  let active: { token: PlaybackOwnershipToken; ticketId?: string } | undefined;
  const releasedTickets = new WeakMap<PlaybackOwnershipToken, Set<string>>();

  function release(token: PlaybackOwnershipToken, ticketId: string) {
    // A delayed response must not release a ticket now owned by the active player.
    if (active?.ticketId === ticketId) return;
    const released = releasedTickets.get(token) ?? new Set<string>();
    if (released.has(ticketId)) return;
    released.add(ticketId);
    releasedTickets.set(token, released);
    try {
      void Promise.resolve(releaseTicket(ticketId)).catch(() => undefined);
    } catch {
      // Cleanup is best effort; the server lease also expires abandoned tickets.
    }
  }

  function invalidate() {
    const previous = active;
    active = undefined;
    if (previous?.ticketId) release(previous.token, previous.ticketId);
  }

  function begin(input: { assetKey: string; line: PlaybackOwnershipLine }): PlaybackOwnershipToken {
    invalidate();
    const token = Object.freeze({ id: ++sequence, assetKey: input.assetKey, line: input.line });
    active = { token };
    return token;
  }

  function isCurrent(token: PlaybackOwnershipToken | undefined): token is PlaybackOwnershipToken {
    return token !== undefined && active?.token === token;
  }

  function adoptTicket(token: PlaybackOwnershipToken, ticketId?: string) {
    if (!isCurrent(token)) {
      if (ticketId) release(token, ticketId);
      return false;
    }
    if (!ticketId || active!.ticketId === ticketId) return true;
    const previousTicket = active!.ticketId;
    active!.ticketId = ticketId;
    if (previousTicket) release(token, previousTicket);
    return true;
  }

  return {
    begin, isCurrent, adoptTicket, invalidate,
    current: () => active?.token,
    ticketId: (token: PlaybackOwnershipToken) => isCurrent(token) ? active?.ticketId : undefined
  };
}
