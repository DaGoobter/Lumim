import { useEffect, useRef, useState } from 'react';
import {
  Captions,
  ChevronRight,
  Gauge,
  Maximize2,
  Minimize2,
  Moon,
  Pause,
  Play,
  RotateCcw,
  RotateCw,
  Sliders,
  Timer,
  Volume2,
  VolumeX,
  X,
} from 'lucide-react';
import { huefinTrickplayUrl, ipc, isTauri } from '../ipc/bridge';
import { mockArtworkSvgDataUri } from '../ipc/mockData';
import type { SubtitleStyleSettings } from '../ipc/types';
import { useAppStore } from '../state/useAppStore';

type PlayerPopover = null | 'info' | 'tracks' | 'speed' | 'aspect' | 'audio' | 'sleep';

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
  const { player, settings, stopVideo, pushNotice } = useAppStore();
  const [hudVisible, setHudVisible] = useState(initialHudVisible);
  const [popover, setPopover] = useState<PlayerPopover>(null);
  const [fullscreen, setFullscreen] = useState(false);
  const [subStyle, setSubStyle] = useState<SubtitleStyleSettings>({
    size: 'medium',
    color: 'white',
    background: 'shadow',
    position: 'bottom',
  });
  const [remoteSubLang, setRemoteSubLang] = useState('eng');
  const [remoteSubs, setRemoteSubs] = useState<Array<{ id: string; name?: string; providerName?: string }>>([]);
  const [hoverTime, setHoverTime] = useState<{ pct: number; secs: number } | null>(null);
  const idleTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(() => {
    document.documentElement.classList.add('video-active');
    ipc.getSubtitleStyle().then(setSubStyle).catch(() => {});
    ipc.windowIsFullscreen().then(setFullscreen).catch(() => {});
    return () => {
      document.documentElement.classList.remove('video-active');
    };
  }, []);

  const resetIdleTimer = () => {
    setHudVisible(true);
    if (idleTimerRef.current) clearTimeout(idleTimerRef.current);
    idleTimerRef.current = setTimeout(() => {
      if (!popover && player && !player.isPaused) {
        setHudVisible(false);
      }
    }, 3500);
  };

  useEffect(() => {
    if (initialHudVisible) resetIdleTimer();
    return () => {
      if (idleTimerRef.current) clearTimeout(idleTimerRef.current);
    };
  }, [popover, player?.isPaused]);

  const pos = player?.positionSecs ?? 0;
  const dur = player?.durationSecs ?? 0;
  const pct = dur > 0 ? Math.min(100, Math.max(0, (pos / dur) * 100)) : 0;
  const bufPct = dur > 0 ? Math.min(100, pct + ((player?.bufferedSecs ?? 15) / dur) * 100) : 0;
  const skipBack = settings?.skipBackSecs ?? 10;
  const skipForward = settings?.skipForwardSecs ?? 10;

  return (
    <div
      id="player-viewport"
      onPointerMove={resetIdleTimer}
      onClick={() => {
        if (!hudVisible) resetIdleTimer();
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
      {player?.upNextItem && player.upNextCountdownSecs !== undefined && (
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

      {/* ZERO-INTERFERENCE IDLE HDR: Unmount entire backdrop-filter HUD when idle */}
      {hudVisible && (
        <div
          id="player-hud-layer"
          className="absolute inset-0 z-20 flex flex-col justify-between p-6"
        >
          {/* Top Floating Chrome */}
          <div className="flex items-start justify-between gap-4">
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
                onClick={async () => {
                  const next = !fullscreen;
                  setFullscreen(next);
                  await ipc.windowSetFullscreen(next);
                }}
                className="w-10 h-10 rounded-full liquid-glass flex items-center justify-center text-[#F4F5F7] hover:bg-white/[0.14]"
                aria-label="Toggle full screen"
              >
                {fullscreen ? <Minimize2 className="w-4 h-4" /> : <Maximize2 className="w-4 h-4" />}
              </button>

              {popover === 'info' && (
                <div className="absolute right-0 top-12 w-80 rounded-[18px] liquid-glass-strong p-4 text-xs space-y-2 z-40">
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
                  <div className="flex justify-between gap-2">
                    <span className="text-[#9CA3B2]">Codec / Range</span>
                    <span className="text-[#F4F5F7]">
                      {player?.videoCodec ?? 'hevc'} · {player?.videoRange ?? 'SDR'}
                    </span>
                  </div>
                  <div className="flex justify-between gap-2">
                    <span className="text-[#9CA3B2]">Colorspace Hint</span>
                    <span className="text-[#F4F5F7]">{player?.colorspaceHint ? 'Enabled' : 'Off'}</span>
                  </div>
                </div>
              )}
            </div>
          </div>

          {/* Bottom Floating Dock */}
          <div className="relative flex flex-col items-center gap-3">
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
              <div className="w-full max-w-[820px] flex justify-end">
                <div className="w-[340px] max-h-[340px] overflow-y-auto hf-scroll rounded-[18px] liquid-glass-strong p-4 space-y-4 text-xs">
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
                          min={-0.3}
                          max={0.5}
                          step={0.05}
                          value={player?.videoZoom ?? 0}
                          onChange={(e) => ipc.playerSetZoom(Number(e.target.value))}
                          className="w-full"
                        />
                      </div>
                      <label className="flex items-center justify-between pt-1">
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
                      <div className="font-semibold text-[#F4F5F7]">Audio & Sync</div>
                      <label className="flex items-center justify-between">
                        <span>Night Mode (Dialogue Boost)</span>
                        <input
                          type="checkbox"
                          checked={Boolean(player?.nightMode)}
                          onChange={() => ipc.playerToggleNightMode()}
                        />
                      </label>
                      <label className="flex items-center justify-between">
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
                          min={-5000}
                          max={5000}
                          step={100}
                          value={player?.subDelayMs ?? 0}
                          onChange={(e) => ipc.playerSetSubDelay(Number(e.target.value))}
                          className="w-full"
                        />
                      </div>
                      <div className="pt-2 border-t border-white/10 space-y-2">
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
                      </div>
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
              {/* Scrub Bar with Trickplay Hover Bubble */}
              {!player?.isLive && (
                <div
                  className="relative py-2 cursor-pointer group"
                  onPointerMove={(e) => {
                    if (dur <= 0) return;
                    const rect = e.currentTarget.getBoundingClientRect();
                    const p = Math.max(0, Math.min(1, (e.clientX - rect.left) / rect.width));
                    setHoverTime({ pct: p * 100, secs: p * dur });
                  }}
                  onPointerLeave={() => setHoverTime(null)}
                  onClick={(e) => {
                    if (dur <= 0) return;
                    const rect = e.currentTarget.getBoundingClientRect();
                    const p = Math.max(0, Math.min(1, (e.clientX - rect.left) / rect.width));
                    ipc.playerSeek(p * dur);
                  }}
                >
                  {hoverTime && player?.itemId && (
                    <div
                      className="absolute bottom-7 -translate-x-1/2 flex flex-col items-center gap-1 pointer-events-none"
                      style={{ left: `${hoverTime.pct}%` }}
                    >
                      <img
                        src={huefinTrickplayUrl(player.itemId, hoverTime.secs * 1000)}
                        alt=""
                        className="w-40 aspect-video rounded-[8px] border border-white/40 bg-black object-cover shadow-xl"
                      />
                      <span className="px-2 py-0.5 rounded-full bg-black/80 text-[11px] font-bold text-[#F4F5F7] tabular">
                        {formatClock(hoverTime.secs)}
                      </span>
                    </div>
                  )}

                  <div className="w-full h-1.5 rounded-full bg-white/20 relative overflow-hidden group-hover:h-2 transition-all">
                    <div
                      className="absolute inset-y-0 left-0 bg-white/25 rounded-full"
                      style={{ width: `${bufPct}%` }}
                    />
                    <div
                      className="absolute inset-y-0 left-0 rounded-full"
                      style={{ width: `${pct}%`, background: 'var(--hf-accent)' }}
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
                </div>

                {/* Right: Popover Toggles */}
                <div className="flex items-center justify-end gap-1">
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
