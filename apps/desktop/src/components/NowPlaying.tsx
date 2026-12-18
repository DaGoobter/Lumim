import { useEffect, useMemo, useRef, useState } from 'react';
import {
  ChevronDown,
  Disc3,
  GripVertical,
  Heart,
  ListMusic,
  Maximize2,
  Minimize2,
  Pause,
  Play,
  Repeat,
  Repeat1,
  Shuffle,
  SkipBack,
  SkipForward,
  Trash2,
  Volume2,
  X,
} from 'lucide-react';
import { huefinCacheImageUrl, ipc } from '../ipc/bridge';
import type { AudioSnapshot, BaseItem } from '../ipc/types';
import { useAppStore } from '../state/useAppStore';
import { SeekBar } from './SeekBar';

/** Album art for a song (its own picture, else its album's). */
export function songArt(baseUrl: string, item: BaseItem, width: number): string {
  if (item.imageTags?.Primary) return huefinCacheImageUrl(baseUrl, item.id, 'Primary', width, item.imageTags.Primary);
  return huefinCacheImageUrl(baseUrl, item.albumId ?? item.id, 'Primary', width);
}

const minutes = (ticks?: number) => {
  if (!ticks) return '';
  const s = Math.round(ticks / 10_000_000);
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
};

/** Scrolls only `container` (never the page around it) so `el` sits at the top or in the middle. */
function scrollWithin(container: HTMLElement | null, el: HTMLElement | null, where: 'start' | 'center') {
  if (!container || !el) return;
  const c = container.getBoundingClientRect();
  const r = el.getBoundingClientRect();
  const offset = r.top - c.top + container.scrollTop;
  const top = where === 'center' ? offset - container.clientHeight / 2 + r.height / 2 : offset - 8;
  container.scrollTo({ top: Math.max(0, top), behavior: 'smooth' });
}

/** After a queue change: pick up the new queue straight away (the engine's own update follows). */
async function refresh() {
  try {
    useAppStore.setState({ audio: await ipc.audioSnapshot() });
  } catch {
    /* the next engine update brings it */
  }
}

/** The whole queue in one scrolling list: what played, what's playing, what's next. Click to jump, drag to reorder. */
export function QueuePanel({ audio, onClose }: { audio: AudioSnapshot; onClose?: () => void }) {
  const { session } = useAppStore();
  const baseUrl = session?.activeUrl ?? '';
  const [dragFrom, setDragFrom] = useState<number | null>(null);
  const [dropAt, setDropAt] = useState<number | null>(null);
  const [showHistory, setShowHistory] = useState(false);
  const currentRef = useRef<HTMLDivElement>(null);
  const listRef = useRef<HTMLDivElement>(null);
  const cur = audio.currentIndex;
  const upNext = audio.queue.length - cur - 1;

  useEffect(() => {
    scrollWithin(listRef.current, currentRef.current, 'start');
  }, [cur, showHistory]);

  const move = async (from: number, to: number) => {
    if (from === to) return;
    await ipc.audioMoveItem(from, to).catch(() => {});
    refresh();
  };

  const row = (item: BaseItem, i: number) => {
    const isCurrent = i === cur;
    const past = i < cur;
    return (
      <div
        key={`${item.id}-${i}`}
        ref={isCurrent ? currentRef : undefined}
        draggable={!isCurrent}
        onDragStart={(e) => {
          setDragFrom(i);
          e.dataTransfer.effectAllowed = 'move';
          e.dataTransfer.setData('text/plain', String(i));
        }}
        onDragOver={(e) => {
          if (dragFrom == null) return;
          e.preventDefault();
          setDropAt(i);
        }}
        onDragEnd={() => {
          setDragFrom(null);
          setDropAt(null);
        }}
        onDrop={(e) => {
          e.preventDefault();
          if (dragFrom != null) move(dragFrom, i);
          setDragFrom(null);
          setDropAt(null);
        }}
        onDoubleClick={() => !isCurrent && ipc.audioPlayIndex(i).then(refresh).catch(() => {})}
        className={`group relative flex items-center gap-3 px-2 py-1.5 rounded-[12px] ${
          isCurrent ? 'bg-white/[0.12]' : 'hover:bg-white/[0.07]'
        } ${past ? 'opacity-50' : ''} ${dragFrom === i ? 'opacity-30' : ''}`}
      >
        {dropAt === i && dragFrom != null && dragFrom !== i && (
          <div
            className={`absolute left-2 right-2 h-0.5 rounded-full ${dragFrom < i ? 'bottom-0' : 'top-0'}`}
            style={{ background: 'var(--hf-accent)' }}
          />
        )}
        <span className={`w-4 flex justify-center text-[#7C8496] ${isCurrent ? 'invisible' : 'cursor-grab'}`} aria-hidden>
          <GripVertical className="w-3.5 h-3.5 opacity-0 group-hover:opacity-100" />
        </span>
        <button
          type="button"
          onClick={() => !isCurrent && ipc.audioPlayIndex(i).then(refresh).catch(() => {})}
          className="flex items-center gap-3 min-w-0 flex-1 text-left"
          title={isCurrent ? 'Playing now' : 'Play from here'}
        >
          <div className="relative w-10 h-10 rounded-[8px] overflow-hidden bg-[#12141A] shrink-0">
            <img src={songArt(baseUrl, item, 120)} alt="" className="w-full h-full object-cover" loading="lazy" />
            {isCurrent && (
              <div className="absolute inset-0 bg-black/45 flex items-center justify-center">
                {audio.isPaused ? (
                  <Pause className="w-3.5 h-3.5 text-white" />
                ) : (
                  <span className="flex items-end gap-[2px] h-3.5" aria-label="Playing">
                    {[0, 1, 2].map((k) => (
                      <span key={k} className="w-[3px] bg-white rounded-sm hf-eq-bar" style={{ animationDelay: `${k * 0.15}s` }} />
                    ))}
                  </span>
                )}
              </div>
            )}
            {!isCurrent && (
              <div className="absolute inset-0 bg-black/45 hidden group-hover:flex items-center justify-center">
                <Play className="w-3.5 h-3.5 text-white fill-current" />
              </div>
            )}
          </div>
          <div className="min-w-0 flex-1">
            <div className={`text-sm truncate ${isCurrent ? 'font-bold' : 'font-medium'} text-[#F4F5F7]`}
              style={isCurrent ? { color: 'var(--hf-accent)' } : undefined}>
              {item.name}
            </div>
            <div className="text-xs text-[#9CA3B2] truncate">{item.artists?.join(', ') ?? item.albumArtist ?? ''}</div>
          </div>
        </button>
        <span className="text-[11px] text-[#7C8496] tabular group-hover:hidden">{minutes(item.runTimeTicks)}</span>
        {!isCurrent && (
          <div className="hidden group-hover:flex items-center gap-0.5">
            {i > cur + 1 && (
              <button
                type="button"
                onClick={() => move(i, cur + 1)}
                className="px-2 h-7 rounded-full text-[11px] text-[#9CA3B2] hover:text-[#F4F5F7] hover:bg-white/10"
                title="Play this next"
              >
                Next
              </button>
            )}
            <button
              type="button"
              onClick={() => ipc.audioRemoveAt(i).then(refresh).catch(() => {})}
              className="w-7 h-7 rounded-full flex items-center justify-center text-[#9CA3B2] hover:text-[#F4F5F7] hover:bg-white/10"
              aria-label={`Remove ${item.name ?? 'song'} from the queue`}
              title="Remove from queue"
            >
              <X className="w-3.5 h-3.5" />
            </button>
          </div>
        )}
      </div>
    );
  };

  const history = audio.queue.slice(0, cur);
  return (
    <div className="h-full flex flex-col min-h-0">
      <div className="flex items-center justify-between px-2 pb-3">
        <div>
          <div className="text-base font-bold text-[#F4F5F7]">Queue</div>
          <div className="text-[11px] text-[#9CA3B2]">
            {audio.stationName ? `Playing from ${audio.stationName} · ` : ''}
            {upNext} {upNext === 1 ? 'song' : 'songs'} up next
          </div>
        </div>
        <div className="flex items-center gap-1">
          {upNext > 0 && (
            <button
              type="button"
              onClick={() => ipc.audioClearUpcoming().then(refresh).catch(() => {})}
              className="glass-control px-3 h-8 rounded-full text-xs text-[#F4F5F7] flex items-center gap-1.5"
              title={audio.stationName ? 'Clear what is coming up (the station stops adding songs)' : 'Clear what is coming up'}
            >
              <Trash2 className="w-3.5 h-3.5" /> Clear
            </button>
          )}
          {onClose && (
            <button
              type="button"
              onClick={onClose}
              className="w-8 h-8 rounded-full flex items-center justify-center text-[#9CA3B2] hover:text-[#F4F5F7] hover:bg-white/10"
              aria-label="Close the queue"
            >
              <X className="w-4 h-4" />
            </button>
          )}
        </div>
      </div>
      <div ref={listRef} className="flex-1 min-h-0 overflow-y-auto hf-scroll pr-1 space-y-0.5">
        {history.length > 0 && (
          <button
            type="button"
            onClick={() => setShowHistory((v) => !v)}
            className="w-full text-left px-2 py-1.5 text-[11px] font-semibold uppercase tracking-wider text-[#7C8496] hover:text-[#F4F5F7]"
          >
            {showHistory ? 'Hide' : 'Show'} previously played ({history.length})
          </button>
        )}
        {showHistory && history.map((it, i) => row(it, i))}
        <div className="px-2 pt-1 pb-1 text-[11px] font-semibold uppercase tracking-wider text-[#7C8496]">Now playing</div>
        {audio.queue[cur] && row(audio.queue[cur], cur)}
        {upNext > 0 && (
          <div className="px-2 pt-3 pb-1 text-[11px] font-semibold uppercase tracking-wider text-[#7C8496]">Up next</div>
        )}
        {audio.queue.slice(cur + 1).map((it, k) => row(it, cur + 1 + k))}
        {upNext === 0 && (
          <div className="px-2 py-6 text-xs text-[#7C8496]">
            Nothing up next. Use ••• → Play next or Add to queue on any song, album or playlist.
          </div>
        )}
      </div>
    </div>
  );
}

/** Synced lyrics that follow the song (the current line is bright and centred); click a line to jump there. */
function Lyrics({ audio, size }: { audio: AudioSnapshot; size: 'small' | 'normal' | 'big' }) {
  const activeRef = useRef<HTMLButtonElement>(null);
  const boxRef = useRef<HTMLDivElement>(null);
  const synced = audio.lyrics.some((l) => l.start != null && l.start > 0);
  const active = useMemo(() => {
    if (!synced) return -1;
    const posTicks = audio.positionSecs * 10_000_000;
    let best = -1;
    audio.lyrics.forEach((l, i) => {
      if ((l.start ?? 0) <= posTicks) best = i;
    });
    return best;
  }, [audio.lyrics, audio.positionSecs, synced]);
  useEffect(() => {
    scrollWithin(boxRef.current, activeRef.current, 'center');
  }, [active]);

  if (audio.lyrics.length === 0) return null;
  return (
    <div ref={boxRef} className="h-full overflow-y-auto hf-scroll hf-fade-y pr-4 py-[30vh] space-y-4">
      {audio.lyrics.map((l, i) => (
        <button
          key={i}
          ref={i === active ? activeRef : undefined}
          type="button"
          disabled={!synced || l.start == null}
          onClick={() => l.start != null && ipc.audioSeek(l.start / 10_000_000).catch(() => {})}
          className={`block text-left font-bold leading-snug transition-all duration-300 ${
            size === 'big' ? 'text-4xl' : size === 'small' ? 'text-lg' : 'text-2xl'
          } ${
            !synced
              ? 'text-[#F4F5F7]/85 cursor-default'
              : i === active
                ? 'text-[#F4F5F7] scale-[1.02] origin-left'
                : 'text-[#F4F5F7]/35 hover:text-[#F4F5F7]/70'
          }`}
        >
          {l.text || '♪'}
        </button>
      ))}
    </div>
  );
}

/** The full-window player: artwork, song, controls, lyrics, queue, and full screen. */
export function NowPlayingScreen() {
  const { audio, session, queueOpen, setQueueOpen, closeNowPlaying, openMusicDetail } = useAppStore();
  const baseUrl = session?.activeUrl ?? '';
  const [fullscreen, setFullscreen] = useState(false);
  const enteredFullscreen = useRef(false);
  const [favorite, setFavorite] = useState<Record<string, boolean>>({});
  const item = audio?.currentItem;

  useEffect(() => {
    ipc.windowIsFullscreen().then(setFullscreen).catch(() => {});
    return () => {
      // Leaving Now Playing leaves the full screen it went into.
      if (enteredFullscreen.current) ipc.windowSetFullscreen(false).catch(() => {});
    };
  }, []);

  const toggleFullscreen = async () => {
    const next = !fullscreen;
    setFullscreen(next);
    enteredFullscreen.current = next;
    await ipc.windowSetFullscreen(next).catch(() => {});
  };

  // Keys: Space play/pause, ← → 10 s, F full screen, Q queue, Esc out of full screen, then close.
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const t = e.target as HTMLElement | null;
      if (t && (t.tagName === 'INPUT' || t.tagName === 'TEXTAREA')) return;
      if (e.ctrlKey || e.metaKey || e.altKey) return;
      const a = useAppStore.getState().audio;
      if (e.key === ' ') { e.preventDefault(); ipc.audioTogglePause().catch(() => {}); }
      else if (e.key === 'ArrowRight' && a) { e.preventDefault(); ipc.audioSeek(Math.min(a.durationSecs, a.positionSecs + 10)).catch(() => {}); }
      else if (e.key === 'ArrowLeft' && a) { e.preventDefault(); ipc.audioSeek(Math.max(0, a.positionSecs - 10)).catch(() => {}); }
      else if (e.key === 'f' || e.key === 'F') { e.preventDefault(); toggleFullscreen(); }
      else if (e.key === 'q' || e.key === 'Q') { e.preventDefault(); setQueueOpen(!useAppStore.getState().queueOpen); }
      else if (e.key === 'Escape') {
        e.preventDefault();
        if (fullscreen) toggleFullscreen();
        else closeNowPlaying();
      }
    };
    window.addEventListener('keydown', onKey, true);
    return () => window.removeEventListener('keydown', onKey, true);
  }); // re-bound each render so it sees the current full-screen state

  // Music stopped: nothing to show.
  useEffect(() => {
    if (audio && !audio.active) closeNowPlaying();
  }, [audio?.active]); // eslint-disable-line react-hooks/exhaustive-deps

  if (!audio || !item) return null;
  const art = songArt(baseUrl, item, 1200);
  const isFav = favorite[item.id] ?? item.userData?.isFavorite ?? false;
  const artistItem = item.artistItems?.[0];
  const hasLyrics = audio.lyrics.length > 0;
  const RepeatIcon = audio.repeatMode === 'one' ? Repeat1 : Repeat;
  const big = fullscreen;

  return (
    <div className="fixed inset-0 z-40 bg-[#07080B] text-[#F4F5F7] flex flex-col overflow-hidden hf-nowplaying" role="dialog" aria-label="Now Playing">
      {/* The album's colours, blurred, behind everything */}
      <img src={art} alt="" aria-hidden className="absolute inset-0 w-full h-full object-cover scale-125 blur-[90px] opacity-60 saturate-150 pointer-events-none" />
      <div className="absolute inset-0 bg-gradient-to-b from-black/30 via-black/45 to-black/75 pointer-events-none" />

      {/* Top bar */}
      <div className="relative z-10 flex items-center justify-between px-6 pt-5" data-tauri-drag-region>
        <button type="button" onClick={closeNowPlaying}
          className="w-10 h-10 rounded-full bg-white/10 hover:bg-white/20 flex items-center justify-center" aria-label="Close Now Playing" title="Close (Esc)">
          <ChevronDown className="w-5 h-5" />
        </button>
        <div className="text-center min-w-0 px-4" data-tauri-drag-region>
          <div className="text-[11px] font-semibold uppercase tracking-[0.18em] text-white/55">
            {audio.djSpeaking ? 'Huefin DJ' : audio.stationName ? 'Playing from' : 'Now playing'}
          </div>
          <div className="text-sm font-semibold truncate">{audio.stationName ?? item.album ?? ''}</div>
        </div>
        <div className="flex items-center gap-2">
          <button type="button" onClick={() => setQueueOpen(!queueOpen)}
            className={`w-10 h-10 rounded-full flex items-center justify-center ${queueOpen ? 'bg-white text-black' : 'bg-white/10 hover:bg-white/20'}`}
            aria-label="Queue" aria-pressed={queueOpen} title="Queue (Q)">
            <ListMusic className="w-[18px] h-[18px]" />
          </button>
          <button type="button" onClick={toggleFullscreen}
            className="w-10 h-10 rounded-full bg-white/10 hover:bg-white/20 flex items-center justify-center"
            aria-label={fullscreen ? 'Exit full screen' : 'Full screen'} title={fullscreen ? 'Exit full screen (F)' : 'Full screen (F)'}>
            {fullscreen ? <Minimize2 className="w-[18px] h-[18px]" /> : <Maximize2 className="w-[18px] h-[18px]" />}
          </button>
        </div>
      </div>

      {/* Body: artwork and controls; lyrics on the right; the queue slides in on the far right */}
      <div className="relative z-10 flex-1 min-h-0 flex gap-10 px-[5vw] pb-8 pt-4">
        <div className={`flex flex-col justify-center min-w-0 ${hasLyrics || queueOpen ? 'w-[46%] max-w-[620px]' : 'flex-1 items-center'}`}>
          <div className={`${hasLyrics || queueOpen ? 'w-full' : 'w-[min(56vh,560px)]'} max-w-[min(56vh,560px)]`}>
            <div className={`aspect-square rounded-[22px] overflow-hidden bg-[#12141A] shadow-[0_30px_80px_rgba(0,0,0,.55)] transition-transform duration-500 ${audio.isPaused ? 'scale-[0.94]' : 'scale-100'}`}>
              <img src={art} alt={item.album ?? item.name ?? ''} className="w-full h-full object-cover" />
            </div>
            <div className="mt-7 flex items-start justify-between gap-4">
              <div className="min-w-0">
                <div className={`${big ? 'text-3xl' : 'text-2xl'} font-extrabold truncate`}>{item.name}</div>
                <div className="mt-1 text-base text-white/70 truncate">
                  {artistItem ? (
                    <button type="button" className="hover:underline" onClick={() => openMusicDetail({ kind: 'artist', id: artistItem.id })}>
                      {item.artists?.join(', ') ?? artistItem.name}
                    </button>
                  ) : (
                    item.albumArtist ?? item.artists?.join(', ') ?? ''
                  )}
                  {item.album && item.albumId && (
                    <>
                      <span className="text-white/40"> · </span>
                      <button type="button" className="hover:underline" onClick={() => openMusicDetail({ kind: 'album', id: item.albumId! })}>
                        {item.album}
                      </button>
                    </>
                  )}
                </div>
                {(audio.connectionNote || audio.playingQuality) && (
                  <div className="mt-2 text-xs font-semibold text-white/65">
                    {audio.connectionNote ?? `${audio.playingQuality} · ${audio.playingSaved ? 'saved on this computer' : 'streaming'}`}
                  </div>
                )}
                {audio.djSpeaking && (
                  <div className="mt-2 inline-flex items-center gap-1.5 text-xs font-semibold" style={{ color: 'var(--hf-accent)' }}>
                    <Disc3 className="w-3.5 h-3.5 animate-spin" /> The DJ is talking
                  </div>
                )}
              </div>
              <button type="button"
                onClick={async () => {
                  const next = !isFav;
                  setFavorite((f) => ({ ...f, [item.id]: next }));
                  await ipc.setFavorite(item.id, next).catch(() => setFavorite((f) => ({ ...f, [item.id]: !next })));
                }}
                className="w-10 h-10 rounded-full hover:bg-white/10 flex items-center justify-center shrink-0"
                aria-label={isFav ? 'Remove from favourites' : 'Add to favourites'} aria-pressed={isFav}>
                <Heart className={`w-5 h-5 ${isFav ? 'fill-current' : ''}`} style={isFav ? { color: 'var(--hf-accent)' } : undefined} />
              </button>
            </div>
            <div className="mt-4">
              <SeekBar position={audio.positionSecs} duration={audio.durationSecs} />
            </div>
            <div className="mt-4 flex items-center justify-between">
              <button type="button" onClick={() => ipc.audioSetShuffle(!audio.shuffle).then(refresh)}
                className={`w-10 h-10 rounded-full flex items-center justify-center ${audio.shuffle ? '' : 'text-white/60 hover:text-white'}`}
                style={audio.shuffle ? { color: 'var(--hf-accent)' } : undefined}
                aria-label="Shuffle" aria-pressed={audio.shuffle}>
                <Shuffle className="w-5 h-5" />
              </button>
              <button type="button" onClick={() => ipc.audioPrevious()} className="w-12 h-12 rounded-full hover:bg-white/10 flex items-center justify-center" aria-label="Previous">
                <SkipBack className="w-7 h-7 fill-current" />
              </button>
              <button type="button" onClick={() => ipc.audioTogglePause()}
                className="w-[68px] h-[68px] rounded-full bg-white text-black flex items-center justify-center hover:scale-105 transition-transform shadow-xl"
                aria-label={audio.isPaused ? 'Play' : 'Pause'}>
                {audio.isPaused ? <Play className="w-8 h-8 fill-current ml-1" /> : <Pause className="w-8 h-8 fill-current" />}
              </button>
              <button type="button" onClick={() => ipc.audioNext()} className="w-12 h-12 rounded-full hover:bg-white/10 flex items-center justify-center" aria-label="Next">
                <SkipForward className="w-7 h-7 fill-current" />
              </button>
              <button type="button" onClick={() => ipc.audioCycleRepeat().then(refresh)}
                className={`w-10 h-10 rounded-full flex items-center justify-center ${audio.repeatMode !== 'off' ? '' : 'text-white/60 hover:text-white'}`}
                style={audio.repeatMode !== 'off' ? { color: 'var(--hf-accent)' } : undefined}
                aria-label={`Repeat: ${audio.repeatMode}`}>
                <RepeatIcon className="w-5 h-5" />
              </button>
            </div>
            <div className="mt-4 flex items-center gap-3 text-white/60">
              <Volume2 className="w-4 h-4" />
              <input type="range" min={0} max={100} value={audio.volume} aria-label="Volume"
                onChange={(e) => ipc.audioSetVolume(Number(e.target.value))} className="flex-1" />
            </div>
          </div>
        </div>

        {hasLyrics && (
          <div className="flex-1 min-w-0 relative">
            <Lyrics audio={audio} size={queueOpen ? 'small' : big ? 'big' : 'normal'} />
          </div>
        )}
        {!hasLyrics && !queueOpen && audio.queue.length > audio.currentIndex + 1 && (
          <div className="flex-1 min-w-0 max-w-[460px] flex flex-col justify-center">
            <div className="text-[11px] font-semibold uppercase tracking-[0.18em] text-white/55 mb-3">Up next</div>
            {audio.queue.slice(audio.currentIndex + 1, audio.currentIndex + 6).map((it, k) => (
              <button key={`${it.id}-${k}`} type="button"
                onClick={() => ipc.audioPlayIndex(audio.currentIndex + 1 + k).then(refresh)}
                className="flex items-center gap-3 py-2 px-2 rounded-[12px] hover:bg-white/10 text-left">
                <img src={songArt(baseUrl, it, 120)} alt="" className="w-11 h-11 rounded-[8px] object-cover bg-[#12141A]" />
                <div className="min-w-0">
                  <div className="text-sm font-semibold truncate">{it.name}</div>
                  <div className="text-xs text-white/60 truncate">{it.artists?.join(', ') ?? it.albumArtist ?? ''}</div>
                </div>
              </button>
            ))}
            <button type="button" onClick={() => setQueueOpen(true)} className="mt-3 self-start text-xs font-semibold text-white/70 hover:text-white">
              See the whole queue →
            </button>
          </div>
        )}

        {queueOpen && (
          <div className="w-[400px] shrink-0 rounded-[24px] bg-black/35 backdrop-blur-xl border border-white/10 p-3 min-h-0">
            <QueuePanel audio={audio} onClose={() => setQueueOpen(false)} />
          </div>
        )}
      </div>
    </div>
  );
}
