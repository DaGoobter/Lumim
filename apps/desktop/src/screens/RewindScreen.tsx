import { useEffect, useState } from 'react';
import { Calendar, Sparkles } from 'lucide-react';
import { ipc } from '../ipc/bridge';
import type { RewindSummary } from '../ipc/types';
import { useAppStore } from '../state/useAppStore';

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

export function RewindScreen() {
  const { appearance, navigate } = useAppStore();
  const [year, setYear] = useState(new Date().getFullYear());
  const [data, setData] = useState<RewindSummary | null>(null);

  useEffect(() => {
    ipc.getRewind(year).then(setData).catch(() => {});
  }, [year]);

  const topPad = appearance.navMode === 'topbar' ? 'pt-[78px]' : 'pt-7';
  const maxMonth = Math.max(1, ...(data?.months ?? [1]));

  return (
    <div className={`h-full overflow-y-auto hf-scroll ${topPad} pb-14 hf-page-pad space-y-7`}>
      <div className="flex flex-wrap items-center justify-between gap-4">
        <div>
          <h1 className="text-2xl font-bold text-[#F4F5F7]">Huefin Rewind · {year}</h1>
          <p className="text-xs text-[#9CA3B2] mt-0.5">Your yearly cinema & series highlights</p>
        </div>
        <select
          aria-label="Rewind year"
          value={year}
          onChange={(e) => setYear(Number(e.target.value))}
          className="rounded-full bg-[#12141A] border border-white/15 px-3.5 py-1.5 text-xs text-[#F4F5F7]"
        >
          {[0, 1, 2].map((d) => {
            const y = new Date().getFullYear() - d;
            return (
              <option key={y} value={y}>
                {y}
              </option>
            );
          })}
        </select>
      </div>

      {data && (
        <>
          {/* Hero Persona & Headline Numbers */}
          <div className="grid grid-cols-1 md:grid-cols-4 gap-4">
            <div className="md:col-span-2 rounded-[20px] liquid-glass p-6 space-y-2">
              <div className="flex items-center gap-2 text-xs font-semibold uppercase tracking-wider" style={{ color: 'var(--hf-accent)' }}>
                <Sparkles className="w-4 h-4" />
                <span>Your Viewing Persona</span>
              </div>
              <div className="text-3xl font-extrabold text-[#F4F5F7]">{data.persona}</div>
              {data.biggestDay && (
                <div className="text-xs text-[#9CA3B2] flex items-center gap-1.5 pt-1">
                  <Calendar className="w-3.5 h-3.5" />
                  <span>Biggest day: {data.biggestDay.date} ({data.biggestDay.count} titles)</span>
                </div>
              )}
            </div>

            <div className="rounded-[20px] bg-[#12141A] border border-white/[0.08] p-6">
              <div className="text-xs text-[#9CA3B2]">Total Watch Time</div>
              <div className="text-3xl font-extrabold tabular mt-1 text-[#F4F5F7]">
                {data.hours.toFixed(1)}h
              </div>
              <div className="text-xs text-[#7C8496] mt-1 tabular">{data.titles} titles</div>
            </div>

            <div className="rounded-[20px] bg-[#12141A] border border-white/[0.08] p-6">
              <div className="text-xs text-[#9CA3B2]">Split</div>
              <div className="text-2xl font-bold tabular mt-1 text-[#F4F5F7]">
                {data.movies} Movies
              </div>
              <div className="text-sm text-[#9CA3B2] tabular">{data.episodes} Episodes</div>
            </div>
          </div>

          {/* 12-Month Chart */}
          <section className="rounded-[18px] bg-[#12141A] border border-white/[0.08] p-5 space-y-4">
            <div className="text-sm font-semibold text-[#F4F5F7]">Monthly Activity</div>
            <div className="grid grid-cols-12 gap-2 items-end h-36 pt-4">
              {data.months.map((count, i) => (
                <div key={MONTHS[i]} className="flex flex-col items-center gap-1.5 h-full justify-end">
                  <div className="text-[11px] text-[#9CA3B2] tabular">{count}</div>
                  <div
                    className="w-full rounded-t-[6px] transition-all"
                    style={{
                      height: `${Math.max(6, Math.round((count / maxMonth) * 100))}%`,
                      background:
                        data.busiestMonth === i ? 'var(--hf-accent)' : 'rgba(255,255,255,0.18)',
                    }}
                  />
                  <div className="text-[11px] text-[#7C8496]">{MONTHS[i]}</div>
                </div>
              ))}
            </div>
          </section>

          {/* Top Shows & Genres */}
          <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
            <section className="rounded-[18px] bg-[#12141A] border border-white/[0.08] p-5 space-y-3">
              <div className="text-sm font-semibold text-[#F4F5F7]">Most Watched Shows</div>
              <div className="space-y-2">
                {data.shows.slice(0, 6).map((s) => (
                  <button
                    key={s.name}
                    type="button"
                    onClick={() => {
                      const id = data.showIds[s.name];
                      if (id) navigate('detail', { detailItemId: id });
                    }}
                    className="w-full flex items-center justify-between text-sm hover:bg-white/[0.04] px-2.5 py-1.5 rounded-[8px]"
                  >
                    <span className="text-[#F4F5F7] truncate">{s.name}</span>
                    <span className="text-xs text-[#9CA3B2] tabular">{s.count} eps</span>
                  </button>
                ))}
              </div>
            </section>

            <section className="rounded-[18px] bg-[#12141A] border border-white/[0.08] p-5 space-y-3">
              <div className="text-sm font-semibold text-[#F4F5F7]">Top Genres</div>
              <div className="space-y-2">
                {data.genres.slice(0, 6).map((g) => (
                  <div
                    key={g.name}
                    className="flex items-center justify-between text-sm px-2.5 py-1.5"
                  >
                    <span className="text-[#F4F5F7]">{g.name}</span>
                    <span className="text-xs text-[#9CA3B2] tabular">{g.count} plays</span>
                  </div>
                ))}
              </div>
            </section>
          </div>
        </>
      )}
    </div>
  );
}
