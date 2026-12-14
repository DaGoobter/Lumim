import { useEffect, useMemo, useRef, useState } from 'react';
import { Bell, Play, Search } from 'lucide-react';
import { ipc } from '../ipc/bridge';
import type { BaseItem, ProgramInfo } from '../ipc/types';
import { useAppStore } from '../state/useAppStore';

const CHANNEL_COL_W = 188;
const GUIDE_VISIBLE_MINS = 120; // Next 2 hours shown without horizontal scrolling
const GUIDE_TOTAL_MINS = 360; // 6 hours scrollable horizontally

export function LiveTvScreen() {
  const { appearance, playItem, pushNotice } = useAppStore();
  const [channels, setChannels] = useState<BaseItem[]>([]);
  const [guide, setGuide] = useState<Record<string, ProgramInfo[]>>({});
  const [viewMode, setViewMode] = useState<'guide' | 'channels'>('guide');
  const [filterText, setFilterText] = useState('');
  const [reminders, setReminders] = useState<Set<string>>(new Set());
  const [selectedProgram, setSelectedProgram] = useState<{ ch: BaseItem; prog: ProgramInfo } | null>(null);
  const [viewportWidth, setViewportWidth] = useState(1148);
  const guideScrollRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    Promise.all([ipc.getLiveChannels(), ipc.getLiveGuide(6)])
      .then(([chs, g]) => {
        setChannels(chs);
        setGuide(g);
      })
      .catch(() => {});
  }, []);

  useEffect(() => {
    const el = guideScrollRef.current;
    if (!el) return;
    const syncWidth = () => {
      if (el.clientWidth > 0) setViewportWidth(el.clientWidth);
    };
    syncWidth();
    if (typeof ResizeObserver !== 'undefined') {
      const ro = new ResizeObserver(syncWidth);
      ro.observe(el);
      return () => ro.disconnect();
    }
    window.addEventListener('resize', syncWidth);
    return () => window.removeEventListener('resize', syncWidth);
  }, [viewMode, channels.length]);

  // Dynamically scale horizontal pixels/min so the visible guide shows strictly the next 2 hours
  const visibleTimelineWidth = Math.max(480, viewportWidth - CHANNEL_COL_W);
  const pxPerMin = visibleTimelineWidth / GUIDE_VISIBLE_MINS;

  const { startMs, slots, nowPx, totalWidth } = useMemo(() => {
    const now = Date.now();
    const d = new Date(now);
    d.setMinutes(d.getMinutes() < 30 ? 0 : 30, 0, 0);
    const origin = d.getTime();
    const slotList: number[] = [];
    for (let m = 0; m < GUIDE_TOTAL_MINS; m += 30) {
      slotList.push(m);
    }
    const nowOffsetMins = Math.max(0, Math.min(GUIDE_TOTAL_MINS, (now - origin) / 60_000));
    return {
      startMs: origin,
      slots: slotList,
      nowPx: nowOffsetMins * pxPerMin,
      totalWidth: GUIDE_TOTAL_MINS * pxPerMin,
    };
  }, [pxPerMin]);

  const formatSlot = (offsetMins: number) => {
    const dt = new Date(startMs + offsetMins * 60_000);
    return dt.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
  };

  const formatDateIso = (iso?: string) => {
    if (!iso) return '';
    const d = new Date(iso);
    return Number.isNaN(d.getTime()) ? '' : d.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
  };

  const q = filterText.trim().toLowerCase();
  const filteredChannels = channels.filter((ch) => {
    if (!q) return true;
    const chMatch = (ch.name ?? '').toLowerCase().includes(q) || (ch.channelNumber ?? '').includes(q);
    const progMatch = (guide[ch.id] ?? []).some((p) => (p.name ?? '').toLowerCase().includes(q));
    return chMatch || progMatch;
  });

  const topPad = appearance.navMode === 'topbar' ? 'pt-[78px]' : 'pt-7';

  return (
    <div className={`h-full flex flex-col ${topPad} pb-6 hf-page-pad space-y-5 overflow-hidden`}>
      <div className="flex flex-wrap items-center justify-between gap-4 shrink-0">
        <div>
          <h1 className="text-2xl font-bold text-[#F4F5F7]">Live TV</h1>
          <p className="text-xs text-[#9CA3B2] mt-0.5">
            Next 2 hours scaled to fit your window · scroll horizontally for upcoming slots
          </p>
        </div>

        <div className="flex flex-wrap items-center gap-3">
          <div className="relative">
            <Search className="w-3.5 h-3.5 text-[#9CA3B2] absolute left-3 top-1/2 -translate-y-1/2" />
            <input
              type="search"
              value={filterText}
              onChange={(e) => setFilterText(e.target.value)}
              placeholder="Filter guide…"
              className="rounded-full bg-white/[0.06] border border-white/12 pl-8 pr-3 py-1.5 text-xs text-[#F4F5F7] placeholder:text-[#7C8496] focus:outline-none focus:border-white/30 w-44"
            />
          </div>

          <div className="hf-segmented" role="group" aria-label="Live TV layout">
            <button
              type="button"
              onClick={() => setViewMode('guide')}
              aria-pressed={viewMode === 'guide'}
              className="hf-seg-btn"
            >
              TV Guide
            </button>
            <button
              type="button"
              onClick={() => setViewMode('channels')}
              aria-pressed={viewMode === 'channels'}
              className="hf-seg-btn"
            >
              Channels
            </button>
          </div>
        </div>
      </div>

      {viewMode === 'channels' ? (
        <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-4 overflow-y-auto hf-scroll pb-4">
          {filteredChannels.map((ch) => {
            const current = (guide[ch.id] ?? [])[0] ?? ch.currentProgram;
            return (
              <button
                key={ch.id}
                type="button"
                onClick={() => playItem(ch)}
                className="rounded-[16px] bg-[#12141A] border border-white/[0.08] hover:border-white/25 p-4 flex items-center justify-between gap-4 text-left transition-colors"
              >
                <div className="min-w-0">
                  <div className="text-xs font-bold tabular" style={{ color: 'var(--hf-accent)' }}>
                    CH {ch.channelNumber ?? '—'}
                  </div>
                  <div className="text-base font-semibold text-[#F4F5F7] truncate">{ch.name}</div>
                  {current && (
                    <div className="text-xs text-[#9CA3B2] truncate mt-1">{current.name}</div>
                  )}
                </div>
                <span className="w-10 h-10 rounded-full bg-[#F4F5F7] text-[#090A0D] flex items-center justify-center shrink-0">
                  <Play className="w-4 h-4 fill-current ml-0.5" />
                </span>
              </button>
            );
          })}
        </div>
      ) : (
        <section className="rounded-[18px] border border-white/[0.09] bg-[#0D0F14] overflow-hidden min-h-0 flex flex-col">
          {filteredChannels.length === 0 ? (
            <div className="py-16 text-center space-y-2">
              <div className="text-sm font-semibold text-[#F4F5F7]">No Matching Channels</div>
              <button
                type="button"
                onClick={() => setFilterText('')}
                className="glass-control px-4 py-1.5 rounded-full text-xs text-[#F4F5F7]"
              >
                Reset Guide Filter
              </button>
            </div>
          ) : (
            <div
              ref={guideScrollRef}
              data-testid="livetv-guide-scroller"
              data-px-per-min={pxPerMin.toFixed(2)}
              className="w-full overflow-x-auto overflow-y-auto hf-scroll relative"
            >
              <div style={{ width: `${CHANNEL_COL_W + totalWidth}px` }} className="relative">
                {/* Sticky Top Time Ruler */}
                <div className="sticky top-0 z-30 flex bg-[#12141A]/95 backdrop-blur-md border-b border-white/[0.09]">
                  <div
                    style={{ width: `${CHANNEL_COL_W}px` }}
                    className="sticky left-0 z-40 shrink-0 h-12 px-4 flex items-center justify-between bg-[#12141A] border-r border-white/[0.09]"
                  >
                    <span className="text-xs font-semibold uppercase tracking-wider text-[#7C8496]">
                      Channel
                    </span>
                    <span className="text-xs font-semibold tabular" style={{ color: 'var(--hf-accent)' }}>
                      {new Date().toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })}
                    </span>
                  </div>
                  <div className="relative h-12 flex items-end" style={{ width: `${totalWidth}px` }}>
                    {slots.map((m) => (
                      <div
                        key={m}
                        className="h-full shrink-0 border-l border-white/[0.08] px-2.5 pb-1.5 flex items-end text-xs font-medium text-[#9CA3B2] tabular"
                        style={{ width: `${30 * pxPerMin}px` }}
                      >
                        {formatSlot(m)}
                      </div>
                    ))}
                    <div
                      className="absolute top-1 -translate-x-1/2 px-1.5 py-0 rounded-full text-[10px] leading-4 font-bold tabular shadow pointer-events-none"
                      style={{
                        left: `${nowPx}px`,
                        background: 'var(--hf-accent)',
                        color: 'var(--hf-accent-fg)',
                      }}
                    >
                      NOW
                    </div>
                  </div>
                </div>

                {/* Channel Rows + Programs dynamically scaling info by width */}
                <div className="relative divide-y divide-white/[0.06]">
                  <div
                    className="absolute top-0 bottom-0 w-[2px] pointer-events-none z-20"
                    style={{
                      left: `${CHANNEL_COL_W + nowPx}px`,
                      background: 'var(--hf-accent)',
                      boxShadow: '0 0 12px var(--hf-accent)',
                    }}
                  />

                  {filteredChannels.map((ch) => {
                    const progs = guide[ch.id] ?? [];
                    return (
                      <div key={ch.id} className="flex items-stretch h-[92px]">
                        <button
                          type="button"
                          onClick={() => playItem(ch)}
                          style={{ width: `${CHANNEL_COL_W}px` }}
                          className="sticky left-0 z-20 shrink-0 px-3 bg-[#12141A]/95 backdrop-blur-md border-r border-white/[0.09] hover:bg-[#1A1D25] flex items-center gap-2.5 text-left transition-colors"
                          title={`Watch ${ch.name} live`}
                        >
                          <span className="w-10 h-9 rounded-[8px] bg-white/[0.06] border border-white/[0.09] flex items-center justify-center text-xs font-bold text-[#F4F5F7] shrink-0 tabular">
                            {ch.channelNumber ?? 'TV'}
                          </span>
                          <div className="min-w-0 flex-1">
                            <div className="text-xs font-semibold text-[#F4F5F7] truncate">
                              {ch.name}
                            </div>
                            <div className="text-[11px] text-[#7C8496]">Watch Live</div>
                          </div>
                        </button>

                        <div className="relative h-full bg-[#090A0D]" style={{ width: `${totalWidth}px` }}>
                          {slots.map((m) => (
                            <div
                              key={m}
                              className="absolute top-0 bottom-0 border-l border-white/[0.04] pointer-events-none"
                              style={{ left: `${m * pxPerMin}px` }}
                            />
                          ))}

                          {progs.map((p) => {
                            const ps = p.startDate ? new Date(p.startDate).getTime() : startMs;
                            const pe = p.endDate ? new Date(p.endDate).getTime() : ps + 60 * 60_000;
                            const leftMins = Math.max(0, (ps - startMs) / 60_000);
                            const endMins = Math.min(GUIDE_TOTAL_MINS, (pe - startMs) / 60_000);
                            if (endMins <= 0 || leftMins >= GUIDE_TOTAL_MINS) return null;
                            const leftPx = leftMins * pxPerMin + 2;
                            const widthPx = Math.max(58, (endMins - leftMins) * pxPerMin - 4);
                            const nowMs = Date.now();
                            const airing = ps <= nowMs && pe > nowMs;
                            const pct = airing ? Math.min(100, Math.max(0, ((nowMs - ps) / (pe - ps)) * 100)) : 0;
                            const showTimeRange = widthPx >= 115;
                            const showEpisode = widthPx >= 195 && Boolean(p.episodeTitle);
                            const showSynopsis = widthPx >= 310 && Boolean(p.overview);

                            return (
                              <button
                                key={p.id}
                                type="button"
                                onClick={() => setSelectedProgram({ ch, prog: p })}
                                className={`hf-epg-cell absolute top-1.5 bottom-1.5 rounded-[12px] px-3 py-2 text-left flex flex-col justify-between overflow-hidden ${
                                  airing ? 'bg-white/[0.08]' : 'bg-[#12141A]'
                                } border border-white/[0.08]`}
                                style={{ left: `${leftPx}px`, width: `${widthPx}px` }}
                              >
                                <div className="space-y-0.5 min-w-0 w-full">
                                  <div className="flex items-center justify-between gap-1.5 w-full min-w-0">
                                    <span className="text-xs font-semibold text-[#F4F5F7] truncate">
                                      {p.name ?? 'Program'}
                                    </span>
                                    {airing && (
                                      <span
                                        className="px-1.5 rounded text-[10px] font-bold shrink-0"
                                        style={{
                                          background: 'var(--hf-accent)',
                                          color: 'var(--hf-accent-fg)',
                                        }}
                                      >
                                        LIVE
                                      </span>
                                    )}
                                    {!airing && reminders.has(p.id) && (
                                      <Bell className="w-3 h-3 shrink-0" style={{ color: 'var(--hf-accent)' }} />
                                    )}
                                  </div>

                                  {showSynopsis && (
                                    <p className="text-[11px] text-[#B8BFCE] line-clamp-2 leading-snug">
                                      {p.overview}
                                    </p>
                                  )}
                                </div>

                                {showTimeRange && (
                                  <div className="text-[11px] text-[#9CA3B2] truncate tabular w-full pb-0.5">
                                    {formatDateIso(p.startDate)} – {formatDateIso(p.endDate)}
                                    {showEpisode ? ` · ${p.episodeTitle}` : ''}
                                  </div>
                                )}

                                {airing && (
                                  <div className="absolute left-2.5 right-2.5 bottom-1.5 h-[2.5px] rounded-full bg-white/20 overflow-hidden pointer-events-none">
                                    <div
                                      className="h-full rounded-full"
                                      style={{ width: `${pct.toFixed(1)}%`, background: 'var(--hf-accent)' }}
                                    />
                                  </div>
                                )}
                              </button>
                            );
                          })}
                        </div>
                      </div>
                    );
                  })}
                </div>
              </div>
            </div>
          )}
        </section>
      )}

      {/* Selected Program Bottom Info Bar */}
      {selectedProgram && (
        <div className="rounded-[16px] liquid-glass p-4 flex flex-wrap items-center justify-between gap-4 shrink-0">
          <div className="min-w-0 flex-1 space-y-0.5">
            <div className="text-xs font-semibold" style={{ color: 'var(--hf-accent)' }}>
              {selectedProgram.ch.name} · {formatDateIso(selectedProgram.prog.startDate)} –{' '}
              {formatDateIso(selectedProgram.prog.endDate)}
            </div>
            <div className="text-base font-bold text-[#F4F5F7] truncate">
              {selectedProgram.prog.name}
            </div>
            {selectedProgram.prog.episodeTitle && (
              <div className="text-xs text-[#9CA3B2] truncate">
                {selectedProgram.prog.episodeTitle}
              </div>
            )}
            {selectedProgram.prog.overview && (
              <p className="text-xs text-[#B8BFCE] line-clamp-2 pt-0.5">
                {selectedProgram.prog.overview}
              </p>
            )}
          </div>
          <div className="flex items-center gap-2 shrink-0">
            <button
              type="button"
              onClick={() => playItem(selectedProgram.ch)}
              className="px-4 py-2 rounded-full bg-[#F4F5F7] text-[#090A0D] text-xs font-semibold flex items-center gap-1.5"
            >
              <Play className="w-3.5 h-3.5 fill-current" />
              <span>Watch Channel</span>
            </button>
            <button
              type="button"
              onClick={() => {
                setReminders((prev) => {
                  const next = new Set(prev);
                  if (next.has(selectedProgram.prog.id)) next.delete(selectedProgram.prog.id);
                  else next.add(selectedProgram.prog.id);
                  return next;
                });
                pushNotice('Live TV Reminder', `Updated reminder for ${selectedProgram.prog.name}`);
              }}
              className="glass-control px-4 py-2 rounded-full text-xs font-semibold text-[#F4F5F7] flex items-center gap-1.5"
            >
              <Bell className="w-3.5 h-3.5" />
              <span>{reminders.has(selectedProgram.prog.id) ? 'Reminder Set' : 'Remind Me'}</span>
            </button>
          </div>
        </div>
      )}
    </div>
  );
}
