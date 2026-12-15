import { Disc3, ListMusic, Pause, Play, SkipForward, X } from 'lucide-react';
import { huefinCacheImageUrl, ipc } from '../ipc/bridge';
import { useAppStore } from '../state/useAppStore';

export function MiniPlayer() {
  const { audio, session, view, nowPlayingOpen, openNowPlaying } = useAppStore();
  if (!audio?.active || !audio.currentItem || view === 'player' || nowPlayingOpen) {
    return null;
  }

  const item = audio.currentItem;
  const baseUrl = session?.activeUrl ?? '';
  const thumb = huefinCacheImageUrl(baseUrl, item.albumId ?? item.id, 'Primary', 160, item.imageTags?.Primary);

  return (
    <div className="fixed bottom-4 right-5 z-30 rounded-full liquid-glass-strong pl-2 pr-3 py-1.5 flex items-center gap-3 max-w-[360px] shadow-2xl">
      <button
        type="button"
        onClick={() => openNowPlaying({ queue: false })}
        className="flex items-center gap-2.5 min-w-0 text-left"
        title="Open Now Playing"
      >
        <img
          src={thumb}
          alt={item.name ?? 'Track'}
          className="w-9 h-9 rounded-full object-cover bg-[#12141A] shrink-0"
        />
        <div className="min-w-0">
          <div className="text-xs font-semibold text-[#F4F5F7] truncate">{item.name}</div>
          <div className="text-[11px] text-[#9CA3B2] truncate flex items-center gap-1">
            {audio.djSpeaking && <Disc3 className="w-3 h-3 animate-spin" style={{ color: 'var(--hf-accent)' }} />}
            <span>{audio.stationName ?? item.albumArtist ?? item.artists?.[0] ?? 'Music'}</span>
          </div>
        </div>
      </button>

      <div className="flex items-center gap-1 shrink-0">
        <button
          type="button"
          onClick={() => ipc.audioTogglePause()}
          className="w-8 h-8 rounded-full bg-[#F4F5F7] text-[#090A0D] flex items-center justify-center hover:scale-105"
          aria-label={audio.isPaused ? 'Resume music' : 'Pause music'}
        >
          {audio.isPaused ? <Play className="w-3.5 h-3.5 fill-current ml-0.5" /> : <Pause className="w-3.5 h-3.5" />}
        </button>
        <button
          type="button"
          onClick={() => ipc.audioNext()}
          className="w-7 h-7 rounded-full hover:bg-white/10 text-[#F4F5F7] flex items-center justify-center"
          aria-label="Next track"
        >
          <SkipForward className="w-3.5 h-3.5" />
        </button>
        <button
          type="button"
          onClick={() => openNowPlaying({ queue: true })}
          className="w-7 h-7 rounded-full hover:bg-white/10 text-[#F4F5F7] flex items-center justify-center"
          aria-label="Queue"
          title="Queue"
        >
          <ListMusic className="w-3.5 h-3.5" />
        </button>
        <button
          type="button"
          onClick={() => ipc.audioStop()}
          className="w-7 h-7 rounded-full hover:bg-white/10 text-[#9CA3B2] flex items-center justify-center"
          aria-label="Stop music"
        >
          <X className="w-3.5 h-3.5" />
        </button>
      </div>
    </div>
  );
}

export function NoticeBanner() {
  const { notices, dismissNotice, nowPlayingOpen } = useAppStore();
  if (notices.length === 0) return null;

  // Over Now Playing they sit at the bottom, clear of its buttons and the queue's header.
  return (
    <div className={`fixed ${nowPlayingOpen ? 'bottom-6 left-1/2 -translate-x-1/2' : 'top-4 right-5'} z-50 flex flex-col gap-2 w-[320px] pointer-events-none`}>
      {notices.map((n) => (
        <div
          key={n.id}
          role="status"
          className="pointer-events-auto rounded-[16px] liquid-glass-strong px-4 py-3 flex items-start justify-between gap-3"
        >
          <div className="min-w-0">
            <div className="text-xs font-semibold text-[#F4F5F7]">{n.title}</div>
            <div className="text-xs text-[#9CA3B2] mt-0.5">{n.message}</div>
          </div>
          <button
            type="button"
            onClick={() => dismissNotice(n.id)}
            className="text-[#9CA3B2] hover:text-[#F4F5F7] shrink-0"
            aria-label="Dismiss notification"
          >
            <X className="w-3.5 h-3.5" />
          </button>
        </div>
      ))}
    </div>
  );
}
