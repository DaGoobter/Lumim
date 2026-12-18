import { useEffect, useState } from 'react';
import { ArrowDownUp, Film } from 'lucide-react';
import { huefinCacheImageUrl, ipc, isTauri } from '../ipc/bridge';
import type { BaseItem, StudioBrand } from '../ipc/types';
import { useAppStore } from '../state/useAppStore';
import { PosterCard } from '../components/MediaCard';
import { GlassSelect } from '../components/GlassSelect';

/**
 * The sidebar's Movies / TV Shows buttons carry stand-in ids ("lib-movies"); on a real server, use the id of your
 * library of that kind (or, with none, everything of that type across your libraries).
 */
async function realLibraryId(libraryId: string | undefined, kind: string | undefined): Promise<string | undefined> {
  if (!isTauri() || (libraryId && !libraryId.startsWith('lib-'))) return libraryId;
  const want = kind === 'shows' ? 'tvshows' : kind;
  const views = await ipc.getUserViews().catch(() => []);
  return views.find((v) => v.collectionType === want)?.id;
}

export function LibraryScreen() {
  const { libraryId, libraryTitle, libraryKind, appearance } = useAppStore();
  const [items, setItems] = useState<BaseItem[]>([]);
  const [genres, setGenres] = useState<string[]>([]);
  const [selectedGenre, setSelectedGenre] = useState('');
  const [filterMode, setFilterMode] = useState<'all' | 'IsUnplayed' | 'IsFavorite'>('all');
  const [sortBy, setSortBy] = useState<'SortName' | 'DateCreated' | 'PremiereDate' | 'CommunityRating'>('SortName');
  const [sortOrder, setSortOrder] = useState<'Ascending' | 'Descending'>('Ascending');
  const [age, setAge] = useState('');
  const [stars, setStars] = useState('');
  const [decade, setDecade] = useState('');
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
    // Age rating, stars and decade (Jellyfin compares ratings by age level, so "up to PG" covers TV-PG too).
    const extra: Record<string, string> = {};
    if (age === 'kids') extra.maxOfficialRating = 'G';
    else if (age === 'family') extra.maxOfficialRating = 'PG';
    else if (age === 'teens') extra.maxOfficialRating = 'PG-13';
    else if (age === 'mature') extra.minOfficialRating = 'R';
    if (stars) extra.minCommunityRating = stars;
    if (decade) {
      const from = decade === 'older' ? 1900 : Number(decade);
      const to = decade === 'older' ? 1969 : from + 9;
      extra.years = Array.from({ length: to - from + 1 }, (_, i) => String(from + i)).join(',');
    }
    realLibraryId(libraryId, libraryKind).then((parentId) => Promise.all([
      ipc.browseItems({
        ...(parentId ? { parentId } : {}),
        ...(types ? { includeItemTypes: types } : {}),
        recursive: 'true',
        sortBy,
        sortOrder,
        ...(filterMode === 'all' ? {} : { filters: filterMode }),
        ...(selectedGenre ? { genres: selectedGenre } : {}),
        enableImageTypes: 'Primary,Backdrop,Thumb',
        limit: '150',
        ...extra,
      }),
      ipc.getGenres(parentId).catch(() => [] as string[]),
    ]))
      .then(([res, g]) => {
        setItems(res.items);
        setGenres(g);
      })
      .catch((e) => {
        setItems([]);
        useAppStore.getState().pushNotice("Couldn't load this library", e instanceof Error ? e.message : String(e));
      })
      .finally(() => setLoading(false));
  }, [libraryId, libraryKind, sortBy, sortOrder, filterMode, selectedGenre, age, stars, decade]);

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

          <GlassSelect
            ariaLabel="Filter by genre"
            pill
            value={selectedGenre}
            onChange={(v) => setSelectedGenre(v)}
            options={[
              { value: '', label: 'All Genres' },
              ...genres.map((g) => ({ value: g, label: g })),
            ]}
          />

          <GlassSelect
            ariaLabel="Filter by age rating"
            pill
            value={age}
            onChange={(v) => setAge(v)}
            options={[
              { value: '', label: 'Any Age' },
              { value: 'kids', label: 'Kids (G / TV-Y)' },
              { value: 'family', label: 'Up to PG' },
              { value: 'teens', label: 'Up to PG-13' },
              { value: 'mature', label: 'R and Up' },
            ]}
          />

          <GlassSelect
            ariaLabel="Filter by rating"
            pill
            value={stars}
            onChange={(v) => setStars(v)}
            options={[
              { value: '', label: 'Any Rating' },
              { value: '6', label: '★ 6+' },
              { value: '7', label: '★ 7+' },
              { value: '8', label: '★ 8+' },
            ]}
          />

          <GlassSelect
            ariaLabel="Filter by decade"
            pill
            value={decade}
            onChange={(v) => setDecade(v)}
            options={[
              { value: '', label: 'Any Year' },
              ...['2020', '2010', '2000', '1990', '1980', '1970'].map((d) => ({ value: d, label: `${d}s` })),
              { value: 'older', label: 'Before 1970' },
            ]}
          />

          <GlassSelect
            ariaLabel="Sort library"
            pill
            value={sortBy}
            onChange={(v) => setSortBy(v as typeof sortBy)}
            options={[
              { value: 'SortName', label: 'Title' },
              { value: 'DateCreated', label: 'Date Added' },
              { value: 'PremiereDate', label: 'Release Date' },
              { value: 'CommunityRating', label: 'Rating' },
            ]}
          />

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
