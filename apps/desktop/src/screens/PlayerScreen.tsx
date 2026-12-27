import { useEffect, useRef, useState } from 'react';
import {
  Captions,
  Check,
  ChevronRight,
  Gauge,
  Loader2,
  Maximize2,
  Minimize2,
  MonitorCog,
  Moon,
  Pause,
  Send,
  Play,
  RotateCcw,
  RotateCw,
  SkipBack,
  SkipForward,
  Sliders,
  Timer,
  Users,
  Volume2,
  VolumeX,
  ListOrdered,
  ListVideo,
  X,
} from 'lucide-react';
import { huefinBackdropUrl, huefinCacheImageUrl, huefinTrickplayUrl, ipc, isTauri } from '../ipc/bridge';
import { mockArtworkSvgDataUri } from '../ipc/mockData';
import type { BaseItem, SubtitleStyleSettings } from '../ipc/types';
import { useAppStore } from '../state/useAppStore';
import { WindowControls } from '../components/WindowControls';

type PlayerPopover =
  | null
  | 'info'
  | 'tracks'
  | 'speed'
  | 'quality'
  | 'aspect'
  | 'audio'
  | 'sleep'
  | 'episodes'
  | 'chapters';

/** The player's Quality menu: the same choices on every Huefin app. null = the Settings maximum. */
const QUALITY_CHOICES: Array<{ label: string; bitrate: number | null }> = [
  { label: 'Maximum (original file)', bitrate: null },
  { label: '40 Mbps', bitrate: 40_000_000 },
  { label: '20 Mbps', bitrate: 20_000_000 },
  { label: '10 Mbps', bitrate: 10_000_000 },
  { label: '8 Mbps', bitrate: 8_000_000 },
  { label: '4 Mbps', bitrate: 4_000_000 },
  { label: '2 Mbps', bitrate: 2_000_000 },
];

function episodeCode(item: BaseItem): string {
  const s = item.parentIndexNumber;
  const e = item.indexNumber;
  if (s != null && e != null) return `S${s} · E${e}`;
  if (e != null) return `Episode ${e}`;
  return '';
}

function runtimeLabel(ticks?: number): string {
  if (!ticks) return '';
  const mins = Math.round(ticks / 600_000_000);
  return mins >= 60 ? `${Math.floor(mins / 60)}h ${mins % 60}m` : `${mins}m`;
}

function formatClock(secs: number): string {
  const s = Math.max(0, Math.floor(secs));
  const h = Math.floor(s / 3600);
  const m = Math.floor((s % 3600) / 60);
  const rem = s % 60;
  const pad = (n: number) => String(n).padStart(2, '0');
  return h > 0 ? `${h}:${pad(m)}:${pad(rem)}` : `${m}:${pad(rem)}`;
}

export function PlayerScreen({
  initialHudVisible = true,
}: {
  initialHudVisible?: boolean;
}) {
  const {
    player,
    settings,
    activeVideoItem,
    watchTogetherItem,
    openWatchTogether,
    stopVideo,
    pushNotice,
    playItem,
    session,
  } = useAppStore();
  const baseUrl = session?.activeUrl ?? '';
  // Full details of what's playing (overview and cast), for the paused screen and the episode list.
  const [details, setDetails] = useState<BaseItem | null>(null);
  // The whole show for the in-player Episodes panel: its seasons, and each season's episodes as they're
  // opened (cached per season, so flipping back and forth doesn't refetch).
  const [seasons, setSeasons] = useState<BaseItem[]>([]);
  const [episodesBySeason, setEpisodesBySeason] = useState<Record<string, BaseItem[]>>({});
  const [viewSeasonId, setViewSeasonId] = useState<string | null>(null);
  const popoverScrollRef = useRef<HTMLDivElement | null>(null);
  const currentEpisodeRef = useRef<HTMLButtonElement | null>(null);
  const tickClickRef = useRef<{ x: number; moved: boolean } | null>(null);

  const [hudVisible, setHudVisible] = useState(initialHudVisible);
  const [popover, setPopover] = useState<PlayerPopover>(null);
  const [fullscreen, setFullscreen] = useState(false);
  // Keep the window the video's shape while resizing: on unless you've switched it off (remembered).
  const [aspectLocked, setAspectLocked] = useState(() => {
    try { return localStorage.getItem('huefin.aspectLock') !== 'false'; } catch { return true; }
  });
  const [subStyle, setSubStyle] = useState<SubtitleStyleSettings>({
    size: 'medium',
    color: 'white',
    background: 'shadow',
    position: 'bottom',
  });
  const [remoteSubLang, setRemoteSubLang] = useState('eng');
  const [remoteSubs, setRemoteSubs] = useState<Array<{ id: string; name?: string; providerName?: string }>>([]);
  const [hoverTime, setHoverTime] = useState<{ pct: number; secs: number } | null>(null);
  const [scrubSecs, setScrubSecs] = useState<number | null>(null);
  const [trickplayFailed, setTrickplayFailed] = useState(false);
  const [volumeToast, setVolumeToast] = useState<string | null>(null);
  // "Send a playback report": 'sent' shows "Report sent" until the next video.
  const [reportState, setReportState] = useState<'idle' | 'sending' | 'sent'>('idle');

  const idleTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const clickTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const volumeTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const scrubbingRef = useRef(false);
  const dragRef = useRef<{ x: number; y: number; moved: boolean; win: [number, number] | null; pending: boolean } | null>(null);

  useEffect(() => {
    document.documentElement.classList.add('video-active');
    ipc.getSubtitleStyle().then(setSubStyle).catch(() => {});
    ipc.windowIsFullscreen().then(setFullscreen).catch(() => {});
    return () => {
      document.documentElement.classList.remove('video-active');
      ipc.windowSetAspectLock(false).catch(() => {});
      if (clickTimerRef.current) clearTimeout(clickTimerRef.current);
      if (volumeTimerRef.current) clearTimeout(volumeTimerRef.current);
    };
  }, []);

  useEffect(() => {
    setTrickplayFailed(false);
    setReportState('idle');
  }, [player?.itemId]);

  const sendReport = async () => {
    if (reportState !== 'idle') return;
    setReportState('sending');
    try {
      await ipc.playerSendReport();
      setReportState('sent');
    } catch (e) {
      setReportState('idle');
      pushNotice("Couldn't send the report", e instanceof Error ? e.message : String(e));
    }
  };

  const pickQuality = (bitrate: number | null) => {
    setPopover(null);
    if ((player?.qualityMaxBitrate ?? null) === bitrate) return;
    ipc.playerSetQuality(bitrate).catch((e) =>
      pushNotice('Quality', e instanceof Error ? e.message : String(e)),
    );
  };

  // Load a season's episodes the first time it's picked in the Episodes panel.
  const seriesIdForPanel = details?.type === 'Episode' ? details.seriesId : undefined;
  const viewSeasonLoaded = viewSeasonId != null && episodesBySeason[viewSeasonId] !== undefined;
  useEffect(() => {
    if (popover !== 'episodes' || !seriesIdForPanel || !viewSeasonId || viewSeasonLoaded) return;
    let cancelled = false;
    const seasonId = viewSeasonId;
    ipc
      .getEpisodes(seriesIdForPanel, seasonId)
      .then((eps) => !cancelled && setEpisodesBySeason((prev) => ({ ...prev, [seasonId]: eps })))
      .catch(() => !cancelled && setEpisodesBySeason((prev) => ({ ...prev, [seasonId]: [] })));
    return () => {
      cancelled = true;
    };
  }, [popover, seriesIdForPanel, viewSeasonId, viewSeasonLoaded]);

  // Open the Episodes panel scrolled to the playing episode.
  useEffect(() => {
    if (popover !== 'episodes' || !viewSeasonLoaded) return;
    const box = popoverScrollRef.current;
    const el = currentEpisodeRef.current;
    if (!box) return;
    if (!el) {
      box.scrollTop = 0;
      return;
    }
    const boxRect = box.getBoundingClientRect();
    const elRect = el.getBoundingClientRect();
    box.scrollTop += elRect.top - boxRect.top - (boxRect.height - elRect.height) / 2;
  }, [popover, viewSeasonId, viewSeasonLoaded]);

  useEffect(() => {
    const id = player?.itemId;
    setDetails(null);
    if (!id || player?.isLive) return;
    let cancelled = false;
    ipc
      .getItem(id)
      .then((item) => {
        if (cancelled) return;
        setDetails(item);
        const seriesId = item.type === 'Episode' ? item.seriesId : undefined;
        const seasonId = item.seasonId;
        if (!seriesId || !seasonId) {
          setSeasons([]);
          setEpisodesBySeason({});
          setViewSeasonId(null);
          return;
        }
        setViewSeasonId(seasonId);
        // A different show starts a fresh cache; the same show keeps the other seasons it already loaded.
        setSeasons((prev) => (prev.length && prev[0].seriesId === seriesId ? prev : []));
        setEpisodesBySeason((prev) => {
          const sameShow = Object.values(prev).some((eps) => eps[0]?.seriesId === seriesId);
          return sameShow ? prev : {};
        });
        ipc
          .getSeasons(seriesId)
          .then((sn) => !cancelled && setSeasons(sn.map((x) => ({ ...x, seriesId: x.seriesId ?? seriesId }))))
          .catch(() => {});
        // Always refresh the playing season so its watched / playing state is current.
        ipc
          .getEpisodes(seriesId, seasonId)
          .then((eps) => !cancelled && setEpisodesBySeason((prev) => ({ ...prev, [seasonId]: eps })))
          .catch(() => {});
      })
      .catch(() => {});
    return () => {
      cancelled = true;
    };
  }, [player?.itemId, player?.isLive]);

  useEffect(() => {
    if (aspectLocked && player?.videoAspect) {
      ipc.windowSetAspectLock(true).catch(() => {});
    }
  }, [aspectLocked, player?.videoAspect]);

  const showVolumeHud = (label: string) => {
    setVolumeToast(label);
    if (volumeTimerRef.current) clearTimeout(volumeTimerRef.current);
    volumeTimerRef.current = setTimeout(() => setVolumeToast(null), 1150);
  };

  const lastActivityRef = useRef(0);
  const resetIdleTimer = () => {
    setHudVisible(true);
    // Tell the player someone's here (at most every 20 s), so "Are you still watching?" doesn't ask.
    const now = Date.now();
    if (now - lastActivityRef.current > 20_000) {
      lastActivityRef.current = now;
      ipc.playerUserActivity().catch(() => {});
    }
    if (idleTimerRef.current) clearTimeout(idleTimerRef.current);
    const paused = !!player?.isPaused;
    idleTimerRef.current = setTimeout(() => {
      if (!popover && !watchTogetherItem && player) {
        setHudVisible(false);
      }
    }, paused ? 5000 : 3500);
  };

  useEffect(() => {
    if (initialHudVisible || watchTogetherItem) {
      resetIdleTimer();
    }
    return () => {
      if (idleTimerRef.current) clearTimeout(idleTimerRef.current);
    };
  }, [popover, watchTogetherItem, player?.isPaused]);

  const toggleFullscreen = async () => {
    const next = !fullscreen;
    setFullscreen(next);
    await ipc.windowSetFullscreen(next).catch(() => {});
  };

  const skipBack = settings?.skipBackSecs ?? 10;
  const skipForward = settings?.skipForwardSecs ?? 10;

  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (watchTogetherItem) return;
      const target = e.target as HTMLElement | null;
      const tag = target?.tagName?.toLowerCase();
      if (tag === 'input' || tag === 'textarea' || tag === 'select' || target?.isContentEditable) {
        return;
      }

      if (e.key === ' ' || e.key.toLowerCase() === 'k') {
        e.preventDefault();
        resetIdleTimer();
        ipc.playerTogglePause();
      } else if (e.key === 'ArrowLeft') {
        e.preventDefault();
        resetIdleTimer();
        ipc.playerSkipRelative(-skipBack);
      } else if (e.key === 'ArrowRight') {
        e.preventDefault();
        resetIdleTimer();
        ipc.playerSkipRelative(skipForward);
      } else if (e.key === 'ArrowUp' || e.key === 'ArrowDown') {
        e.preventDefault();
        const delta = e.key === 'ArrowUp' ? 5 : -5;
        const nextVol = Math.max(0, Math.min(100, (player?.volume ?? 100) + delta));
        ipc.playerSetVolume(nextVol);
        showVolumeHud(`Volume ${nextVol}%`);
      } else if (e.key.toLowerCase() === 'f') {
        e.preventDefault();
        resetIdleTimer();
        toggleFullscreen();
      } else if (e.key.toLowerCase() === 'm') {
        e.preventDefault();
        resetIdleTimer();
        const nextMuted = !player?.muted;
        ipc.playerToggleMute();
        showVolumeHud(nextMuted ? 'Muted' : `Volume ${player?.volume ?? 100}%`);
      } else if (e.key === 'Escape' || e.key === 'Backspace') {
        // Backspace too: some laptops (Touch Bar MacBooks on Linux) have no working Esc key.
        e.preventDefault();
        if (popover) {
          setPopover(null);
        } else if (fullscreen) {
          setFullscreen(false);
          ipc.windowSetFullscreen(false).catch(() => {});
        } else {
          stopVideo();
        }
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [watchTogetherItem, popover, fullscreen, player?.volume, player?.muted, skipBack, skipForward]);

  const pos = scrubSecs ?? player?.positionSecs ?? 0;
  const dur = player?.durationSecs ?? 0;
  const pct = dur > 0 ? Math.min(100, Math.max(0, (pos / dur) * 100)) : 0;
  const bufPct = dur > 0 ? Math.min(100, pct + ((player?.bufferedSecs ?? 15) / dur) * 100) : 0;

  const hoverChapter = hoverTime && player?.chapters?.length
    ? [...player.chapters]
        .filter((c) => ((c.startPositionTicks ?? 0) / 10_000_000) <= hoverTime.secs)
        .pop()?.name
    : undefined;

  // Chapters in order with their start in seconds, and the one playing now.
  const chapterList = (player?.chapters ?? [])
    .map((c, idx) => ({ idx, name: c.name, secs: (c.startPositionTicks ?? 0) / 10_000_000 }))
    .sort((a, b) => a.secs - b.secs);
  const currentChapterIdx = chapterList.reduce((acc, c, i) => (c.secs <= pos + 0.5 ? i : acc), -1);
  const showChapters = !player?.isLive && chapterList.length > 1;

  // Clicking on (or right next to) a chapter tick jumps to that chapter's exact start.
  const chapterNear = (clientX: number, rect: DOMRect): number | null => {
    if (dur <= 0 || rect.width <= 0) return null;
    const x = clientX - rect.left;
    let best: number | null = null;
    let bestDist = 6;
    for (const c of chapterList) {
      if (c.secs <= 1 || c.secs >= dur) continue;
      const dist = Math.abs((c.secs / dur) * rect.width - x);
      if (dist <= bestDist) {
        best = c.secs;
        bestDist = dist;
      }
    }
    return best;
  };

  const viewSeasonEpisodes = viewSeasonId ? episodesBySeason[viewSeasonId] : undefined;
  const openEpisodes = () => {
    if (popover === 'episodes') {
      setPopover(null);
      return;
    }
    // Always open on the season that's playing.
    if (details?.seasonId) setViewSeasonId(details.seasonId);
    setPopover('episodes');
  };

  const isVideoSurfaceTarget = (target: EventTarget | null): boolean => {
    if (!(target instanceof Element)) return true;
    return !target.closest('#player-top-bar, #player-bottom-dock, #player-popovers, button, input, label, dialog');
  };

  return (
    <div
      id="player-viewport"
      onWheel={(e) => {
        if (e.target instanceof Element && e.target.closest('#player-popovers, dialog')) return;
        const delta = e.deltaY < 0 ? 5 : -5;
        const nextVol = Math.max(0, Math.min(100, (player?.volume ?? 100) + delta));
        ipc.playerSetVolume(nextVol);
        showVolumeHud(`Volume ${nextVol}%`);
      }}
      // Drag the picture (or the empty top strip) to move the window. Huefin moves it itself, following the pointer,
      // because Windows' own drag-move doesn't start over the video. A click still pauses, a double-click still
      // goes full screen.
      onPointerDown={(e) => {
        const onStrip = e.target instanceof Element && e.target.closest('[data-player-drag]');
        if (e.button !== 0 || fullscreen || (!onStrip && !isVideoSurfaceTarget(e.target))) { dragRef.current = null; return; }
        const d = { x: e.screenX, y: e.screenY, moved: false, win: null as [number, number] | null, pending: false };
        dragRef.current = d;
        ipc.windowOuterPosition().then((p) => { d.win = p; }).catch(() => {});
      }}
      onPointerMove={(e) => {
        resetIdleTimer();
        const d = dragRef.current;
        if (!d || (e.buttons & 1) === 0) return;
        const dx = e.screenX - d.x;
        const dy = e.screenY - d.y;
        if (!d.moved && Math.abs(dx) + Math.abs(dy) <= 5) return;
        if (!d.moved) {
          d.moved = true;
          try { (e.currentTarget as Element).setPointerCapture(e.pointerId); } catch { /* ignore */ }
        }
        if (!d.win || d.pending) return;
        const k = window.devicePixelRatio || 1;
        d.pending = true;
        ipc.windowSetPosition(Math.round(d.win[0] + dx * k), Math.round(d.win[1] + dy * k))
          .catch(() => {})
          .finally(() => { d.pending = false; });
      }}
      onPointerUp={(e) => {
        try { (e.currentTarget as Element).releasePointerCapture(e.pointerId); } catch { /* ignore */ }
        if (dragRef.current && !dragRef.current.moved) dragRef.current = null;
      }}
      onClick={(e) => {
        if (!isVideoSurfaceTarget(e.target)) return;
        if (dragRef.current?.moved) { dragRef.current = null; return; }
        if (popover) {
          setPopover(null);
          resetIdleTimer();
          return;
        }
        if (clickTimerRef.current) clearTimeout(clickTimerRef.current);
        clickTimerRef.current = setTimeout(() => {
          resetIdleTimer();
          ipc.playerTogglePause();
        }, 210);
      }}
      onDoubleClick={(e) => {
        if (!isVideoSurfaceTarget(e.target)) return;
        if (clickTimerRef.current) clearTimeout(clickTimerRef.current);
        resetIdleTimer();
        toggleFullscreen();
      }}
      className={`relative w-full h-full overflow-hidden select-none ${
        isTauri() ? 'bg-transparent' : 'bg-black'
      }`}
      style={{ cursor: hudVisible ? 'default' : 'none' }}
    >
      {/* Preview-only video backdrop when running outside native DirectComposition host */}
      {!isTauri() && (
        <div className="absolute inset-0 pointer-events-none">
          <img
            src={mockArtworkSvgDataUri(player?.itemId ?? 'dune-2', true)}
            alt=""
            className="w-full h-full object-cover opacity-80"
          />
          <div className="absolute inset-0 bg-gradient-to-t from-black/50 via-transparent to-black/35" />
        </div>
      )}

      {/* Centered Frosted Buffering Spinner */}
      {player?.isBuffering && !player?.isPaused && (
        <div className="absolute inset-0 z-10 flex items-center justify-center pointer-events-none">
          <div className="w-14 h-14 rounded-full liquid-glass flex items-center justify-center">
            <Loader2 className="w-6 h-6 animate-spin" style={{ color: 'var(--hf-accent)' }} />
          </div>
        </div>
      )}

      {/* Brief Volume HUD Toast */}
      {volumeToast && (
        <div className="absolute top-20 left-1/2 -translate-x-1/2 z-40 pointer-events-none">
          <div className="px-4 py-1.5 rounded-full liquid-glass-strong text-xs font-semibold text-[#F4F5F7] tabular">
            {volumeToast}
          </div>
        </div>
      )}

      {/* Still Watching Prompt */}
      {player?.stillWatchingPrompt && (
        <div className="absolute inset-0 z-40 bg-black/65 flex items-center justify-center p-6">
          <div className="rounded-[22px] liquid-glass-strong p-6 max-w-sm w-full text-center space-y-4">
            <div className="text-lg font-bold text-[#F4F5F7]">Still watching?</div>
            <p className="text-xs text-[#9CA3B2]">
              Confirm you’re still there to continue uninterrupted playback.
            </p>
            <div className="flex justify-center gap-2.5">
              <button
                type="button"
                onClick={stopVideo}
                className="glass-control px-4 py-2 rounded-full text-xs font-semibold text-[#F4F5F7]"
              >
                Stop Playback
              </button>
              <button
                type="button"
                onClick={() => ipc.playerDismissStillWatching()}
                className="px-5 py-2 rounded-full text-xs font-semibold"
                style={{ background: 'var(--hf-accent)', color: 'var(--hf-accent-fg)' }}
              >
                Continue Watching
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Up Next Countdown Card */}
      {player?.upNextItem && player.upNextCountdownSecs != null && (
        <div className="absolute right-7 bottom-32 z-30 w-80 rounded-[18px] liquid-glass-strong p-4 space-y-3">
          <div className="text-xs font-semibold uppercase tracking-wider" style={{ color: 'var(--hf-accent)' }}>
            Up Next in {player.upNextCountdownSecs}s
          </div>
          <div className="text-sm font-semibold text-[#F4F5F7] truncate">
            {player.upNextItem.name}
          </div>
          <button
            type="button"
            onClick={() => ipc.playerPlayNextEpisode()}
            className="w-full py-2 rounded-full bg-[#F4F5F7] text-[#090A0D] text-xs font-semibold flex items-center justify-center gap-1.5"
          >
            <Play className="w-3.5 h-3.5 fill-current" />
            <span>Play Next Episode Now</span>
          </button>
        </div>
      )}

      {/* ZERO-INTERFERENCE IDLE HDR: Unmount entire backdrop-filter HUD + window controls when idle */}
      {/* Paused: what you're watching, its story and its cast (shows once the controls fade) */}
      {player?.isPaused && !hudVisible && !popover && details && (
        <div className="absolute inset-0 z-20 pointer-events-none">
          <div className="absolute inset-0 bg-gradient-to-r from-black/85 via-black/55 to-transparent" />
          <div className="absolute left-[6%] top-1/2 -translate-y-1/2 max-w-[560px] space-y-4">
            <div className="text-xs font-semibold uppercase tracking-[0.18em] text-[#9CA3B2]">Paused</div>
            {details.type === 'Episode' ? (
              <>
                <div className="text-3xl font-bold text-[#F4F5F7] leading-tight">{details.seriesName}</div>
                <div className="text-base font-semibold text-[#F4F5F7]/90">
                  {episodeCode(details)}
                  {episodeCode(details) && details.name ? ' · ' : ''}
                  {details.name}
                </div>
              </>
            ) : (
              <div className="text-3xl font-bold text-[#F4F5F7] leading-tight">{details.name}</div>
            )}
            <div className="flex items-center gap-3 text-xs text-[#9CA3B2]">
              {details.productionYear && <span>{details.productionYear}</span>}
              {details.officialRating && (
                <span className="px-1.5 py-0.5 rounded border border-white/25">{details.officialRating}</span>
              )}
              {details.runTimeTicks ? <span>{runtimeLabel(details.runTimeTicks)}</span> : null}
            </div>
            {details.overview && (
              <p className="text-sm text-[#F4F5F7]/85 leading-relaxed line-clamp-5">{details.overview}</p>
            )}
            {(() => {
              const cast = (details.people ?? []).filter((p) => p.type === 'Actor' || p.type === 'GuestStar').slice(0, 6);
              if (!cast.length) return null;
              return (
                <div className="flex gap-4 pt-2">
                  {cast.map((p) => (
                    <div key={p.id || p.name} className="w-[76px] text-center">
                      <div className="w-[64px] h-[64px] mx-auto rounded-full overflow-hidden bg-white/10">
                        {p.primaryImageTag && p.id && (
                          <img
                            src={huefinCacheImageUrl(baseUrl, p.id, 'Primary', 160, p.primaryImageTag)}
                            alt=""
                            className="w-full h-full object-cover"
                          />
                        )}
                      </div>
                      <div className="mt-1.5 text-[11px] font-semibold text-[#F4F5F7] leading-tight line-clamp-2">{p.name}</div>
                      {p.role && <div className="text-[10px] text-[#9CA3B2] leading-tight line-clamp-2">{p.role}</div>}
                    </div>
                  ))}
                </div>
              );
            })()}
          </div>
        </div>
      )}

      {hudVisible && (
        <div
          id="player-hud-layer"
          className="absolute inset-0 z-20 flex flex-col justify-between p-6"
        >
          {/* Top Floating Chrome */}
          <div id="player-top-bar" className="flex items-center justify-between gap-4">
            <div className="flex items-center gap-3 min-w-0">
              <button
                type="button"
                onClick={stopVideo}
                className="w-10 h-10 rounded-full liquid-glass flex items-center justify-center text-[#F4F5F7] hover:bg-white/[0.14] shrink-0"
                aria-label="Close player"
              >
                <X className="w-4 h-4" />
              </button>
              <div className="px-4 py-2 rounded-full liquid-glass flex items-center gap-2.5 min-w-0">
                <span className="text-sm font-semibold text-[#F4F5F7] truncate">
                  {player?.title ?? 'Video Player'}
                </span>
                {player?.subtitle && (
                  <span className="text-xs text-[#9CA3B2] truncate">{player.subtitle}</span>
                )}
              </div>
            </div>

            {/* Drag strip across empty top area of HUD */}
            <div
              data-player-drag
              onDoubleClick={() => ipc.windowToggleMaximize().catch(() => {})}
              className="flex-1 h-10"
            />

            <div className="flex items-center gap-2 relative shrink-0">
              <button
                type="button"
                onClick={() => setPopover(popover === 'info' ? null : 'info')}
                className="h-10 px-3.5 rounded-full liquid-glass text-xs font-medium text-[#F4F5F7] hover:bg-white/[0.14] flex items-center gap-2"
              >
                <span className="w-1.5 h-1.5 rounded-full" style={{ background: 'var(--hf-accent)' }} />
                <span>
                  {player?.playbackMethod ?? 'Direct Play'}
                  {player?.videoRange ? ` · ${player.videoRange}` : ''}
                </span>
              </button>
              <button
                type="button"
                onClick={() =>
                  openWatchTogether(
                    activeVideoItem ??
                      (player?.itemId
                        ? { id: player.itemId, name: player.title || 'Current Video' }
                        : { id: 'player-item', name: player?.title ?? 'Current Video' }),
                  )
                }
                className="w-10 h-10 rounded-full liquid-glass flex items-center justify-center text-[#F4F5F7] hover:bg-white/[0.14]"
                aria-label="Watch Together"
                title="Watch Together"
              >
                <Users className="w-4 h-4" />
              </button>
              <button
                type="button"
                onClick={toggleFullscreen}
                className="w-10 h-10 rounded-full liquid-glass flex items-center justify-center text-[#F4F5F7] hover:bg-white/[0.14]"
                aria-label="Toggle full screen"
                title={fullscreen ? 'Exit Full Screen' : 'Full Screen'}
              >
                {fullscreen ? <Minimize2 className="w-4 h-4" /> : <Maximize2 className="w-4 h-4" />}
              </button>

              <WindowControls variant="player" />

              {popover === 'info' && (
                <div
                  id="player-popovers"
                  className="absolute right-0 top-12 w-80 rounded-[18px] liquid-glass-strong p-4 text-xs space-y-2 z-40"
                >
                  <div className="font-semibold text-sm text-[#F4F5F7]">Playback & HDR Diagnostics</div>
                  <div className="flex justify-between gap-2">
                    <span className="text-[#9CA3B2]">Method</span>
                    <span className="text-[#F4F5F7] font-medium">{player?.playbackMethod}</span>
                  </div>
                  <div className="flex justify-between gap-2">
                    <span className="text-[#9CA3B2]">Surface Mode</span>
                    <span className="text-[#F4F5F7]">
                      {player?.useChildHwndFallback ? 'Child HWND Fallback' : 'DirectComposition'}
                    </span>
                  </div>
                  <div className="flex justify-between gap-2">
                    <span className="text-[#9CA3B2]">Decoder</span>
                    <span className="text-[#F4F5F7]">{player?.hwdec ?? 'd3d11va'}</span>
                  </div>
                  {(player?.videoWidth || player?.videoHeight) && (
                    <div className="flex justify-between gap-2">
                      <span className="text-[#9CA3B2]">Resolution</span>
                      <span className="text-[#F4F5F7] tabular">
                        {player.videoWidth} × {player.videoHeight}
                      </span>
                    </div>
                  )}
                  <div className="flex justify-between gap-2">
                    <span className="text-[#9CA3B2]">Codec / Range</span>
                    <span className="text-[#F4F5F7]">
                      {player?.videoCodec ?? 'hevc'} · {player?.videoRange ?? 'SDR'}
                    </span>
                  </div>
                  {(player?.outputGamma || player?.outputPrimaries) && (
                    <div className="flex justify-between gap-2">
                      <span className="text-[#9CA3B2]">Transfer / Primaries</span>
                      <span className="text-[#F4F5F7]">
                        {[player?.outputGamma, player?.outputPrimaries].filter(Boolean).join(' · ')}
                      </span>
                    </div>
                  )}
                  {(player?.outputColormatrix || player?.sigPeak) && (
                    <div className="flex justify-between gap-2">
                      <span className="text-[#9CA3B2]">Matrix / Peak</span>
                      <span className="text-[#F4F5F7] tabular">
                        {player?.outputColormatrix ?? 'auto'}
                        {player?.sigPeak ? ` · ${player.sigPeak.toFixed(1)}×` : ''}
                      </span>
                    </div>
                  )}
                  <div className="flex justify-between gap-2">
                    <span className="text-[#9CA3B2]">Renderer</span>
                    <span className="text-[#F4F5F7]">
                      {player?.qualityPreset === 'standard' ? 'Standard' : 'libplacebo High Quality'}
                      {player?.deband ? ' · Deband' : ''}
                    </span>
                  </div>
                  {(player?.estimatedFps !== undefined || player?.droppedFrames !== undefined) && (
                    <div className="flex justify-between gap-2">
                      <span className="text-[#9CA3B2]">Output FPS / Drops</span>
                      <span className="text-[#F4F5F7] tabular">
                        {player?.estimatedFps ? `${player.estimatedFps.toFixed(2)} fps` : '—'} ·{' '}
                        {player?.droppedFrames ?? 0} dropped
                      </span>
                    </div>
                  )}
                  <div className="flex justify-between gap-2">
                    <span className="text-[#9CA3B2]">Colorspace Hint</span>
                    <span className="text-[#F4F5F7]">{player?.colorspaceHint ? 'Enabled' : 'Off'}</span>
                  </div>
                  <div className="pt-2 border-t border-white/10">
                    <button
                      type="button"
                      onClick={sendReport}
                      disabled={reportState !== 'idle'}
                      className="w-full px-3 py-2 rounded-[10px] bg-white/10 hover:bg-white/15 text-[#F4F5F7] font-medium flex items-center justify-center gap-2 disabled:hover:bg-white/10"
                    >
                      {reportState === 'sent' ? <Check className="w-3.5 h-3.5" /> : <Send className="w-3.5 h-3.5" />}
                      {reportState === 'sent'
                        ? 'Report sent'
                        : reportState === 'sending'
                          ? 'Sending…'
                          : 'Send a playback report'}
                    </button>
                    <div className="mt-1.5 text-[11px] text-[#9CA3B2]">
                      Something look wrong? This sends what the player noted about this video to your own server.
                    </div>
                  </div>
                </div>
              )}
            </div>
          </div>

          {/* Bottom Floating Dock */}
          <div id="player-bottom-dock" className="relative flex flex-col items-center gap-3">
            {/* Active Skip Segment Button */}
            {player?.activeSegment && (
              <div className="w-full max-w-[820px] flex justify-end">
                <button
                  type="button"
                  onClick={() => ipc.playerSkipSegment()}
                  className="liquid-glass-strong px-4 py-2 rounded-full text-xs font-semibold text-[#F4F5F7] flex items-center gap-1.5 hover:bg-white/15"
                >
                  <span>Skip {player.activeSegment.type ?? 'Intro'}</span>
                  <ChevronRight className="w-4 h-4" />
                </button>
              </div>
            )}

            {/* Popover Sheets */}
            {popover && popover !== 'info' && (
              <div id="player-popovers" className="w-full max-w-[820px] flex justify-end">
                <div
                  ref={popoverScrollRef}
                  className="w-[340px] max-h-[360px] overflow-y-auto hf-scroll rounded-[18px] liquid-glass-strong p-4 space-y-4 text-xs">
                  {popover === 'tracks' && (
                    <div className="space-y-4">
                      <div>
                        <div className="font-semibold text-[#F4F5F7] mb-1.5">Audio Tracks</div>
                        <div className="space-y-1">
                          {(player?.audioTracks ?? []).map((a) => (
                            <button
                              key={a.id}
                              type="button"
                              onClick={() => ipc.playerSetAudioTrack(a.id)}
                              className={`w-full px-3 py-1.5 rounded-[9px] text-left ${
                                player?.selectedAudioId === a.id
                                  ? 'bg-white/15 text-[#F4F5F7] font-semibold'
                                  : 'text-[#9CA3B2] hover:bg-white/5'
                              }`}
                            >
                              {a.title}
                            </button>
                          ))}
                        </div>
                      </div>

                      <div>
                        <div className="font-semibold text-[#F4F5F7] mb-1.5">Subtitles</div>
                        <div className="space-y-1">
                          <button
                            type="button"
                            onClick={() => ipc.playerSetSubtitleTrack(null)}
                            className={`w-full px-3 py-1.5 rounded-[9px] text-left ${
                              player?.selectedSubId == null
                                ? 'bg-white/15 text-[#F4F5F7] font-semibold'
                                : 'text-[#9CA3B2] hover:bg-white/5'
                            }`}
                          >
                            Off
                          </button>
                          {(player?.subTracks ?? []).map((s) => (
                            <button
                              key={s.id}
                              type="button"
                              onClick={() => ipc.playerSetSubtitleTrack(s.id)}
                              className={`w-full px-3 py-1.5 rounded-[9px] text-left ${
                                player?.selectedSubId === s.id
                                  ? 'bg-white/15 text-[#F4F5F7] font-semibold'
                                  : 'text-[#9CA3B2] hover:bg-white/5'
                              }`}
                            >
                              {s.title}
                            </button>
                          ))}
                        </div>
                      </div>

                      {player?.itemId && (
                        <div className="pt-2 border-t border-white/10 space-y-2">
                          <div className="font-semibold text-[#F4F5F7]">Download Subtitles</div>
                          <div className="flex gap-1.5">
                            <input
                              type="text"
                              value={remoteSubLang}
                              onChange={(e) => setRemoteSubLang(e.target.value)}
                              className="w-16 rounded-[8px] bg-white/10 px-2 py-1 text-xs text-[#F4F5F7]"
                              placeholder="eng"
                            />
                            <button
                              type="button"
                              onClick={async () => {
                                if (!player.itemId) return;
                                const list = await ipc.searchRemoteSubtitles(player.itemId, remoteSubLang);
                                setRemoteSubs(list);
                              }}
                              className="glass-control px-3 py-1 rounded-[8px] text-xs font-medium"
                            >
                              Search Server
                            </button>
                          </div>
                          {remoteSubs.slice(0, 5).map((rs) => (
                            <button
                              key={rs.id}
                              type="button"
                              onClick={async () => {
                                if (!player.itemId) return;
                                await ipc.downloadRemoteSubtitle(player.itemId, rs.id);
                                pushNotice('Subtitles', `Downloaded ${rs.name ?? 'subtitle'}`);
                              }}
                              className="w-full text-left px-2.5 py-1.5 rounded-[8px] bg-white/5 hover:bg-white/10 truncate"
                            >
                              {rs.name ?? rs.id}
                            </button>
                          ))}
                        </div>
                      )}
                    </div>
                  )}

                  {popover === 'speed' && (
                    <div className="space-y-2">
                      <div className="font-semibold text-[#F4F5F7]">Playback Speed</div>
                      <div className="grid grid-cols-4 gap-1.5">
                        {[0.5, 0.75, 1, 1.25, 1.5, 1.75, 2].map((r) => (
                          <button
                            key={r}
                            type="button"
                            onClick={() => ipc.playerSetRate(r)}
                            className={`py-1.5 rounded-[8px] tabular ${
                              player?.rate === r
                                ? 'bg-white text-[#090A0D] font-bold'
                                : 'bg-white/10 text-[#F4F5F7]'
                            }`}
                          >
                            {r}x
                          </button>
                        ))}
                      </div>
                    </div>
                  )}

                  {popover === 'quality' && (
                    <div className="space-y-2">
                      <div className="font-semibold text-[#F4F5F7]">Quality</div>
                      <div className="space-y-1" role="menu" aria-label="Quality">
                        {QUALITY_CHOICES.map((q) => {
                          const selected = (player?.qualityMaxBitrate ?? null) === q.bitrate;
                          return (
                            <button
                              key={q.label}
                              type="button"
                              role="menuitemradio"
                              aria-checked={selected}
                              onClick={() => pickQuality(q.bitrate)}
                              className={`w-full px-3 py-1.5 rounded-[9px] text-left flex items-center justify-between ${
                                selected
                                  ? 'bg-white/15 text-[#F4F5F7] font-semibold'
                                  : 'text-[#9CA3B2] hover:bg-white/5'
                              }`}
                            >
                              <span>{q.label}</span>
                              {selected && <Check className="w-3.5 h-3.5" />}
                            </button>
                          );
                        })}
                      </div>
                    </div>
                  )}

                  {popover === 'aspect' && (
                    <div className="space-y-3">
                      <div className="font-semibold text-[#F4F5F7]">Aspect & Framing</div>
                      <div className="flex flex-wrap gap-1.5">
                        {['fit', 'fill', '16:9', '4:3', '2.39:1'].map((m) => (
                          <button
                            key={m}
                            type="button"
                            onClick={() => ipc.playerSetAspect(m)}
                            className={`px-3 py-1.5 rounded-[8px] ${
                              player?.aspectMode === m
                                ? 'bg-white text-[#090A0D] font-semibold'
                                : 'bg-white/10 text-[#F4F5F7]'
                            }`}
                          >
                            {m}
                          </button>
                        ))}
                      </div>
                      <div className="space-y-1">
                        <div className="flex justify-between text-[#9CA3B2]">
                          <span>Zoom</span>
                          <span className="tabular">{(player?.videoZoom ?? 0).toFixed(2)}</span>
                        </div>
                        <input
                          type="range"
                          aria-label="Zoom"
                          min={-0.3}
                          max={0.5}
                          step={0.05}
                          value={player?.videoZoom ?? 0}
                          onChange={(e) => ipc.playerSetZoom(Number(e.target.value))}
                          className="w-full"
                        />
                      </div>
                      <label className="flex items-center justify-between pt-1 cursor-pointer">
                        <div>
                          <div className="text-[#F4F5F7]">Lock Window to Content Aspect Ratio</div>
                          <div className="text-[11px] text-[#9CA3B2] tabular">
                            {player?.videoAspect
                              ? `Detected ${player.videoAspect.toFixed(2)}:1`
                              : 'Auto-fit windowed frame'}
                          </div>
                        </div>
                        <input
                          type="checkbox"
                          aria-label="Lock Window to Content Aspect Ratio"
                          checked={aspectLocked}
                          onChange={async (e) => {
                            const next = e.target.checked;
                            setAspectLocked(next);
                            try { localStorage.setItem('huefin.aspectLock', String(next)); } catch { /* ignore */ }
                            await ipc.windowSetAspectLock(next).catch(() => {});
                          }}
                        />
                      </label>
                      <label className="flex items-center justify-between pt-1 cursor-pointer">
                        <span>Deinterlace</span>
                        <input
                          type="checkbox"
                          checked={Boolean(player?.deinterlace)}
                          onChange={() => ipc.playerToggleDeinterlace()}
                        />
                      </label>
                    </div>
                  )}

                  {popover === 'audio' && (
                    <div className="space-y-3">
                      <div className="font-semibold text-[#F4F5F7]">Audio, Sync & Subtitles</div>
                      <label className="flex items-center justify-between cursor-pointer">
                        <span>Night Mode (Dialogue Boost)</span>
                        <input
                          type="checkbox"
                          checked={Boolean(player?.nightMode)}
                          onChange={() => ipc.playerToggleNightMode()}
                        />
                      </label>
                      <label className="flex items-center justify-between cursor-pointer">
                        <span>HDMI Bitstream Passthrough</span>
                        <input
                          type="checkbox"
                          checked={Boolean(player?.passthrough)}
                          onChange={() => ipc.playerTogglePassthrough()}
                        />
                      </label>
                      <div>
                        <div className="flex justify-between text-[#9CA3B2]">
                          <span>Audio Delay</span>
                          <span className="tabular">{player?.audioDelayMs ?? 0} ms</span>
                        </div>
                        <input
                          type="range"
                          aria-label="Audio Delay"
                          min={-2000}
                          max={2000}
                          step={50}
                          value={player?.audioDelayMs ?? 0}
                          onChange={(e) => ipc.playerSetAudioDelay(Number(e.target.value))}
                          className="w-full"
                        />
                      </div>
                      <div>
                        <div className="flex justify-between text-[#9CA3B2]">
                          <span>Subtitle Delay</span>
                          <span className="tabular">{player?.subDelayMs ?? 0} ms</span>
                        </div>
                        <input
                          type="range"
                          aria-label="Subtitle Delay"
                          min={-5000}
                          max={5000}
                          step={100}
                          value={player?.subDelayMs ?? 0}
                          onChange={(e) => ipc.playerSetSubDelay(Number(e.target.value))}
                          className="w-full"
                        />
                      </div>
                      <div className="pt-2 border-t border-white/10 space-y-2.5">
                        <div className="font-semibold text-[#F4F5F7]">Subtitle Size</div>
                        <div className="flex gap-1.5">
                          {(['small', 'medium', 'large', 'huge'] as const).map((sz) => (
                            <button
                              key={sz}
                              type="button"
                              onClick={() => {
                                const next = { ...subStyle, size: sz };
                                setSubStyle(next);
                                ipc.saveSubtitleStyle(next);
                              }}
                              className={`px-2.5 py-1 rounded-[7px] capitalize ${
                                subStyle.size === sz
                                  ? 'bg-white text-[#090A0D] font-semibold'
                                  : 'bg-white/10 text-[#F4F5F7]'
                              }`}
                            >
                              {sz}
                            </button>
                          ))}
                        </div>

                        <div className="font-semibold text-[#F4F5F7]">Subtitle Color</div>
                        <div className="flex gap-1.5">
                          {(
                            [
                              ['white', 'White'],
                              ['yellow', 'Yellow'],
                              ['cyan', 'Cyan'],
                            ] as const
                          ).map(([col, label]) => (
                            <button
                              key={col}
                              type="button"
                              onClick={() => {
                                const next = { ...subStyle, color: col };
                                setSubStyle(next);
                                ipc.saveSubtitleStyle(next);
                              }}
                              className={`px-2.5 py-1 rounded-[7px] ${
                                subStyle.color === col
                                  ? 'bg-white text-[#090A0D] font-semibold'
                                  : 'bg-white/10 text-[#F4F5F7]'
                              }`}
                            >
                              {label}
                            </button>
                          ))}
                        </div>

                        <div className="font-semibold text-[#F4F5F7]">Subtitle Background</div>
                        <div className="flex gap-1.5">
                          {(
                            [
                              ['none', 'None'],
                              ['shadow', 'Shadow'],
                              ['box', 'Box'],
                            ] as const
                          ).map(([bg, label]) => (
                            <button
                              key={bg}
                              type="button"
                              onClick={() => {
                                const next = { ...subStyle, background: bg };
                                setSubStyle(next);
                                ipc.saveSubtitleStyle(next);
                              }}
                              className={`px-2.5 py-1 rounded-[7px] ${
                                subStyle.background === bg
                                  ? 'bg-white text-[#090A0D] font-semibold'
                                  : 'bg-white/10 text-[#F4F5F7]'
                              }`}
                            >
                              {label}
                            </button>
                          ))}
                        </div>

                        <div className="font-semibold text-[#F4F5F7]">Subtitle Position</div>
                        <div className="flex gap-1.5">
                          {(
                            [
                              ['bottom', 'Bottom'],
                              ['raised', 'Raised'],
                            ] as const
                          ).map(([posVal, label]) => (
                            <button
                              key={posVal}
                              type="button"
                              onClick={() => {
                                const next = { ...subStyle, position: posVal };
                                setSubStyle(next);
                                ipc.saveSubtitleStyle(next);
                              }}
                              className={`px-2.5 py-1 rounded-[7px] ${
                                subStyle.position === posVal
                                  ? 'bg-white text-[#090A0D] font-semibold'
                                  : 'bg-white/10 text-[#F4F5F7]'
                              }`}
                            >
                              {label}
                            </button>
                          ))}
                        </div>
                      </div>
                    </div>
                  )}

                  {popover === 'episodes' && (
                    <div className="space-y-2">
                      <div className="font-semibold text-[#F4F5F7]">
                        {details?.seriesName ?? 'Episodes'}
                        {seasons.length <= 1 && details?.parentIndexNumber != null
                          ? ` · Season ${details.parentIndexNumber}`
                          : ''}
                      </div>
                      {seasons.length > 1 && (
                        <div className="flex flex-wrap gap-1.5" role="tablist" aria-label="Seasons">
                          {seasons.map((sn) => {
                            const selected = sn.id === viewSeasonId;
                            const playing = sn.id === details?.seasonId;
                            return (
                              <button
                                key={sn.id}
                                type="button"
                                role="tab"
                                aria-selected={selected}
                                onClick={() => setViewSeasonId(sn.id)}
                                className={`px-2.5 py-1 rounded-[7px] ${
                                  selected
                                    ? 'bg-white text-[#090A0D] font-semibold'
                                    : 'bg-white/10 text-[#F4F5F7] hover:bg-white/20'
                                }`}
                                title={playing ? `${sn.name ?? 'Season'} (playing)` : sn.name}
                              >
                                {sn.name ?? (sn.indexNumber != null ? `Season ${sn.indexNumber}` : 'Season')}
                                {playing && !selected ? ' •' : ''}
                              </button>
                            );
                          })}
                        </div>
                      )}
                      {viewSeasonEpisodes === undefined && <div className="text-[#9CA3B2]">Loading episodes…</div>}
                      {viewSeasonEpisodes?.length === 0 && <div className="text-[#9CA3B2]">No episodes in this season.</div>}
                      {(viewSeasonEpisodes ?? []).map((ep) => {
                        const current = ep.id === player?.itemId;
                        return (
                          <button
                            key={ep.id}
                            ref={current ? currentEpisodeRef : undefined}
                            type="button"
                            disabled={current}
                            aria-current={current ? 'true' : undefined}
                            onClick={() => {
                              setPopover(null);
                              playItem(ep);
                            }}
                            className={`w-full flex gap-3 items-center text-left p-1.5 rounded-[10px] ${
                              current ? 'bg-white/20' : 'hover:bg-white/10'
                            }`}
                          >
                            <img
                              src={huefinBackdropUrl(baseUrl, ep, 240)}
                              alt=""
                              className="w-[88px] h-[50px] rounded-[6px] object-cover bg-white/10 shrink-0"
                            />
                            <div className="min-w-0">
                              <div className="text-[#F4F5F7] font-semibold truncate">
                                {ep.indexNumber != null ? `${ep.indexNumber}. ` : ''}
                                {ep.name}
                              </div>
                              <div className="text-[#9CA3B2]">
                                {current ? 'Playing now' : runtimeLabel(ep.runTimeTicks)}
                                {!current && ep.userData?.played ? ' · Watched' : ''}
                              </div>
                            </div>
                          </button>
                        );
                      })}
                    </div>
                  )}

                  {popover === 'chapters' && (
                    <div className="space-y-2">
                      <div className="font-semibold text-[#F4F5F7]">Chapters</div>
                      {chapterList.map((ch, i) => {
                        const current = i === currentChapterIdx;
                        return (
                          <button
                            key={`${ch.name ?? 'ch'}-${ch.idx}`}
                            type="button"
                            aria-current={current ? 'true' : undefined}
                            onClick={() => {
                              setPopover(null);
                              ipc.playerSeek(ch.secs);
                            }}
                            className={`w-full flex gap-3 items-center text-left p-1.5 rounded-[10px] ${
                              current ? 'bg-white/20' : 'hover:bg-white/10'
                            }`}
                          >
                            {player?.itemId && !trickplayFailed && (
                              <img
                                src={huefinTrickplayUrl(player.itemId, ch.secs * 1000)}
                                alt=""
                                onError={() => setTrickplayFailed(true)}
                                className="w-[88px] h-[50px] rounded-[6px] object-cover bg-white/10 shrink-0"
                              />
                            )}
                            <div className="min-w-0">
                              <div className="text-[#F4F5F7] font-semibold truncate">
                                {ch.name || `Chapter ${i + 1}`}
                              </div>
                              <div className="text-[#9CA3B2] tabular">
                                {formatClock(ch.secs)}
                                {current ? ' · Playing now' : ''}
                              </div>
                            </div>
                          </button>
                        );
                      })}
                    </div>
                  )}

                  {popover === 'sleep' && (
                    <div className="space-y-2">
                      <div className="font-semibold text-[#F4F5F7]">Sleep Timer</div>
                      <div className="grid grid-cols-3 gap-1.5">
                        {[
                          [null, 'Off'],
                          [15, '15 min'],
                          [30, '30 min'],
                          [45, '45 min'],
                          [60, '60 min'],
                          [90, '90 min'],
                        ].map(([m, lbl]) => (
                          <button
                            key={String(lbl)}
                            type="button"
                            onClick={() => ipc.playerSetSleepTimer(m as number | null)}
                            className="py-1.5 rounded-[8px] bg-white/10 hover:bg-white/20 text-[#F4F5F7]"
                          >
                            {lbl}
                          </button>
                        ))}
                      </div>
                    </div>
                  )}
                </div>
              </div>
            )}

            {/* Main Liquid Glass Control Pill */}
            <div className="relative w-full max-w-[820px] rounded-[24px] liquid-glass-strong px-5 py-3.5 space-y-2.5">
              {/* Interactive Pointer-Capture Scrub Bar with Chapter Ticks & Trickplay Hover */}
              {!player?.isLive && (
                <div
                  role="slider"
                  aria-label="Seek timeline"
                  aria-valuemin={0}
                  aria-valuemax={Math.round(dur)}
                  aria-valuenow={Math.round(pos)}
                  tabIndex={0}
                  className="relative py-2 cursor-pointer group"
                  onPointerDown={(e) => {
                    if (dur <= 0) return;
                    scrubbingRef.current = true;
                    tickClickRef.current = { x: e.clientX, moved: false };
                    e.currentTarget.setPointerCapture?.(e.pointerId);
                    const rect = e.currentTarget.getBoundingClientRect();
                    const p = rect.width > 0 ? Math.max(0, Math.min(1, (e.clientX - rect.left) / rect.width)) : 0;
                    const targetSecs = p * dur;
                    setScrubSecs(targetSecs);
                    setHoverTime({ pct: p * 100, secs: targetSecs });
                  }}
                  onPointerMove={(e) => {
                    if (dur <= 0) return;
                    const rect = e.currentTarget.getBoundingClientRect();
                    const p = rect.width > 0 ? Math.max(0, Math.min(1, (e.clientX - rect.left) / rect.width)) : 0;
                    const targetSecs = p * dur;
                    if (tickClickRef.current && Math.abs(e.clientX - tickClickRef.current.x) > 3) {
                      tickClickRef.current.moved = true;
                    }
                    const snap = scrubbingRef.current ? null : chapterNear(e.clientX, rect);
                    setHoverTime(
                      snap != null ? { pct: (snap / dur) * 100, secs: snap } : { pct: p * 100, secs: targetSecs },
                    );
                    if (scrubbingRef.current) {
                      setScrubSecs(targetSecs);
                    }
                  }}
                  onPointerUp={(e) => {
                    if (!scrubbingRef.current) return;
                    scrubbingRef.current = false;
                    e.currentTarget.releasePointerCapture?.(e.pointerId);
                    if (dur > 0) {
                      const rect = e.currentTarget.getBoundingClientRect();
                      const p = rect.width > 0 ? Math.max(0, Math.min(1, (e.clientX - rect.left) / rect.width)) : 0;
                      const snap = tickClickRef.current && !tickClickRef.current.moved ? chapterNear(e.clientX, rect) : null;
                      ipc.playerSeek(snap ?? p * dur);
                    }
                    tickClickRef.current = null;
                    setScrubSecs(null);
                  }}
                  onPointerCancel={() => {
                    scrubbingRef.current = false;
                    tickClickRef.current = null;
                    setScrubSecs(null);
                  }}
                  onPointerLeave={() => {
                    if (!scrubbingRef.current) setHoverTime(null);
                  }}
                >
                  {hoverTime && player?.itemId && (
                    <div
                      className="absolute bottom-7 -translate-x-1/2 flex flex-col items-center gap-1 pointer-events-none"
                      style={{ left: `${hoverTime.pct}%` }}
                    >
                      {!trickplayFailed && (
                        <img
                          src={huefinTrickplayUrl(player.itemId, hoverTime.secs * 1000)}
                          alt=""
                          onError={() => setTrickplayFailed(true)}
                          className="w-40 aspect-video rounded-[8px] border border-white/40 bg-black object-cover shadow-xl"
                        />
                      )}
                      <div className="px-2.5 py-0.5 rounded-full bg-black/85 text-[11px] font-bold text-[#F4F5F7] tabular whitespace-nowrap">
                        {formatClock(hoverTime.secs)}
                        {hoverChapter ? ` · ${hoverChapter}` : ''}
                      </div>
                    </div>
                  )}

                  <div className="w-full h-1.5 rounded-full bg-white/20 relative group-hover:h-2 transition-all">
                    <div
                      className="absolute inset-y-0 left-0 bg-white/25 rounded-full"
                      style={{ width: `${bufPct}%` }}
                    />
                    <div
                      className="absolute inset-y-0 left-0 rounded-full"
                      style={{ width: `${pct}%`, background: 'var(--hf-accent)' }}
                    />
                    {dur > 0 &&
                      (player?.chapters ?? []).map((ch, idx) => {
                        const cSecs = (ch.startPositionTicks ?? 0) / 10_000_000;
                        if (cSecs <= 1 || cSecs >= dur) return null;
                        const cpct = (cSecs / dur) * 100;
                        return (
                          <span
                            key={`${ch.name ?? 'ch'}-${idx}`}
                            title={ch.name ?? ''}
                            className="absolute top-0 bottom-0 w-[2px] bg-black/75 pointer-events-none"
                            style={{ left: `${cpct}%` }}
                          />
                        );
                      })}
                    <span
                      className="absolute top-1/2 -translate-x-1/2 -translate-y-1/2 w-3.5 h-3.5 rounded-full bg-white shadow opacity-0 group-hover:opacity-100 transition-opacity pointer-events-none"
                      style={{ left: `${pct}%` }}
                    />
                  </div>
                </div>
              )}

              <div className="grid grid-cols-[1fr_auto_1fr] items-center gap-3">
                {/* Left: Mute, Volume, Timestamps */}
                <div className="flex items-center gap-2 min-w-0">
                  <button
                    type="button"
                    onClick={() => ipc.playerToggleMute()}
                    className="w-8 h-8 rounded-full hover:bg-white/10 text-[#F4F5F7] flex items-center justify-center"
                    aria-label="Mute"
                  >
                    {player?.muted ? <VolumeX className="w-4 h-4" /> : <Volume2 className="w-4 h-4" />}
                  </button>
                  <input
                    type="range"
                    aria-label="Volume"
                    min={0}
                    max={100}
                    value={player?.volume ?? 100}
                    onChange={(e) => ipc.playerSetVolume(Number(e.target.value))}
                    className="w-20"
                  />
                  <span className="text-xs text-[#9CA3B2] tabular truncate">
                    {player?.isLive ? 'LIVE' : `${formatClock(pos)} / ${formatClock(dur)}`}
                  </span>
                </div>

                {/* Center Transport */}
                <div className="flex items-center gap-2">
                  {player?.isEpisode && (
                    <button
                      type="button"
                      onClick={() => ipc.playerPlayPreviousEpisode()}
                      className="w-9 h-9 rounded-full hover:bg-white/10 text-[#F4F5F7] flex items-center justify-center"
                      aria-label={player?.hasPrevious ? 'Previous episode' : 'Back to the start'}
                      title={player?.hasPrevious ? 'Previous episode (or back to the start)' : 'Back to the start'}
                    >
                      <SkipBack className="w-4 h-4" />
                    </button>
                  )}
                  {!player?.isLive && (
                    <button
                      type="button"
                      onClick={() => ipc.playerSkipRelative(-skipBack)}
                      className="w-9 h-9 rounded-full hover:bg-white/10 text-[#F4F5F7] flex items-center justify-center"
                      aria-label={`Skip back ${skipBack} seconds`}
                      title={`Skip back ${skipBack}s`}
                    >
                      <RotateCcw className="w-4 h-4" />
                    </button>
                  )}
                  <button
                    type="button"
                    onClick={() => ipc.playerTogglePause()}
                    className="w-11 h-11 rounded-full bg-[#F4F5F7] text-[#090A0D] flex items-center justify-center shadow-lg hover:scale-105 transition-transform"
                    aria-label={player?.isPaused ? 'Play' : 'Pause'}
                  >
                    {player?.isPaused ? (
                      <Play className="w-5 h-5 fill-current ml-0.5" />
                    ) : (
                      <Pause className="w-5 h-5" />
                    )}
                  </button>
                  {!player?.isLive && (
                    <button
                      type="button"
                      onClick={() => ipc.playerSkipRelative(skipForward)}
                      className="w-9 h-9 rounded-full hover:bg-white/10 text-[#F4F5F7] flex items-center justify-center"
                      aria-label={`Skip forward ${skipForward} seconds`}
                      title={`Skip forward ${skipForward}s`}
                    >
                      <RotateCw className="w-4 h-4" />
                    </button>
                  )}
                  {player?.isEpisode && (
                    <button
                      type="button"
                      onClick={() => ipc.playerPlayNextEpisode()}
                      disabled={!player?.upNextItem}
                      className="w-9 h-9 rounded-full hover:bg-white/10 text-[#F4F5F7] flex items-center justify-center disabled:opacity-30"
                      aria-label="Next episode"
                      title="Next episode"
                    >
                      <SkipForward className="w-4 h-4" />
                    </button>
                  )}
                  {player?.isEpisode && (
                    <button
                      type="button"
                      onClick={openEpisodes}
                      className={`w-9 h-9 rounded-full flex items-center justify-center ${
                        popover === 'episodes' ? 'bg-white/20 text-[#F4F5F7]' : 'text-[#F4F5F7] hover:bg-white/10'
                      }`}
                      aria-label="Episodes"
                      title="Episodes"
                    >
                      <ListVideo className="w-4 h-4" />
                    </button>
                  )}
                </div>

                {/* Right: Popover Toggles */}
                <div className="flex items-center justify-end gap-1">
                  {showChapters && (
                    <button
                      type="button"
                      onClick={() => setPopover(popover === 'chapters' ? null : 'chapters')}
                      className={`w-8 h-8 rounded-full flex items-center justify-center ${
                        popover === 'chapters' ? 'bg-white/20 text-[#F4F5F7]' : 'text-[#9CA3B2] hover:text-[#F4F5F7] hover:bg-white/10'
                      }`}
                      title="Chapters"
                      aria-label="Chapters"
                    >
                      <ListOrdered className="w-4 h-4" />
                    </button>
                  )}
                  <button
                    type="button"
                    onClick={() => setPopover(popover === 'tracks' ? null : 'tracks')}
                    className={`w-8 h-8 rounded-full flex items-center justify-center ${
                      popover === 'tracks' ? 'bg-white/20 text-[#F4F5F7]' : 'text-[#9CA3B2] hover:text-[#F4F5F7] hover:bg-white/10'
                    }`}
                    title="Audio & Subtitles"
                    aria-label="Audio & Subtitles"
                  >
                    <Captions className="w-4 h-4" />
                  </button>
                  <button
                    type="button"
                    onClick={() => setPopover(popover === 'audio' ? null : 'audio')}
                    className={`w-8 h-8 rounded-full flex items-center justify-center ${
                      popover === 'audio' ? 'bg-white/20 text-[#F4F5F7]' : 'text-[#9CA3B2] hover:text-[#F4F5F7] hover:bg-white/10'
                    }`}
                    title="Night Mode, Passthrough & Sync"
                    aria-label="Audio & Sync"
                  >
                    <Moon className="w-4 h-4" />
                  </button>
                  <button
                    type="button"
                    onClick={() => setPopover(popover === 'speed' ? null : 'speed')}
                    className={`w-8 h-8 rounded-full flex items-center justify-center ${
                      popover === 'speed' ? 'bg-white/20 text-[#F4F5F7]' : 'text-[#9CA3B2] hover:text-[#F4F5F7] hover:bg-white/10'
                    }`}
                    title="Playback Speed"
                    aria-label="Playback Speed"
                  >
                    <Gauge className="w-4 h-4" />
                  </button>
                  <button
                    type="button"
                    onClick={() => setPopover(popover === 'quality' ? null : 'quality')}
                    className={`w-8 h-8 rounded-full flex items-center justify-center ${
                      popover === 'quality' || player?.qualityMaxBitrate
                        ? 'bg-white/20 text-[#F4F5F7]'
                        : 'text-[#9CA3B2] hover:text-[#F4F5F7] hover:bg-white/10'
                    }`}
                    title="Quality"
                    aria-label="Quality"
                  >
                    <MonitorCog className="w-4 h-4" />
                  </button>
                  <button
                    type="button"
                    onClick={() => setPopover(popover === 'aspect' ? null : 'aspect')}
                    className={`w-8 h-8 rounded-full flex items-center justify-center ${
                      popover === 'aspect' ? 'bg-white/20 text-[#F4F5F7]' : 'text-[#9CA3B2] hover:text-[#F4F5F7] hover:bg-white/10'
                    }`}
                    title="Aspect Ratio & Zoom"
                    aria-label="Aspect Ratio & Zoom"
                  >
                    <Sliders className="w-4 h-4" />
                  </button>
                  <button
                    type="button"
                    onClick={() => setPopover(popover === 'sleep' ? null : 'sleep')}
                    className={`w-8 h-8 rounded-full flex items-center justify-center ${
                      popover === 'sleep' || player?.sleepRemainingSecs
                        ? 'bg-white/20 text-[#F4F5F7]'
                        : 'text-[#9CA3B2] hover:text-[#F4F5F7] hover:bg-white/10'
                    }`}
                    title="Sleep Timer"
                    aria-label="Sleep Timer"
                  >
                    <Timer className="w-4 h-4" />
                  </button>
                </div>
              </div>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
