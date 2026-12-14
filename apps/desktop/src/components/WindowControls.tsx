import { useEffect, useState } from 'react';
import { Minus, Square, X } from 'lucide-react';
import { ipc } from '../ipc/bridge';

export function WindowControls({ variant = 'chrome' }: { variant?: 'chrome' | 'player' }) {
  const [maximized, setMaximized] = useState(false);

  useEffect(() => {
    let alive = true;
    const sync = () => {
      ipc
        .windowIsMaximized()
        .then((m) => {
          if (alive) setMaximized(Boolean(m));
        })
        .catch(() => {});
    };
    sync();
    window.addEventListener('resize', sync);
    return () => {
      alive = false;
      window.removeEventListener('resize', sync);
    };
  }, []);

  const btnSize = variant === 'player' ? 'w-8 h-8' : 'w-8 h-8';

  return (
    <div
      className={`rounded-full liquid-glass flex items-center gap-0.5 pointer-events-auto select-none shrink-0 ${
        variant === 'player' ? 'h-10 px-1' : 'h-10 px-1'
      }`}
      role="group"
      aria-label="Window controls"
    >
      <button
        type="button"
        onClick={() => ipc.windowMinimize().catch(() => {})}
        className={`${btnSize} rounded-full flex items-center justify-center text-[#9CA3B2] hover:text-[#F4F5F7] hover:bg-white/[0.12] transition-colors`}
        aria-label="Minimize"
        title="Minimize"
      >
        <Minus className="w-3.5 h-3.5" />
      </button>
      <button
        type="button"
        onClick={() => {
          ipc
            .windowToggleMaximize()
            .then((next) => setMaximized(Boolean(next)))
            .catch(() => {});
        }}
        className={`${btnSize} rounded-full flex items-center justify-center text-[#9CA3B2] hover:text-[#F4F5F7] hover:bg-white/[0.12] transition-colors`}
        aria-label={maximized ? 'Restore' : 'Maximize'}
        title={maximized ? 'Restore' : 'Maximize'}
      >
        {maximized ? (
          <svg
            viewBox="0 0 14 14"
            className="w-3 h-3"
            fill="none"
            stroke="currentColor"
            strokeWidth="1.4"
            aria-hidden="true"
          >
            <rect x="2.2" y="4.2" width="7.6" height="7.6" rx="1.2" />
            <path d="M4.5 4.2V2.9A1.2 1.2 0 0 1 5.7 1.7h5.4A1.2 1.2 0 0 1 12.3 2.9v5.4a1.2 1.2 0 0 1-1.2 1.2H9.8" />
          </svg>
        ) : (
          <Square className="w-3 h-3" />
        )}
      </button>
      <button
        type="button"
        onClick={() => ipc.windowClose().catch(() => {})}
        className={`${btnSize} rounded-full flex items-center justify-center text-[#9CA3B2] hover:text-white hover:bg-rose-500/80 transition-colors`}
        aria-label="Close window"
        title="Close"
      >
        <X className="w-3.5 h-3.5" />
      </button>
    </div>
  );
}
