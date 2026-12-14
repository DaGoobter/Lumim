import { useState } from 'react';
import { ipc } from '../ipc/bridge';

const clock = (s: number) => {
  const t = Math.max(0, Math.floor(s));
  const h = Math.floor(t / 3600);
  const m = Math.floor((t % 3600) / 60);
  const sec = String(t % 60).padStart(2, '0');
  return h > 0 ? `${h}:${String(m).padStart(2, '0')}:${sec}` : `${m}:${sec}`;
};

/** The music timeline: drag or click anywhere to jump through the song. */
export function SeekBar({ position, duration, compact }: { position: number; duration: number; compact?: boolean }) {
  const [drag, setDrag] = useState<number | null>(null);
  const shown = drag ?? position;
  const pct = duration > 0 ? Math.min(100, (shown / duration) * 100) : 0;
  const commit = () => {
    if (drag != null) ipc.audioSeek(drag).catch(() => {});
    setDrag(null);
  };
  return (
    <div className={`flex items-center gap-2 w-full ${compact ? '' : 'pt-1'}`}>
      {!compact && <span className="text-[11px] text-[#9CA3B2] tabular w-10 text-right">{clock(shown)}</span>}
      <div className="relative flex-1 h-4 flex items-center group">
        <div className="absolute inset-x-0 h-1 rounded-full bg-white/15 overflow-hidden">
          <div className="h-full rounded-full" style={{ width: `${pct}%`, background: 'var(--hf-accent)' }} />
        </div>
        <input
          type="range"
          aria-label="Song position"
          min={0}
          max={Math.max(1, duration)}
          step={0.5}
          value={shown}
          disabled={duration <= 0}
          onChange={(e) => setDrag(Number(e.target.value))}
          onPointerUp={commit}
          onKeyUp={commit}
          className="absolute inset-0 w-full opacity-0 cursor-pointer"
        />
        <div className="absolute w-3 h-3 rounded-full bg-white shadow opacity-0 group-hover:opacity-100 pointer-events-none" style={{ left: `calc(${pct}% - 6px)` }} />
      </div>
      {!compact && <span className="text-[11px] text-[#9CA3B2] tabular w-10">-{clock(Math.max(0, duration - shown))}</span>}
    </div>
  );
}
