import { useEffect, useState } from 'react';
import { ipc } from '../ipc/bridge';
import type { MusicSettings } from '../ipc/types';
import { GlassSelect } from './GlassSelect';

/** Music quality and the songs Huefin keeps on this computer so music carries on through bad connections. */
export function MusicStreamingCard() {
  const [m, setM] = useState<MusicSettings | null>(null);
  useEffect(() => {
    ipc.musicSettings().then(setM).catch(() => {});
  }, []);
  if (!m) return null;
  const save = async (next: Partial<MusicSettings>) => setM(await ipc.musicSetSettings({ ...m, ...next }));
  const gb = (bytes: number) => (bytes >= 1e9 ? `${(bytes / 1e9).toFixed(1)} GB` : `${Math.round(bytes / 1e6)} MB`);
  const row = (title: string, sub: string, right: React.ReactNode) => (
    <div className="flex items-center justify-between gap-4 px-4 py-3.5 border-b border-white/[0.07] last:border-b-0">
      <div className="min-w-0">
        <div className="text-sm font-medium text-[#F4F5F7]">{title}</div>
        {sub && <div className="text-xs text-[#9CA3B2] mt-0.5">{sub}</div>}
      </div>
      {right}
    </div>
  );
  return (
    <div className="space-y-2">
      <h2 className="text-sm font-semibold text-[#F4F5F7]">Music</h2>
      <div className="rounded-[16px] bg-[#12141A] border border-white/[0.08]">
        {row(
          'Quality',
          'Automatic: original files at home, 256 kbps away',
          <GlassSelect
            ariaLabel="Music quality"
            value={m.quality}
            onChange={(v) => save({ quality: String(v) })}
            options={[
              { value: 'auto', label: 'Automatic' },
              { value: 'lossless', label: 'Lossless' },
              { value: 'high', label: 'High (256 kbps)' },
              { value: 'normal', label: 'Normal (128 kbps)' },
              { value: 'saver', label: 'Data Saver (64 kbps)' },
            ]}
          />,
        )}
        {row(
          'Save favorites & most played',
          'At home, so they play anywhere later',
          <button
            type="button"
            role="switch"
            aria-checked={m.smartCache}
            aria-label="Save favorites and most played"
            onClick={() => save({ smartCache: !m.smartCache })}
            className={`w-10 h-6 rounded-full p-0.5 transition-colors flex items-center shrink-0 ${m.smartCache ? 'justify-end' : 'justify-start bg-white/15'}`}
            style={m.smartCache ? { background: 'var(--hf-accent)' } : undefined}
          >
            <span className="w-5 h-5 rounded-full bg-[#F4F5F7] shadow" />
          </button>,
        )}
        {row(
          'Space for saved music',
          `${gb(m.usedBytes)} used`,
          <GlassSelect
            ariaLabel="Space for saved music"
            value={m.cacheMb}
            onChange={(v) => save({ cacheMb: Number(v) })}
            options={[500, 1024, 2048, 5120, 10240].map((mb) => ({ value: mb, label: mb < 1024 ? `${mb} MB` : `${mb / 1024} GB` }))}
          />,
        )}
        {row(
          'Saved music',
          'The next few songs always save as you listen',
          <button type="button" onClick={async () => setM(await ipc.musicClearCache())} className="glass-control px-3 py-1.5 rounded-full text-xs text-rose-300">
            Clear
          </button>,
        )}
      </div>
    </div>
  );
}
