import { useEffect, useState } from 'react';
import { ChevronLeft, ListMusic, Play, Radio, Shuffle } from 'lucide-react';
import { huefinCacheImageUrl, ipc, isTauri } from '../ipc/bridge';
import type { BaseItem } from '../ipc/types';
import { useAppStore, type MusicDetail } from '../state/useAppStore';
import { SongMenu } from './SongMenu';

/** Your music library (or the first one), for Albums, Artists and Songs. */
let libraryIdCache: Promise<string | undefined> | null = null;
export async function musicLibraryId(): Promise<string | undefined> {
  if (!isTauri()) return 'lib-music';
  libraryIdCache ??= ipc
    .getUserViews()
    .then((views) => views.find((v) => v.collectionType === 'music')?.id)
    .catch(() => {
      libraryIdCache = null;
      return undefined;
    });
  return libraryIdCache;
}

export const shuffled = <T,>(a: T[]) => {
  const b = [...a];
  for (let i = b.length - 1; i > 0; i--) { const j = Math.floor(Math.random() * (i + 1)); [b[i], b[j]] = [b[j], b[i]]; }
  return b;
};

const minutes = (ticks?: number) => {
  if (!ticks) return '';
  const s = Math.round(ticks / 10_000_000);
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
};

/** Square artwork tile (round for artists) with a play button on hover. */
export function Tile({
  item,
  round,
  subtitle,
  onOpen,
  onPlay,
  width,
}: {
  item: BaseItem;
  round?: boolean;
  subtitle?: string;
  onOpen: () => void;
  onPlay?: () => void;
  width?: number;
}) {
  const { session } = useAppStore();
  const src = huefinCacheImageUrl(session?.activeUrl ?? '', item.id, 'Primary', 400, item.imageTags?.Primary);
  return (
    <div className="text-left group min-w-0 shrink-0" style={width ? { width } : undefined}>
      <div className="relative">
        <button type="button" onClick={onOpen} className="block w-full" aria-label={`Open ${item.name ?? ''}`}>
          <div className={`aspect-square overflow-hidden bg-[#12141A] border border-white/[0.08] ${round ? 'rounded-full' : 'rounded-[14px]'}`}>
            {(item.imageTags?.Primary || !isTauri()) ? (
              <img src={src} alt="" loading="lazy" className="w-full h-full object-cover group-hover:scale-[1.04] transition-transform duration-300" />
            ) : (
              <div className="w-full h-full flex items-center justify-center text-[#3A3F4B]"><ListMusic className="w-1/3 h-1/3" /></div>
            )}
          </div>
        </button>
        {onPlay && (
          <button
            type="button"
            onClick={onPlay}
            aria-label={`Play ${item.name ?? ''}`}
            className="absolute right-2 bottom-2 w-10 h-10 rounded-full bg-[#F4F5F7] text-[#090A0D] shadow-xl flex items-center justify-center opacity-0 translate-y-1 group-hover:opacity-100 group-hover:translate-y-0 transition-all"
          >
            <Play className="w-4 h-4 fill-current ml-0.5" />
          </button>
        )}
      </div>
      <button type="button" onClick={onOpen} className={`block w-full mt-2 ${round ? 'text-center' : 'text-left'}`}>
        <div className="text-sm font-semibold text-[#F4F5F7] truncate">{item.name}</div>
        {subtitle && <div className="text-xs text-[#9CA3B2] truncate">{subtitle}</div>}
      </button>
    </div>
  );
}

/** A list of songs: click to play from there; the playing one is marked; ••• for Play next / Add to queue / more. */
export function TrackList({ tracks, showArt, numbered = true }: { tracks: BaseItem[]; showArt?: boolean; numbered?: boolean }) {
  const { audio, session } = useAppStore();
  const baseUrl = session?.activeUrl ?? '';
  const playingId = audio?.active ? audio.currentItem?.id : undefined;
  return (
    <div className="rounded-[18px] bg-[#12141A]/80 border border-white/[0.08] divide-y divide-white/[0.05]">
      {tracks.map((t, i) => {
        const playing = t.id === playingId;
        return (
          <div key={`${t.id}-${i}`} className="group px-3 py-2 flex items-center gap-3 hover:bg-white/[0.04]">
            <button type="button" onClick={() => ipc.audioPlayTracks(tracks, i).then((a) => useAppStore.setState({ audio: a })).catch(() => {})}
              className="flex items-center gap-3 min-w-0 flex-1 text-left">
              {numbered && (
                <span className="w-7 text-right text-xs tabular" style={{ color: playing ? 'var(--hf-accent)' : '#7C8496' }}>
                  <span className="group-hover:hidden">{playing ? '♪' : (t.indexNumber ?? i + 1)}</span>
                  <Play className="w-3 h-3 fill-current hidden group-hover:inline text-[#F4F5F7]" />
                </span>
              )}
              {showArt && (
                <img src={huefinCacheImageUrl(baseUrl, t.albumId ?? t.id, 'Primary', 100)} alt="" loading="lazy"
                  className="w-9 h-9 rounded-[6px] object-cover bg-[#1A1D24] shrink-0" />
              )}
              <div className="min-w-0 flex-1">
                <div className="text-sm font-medium truncate" style={{ color: playing ? 'var(--hf-accent)' : '#F4F5F7' }}>{t.name}</div>
                <div className="text-xs text-[#9CA3B2] truncate">
                  {[t.artists?.join(', ') ?? t.albumArtist, showArt ? t.album : undefined].filter(Boolean).join(' · ')}
                </div>
              </div>
            </button>
            <span className="text-xs text-[#7C8496] tabular w-10 text-right">{minutes(t.runTimeTicks)}</span>
            <SongMenu item={t} />
          </div>
        );
      })}
    </div>
  );
}

function BackButton({ label = 'Back' }: { label?: string }) {
  const { openMusicDetail } = useAppStore();
  return (
    <button type="button" onClick={() => openMusicDetail(null)} className="glass-control px-3 py-1.5 rounded-full text-xs text-[#F4F5F7] flex items-center gap-1">
      <ChevronLeft className="w-3.5 h-3.5" /> {label}
    </button>
  );
}

function PlayButtons({ tracks, what, extra, menuItem }: { tracks: BaseItem[]; what: string; extra?: React.ReactNode; menuItem?: BaseItem }) {
  const play = (list: BaseItem[]) => ipc.audioPlayTracks(list, 0).then((a) => useAppStore.setState({ audio: a })).catch(() => {});
  return (
    <div className="flex items-center gap-2 pt-1">
      <button type="button" disabled={!tracks.length} onClick={() => play(tracks)}
        className="px-5 py-2.5 rounded-full text-sm font-bold flex items-center gap-1.5 bg-[#F4F5F7] text-[#090A0D] disabled:opacity-40">
        <Play className="w-4 h-4 fill-current" /> Play
      </button>
      <button type="button" disabled={!tracks.length} onClick={() => play(shuffled(tracks))}
        className="glass-control px-5 py-2.5 rounded-full text-sm font-semibold flex items-center gap-1.5 text-[#F4F5F7] disabled:opacity-40">
        <Shuffle className="w-4 h-4" /> Shuffle
      </button>
      {extra}
      {tracks.length > 0 && menuItem && (
        <SongMenu item={{ ...menuItem, albumId: undefined, artistItems: undefined }} label={what} loadItems={async () => tracks} align="left" />
      )}
    </div>
  );
}

/** An album or playlist page: big artwork, Play / Shuffle / •••, then its songs. */
function Collection({ detail }: { detail: MusicDetail }) {
  const { session } = useAppStore();
  const [item, setItem] = useState<BaseItem | undefined>(detail.item);
  const [tracks, setTracks] = useState<BaseItem[] | null>(null);
  useEffect(() => {
    setTracks(null);
    if (!detail.item || detail.item.id !== detail.id) ipc.getItem(detail.id).then(setItem).catch(() => {});
    (detail.kind === 'playlist' ? ipc.getPlaylistItems(detail.id) : ipc.getAlbumTracks(detail.id))
      .then(setTracks)
      .catch(() => setTracks([]));
  }, [detail.id, detail.kind]); // eslint-disable-line react-hooks/exhaustive-deps
  const baseUrl = session?.activeUrl ?? '';
  const total = (tracks ?? []).reduce((n, t) => n + (t.runTimeTicks ?? 0), 0);
  const mins = Math.round(total / 600_000_000);
  return (
    <div className="space-y-6">
      <BackButton />
      <div className="flex items-end gap-7">
        <div className="w-56 h-56 shrink-0 rounded-[18px] overflow-hidden bg-[#12141A] border border-white/[0.08] shadow-2xl">
          <img src={huefinCacheImageUrl(baseUrl, detail.id, 'Primary', 600, item?.imageTags?.Primary)} alt="" className="w-full h-full object-cover" />
        </div>
        <div className="space-y-2 pb-2 min-w-0">
          <div className="text-[11px] font-semibold uppercase tracking-[0.16em] text-[#9CA3B2]">{detail.kind === 'playlist' ? 'Playlist' : 'Album'}</div>
          <div className="text-4xl font-extrabold text-[#F4F5F7] leading-tight line-clamp-2">{item?.name}</div>
          <div className="text-sm text-[#9CA3B2]">
            {[item?.albumArtist, item?.productionYear, tracks ? `${tracks.length} songs` : null, mins ? `${mins} min` : null].filter(Boolean).join(' · ')}
          </div>
          <PlayButtons tracks={tracks ?? []} what={item?.name ?? ''} menuItem={item ?? detail.item} />
        </div>
      </div>
      {tracks === null ? <div className="py-10 text-xs text-[#9CA3B2]">Loading songs…</div> : <TrackList tracks={tracks} showArt={detail.kind === 'playlist'} numbered />}
    </div>
  );
}

/** An artist: photo, Play / Shuffle / Artist radio, their most played songs, then their albums. */
function Artist({ detail }: { detail: MusicDetail }) {
  const { session, openMusicDetail } = useAppStore();
  const [item, setItem] = useState<BaseItem | undefined>(detail.item);
  const [albums, setAlbums] = useState<BaseItem[]>([]);
  const [top, setTop] = useState<BaseItem[]>([]);
  useEffect(() => {
    setAlbums([]); setTop([]);
    if (!detail.item || detail.item.id !== detail.id) ipc.getItem(detail.id).then(setItem).catch(() => {});
    ipc.getArtistAlbums(detail.id).then(setAlbums).catch(() => {});
    ipc.browseItems({ includeItemTypes: 'Audio', artistIds: detail.id, recursive: 'true', sortBy: 'PlayCount,SortName', sortOrder: 'Descending', limit: '10' })
      .then((r) => setTop(r.items))
      .catch(() => {});
  }, [detail.id]); // eslint-disable-line react-hooks/exhaustive-deps
  const baseUrl = session?.activeUrl ?? '';
  const name = item?.name ?? '';
  return (
    <div className="space-y-7">
      <BackButton />
      <div className="flex items-end gap-7">
        <div className="w-48 h-48 shrink-0 rounded-full overflow-hidden bg-[#12141A] border border-white/[0.08] shadow-2xl">
          <img src={huefinCacheImageUrl(baseUrl, detail.id, 'Primary', 500, item?.imageTags?.Primary)} alt="" className="w-full h-full object-cover" />
        </div>
        <div className="space-y-2 pb-2">
          <div className="text-[11px] font-semibold uppercase tracking-[0.16em] text-[#9CA3B2]">Artist</div>
          <div className="text-4xl font-extrabold text-[#F4F5F7]">{name}</div>
          <PlayButtons tracks={top} what={name} menuItem={item ?? detail.item}
            extra={
              <button type="button" onClick={() => ipc.audioPlayRadio(`${name} Radio`, detail.id).catch(() => {})}
                className="glass-control px-5 py-2.5 rounded-full text-sm font-semibold flex items-center gap-1.5 text-[#F4F5F7]">
                <Radio className="w-4 h-4" /> Artist radio
              </button>
            } />
        </div>
      </div>
      {top.length > 0 && (
        <section className="space-y-3">
          <h2 className="text-lg font-semibold text-[#F4F5F7]">Top songs</h2>
          <TrackList tracks={top} showArt numbered={false} />
        </section>
      )}
      {albums.length > 0 && (
        <section className="space-y-3">
          <h2 className="text-lg font-semibold text-[#F4F5F7]">Albums</h2>
          <div className="grid gap-5" style={{ gridTemplateColumns: 'repeat(auto-fill, minmax(160px, 1fr))' }}>
            {albums.map((a) => (
              <Tile key={a.id} item={a} subtitle={a.productionYear ? String(a.productionYear) : undefined}
                onOpen={() => openMusicDetail({ kind: 'album', id: a.id, item: a })}
                onPlay={() => ipc.getAlbumTracks(a.id).then((t) => ipc.audioPlayTracks(t, 0)).catch(() => {})} />
            ))}
          </div>
        </section>
      )}
    </div>
  );
}

export function MusicDetailView({ detail }: { detail: MusicDetail }) {
  return detail.kind === 'artist' ? <Artist detail={detail} /> : <Collection detail={detail} />;
}

/** Albums, Artists or Playlists from your music library as a grid; open one to see and play it. */
export function MusicGrid({ kind }: { kind: 'albums' | 'artists' | 'playlists' }) {
  const [list, setList] = useState<BaseItem[] | null>(null);
  const { pushNotice, openMusicDetail } = useAppStore();

  useEffect(() => {
    setList(null);
    musicLibraryId().then(async (parentId) => {
      const res = kind === 'albums'
        ? await ipc.getItems({ parentId, types: 'MusicAlbum', recursive: true, sortBy: 'SortName', limit: 1000 })
        : kind === 'artists'
          ? await ipc.getAlbumArtists(parentId ?? '')
          : await ipc.browseItems({ includeItemTypes: 'Playlist', recursive: 'true', mediaTypes: 'Audio', sortBy: 'SortName' });
      setList(res.items);
    }).catch((e) => { setList([]); pushNotice("Couldn't load your music", e instanceof Error ? e.message : String(e)); });
  }, [kind]); // eslint-disable-line react-hooks/exhaustive-deps

  if (list === null) return <div className="py-16 text-center text-xs text-[#9CA3B2]">Loading your music…</div>;
  if (list.length === 0) return <div className="py-16 text-center text-sm text-[#9CA3B2]">{kind === 'playlists' ? 'No music playlists yet.' : 'No music found in your library.'}</div>;
  const playAlbum = (a: BaseItem) =>
    (kind === 'playlists' ? ipc.getPlaylistItems(a.id) : ipc.getAlbumTracks(a.id)).then((t) => ipc.audioPlayTracks(t, 0)).catch(() => {});
  return (
    <div className="grid gap-5" style={{ gridTemplateColumns: 'repeat(auto-fill, minmax(160px, 1fr))' }}>
      {list.map((it) =>
        kind === 'artists'
          ? <Tile key={it.id} item={it} round onOpen={() => openMusicDetail({ kind: 'artist', id: it.id, item: it })} />
          : <Tile key={it.id} item={it} subtitle={kind === 'albums' ? it.albumArtist : it.childCount ? `${it.childCount} songs` : undefined}
              onOpen={() => openMusicDetail({ kind: kind === 'albums' ? 'album' : 'playlist', id: it.id, item: it })}
              onPlay={() => playAlbum(it)} />,
      )}
    </div>
  );
}


/** Search inside Music: artists, albums and songs, as you type. */
export function MusicSearchResults({ query }: { query: string }) {
  const { openMusicDetail } = useAppStore();
  const [res, setRes] = useState<{ artists: BaseItem[]; albums: BaseItem[]; songs: BaseItem[] } | null>(null);
  useEffect(() => {
    const q = query.trim();
    if (q.length < 2) { setRes(null); return; }
    let live = true;
    const t = setTimeout(async () => {
      const parentId = (await musicLibraryId().catch(() => undefined)) ?? undefined;
      const base = { searchTerm: q, recursive: 'true' } as Record<string, string>;
      const withLib = parentId ? { ...base, parentId } : base;
      const [a, b, c] = await Promise.all([
        ipc.browseItems({ ...base, includeItemTypes: 'MusicArtist', limit: '20' }).catch(() => ({ items: [] as BaseItem[] })),
        ipc.browseItems({ ...withLib, includeItemTypes: 'MusicAlbum', limit: '30' }).catch(() => ({ items: [] as BaseItem[] })),
        ipc.browseItems({ ...withLib, includeItemTypes: 'Audio', limit: '60' }).catch(() => ({ items: [] as BaseItem[] })),
      ]);
      if (live) setRes({ artists: a.items, albums: b.items, songs: c.items });
    }, 300);
    return () => { live = false; clearTimeout(t); };
  }, [query]);
  if (query.trim().length < 2) return null;
  if (res === null) return <div className="py-16 text-center text-xs text-[#9CA3B2]">Searching your music…</div>;
  if (!res.artists.length && !res.albums.length && !res.songs.length)
    return <div className="py-16 text-center text-sm text-[#9CA3B2]">No music matches “{query.trim()}”.</div>;
  const grid = { gridTemplateColumns: 'repeat(auto-fill, minmax(160px, 1fr))' };
  return (
    <div className="space-y-7">
      {res.artists.length > 0 && (
        <section className="space-y-3">
          <h2 className="text-lg font-bold text-[#F4F5F7]">Artists</h2>
          <div className="grid gap-5" style={grid}>
            {res.artists.map((it) => <Tile key={it.id} item={it} round onOpen={() => openMusicDetail({ kind: 'artist', id: it.id, item: it })} />)}
          </div>
        </section>
      )}
      {res.albums.length > 0 && (
        <section className="space-y-3">
          <h2 className="text-lg font-bold text-[#F4F5F7]">Albums</h2>
          <div className="grid gap-5" style={grid}>
            {res.albums.map((it) => (
              <Tile key={it.id} item={it} subtitle={it.albumArtist}
                onOpen={() => openMusicDetail({ kind: 'album', id: it.id, item: it })}
                onPlay={() => ipc.getAlbumTracks(it.id).then((t) => ipc.audioPlayTracks(t, 0)).catch(() => {})} />
            ))}
          </div>
        </section>
      )}
      {res.songs.length > 0 && (
        <section className="space-y-3">
          <h2 className="text-lg font-bold text-[#F4F5F7]">Songs</h2>
          <TrackList tracks={res.songs} showArt numbered={false} />
        </section>
      )}
    </div>
  );
}
