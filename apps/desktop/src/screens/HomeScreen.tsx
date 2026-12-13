import { useEffect } from 'react';
import { ChevronLeft, ChevronRight, Info, Play, Users } from 'lucide-react';
import { huefinCacheImageUrl } from '../ipc/bridge';
import type { BaseItem } from '../ipc/types';
import { useAppStore } from '../state/useAppStore';
import { LandscapeCard, PosterCard, formatTicks, itemBadges } from '../components/MediaCard';

export function HomeScreen() {
  const {
    home,
    session,
    heroIndex,
    setHeroIndex,
    navigate,
    playItem,
    openWatchTogether,
  } = useAppStore();

  const featured: BaseItem[] = (() => {
    const pool = [
      ...(home?.resume ?? []),
      ...(home?.recentlyAdded ?? []),
    ];
    const seen = new Set<string>();
    const unique: BaseItem[] = [];
    for (const it of pool) {
      if (!seen.has(it.id)) {
        seen.add(it.id);
        unique.push(it);
      }
      if (unique.length >= 6) break;
    }
    return unique;
  })();

  useEffect(() => {
    if (featured.length <= 1) return;
    const t = setInterval(() => {
      setHeroIndex((heroIndex + 1) % featured.length);
    }, 9000);
    return () => clearInterval(t);
  }, [heroIndex, featured.length, setHeroIndex]);

  const baseUrl = session?.activeUrl ?? '';
  const hero = featured[heroIndex % Math.max(1, featured.length)];

  // Organize Recently Added into two crisp rows flowing horizontally in columns (exact mockup parity)
  const recentRaw = home?.recentlyAdded ?? [];
  const recentHalf = Math.ceil(recentRaw.length / 2);
  const recentTwoRow: BaseItem[] = [];
  for (let i = 0; i < recentHalf; i++) {
    if (recentRaw[i]) recentTwoRow.push(recentRaw[i]);
    if (recentRaw[i + recentHalf]) recentTwoRow.push(recentRaw[i + recentHalf]);
  }

  return (
    <div className="h-full overflow-y-auto hf-scroll pb-14 space-y-8 relative">
      {/* Feathered Full-Bleed Hero Banner */}
      {hero && (
        <section className="relative w-full h-[60%] min-h-[410px] max-h-[540px] overflow-hidden bg-[#090A0D]">
          <img
            src={huefinCacheImageUrl(
              baseUrl,
              hero.parentBackdropItemId ?? hero.id,
              hero.backdropImageTags?.length || hero.parentBackdropImageTags?.length ? 'Backdrop' : 'Primary',
              1600,
              hero.backdropImageTags?.[0] ?? hero.parentBackdropImageTags?.[0] ?? hero.imageTags?.Primary,
            )}
            alt={hero.name ?? 'Featured'}
            className="absolute inset-0 w-full h-full object-cover object-center"
          />
          {/* Smooth edge feathered gradients matching mockup */}
          <div
            className="absolute inset-0 pointer-events-none"
            style={{
              background:
                'linear-gradient(90deg, #090A0D 0%, rgba(9, 10, 13, 0.94) 12%, rgba(9, 10, 13, 0.56) 44%, transparent 100%)',
            }}
          />
          <div
            className="absolute inset-0 pointer-events-none"
            style={{
              background: 'linear-gradient(180deg, rgba(9, 10, 13, 0.50) 0%, transparent 18%)',
            }}
          />
          <div className="absolute inset-0 bg-gradient-to-t from-[#090A0D] via-[#090A0D]/25 to-transparent pointer-events-none" />

          <div className="relative h-full hf-page-pad pb-11 flex flex-col justify-end gap-3">
            <div className="max-w-[600px] space-y-3">
              <div
                className="text-xs font-semibold uppercase tracking-wider"
                style={{ color: 'var(--hf-accent)' }}
              >
                {(hero.userData?.playbackPositionTicks ?? 0) > 0
                  ? 'Continue Watching'
                  : 'Featured in Your Library'}
              </div>
              <h1 className="display-title text-4xl sm:text-5xl font-bold text-[#F4F5F7] leading-[1.04]">
                {hero.seriesName && hero.type === 'Episode' ? hero.seriesName : hero.name}
              </h1>
              <div className="flex flex-wrap items-center gap-2 text-xs text-[#9CA3B2] tabular">
                {hero.genres?.[0] && <span className="text-[#F4F5F7]">{hero.genres[0]}</span>}
                {hero.productionYear && (
                  <>
                    <span>·</span>
                    <span>{hero.productionYear}</span>
                  </>
                )}
                {hero.runTimeTicks && (
                  <>
                    <span>·</span>
                    <span>{formatTicks(hero.runTimeTicks)}</span>
                  </>
                )}
                {hero.officialRating && <span className="hf-spec-badge">{hero.officialRating}</span>}
                {itemBadges(hero).map((b) => (
                  <span key={b} className="hf-spec-badge">
                    {b}
                  </span>
                ))}
              </div>
              {hero.overview && (
                <p className="text-sm text-[#B8BFCE] line-clamp-2 leading-relaxed">
                  {hero.overview}
                </p>
              )}
              <div className="flex flex-wrap items-center gap-2.5 pt-1">
                <button
                  type="button"
                  onClick={() => playItem(hero)}
                  className="px-5 py-2.5 rounded-full bg-[#F4F5F7] text-[#090A0D] text-sm font-semibold flex items-center gap-2 hover:bg-white transition-colors shadow-lg"
                >
                  <Play className="w-4 h-4 fill-current" />
                  <span>{(hero.userData?.playbackPositionTicks ?? 0) > 0 ? 'Resume' : 'Play'}</span>
                </button>
                <button
                  type="button"
                  onClick={() => navigate('detail', { detailItemId: hero.seriesId ?? hero.id })}
                  className="glass-control px-4 py-2.5 rounded-full text-sm font-medium text-[#F4F5F7] flex items-center gap-2"
                >
                  <Info className="w-4 h-4" />
                  <span>Details</span>
                </button>
                <button
                  type="button"
                  onClick={() => openWatchTogether(hero)}
                  className="glass-control px-4 py-2.5 rounded-full text-sm font-medium text-[#F4F5F7] flex items-center gap-1.5"
                >
                  <Users className="w-4 h-4" />
                  <span>Watch Together</span>
                </button>
              </div>
            </div>
          </div>

          {featured.length > 1 && (
            <div className="absolute right-[36px] bottom-11 flex items-center gap-2.5">
              <button
                type="button"
                onClick={() =>
                  setHeroIndex((heroIndex - 1 + featured.length) % featured.length)
                }
                className="w-8 h-8 rounded-full glass-control flex items-center justify-center text-[#F4F5F7]"
                aria-label="Previous featured item"
              >
                <ChevronLeft className="w-4 h-4" />
              </button>
              <div className="flex items-center gap-1.5">
                {featured.map((f, idx) => (
                  <button
                    key={f.id}
                    type="button"
                    onClick={() => setHeroIndex(idx)}
                    aria-label={`Feature ${f.name ?? idx + 1}`}
                    className={`h-1.5 rounded-full transition-all ${
                      idx === heroIndex % featured.length
                        ? 'w-5 bg-[#F4F5F7]'
                        : 'w-1.5 bg-white/30 hover:bg-white/60'
                    }`}
                  />
                ))}
              </div>
              <button
                type="button"
                onClick={() => setHeroIndex((heroIndex + 1) % featured.length)}
                className="w-8 h-8 rounded-full glass-control flex items-center justify-center text-[#F4F5F7]"
                aria-label="Next featured item"
              >
                <ChevronRight className="w-4 h-4" />
              </button>
            </div>
          )}
        </section>
      )}

      {/* Continue Watching */}
      {home && home.resume.length > 0 && (
        <section className="space-y-3">
          <div className="hf-page-pad flex items-center justify-between">
            <h2 className="text-lg font-semibold text-[#F4F5F7]">Continue Watching</h2>
          </div>
          <div className="hf-page-pad flex gap-4 overflow-x-auto pb-2 hf-scroll">
            {home.resume.map((it) => (
              <LandscapeCard key={it.id} item={it} />
            ))}
          </div>
        </section>
      )}

      {/* Up Next */}
      {home && home.nextUp.length > 0 && (
        <section className="space-y-3">
          <div className="hf-page-pad flex items-center justify-between">
            <h2 className="text-lg font-semibold text-[#F4F5F7]">Up Next</h2>
          </div>
          <div className="hf-page-pad flex gap-4 overflow-x-auto pb-2 hf-scroll">
            {home.nextUp.map((it) => (
              <LandscapeCard key={it.id} item={it} />
            ))}
          </div>
        </section>
      )}

      {/* Two-Row Recently Added Section (explicit user requirement) */}
      {recentTwoRow.length > 0 && (
        <section id="recently-added-section" className="space-y-3">
          <div className="hf-page-pad flex items-center justify-between">
            <h2 className="text-lg font-semibold text-[#F4F5F7]">Recently Added</h2>
            <button
              type="button"
              onClick={() =>
                navigate('library', {
                  libraryId: 'lib-movies',
                  libraryTitle: 'Movies',
                  libraryKind: 'movies',
                })
              }
              className="text-xs font-medium text-[#9CA3B2] hover:text-[#F4F5F7]"
            >
              See All
            </button>
          </div>
          <div
            data-testid="recently-added-2row"
            className="hf-page-pad grid gap-4 overflow-x-auto pb-3 hf-scroll"
            style={{
              gridTemplateRows: 'repeat(2, minmax(0, 1fr))',
              gridAutoFlow: 'column',
              gridAutoColumns: '164px',
            }}
          >
            {recentTwoRow.map((it) => (
              <PosterCard key={it.id} item={it} compact />
            ))}
          </div>
        </section>
      )}

      {/* Collections */}
      {home && home.collections.length > 0 && (
        <section className="space-y-3">
          <div className="hf-page-pad flex items-center justify-between">
            <h2 className="text-lg font-semibold text-[#F4F5F7]">Collections</h2>
          </div>
          <div className="hf-page-pad flex gap-4 overflow-x-auto pb-2 hf-scroll">
            {home.collections.map((c) => (
              <PosterCard key={c.id} item={c} />
            ))}
          </div>
        </section>
      )}
    </div>
  );
}
