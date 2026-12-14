import { useEffect, useState } from 'react';
import {
  Check,
  Download,
  Edit3,
  Heart,
  Play,
  RefreshCw,
  Users,
} from 'lucide-react';
import { huefinBackdropUrl, huefinCacheImageUrl, ipc } from '../ipc/bridge';
import type { BaseItem } from '../ipc/types';
import { useAppStore } from '../state/useAppStore';
import { PosterCard, formatTicks, itemBadges, itemProgress } from '../components/MediaCard';
import { GlassSelect } from '../components/GlassSelect';
import { ArtworkImg } from '../components/ArtworkImg';
import { MetadataEditor } from '../components/MetadataEditor';

export function DetailScreen() {
  const {
    detailItemId,
    session,
    isAdmin,
    playItem,
    openWatchTogether,
    openBook,
    pushNotice,
  } = useAppStore();

  const [item, setItem] = useState<BaseItem | null>(null);
  const [seasons, setSeasons] = useState<BaseItem[]>([]);
  const [selectedSeasonId, setSelectedSeasonId] = useState<string | null>(null);
  const [episodes, setEpisodes] = useState<BaseItem[]>([]);
  const [extras, setExtras] = useState<BaseItem[]>([]);
  const [similar, setSimilar] = useState<BaseItem[]>([]);
  const [selectedSourceIdx, setSelectedSourceIdx] = useState(0);
  const [editing, setEditing] = useState(false);

  useEffect(() => {
    if (!detailItemId) return;
    ipc.getItem(detailItemId).then((loaded) => {
      setItem(loaded);
      setSelectedSourceIdx(0);
      if (loaded.type === 'Series') {
        ipc.getSeasons(loaded.id).then((sn) => {
          setSeasons(sn);
          if (sn[0]) setSelectedSeasonId(sn[0].id);
        });
      } else {
        setSeasons([]);
        setEpisodes([]);
      }
      ipc.getSpecialFeatures(loaded.id).then(setExtras).catch(() => {});
      ipc.getSimilar(loaded.id).then(setSimilar).catch(() => {});
    });
  }, [detailItemId]);

  useEffect(() => {
    if (item?.type === 'Series' && selectedSeasonId) {
      ipc.getEpisodes(item.id, selectedSeasonId).then(setEpisodes).catch(() => {});
    }
  }, [item, selectedSeasonId]);

  if (!item) {
    return <div className="h-full flex items-center justify-center text-xs text-[#9CA3B2]">Loading details…</div>;
  }

  const baseUrl = session?.activeUrl ?? '';
  const backdropUrl = huefinBackdropUrl(baseUrl, item, 1600);
  const posterUrl = huefinCacheImageUrl(baseUrl, item.id, 'Primary', 460, item.imageTags?.Primary);
  const isFav = Boolean(item.userData?.isFavorite);
  const isPlayed = Boolean(item.userData?.played);
  const activeSource = item.mediaSources?.[selectedSourceIdx];
  const artKind = item.type === 'Series' ? 'show' : item.type === 'Book' ? 'book' : 'movie';

  return (
    <div className="h-full overflow-y-auto hf-scroll pb-16 relative">
      {/* Backdrop Hero */}
      <div className="relative h-[420px] bg-[#090A0D] overflow-hidden">
        <ArtworkImg
          src={backdropUrl}
          alt={item.name ?? ''}
          kind={artKind}
          className="w-full h-full object-cover opacity-65"
        />
        <div
          className="absolute inset-0"
          style={{
            background:
              'linear-gradient(90deg, #0B0C0F 0%, rgba(11,12,15,0.88) 40%, transparent 100%)',
          }}
        />
        <div className="absolute inset-0 bg-gradient-to-t from-[#0B0C0F] via-[#0B0C0F]/35 to-transparent" />
      </div>

      <div className="hf-page-pad -mt-56 relative z-10 space-y-8">
        <div className="flex flex-col md:flex-row gap-7 items-start">
          <ArtworkImg
            src={posterUrl}
            alt={item.name ?? ''}
            kind={artKind}
            className="w-44 sm:w-52 aspect-[2/3] rounded-[16px] object-cover border border-white/15 shadow-2xl shrink-0"
          />

          <div className="flex-1 min-w-0 space-y-4 pt-2">
            <div>
              <h1 className="display-title text-3xl sm:text-4xl font-bold text-[#F4F5F7]">
                {item.name}
              </h1>
              <div className="flex flex-wrap items-center gap-2 text-xs text-[#9CA3B2] mt-2 tabular">
                {item.productionYear && <span>{item.productionYear}</span>}
                {item.runTimeTicks && (
                  <>
                    <span>·</span>
                    <span>{formatTicks(item.runTimeTicks)}</span>
                  </>
                )}
                {item.officialRating && <span className="hf-spec-badge">{item.officialRating}</span>}
                {item.communityRating && (
                  <span className="hf-spec-badge">★ {item.communityRating.toFixed(1)}</span>
                )}
                {itemBadges(item).map((b) => (
                  <span key={b} className="hf-spec-badge">
                    {b}
                  </span>
                ))}
              </div>
            </div>

            {item.overview && (
              <p className="text-sm text-[#C7CEDB] max-w-3xl leading-relaxed">{item.overview}</p>
            )}

            {item.mediaSources && item.mediaSources.length > 1 && (
              <div className="flex items-center gap-2">
                <span className="text-xs text-[#9CA3B2]">Version:</span>
                <GlassSelect
                  ariaLabel="Media version"
                  pill
                  value={selectedSourceIdx}
                  onChange={(v) => setSelectedSourceIdx(Number(v))}
                  options={item.mediaSources.map((ms, idx) => ({
                    value: idx,
                    label: ms.name ?? `Version ${idx + 1}`,
                  }))}
                />
              </div>
            )}

            {/* Primary Action Row */}
            <div className="flex flex-wrap items-center gap-2.5 pt-1">
              <button
                type="button"
                onClick={() => {
                  if (item.type === 'Book') return openBook(item);
                  const startTarget = item.type === 'Series' && episodes[0] ? episodes[0] : item;
                  playItem(startTarget, undefined, activeSource?.id);
                }}
                className="px-5 py-2.5 rounded-full bg-[#F4F5F7] text-[#090A0D] text-sm font-semibold flex items-center gap-2 hover:bg-white transition-colors shadow-lg"
              >
                <Play className="w-4 h-4 fill-current" />
                <span>
                  {item.type === 'Book'
                    ? 'Read'
                    : (item.userData?.playbackPositionTicks ?? 0) > 0
                      ? 'Resume'
                      : 'Play'}
                </span>
              </button>

              <button
                type="button"
                onClick={() => openWatchTogether(item)}
                className="glass-control px-4 py-2.5 rounded-full text-xs font-semibold text-[#F4F5F7] flex items-center gap-1.5"
              >
                <Users className="w-4 h-4" />
                <span>Watch Together</span>
              </button>

              <button
                type="button"
                onClick={async () => {
                  if (item.type === 'Series') {
                    await ipc.setSmartRule(item.id, item.name ?? 'Series', 3);
                    pushNotice('Smart Downloads', `Keeping next 3 unwatched episodes of ${item.name}`);
                  } else {
                    await ipc.startDownload(item);
                    pushNotice('Downloads', `Queued ${item.name}`);
                  }
                }}
                className="glass-control px-4 py-2.5 rounded-full text-xs font-semibold text-[#F4F5F7] flex items-center gap-1.5"
              >
                <Download className="w-4 h-4" />
                <span>{item.type === 'Series' ? 'Auto-Download 3 Eps' : 'Download'}</span>
              </button>

              <button
                type="button"
                onClick={async () => {
                  const next = !isFav;
                  await ipc.setFavorite(item.id, next);
                  setItem({
                    ...item,
                    userData: { ...item.userData, isFavorite: next },
                  });
                }}
                className="glass-control w-10 h-10 rounded-full flex items-center justify-center text-[#F4F5F7]"
                aria-label="Toggle favorite"
                title="Favorite"
              >
                <Heart
                  className={`w-4 h-4 ${isFav ? 'fill-rose-400 text-rose-400' : ''}`}
                />
              </button>

              <button
                type="button"
                onClick={async () => {
                  const next = !isPlayed;
                  await ipc.markPlayed(item.id, next);
                  setItem({
                    ...item,
                    userData: { ...item.userData, played: next },
                  });
                }}
                className="glass-control w-10 h-10 rounded-full flex items-center justify-center text-[#F4F5F7]"
                aria-label="Mark played"
                title={isPlayed ? 'Mark Unplayed' : 'Mark Played'}
              >
                <Check className="w-4 h-4" style={isPlayed ? { color: 'var(--hf-accent)' } : undefined} />
              </button>

              {isAdmin && (
                <>
                  <button
                    type="button"
                    onClick={() => setEditing(true)}
                    className="glass-control px-3.5 py-2.5 rounded-full text-xs font-medium text-[#F4F5F7] flex items-center gap-1.5"
                  >
                    <Edit3 className="w-3.5 h-3.5" />
                    <span>Edit Metadata</span>
                  </button>
                  {editing && (
                    <MetadataEditor
                      itemId={item.id}
                      title={item.name}
                      onClose={() => {
                        setEditing(false);
                        ipc.getItem(item.id).then(setItem).catch(() => {});
                      }}
                    />
                  )}
                  <button
                    type="button"
                    onClick={() => pushNotice('Refresh', 'Requested metadata scan for item.')}
                    className="glass-control w-10 h-10 rounded-full flex items-center justify-center text-[#F4F5F7]"
                    title="Refresh Metadata"
                    aria-label="Refresh Metadata"
                  >
                    <RefreshCw className="w-4 h-4" />
                  </button>
                </>
              )}
            </div>
          </div>
        </div>

        {/* Seasons & Episodes */}
        {seasons.length > 0 && (
          <section className="space-y-4">
            <div className="flex items-center justify-between gap-4">
              <div className="hf-segmented">
                {seasons.map((s) => (
                  <button
                    key={s.id}
                    type="button"
                    onClick={() => setSelectedSeasonId(s.id)}
                    aria-pressed={selectedSeasonId === s.id}
                    className="hf-seg-btn"
                  >
                    {s.name ?? `Season ${s.indexNumber ?? 1}`}
                  </button>
                ))}
              </div>
            </div>

            <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-4">
              {episodes.map((ep) => {
                const prog = itemProgress(ep);
                const thumb = huefinCacheImageUrl(baseUrl, ep.id, 'Primary', 480, ep.imageTags?.Primary);
                return (
                  <button
                    key={ep.id}
                    type="button"
                    onClick={() => playItem(ep)}
                    className="rounded-[14px] bg-[#12141A] border border-white/[0.08] hover:border-white/20 p-3 flex gap-3.5 text-left group transition-colors"
                  >
                    <div className="relative w-36 aspect-video rounded-[9px] overflow-hidden bg-black/50 shrink-0">
                      <ArtworkImg src={thumb} alt={ep.name ?? ''} kind="show" className="w-full h-full object-cover" />
                      {prog > 0 && (
                        <div className="absolute left-1.5 right-1.5 bottom-1.5 h-[3px] rounded-full bg-white/25">
                          <div
                            className="h-full rounded-full"
                            style={{ width: `${Math.round(prog * 100)}%`, background: 'var(--hf-accent)' }}
                          />
                        </div>
                      )}
                    </div>
                    <div className="min-w-0 flex-1">
                      <div className="text-xs font-semibold" style={{ color: 'var(--hf-accent)' }}>
                        Episode {ep.indexNumber ?? ''}
                      </div>
                      <div className="text-sm font-semibold text-[#F4F5F7] truncate">{ep.name}</div>
                      {ep.overview && (
                        <p className="text-xs text-[#9CA3B2] line-clamp-2 mt-1">{ep.overview}</p>
                      )}
                    </div>
                  </button>
                );
              })}
            </div>
          </section>
        )}

        {/* Special Features */}
        {extras.length > 0 && (
          <section className="space-y-3">
            <h2 className="text-lg font-semibold text-[#F4F5F7]">Special Features</h2>
            <div className="flex gap-4 overflow-x-auto pb-2 hf-scroll">
              {extras.map((ex) => (
                <PosterCard key={ex.id} item={ex} />
              ))}
            </div>
          </section>
        )}

        {/* More Like This */}
        {similar.length > 0 && (
          <section className="space-y-3">
            <h2 className="text-lg font-semibold text-[#F4F5F7]">More Like This</h2>
            <div className="flex gap-4 overflow-x-auto pb-2 hf-scroll">
              {similar.map((sim) => (
                <PosterCard key={sim.id} item={sim} />
              ))}
            </div>
          </section>
        )}
      </div>
    </div>
  );
}
