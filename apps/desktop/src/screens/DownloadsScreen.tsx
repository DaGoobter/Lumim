import { useEffect, useState } from 'react';
import { Pause, Play, RefreshCw, RotateCcw, Sparkles, Trash2 } from 'lucide-react';
import { huefinCacheImageUrl, ipc } from '../ipc/bridge';
import type { DownloadRecord, SmartRule } from '../ipc/types';
import { useAppStore } from '../state/useAppStore';

function formatBytes(bytes?: number): string {
  if (!bytes || bytes <= 0) return '';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  let v = bytes;
  let i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  return `${v.toFixed(1)} ${units[i]}`;
}

export function DownloadsScreen() {
  const { appearance, session, playItem, pushNotice } = useAppStore();
  const [records, setRecords] = useState<DownloadRecord[]>([]);
  const [rules, setRules] = useState<SmartRule[]>([]);

  const load = async () => {
    const [recs, rls] = await Promise.all([ipc.listDownloads(), ipc.listSmartRules()]);
    setRecords(recs);
    setRules(rls);
  };

  useEffect(() => {
    load();
    const t = setInterval(() => load().catch(() => {}), 2500);
    return () => clearInterval(t);
  }, []);

  const topPad = appearance.navMode === 'topbar' ? 'pt-[78px]' : 'pt-7';
  const baseUrl = session?.activeUrl ?? '';

  return (
    <div className={`h-full overflow-y-auto hf-scroll ${topPad} pb-14 hf-page-pad space-y-8`}>
      <div className="flex flex-wrap items-center justify-between gap-4">
        <div>
          <h1 className="text-2xl font-bold text-[#F4F5F7]">Downloads</h1>
          <p className="text-xs text-[#9CA3B2] mt-0.5">
            Resumable full-quality offline files & smart episode retention
          </p>
        </div>
        <button
          type="button"
          onClick={async () => {
            await ipc.syncOfflineProgress();
            await load();
            pushNotice('Downloads', 'Synced offline watch progress to Jellyfin.');
          }}
          className="glass-control px-4 py-2 rounded-full text-xs font-semibold text-[#F4F5F7] flex items-center gap-1.5"
        >
          <RefreshCw className="w-3.5 h-3.5" />
          <span>Sync Offline Progress</span>
        </button>
      </div>

      {/* Smart Rules */}
      {rules.length > 0 && (
        <section className="space-y-3">
          <div className="flex items-center gap-1.5 text-xs font-semibold uppercase tracking-wider text-[#7C8496]">
            <Sparkles className="w-3.5 h-3.5" style={{ color: 'var(--hf-accent)' }} />
            <span>Smart Series Rules</span>
          </div>
          <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-3">
            {rules.map((r) => (
              <div
                key={r.seriesId}
                className="rounded-[14px] bg-[#12141A] border border-white/[0.08] px-4 py-3 flex items-center justify-between gap-3"
              >
                <div>
                  <div className="text-sm font-semibold text-[#F4F5F7]">{r.name}</div>
                  <div className="text-xs text-[#9CA3B2]">Keep next {r.count} unwatched episodes</div>
                </div>
                <button
                  type="button"
                  onClick={async () => {
                    await ipc.setSmartRule(r.seriesId, r.name, 0);
                    await load();
                  }}
                  className="text-xs text-[#9CA3B2] hover:text-rose-400"
                  aria-label={`Remove smart rule for ${r.name}`}
                >
                  <Trash2 className="w-4 h-4" />
                </button>
              </div>
            ))}
          </div>
        </section>
      )}

      {/* Download Queue & Library */}
      {records.length === 0 ? (
        <div className="rounded-[18px] bg-[#12141A] border border-white/[0.08] py-16 text-center space-y-2">
          <div className="text-sm font-semibold text-[#F4F5F7]">No offline downloads yet</div>
          <div className="text-xs text-[#9CA3B2]">
            Open any movie, show, or book and click Download to keep a full-quality local copy.
          </div>
        </div>
      ) : (
        <div className="rounded-[18px] bg-[#12141A] border border-white/[0.08] divide-y divide-white/[0.06]">
          {records.map((rec) => {
            const thumb = huefinCacheImageUrl(
              baseUrl,
              rec.item.id,
              'Primary',
              180,
              rec.item.imageTags?.Primary,
            );
            return (
              <div key={rec.itemId} className="p-4 flex items-center justify-between gap-4">
                <div className="flex items-center gap-3.5 min-w-0 flex-1">
                  <img
                    src={thumb}
                    alt={rec.item.name ?? ''}
                    className="w-12 h-16 rounded-[8px] object-cover bg-black/40 shrink-0"
                  />
                  <div className="min-w-0 flex-1 space-y-1">
                    <div className="text-sm font-semibold text-[#F4F5F7] truncate">
                      {rec.item.seriesName ? `${rec.item.seriesName} · ${rec.item.name}` : rec.item.name}
                    </div>
                    <div className="text-xs text-[#9CA3B2] flex items-center gap-2 tabular">
                      <span className="capitalize">{rec.state}</span>
                      {rec.sizeBytes && <span>· {formatBytes(rec.sizeBytes)}</span>}
                      {rec.needsSync && <span className="text-amber-300">· Pending Sync</span>}
                    </div>
                    {rec.state === 'downloading' && (
                      <div className="w-full max-w-xs h-1.5 rounded-full bg-white/15 overflow-hidden">
                        <div
                          className="h-full rounded-full"
                          style={{
                            width: `${Math.round(rec.progress * 100)}%`,
                            background: 'var(--hf-accent)',
                          }}
                        />
                      </div>
                    )}
                    {rec.errorText && <div className="text-xs text-rose-400">{rec.errorText}</div>}
                  </div>
                </div>

                <div className="flex items-center gap-2 shrink-0">
                  {rec.state === 'completed' && (
                    <button
                      type="button"
                      onClick={() => playItem(rec.item)}
                      className="px-3.5 py-1.5 rounded-full bg-[#F4F5F7] text-[#090A0D] text-xs font-semibold flex items-center gap-1"
                    >
                      <Play className="w-3.5 h-3.5 fill-current" />
                      <span>Play</span>
                    </button>
                  )}
                  {(rec.state === 'downloading' || rec.state === 'queued') && (
                    <button
                      type="button"
                      onClick={async () => {
                        await ipc.pauseDownload(rec.itemId);
                        await load();
                      }}
                      className="glass-control w-8 h-8 rounded-full flex items-center justify-center"
                      aria-label="Pause download"
                    >
                      <Pause className="w-3.5 h-3.5" />
                    </button>
                  )}
                  {rec.state === 'paused' && (
                    <button
                      type="button"
                      onClick={async () => {
                        await ipc.resumeDownload(rec.itemId);
                        await load();
                      }}
                      className="glass-control w-8 h-8 rounded-full flex items-center justify-center"
                      aria-label="Resume download"
                    >
                      <Play className="w-3.5 h-3.5" />
                    </button>
                  )}
                  {rec.state === 'failed' && (
                    <button
                      type="button"
                      onClick={async () => {
                        await ipc.retryDownload(rec.itemId);
                        await load();
                      }}
                      className="glass-control w-8 h-8 rounded-full flex items-center justify-center"
                      aria-label="Retry download"
                    >
                      <RotateCcw className="w-3.5 h-3.5" />
                    </button>
                  )}
                  <button
                    type="button"
                    onClick={async () => {
                      await ipc.removeDownload(rec.itemId);
                      await load();
                    }}
                    className="glass-control w-8 h-8 rounded-full flex items-center justify-center hover:text-rose-400"
                    aria-label="Delete download"
                  >
                    <Trash2 className="w-3.5 h-3.5" />
                  </button>
                </div>
              </div>
            );
          })}
        </div>
      )}
    </div>
  );
}
