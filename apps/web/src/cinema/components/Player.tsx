import { installPlaybackSubtitles } from "../playback-subtitles";
import { readSession, writeSession } from "../session-state";
import { useCallback, useEffect, useRef, useState } from "react";
import Artplayer from "artplayer";
import type Hls from "hls.js";
import { ChevronLeft, ChevronRight, ListVideo, Monitor, Play, Repeat, Smartphone, TriangleAlert } from "lucide-react";
import type { PlaybackResponse } from "@wwpdw/shared";
import { episodeRangeFromLabel } from "@wwpdw/shared";
import { Button } from "../../components/ui/button";
import { reportPlaybackDiagnostic } from "../../api";
import { copy } from "../i18n";
import { observeAppearanceColors, readAppearanceColors } from "../use-appearance-colors";
import { MediaDiagnosticsView } from "./MediaDiagnosticsView";
import {
  fatalPlaybackFailure,
  type FatalPlaybackFailure
} from "../media-compatibility";

const renewAheadMs = 10 * 60 * 1000;

function expiresInMs(expiresAt: string) {
  return new Date(expiresAt).getTime() - Date.now();
}

function ArtPlayerView({
  playback,
  portrait = false,
  initialSeekSeconds,
  seekRequest,
  highlights,
  onTimeUpdate,
  onRenewPlayback,
  onFatalPlaybackError,
  onPlaybackEnded
}: {
  playback: PlaybackResponse;
  portrait?: boolean;
  initialSeekSeconds?: number;
  seekRequest?: { seconds: number; nonce: number };
  highlights?: Array<{ time: number; text: string }>;
  onTimeUpdate?: (seconds: number) => void;
  onRenewPlayback: () => Promise<PlaybackResponse | undefined>;
  onFatalPlaybackError: (failure: FatalPlaybackFailure) => void;
  onPlaybackEnded: () => void;
}) {
  const containerRef = useRef<HTMLDivElement | null>(null);
  const artRef = useRef<Artplayer | null>(null);
  const playbackRef = useRef(playback);
  const onRenewPlaybackRef = useRef(onRenewPlayback);
  const onPlaybackEndedRef = useRef(onPlaybackEnded);
  const onTimeUpdateRef = useRef(onTimeUpdate);
  const initialSeekRef = useRef(initialSeekSeconds);
  const renewPromiseRef = useRef<Promise<PlaybackResponse | undefined> | undefined>(undefined);

  useEffect(() => {
    playbackRef.current = playback;
  }, [playback]);

  useEffect(() => {
    onRenewPlaybackRef.current = onRenewPlayback;
  }, [onRenewPlayback]);

  useEffect(() => {
    onPlaybackEndedRef.current = onPlaybackEnded;
  }, [onPlaybackEnded]);

  useEffect(() => {
    onTimeUpdateRef.current = onTimeUpdate;
  }, [onTimeUpdate]);

  useEffect(() => {
    initialSeekRef.current = initialSeekSeconds;
  }, [initialSeekSeconds]);

  const renewPlayback = useCallback(async (force = false) => {
    const current = playbackRef.current;
    if (!force && expiresInMs(current.expiresAt) > renewAheadMs) {
      return current;
    }

    if (renewPromiseRef.current) {
      return renewPromiseRef.current;
    }

    const art = artRef.current;
    const resumeAt = art?.currentTime ?? 0;
    const wasPlaying = art?.playing ?? false;

    renewPromiseRef.current = onRenewPlaybackRef.current()
      .then(async (nextPlayback) => {
        const currentArt = artRef.current;
        if (!nextPlayback || !currentArt || currentArt.url === nextPlayback.playbackUrl) {
          return nextPlayback;
        }

        await currentArt.switchUrl(nextPlayback.playbackUrl);
        if (Number.isFinite(resumeAt) && resumeAt > 0) {
          currentArt.currentTime = Math.max(0, resumeAt - 0.25);
        }
        if (wasPlaying) {
          await currentArt.play().catch(() => undefined);
        }
        return nextPlayback;
      })
      .finally(() => {
        renewPromiseRef.current = undefined;
      });

    return renewPromiseRef.current;
  }, []);

  useEffect(() => {
    if (!containerRef.current) {
      return;
    }

    const art = new Artplayer({
      container: containerRef.current,
      url: playback.playbackUrl,
      type: playback.playbackUrl.includes(".m3u8") ? "m3u8" : "mp4",
      customType: {
        m3u8(video, url, player) {
          if (video.canPlayType("application/vnd.apple.mpegurl")) {
            video.src = url;
            return;
          }
          let destroyed = false;
          let hls: Hls | undefined;
          player.on("destroy", () => {
            destroyed = true;
            hls?.destroy();
          });
          void import("hls.js").then(({ default: HlsRuntime }) => {
            if (destroyed) return;
            if (!HlsRuntime.isSupported()) {
              video.src = url;
              return;
            }
            hls = new HlsRuntime();
            hls.loadSource(url);
            hls.attachMedia(video);
          });
        }
      },
      theme: readAppearanceColors().accent400,
      volume: 0.8,
      autoplay: false,
      autoSize: true,
      autoPlayback: initialSeekRef.current === undefined,
      highlight: highlights ?? [],
      hotkey: true,
      mutex: true,
      setting: true,
      playbackRate: true,
      aspectRatio: true,
      pip: true,
      fullscreen: true,
      fullscreenWeb: true,
      miniProgressBar: false,
      playsInline: true,
      lock: true,
      fastForward: true,
      moreVideoAttr: {
        preload: "metadata"
      }
    });
    artRef.current = art;
    const removeSubtitles = installPlaybackSubtitles(art, playback.subtitles);
    const stopAppearanceUpdates = observeAppearanceColors((colors) => {
      art.theme = colors.accent400;
    });

    const lastReportedAt = new Map<string, number>();
    const reportVideoState = (event: Event) => {
      const now = Date.now();
      const eventName = event.type;
      const minimumIntervalMs = eventName === "waiting" || eventName === "stalled" ? 10_000 : Infinity;
      const previous = lastReportedAt.get(eventName);
      if (previous !== undefined && now - previous < minimumIntervalMs) return;
      lastReportedAt.set(eventName, now);

      const video = art.video;
      const bufferedEnd = video.buffered.length > 0
        ? video.buffered.end(video.buffered.length - 1)
        : undefined;
      void reportPlaybackDiagnostic({
        assetKey: playback.assetKey,
        event: eventName,
        readyState: video.readyState,
        networkState: video.networkState,
        currentTime: Number.isFinite(video.currentTime) ? video.currentTime : undefined,
        duration: Number.isFinite(video.duration) ? video.duration : undefined,
        bufferedEnd: Number.isFinite(bufferedEnd) ? bufferedEnd : undefined,
        errorCode: video.error?.code
      }).catch(() => undefined);
    };
    const diagnosticEvents = [
      "loadstart",
      "loadedmetadata",
      "loadeddata",
      "canplay",
      "playing",
      "waiting",
      "stalled",
      "suspend",
      "error"
    ];
    diagnosticEvents.forEach((eventName) => art.video.addEventListener(eventName, reportVideoState));

    const renewIfNeeded = () => {
      void renewPlayback(false);
    };
    let networkInterrupted = false;
    const handlePlaybackFailure = () => {
      networkInterrupted = art.video.error?.code === MediaError.MEDIA_ERR_NETWORK;
      if (networkInterrupted) renewIfNeeded();
      const failure = fatalPlaybackFailure(art.video.error?.code);
      if (failure) {
        art.pause();
        onFatalPlaybackError(failure);
      }
    };
    const renewWhenVisible = () => {
      if (document.visibilityState === "visible") {
        renewIfNeeded();
      }
    };

    art.on("play", renewIfNeeded);
    art.on("seek", renewIfNeeded);
    art.on("video:waiting", renewIfNeeded);
    art.on("video:stalled", renewIfNeeded);
    art.on("video:error", handlePlaybackFailure);
    art.on("video:canplay", () => { networkInterrupted = false; });
    // Artplayer emits this after starting a retry. Replace its numbered notice in place.
    art.on("error", () => {
      if (networkInterrupted && artRef.current === art) art.notice.show = copy.player.reconnecting;
    });
    const progressKey = `playback:${playback.assetKey}`;
    let lastProgressSave = 0;
    let lastTimeNotify = 0;
    const saveProgress = () => { if (Number.isFinite(art.currentTime)) writeSession(progressKey, art.currentTime); };
    art.on("video:loadedmetadata", () => {
      const requestedStart = initialSeekRef.current;
      if (requestedStart !== undefined && Number.isFinite(requestedStart) && requestedStart >= 0) {
        art.currentTime = Math.min(requestedStart, Math.max(0, (art.duration || requestedStart) - 0.5));
        onTimeUpdateRef.current?.(art.currentTime);
        void art.play().catch(() => undefined);
        return;
      }
      const seconds = readSession(progressKey, 0);
      if (seconds > 0 && seconds < art.duration - 5) art.currentTime = seconds;
      onTimeUpdateRef.current?.(art.currentTime);
    });
    art.on("video:timeupdate", () => {
      const now = Date.now();
      if (now - lastProgressSave > 2000) {
        saveProgress();
        lastProgressSave = now;
      }
      if (now - lastTimeNotify > 350) {
        lastTimeNotify = now;
        onTimeUpdateRef.current?.(art.currentTime);
      }
    });
    window.addEventListener("pagehide", saveProgress);
    art.on("video:ended", () => { writeSession(progressKey, 0); onPlaybackEndedRef.current(); });
    art.on("document:visibilitychange", renewWhenVisible);

    const renewTimer = window.setInterval(() => {
      if (art.playing) {
        renewIfNeeded();
      }
    }, 60_000);

    return () => {
      stopAppearanceUpdates();
      saveProgress(); window.removeEventListener("pagehide", saveProgress);
      window.clearInterval(renewTimer);
      diagnosticEvents.forEach((eventName) => art.video.removeEventListener(eventName, reportVideoState));
      artRef.current = null;
      removeSubtitles();
      art.destroy(false);
    };
  }, [onFatalPlaybackError, playback.assetKey, renewPlayback]);

  useEffect(() => {
    const art = artRef.current;
    if (!art || art.url === playback.playbackUrl) {
      return;
    }

    const resumeAt = art.currentTime;
    const wasPlaying = art.playing;
    void art.switchUrl(playback.playbackUrl).then(async () => {
      if (Number.isFinite(resumeAt) && resumeAt > 0) {
        art.currentTime = Math.max(0, resumeAt - 0.25);
      }
      if (wasPlaying) {
        await art.play().catch(() => undefined);
      }
    });
  }, [playback.playbackUrl]);

  useEffect(() => {
    const art = artRef.current;
    if (!art || !seekRequest) return;
    if (Number.isFinite(seekRequest.seconds) && seekRequest.seconds >= 0) {
      art.currentTime = seekRequest.seconds;
      onTimeUpdateRef.current?.(seekRequest.seconds);
      void art.play().catch(() => undefined);
    }
  }, [seekRequest]);

  return (
    <div
      ref={containerRef}
      className={portrait ? "mx-auto aspect-[9/16] h-[min(80dvh,760px)] w-full max-w-[440px] bg-black" : "mx-auto aspect-video w-full bg-black"}
      style={portrait ? undefined : { maxWidth: "calc((100dvh - 9rem) * 16 / 9)" }}
    />
  );
}

export interface PlayerEpisodeItem {
  id: string;
  assetKey: string;
  label: string;
  episodeNumber?: number;
  startSeconds?: number;
  endSeconds?: number;
  isChapter?: boolean;
}

export function Player({
  playback,
  orientation,
  initialSeekSeconds,
  playlist,
  autoPlayNext = true,
  onToggleAutoPlayNext,
  onSelectEpisode,
  onClose,
  onPlaybackEnded,
  onRenewPlayback
}: {
  playback: PlaybackResponse;
  orientation?: "portrait" | "landscape";
  initialSeekSeconds?: number;
  playlist?: PlayerEpisodeItem[];
  autoPlayNext?: boolean;
  onToggleAutoPlayNext?: (enabled: boolean) => void;
  onSelectEpisode?: (episode: PlayerEpisodeItem) => void;
  onClose: () => void;
  onPlaybackEnded: () => void;
  onRenewPlayback: () => Promise<PlaybackResponse | undefined>;
}) {
  const isMock = playback.playbackUrl.startsWith("mock://");
  const [runtimeFailure, setRuntimeFailure] = useState<FatalPlaybackFailure>();
  const [episodesExpanded, setEpisodesExpanded] = useState(false);
  const [portraitOverride, setPortraitOverride] = useState<boolean | undefined>(undefined);
  const [currentTimeSeconds, setCurrentTimeSeconds] = useState<number>(initialSeekSeconds ?? 0);
  const [seekRequest, setSeekRequest] = useState<{ seconds: number; nonce: number } | undefined>(undefined);

  useEffect(() => {
    setPortraitOverride(undefined);
    setCurrentTimeSeconds(initialSeekSeconds ?? 0);
    setSeekRequest(undefined);
  }, [playback.assetKey, initialSeekSeconds]);

  const isPortrait = portraitOverride ?? (orientation === "portrait");
  const episodes = playlist && playlist.length > 1 ? playlist : undefined;
  const activeSegmentHighlights = episodes
    ? episodes
      .filter((item) => item.assetKey === playback.assetKey && item.isChapter && item.startSeconds !== undefined)
      .map((item) => ({
        time: item.startSeconds!,
        text: item.episodeNumber !== undefined ? `第 ${item.episodeNumber} 集` : item.label
      }))
    : undefined;

  const currentEpisodeIndex = (() => {
    if (!episodes) return -1;
    const sameSegmentChapters = episodes
      .map((item, idx) => ({ item, idx }))
      .filter(({ item }) => item.assetKey === playback.assetKey && item.isChapter && item.startSeconds !== undefined);
    if (sameSegmentChapters.length > 0) {
      let matched = sameSegmentChapters[0].idx;
      for (const entry of sameSegmentChapters) {
        if (currentTimeSeconds + 0.35 >= entry.item.startSeconds!) {
          matched = entry.idx;
        } else {
          break;
        }
      }
      return matched;
    }
    return episodes.findIndex((item) => item.assetKey === playback.assetKey);
  })();

  const currentEpisode = episodes && currentEpisodeIndex >= 0 ? episodes[currentEpisodeIndex] : undefined;
  const previousEpisode = episodes && currentEpisodeIndex > 0 ? episodes[currentEpisodeIndex - 1] : undefined;
  const nextEpisode = episodes && currentEpisodeIndex >= 0 && currentEpisodeIndex < episodes.length - 1
    ? episodes[currentEpisodeIndex + 1]
    : undefined;

  function triggerEpisode(target: PlayerEpisodeItem) {
    if (target.assetKey === playback.assetKey && target.startSeconds !== undefined) {
      setCurrentTimeSeconds(target.startSeconds);
      setSeekRequest((prev) => ({ seconds: target.startSeconds!, nonce: (prev?.nonce ?? 0) + 1 }));
      return;
    }
    onSelectEpisode?.(target);
  }

  const playbackBlocked = Boolean(runtimeFailure);
  const blockedTitle = runtimeFailure === "decode"
      ? copy.player.decodeFailedTitle
      : copy.player.sourceUnsupportedTitle;
  const blockedDescription = runtimeFailure === "decode"
      ? copy.player.decodeFailedDescription
      : copy.player.sourceUnsupportedDescription;

  useEffect(() => {
    setRuntimeFailure(undefined);
  }, [playback.assetKey, playback.playbackUrl]);

  const sidebarListRef = useRef<HTMLDivElement | null>(null);
  useEffect(() => {
    const list = sidebarListRef.current;
    const active = list?.querySelector<HTMLElement>('[aria-current="true"]');
    if (!list || !active) return;
    const top = active.offsetTop;
    if (top < list.scrollTop || top + active.offsetHeight > list.scrollTop + list.clientHeight) {
      list.scrollTop = top - (list.clientHeight - active.offsetHeight) / 2;
    }
  }, [currentEpisodeIndex, episodes?.length]);

  function episodeShortLabel(episode: PlayerEpisodeItem, index: number) {
    if (!episode.isChapter && episodeRangeFromLabel(episode.label)) return episode.label;
    return episode.episodeNumber !== undefined
      ? `第 ${episode.episodeNumber} 集`
      : episode.label.length <= 12
        ? episode.label
        : `第 ${index + 1} 集`;
  }

  const collapsedEpisodeLimit = 16;
  const inlineEpisodeStart = episodes && !episodesExpanded && episodes.length > collapsedEpisodeLimit
    ? Math.min(Math.max(0, currentEpisodeIndex - Math.floor(collapsedEpisodeLimit / 2)), episodes.length - collapsedEpisodeLimit)
    : 0;
  const inlineEpisodes = episodes && !episodesExpanded && episodes.length > collapsedEpisodeLimit
    ? episodes.slice(inlineEpisodeStart, inlineEpisodeStart + collapsedEpisodeLimit)
    : episodes;

  const episodeControls = episodes && onSelectEpisode ? (
    <div className="flex flex-wrap items-center gap-2">
      <Button
        type="button"
        size="sm"
        variant="outline"
        disabled={!previousEpisode}
        onClick={() => previousEpisode && triggerEpisode(previousEpisode)}
      >
        <ChevronLeft className="h-4 w-4" />
        上一集
      </Button>
      <Button
        type="button"
        size="sm"
        variant="outline"
        disabled={!nextEpisode}
        onClick={() => nextEpisode && triggerEpisode(nextEpisode)}
      >
        下一集
        <ChevronRight className="h-4 w-4" />
      </Button>
      {onToggleAutoPlayNext ? (
        <Button
          type="button"
          size="sm"
          variant={autoPlayNext ? "default" : "outline"}
          aria-pressed={autoPlayNext}
          onClick={() => onToggleAutoPlayNext(!autoPlayNext)}
        >
          <Repeat className="h-4 w-4" />
          {autoPlayNext ? "自动连播：开" : "自动连播：关"}
        </Button>
      ) : null}
    </div>
  ) : null;

  const episodeHeading = episodes ? (
    <div className="flex items-center gap-2 text-sm font-semibold text-slate-100">
      <ListVideo className="h-4 w-4 text-emerald-300" />
      <span>
        选集{currentEpisodeIndex >= 0 ? ` · 第 ${currentEpisodeIndex + 1} / ${episodes.length} 集` : ` · 共 ${episodes.length} 集`}
      </span>
    </div>
  ) : null;

  function episodeButtonClass(active: boolean) {
    return active
      ? "border-emerald-300/60 bg-emerald-300 font-semibold text-slate-950"
      : "border-slate-800 bg-slate-900/90 text-slate-300 hover:border-slate-600 hover:text-slate-50";
  }

  return (
    <main className="min-h-[100dvh] px-0 py-0 sm:px-5 sm:py-6 md:px-8">
      <div className={`mx-auto grid gap-4 sm:gap-5 ${episodes ? "max-w-[1500px]" : "max-w-6xl"}`}>
        <div className="grid gap-3 px-3 pt-4 sm:flex sm:items-center sm:justify-between sm:px-0 sm:pt-0">
          <div className="min-w-0">
            {currentEpisode?.episodeNumber !== undefined && (
              <p className="text-xs font-semibold text-emerald-300">{episodeShortLabel(currentEpisode, currentEpisodeIndex)}</p>
            )}
            <h1 className="mt-1 line-clamp-3 text-xl font-semibold text-slate-50 sm:text-2xl">{playback.title}</h1>
          </div>
          <div className="flex flex-wrap items-center gap-2">
            <Button
              type="button"
              variant="outline"
              size="sm"
              onClick={() => setPortraitOverride(!isPortrait)}
              title={isPortrait ? "切换为横屏画幅" : "切换为竖屏画幅"}
            >
              {isPortrait ? <Monitor className="h-4 w-4" /> : <Smartphone className="h-4 w-4" />}
              {isPortrait ? "切横屏" : "切竖屏"}
            </Button>
            <Button className="w-full sm:w-auto" type="button" variant="outline" onClick={onClose}>
              {copy.player.back}
            </Button>
          </div>
        </div>
        <div className={episodes && onSelectEpisode ? "grid gap-4 lg:grid-cols-[minmax(0,1fr)_18rem] xl:grid-cols-[minmax(0,1fr)_20rem]" : "grid"}>
        <div className="overflow-hidden border-y border-slate-800 bg-black shadow-2xl sm:rounded-lg sm:border">
          {playbackBlocked ? (
            <div className="grid min-h-[16rem] place-items-center px-5 py-10 text-center sm:aspect-video">
              <div className="grid max-w-lg place-items-center gap-3">
                <div className="grid h-14 w-14 place-items-center rounded-full border border-amber-300/35 bg-amber-300/10 text-amber-200">
                  <TriangleAlert className="h-6 w-6" />
                </div>
                <h2 className="text-lg font-semibold text-slate-50">{blockedTitle}</h2>
                <p className="text-sm leading-6 text-slate-400">{blockedDescription}</p>
                <Button type="button" variant="outline" onClick={onClose}>{copy.player.back}</Button>
              </div>
            </div>
          ) : isMock ? (
            <div className="grid aspect-video place-items-center text-slate-400">
              <div className="grid place-items-center gap-3">
                <div className="grid h-20 w-20 place-items-center rounded-full bg-emerald-400 text-slate-950">
                  <Play className="h-9 w-9" />
                </div>
                <p className="max-w-full truncate px-4 text-sm">{playback.assetKey}</p>
              </div>
            </div>
          ) : (
            <ArtPlayerView
              playback={playback}
              portrait={isPortrait}
              initialSeekSeconds={initialSeekSeconds}
              seekRequest={seekRequest}
              highlights={activeSegmentHighlights}
              onTimeUpdate={setCurrentTimeSeconds}
              onRenewPlayback={onRenewPlayback}
              onFatalPlaybackError={setRuntimeFailure}
              onPlaybackEnded={onPlaybackEnded}
            />
          )}
        </div>
        {episodes && onSelectEpisode ? (
          <aside className="relative hidden lg:block" aria-label="选集">
            <div className="absolute inset-0 flex flex-col gap-3 rounded-lg border border-slate-800 bg-slate-950/85 p-3">
              {episodeHeading}
              {episodeControls}
              <div ref={sidebarListRef} className="relative -mr-1 grid min-h-0 flex-1 content-start gap-1.5 overflow-y-auto pr-1">
                {episodes.map((episode, index) => {
                  const active = index === currentEpisodeIndex;
                  return (
                    <button
                      key={episode.id}
                      type="button"
                      title={episode.label}
                      aria-current={active ? "true" : undefined}
                      onClick={() => !active && triggerEpisode(episode)}
                      className={`flex min-h-10 items-center gap-2 rounded-lg border px-3 text-left text-sm transition ${episodeButtonClass(active)}`}
                    >
                      {active ? <Play className="h-3.5 w-3.5 shrink-0 fill-current" /> : null}
                      <span className="truncate">{episodeShortLabel(episode, index)}</span>
                    </button>
                  );
                })}
              </div>
            </div>
          </aside>
        ) : null}
        </div>
        <div className="px-3 sm:px-0">
          {episodes && inlineEpisodes && onSelectEpisode ? (
            <div className="mb-4 grid gap-3 rounded-xl border border-slate-800 bg-slate-950/85 p-3 sm:p-4 lg:hidden">
              <div className="flex flex-wrap items-center justify-between gap-2">
                {episodeHeading}
                <div className="flex flex-wrap items-center gap-2">
                  {episodeControls}
                  {episodes.length > collapsedEpisodeLimit ? (
                    <Button
                      type="button"
                      size="sm"
                      variant="ghost"
                      onClick={() => setEpisodesExpanded((current) => !current)}
                    >
                      {episodesExpanded ? "收起选集" : `展开全部 (${episodes.length})`}
                    </Button>
                  ) : null}
                </div>
              </div>
              <div className="grid grid-cols-[repeat(auto-fill,minmax(5.5rem,1fr))] gap-1.5">
                {inlineEpisodes.map((episode, offset) => {
                  const index = inlineEpisodeStart + offset;
                  const active = index === currentEpisodeIndex;
                  return (
                    <button
                      key={episode.id}
                      type="button"
                      title={episode.label}
                      aria-current={active ? "true" : undefined}
                      onClick={() => !active && triggerEpisode(episode)}
                      className={`flex min-h-9 items-center justify-center gap-1 rounded-lg border px-2 text-xs font-medium transition ${episodeButtonClass(active)}`}
                    >
                      <span className="truncate">{episodeShortLabel(episode, index)}</span>
                    </button>
                  );
                })}
              </div>
            </div>
          ) : null}
          <MediaDiagnosticsView media={playback.media} />
        </div>
      </div>
    </main>
  );
}
