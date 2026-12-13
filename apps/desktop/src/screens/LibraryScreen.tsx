import { useEffect, useState } from 'react';
import { ArrowDownUp, Film } from 'lucide-react';
import { huefinCacheImageUrl, ipc } from '../ipc/bridge';
import type { BaseItem, StudioBrand } from '../ipc/types';
import { useAppStore } from '../state/useAppStore';
import { PosterCard } from '../components/MediaCard';

export function LibraryScreen() {
  const { libraryId, libraryTitle, libraryKind, appearance } = useAppStore();
  const [items, setItems] = useState<BaseItem[]>([]);
  const [genres, setGenres] = useState<string[]>([]);
  const [selectedGenre, setSelectedGenre] = useState('');
  const [filterMode, setFilterMode] = useState<'all' | 'IsUnplayed' | 'IsFavorite'>('all');
  const [sortBy, setSortBy] = useState<'SortName' | 'DateCreated' | 'PremiereDate' | 'CommunityRating'>('SortName');
  const [sortOrder, setSortOrder] = useState<'Ascending' | 'Descending'>('Ascending');
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    setLoading(true);
    const types =
      libraryKind === 'movies'
        ? 'Movie'
        : libraryKind === 'shows'
          ? 'Series'
          : libraryKind === 'books'
            ? 'Book'
            : undefined;
    Promise.all([
      ipc.getItems({
        parentId: libraryId,
        types,
        recursive: true,
        sortBy,
        sortOrder,
        filters: filterMode === 'all' ? undefined : filterMode,
        genres: selectedGenre || undefined,
        limit: 150,
      }),
      ipc.getGenres(libraryId),
    ])
      .then(([res, g]) => {
        setItems(res.items);
        setGenres(g);
      })
      .finally(() => setLoading(false));
  }, [libraryId, libraryKind, sortBy, sortOrder, filterMode, selectedGenre]);

  const topPad = appearance.navMode === 'topbar' ? 'pt-[78px]' : 'pt-7';

  return (
    <div className={`h-full overflow-y-auto hf-scroll ${topPad} pb-14 hf-page-pad space-y-6`}>
      <div className="flex flex-wrap items-center justify-between gap-4">
        <div>
          <h1 className="text-2xl font-bold text-[#F4F5F7]">{libraryTitle ?? 'Library'}</h1>
          <p className="text-xs text-[#9CA3B2] mt-0.5 tabular">{items.length} titles</p>
        </div>

        <div className="flex flex-wrap items-center gap-2.5">
          <div className="hf-segmented" role="group" aria-label="Filter items">
            {(
              [
                ['all', 'All'],
                ['IsUnplayed', 'Unwatched'],
                ['IsFavorite', 'Favorites'],
              ] as const
            ).map(([k, label]) => (
              <button
                key={k}
                type="button"
                onClick={() => setFilterMode(k)}
                aria-pressed={filterMode === k}
                className="hf-seg-btn"
              >
                {label}
              </button>
            ))}
          </div>

          <select
            aria-label="Filter by genre"
            value={selectedGenre}
            onChange={(e) => setSelectedGenre(e.target.value)}
            className="rounded-full bg-[#12141A] border border-white/15 px-3 py-1.5 text-xs text-[#F4F5F7] focus:outline-none"
          >
            <option value="">All Genres</option>
            {genres.map((g) => (
              <option key={g} value={g}>
                {g}
              </option>
            ))}
          </select>

          <select
            aria-label="Sort library"
            value={sortBy}
            onChange={(e) => setSortBy(e.target.value as typeof sortBy)}
            className="rounded-full bg-[#12141A] border border-white/15 px-3 py-1.5 text-xs text-[#F4F5F7] focus:outline-none"
          >
            <option value="SortName">Title</option>
            <option value="DateCreated">Date Added</option>
            <option value="PremiereDate">Release Date</option>
            <option value="CommunityRating">Rating</option>
          </select>

          <button
            type="button"
            onClick={() => setSortOrder((o) => (o === 'Ascending' ? 'Descending' : 'Ascending'))}
            className="glass-control px-3 py-1.5 rounded-full text-xs text-[#F4F5F7] flex items-center gap-1.5"
            title="Toggle sort direction"
          >
            <ArrowDownUp className="w-3.5 h-3.5" />
            <span>{sortOrder === 'Ascending' ? 'Asc' : 'Desc'}</span>
          </button>
        </div>
      </div>

      {loading ? (
        <div className="py-16 text-center text-xs text-[#9CA3B2]">Loading library…</div>
      ) : items.length === 0 ? (
        <div className="py-16 text-center text-sm text-[#9CA3B2]">No items match this filter.</div>
      ) : (
        <div className="grid grid-cols-2 sm:grid-cols-3 md:grid-cols-5 lg:grid-cols-6 xl:grid-cols-7 gap-4">
          {items.map((it) => (
            <PosterCard key={it.id} item={it} compact />
          ))}
        </div>
      )}
    </div>
  );
}

const BRAND_HUE_COLORS = ['#E06C75', '#E5A35A', '#E5C07B', '#67C28D', '#60A5FA', '#A78BFA'];

export function StudiosScreen() {
  const { appearance, session } = useAppStore();
  const [kind, setKind] = useState<'studio' | 'network'>('studio');
  const [brands, setBrands] = useState<StudioBrand[]>([]);
  const [selectedBrand, setSelectedBrand] = useState<StudioBrand | null>(null);
  const [brandItems, setBrandItems] = useState<BaseItem[]>([]);

  useEffect(() => {
    ipc.getStudioCatalog().then(setBrands).catch(() => {});
  }, []);

  useEffect(() => {
    if (!selectedBrand) return;
    ipc
      .browseItems({
        recursive: 'true',
        includeItemTypes: 'Movie,Series',
        studioIds: selectedBrand.studioIds,
        sortBy: 'SortName',
      })
      .then((res) => setBrandItems(res.items))
      .catch(() => {});
  }, [selectedBrand]);

  const topPad = appearance.navMode === 'topbar' ? 'pt-[78px]' : 'pt-7';
  const baseUrl = session?.activeUrl ?? '';
  const visible = brands.filter((b) => b.kind === kind);

  return (
    <div className={`h-full overflow-y-auto hf-scroll ${topPad} pb-14 hf-page-pad space-y-6`}>
      <div className="flex flex-wrap items-center justify-between gap-4">
        <div>
          <h1 className="text-2xl font-bold text-[#F4F5F7]">
            {selectedBrand ? selectedBrand.name : 'Studios & Networks'}
          </h1>
          <p className="text-xs text-[#9CA3B2] mt-0.5">
            {selectedBrand
              ? selectedBrand.countText
              : 'Curated film studios and television networks from your library'}
          </p>
        </div>

        {selectedBrand ? (
          <button
            type="button"
            onClick={() => setSelectedBrand(null)}
            className="glass-control px-4 py-2 rounded-full text-xs font-semibold text-[#F4F5F7]"
          >
            All Studios
          </button>
        ) : (
          <div className="hf-segmented" role="group" aria-label="Studio or network">
            <button
              type="button"
              onClick={() => setKind('studio')}
              aria-pressed={kind === 'studio'}
              className="hf-seg-btn"
            >
              Movie Studios
            </button>
            <button
              type="button"
              onClick={() => setKind('network')}
              aria-pressed={kind === 'network'}
              className="hf-seg-btn"
            >
              TV Networks
            </button>
          </div>
        )}
      </div>

      {selectedBrand ? (
        <div className="grid grid-cols-2 sm:grid-cols-4 md:grid-cols-6 gap-4">
          {brandItems.map((it) => (
            <PosterCard key={it.id} item={it} compact />
          ))}
        </div>
      ) : (
        <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 xl:grid-cols-4 gap-4">
          {visible.map((b) => {
            const cA = BRAND_HUE_COLORS[b.hues[0] % BRAND_HUE_COLORS.length];
            const cB = BRAND_HUE_COLORS[b.hues[1] % BRAND_HUE_COLORS.length];
            const artUrl = b.art
              ? huefinCacheImageUrl(
                  baseUrl,
                  b.art.itemId,
                  b.art.kind === 'thumb' ? 'Thumb' : b.art.kind === 'logo' ? 'Primary' : 'Backdrop',
                  600,
                  b.art.tag,
                )
              : null;

            return (
              <button
                key={b.id}
                type="button"
                onClick={() => setSelectedBrand(b)}
                className="relative aspect-video rounded-[16px] overflow-hidden border border-white/10 hover:border-white/25 text-left group transition-transform hover:scale-[1.015]"
                style={{
                  background: `radial-gradient(circle at 80% 25%, ${cA}35, transparent 60%), linear-gradient(135deg, #131620, ${cB}25)`,
                }}
              >
                {artUrl && (
                  <img
                    src={artUrl}
                    alt={b.name}
                    className={`absolute inset-0 w-full h-full ${
                      b.art?.kind === 'logo' ? 'object-contain p-6 opacity-90' : 'object-cover opacity-50 group-hover:opacity-65'
                    } transition-opacity`}
                  />
                )}
                <div className="absolute inset-0 bg-gradient-to-t from-black/80 via-black/25 to-transparent" />
                <div className="relative h-full p-4 flex flex-col justify-end">
                  <div className="flex items-center gap-1.5 text-base font-bold text-[#F4F5F7]">
                    <Film className="w-4 h-4 opacity-75" />
                    <span>{b.name}</span>
                  </div>
                  <div className="text-xs text-[#9CA3B2] mt-0.5 tabular">{b.countText}</div>
                </div>
              </button>
            );
          })}
        </div>
      )}
    </div>
  );
}
