import { useEffect, useState } from 'react';
import { Disc3, Play, Radio, Shuffle, Sparkles } from 'lucide-react';
import { huefinCacheImageUrl, ipc } from '../ipc/bridge';
import type { BaseItem, StationInfo } from '../ipc/types';
import { useAppStore } from '../state/useAppStore';
import { HorizontalShelf } from '../screens/HomeScreen';
import { musicLibraryId, shuffled, Tile } from './MusicLibrary';

interface Mix { seed: { id: string; name: string }; others: string[] }
interface HomeData {
  recent: BaseItem[];
  stations: StationInfo[];
  mixes: Mix[];
  recentlyAdded: BaseItem[];
  topArtists: BaseItem[];
  genres: string[];
  playlists: BaseItem[];
}

/** Kept between visits so Music Home shows straight away, then refreshes (like the other apps). */
let cached: HomeData | null = null;

async function loadHome(): Promise<HomeData> {
  const lib = await musicLibraryId();
  const safe = <T,>(p: Promise<T>, fallback: T) => p.catch(() => fallback);
  const [recentSongs, topSongs, added, lists, genres, stations] = await Promise.all([
    safe(ipc.getSongs(lib, 'DatePlayed', 'Descending', 'IsPlayed', 80), [] as BaseItem[]),
    safe(ipc.getSongs(lib, 'PlayCount', 'Descending', 'IsPlayed', 120), [] as BaseItem[]),
    safe(ipc.getItems({ parentId: lib, types: 'MusicAlbum', recursive: true, sortBy: 'DateCreated', sortOrder: 'Descending', limit: 24 }).then((r) => r.items), [] as BaseItem[]),
    safe(ipc.browseItems({ includeItemTypes: 'Playlist', recursive: 'true', mediaTypes: 'Audio', sortBy: 'DateCreated', sortOrder: 'Descending', limit: '12' }).then((r) => r.items), [] as BaseItem[]),
    safe(ipc.getGenres(lib), [] as string[]),
    safe(ipc.audioStations(), [] as StationInfo[]),
  ]);

  // Jump back in: the albums of the songs you played last, newest first, then a couple of playlists.
  const albumIds: string[] = [];
  for (const s of recentSongs) if (s.albumId && !albumIds.includes(s.albumId)) albumIds.push(s.albumId);
  let recentAlbums: BaseItem[] = [];
  if (albumIds.length) {
    const found = await safe(ipc.browseItems({ ids: albumIds.slice(0, 12).join(',') }).then((r) => r.items), [] as BaseItem[]);
    const byId = new Map(found.map((a) => [a.id, a]));
    recentAlbums = albumIds.map((id) => byId.get(id)).filter((a): a is BaseItem => !!a);
  }

  // Top artists, by how often their songs come up in what you play most.
  const counts = new Map<string, { id: string; name: string; n: number }>();
  for (const s of topSongs) {
    for (const a of s.artistItems ?? []) {
      const c = counts.get(a.id) ?? { id: a.id, name: a.name ?? '', n: 0 };
      c.n += Math.max(1, s.userData?.playCount ?? 1);
      counts.set(a.id, c);
    }
  }
  const top = [...counts.values()].sort((a, b) => b.n - a.n).slice(0, 12);
  let topArtists: BaseItem[] = [];
  if (top.length) {
    const found = await safe(ipc.browseItems({ ids: top.map((t) => t.id).join(',') }).then((r) => r.items), [] as BaseItem[]);
    const byId = new Map(found.map((a) => [a.id, a]));
    topArtists = top.map((t) => byId.get(t.id)).filter((a): a is BaseItem => !!a);
  }
  const mixes = top.slice(0, 4).map((seed, i) => ({ seed, others: top.slice(4 + i * 2, 6 + i * 2).map((t) => t.name) }));

  return {
    recent: [...recentAlbums.slice(0, 10), ...lists.slice(0, 2)],
    stations: stations.filter((s) => s.id !== 'dj'),
    mixes,
    recentlyAdded: added,
    topArtists,
    genres: genres.slice(0, 18),
    playlists: lists,
  };
}

const MIX_COLOURS = [
  ['#FF4D6D', '#7B2FF7'],
  ['#00C2FF', '#3A47D5'],
  ['#FFB347', '#FF5E62'],
  ['#2BE7A6', '#118AB2'],
];
const GENRE_COLOURS = ['#FF4D6D', '#7B2FF7', '#00A3FF', '#16C79A', '#FF9F1C', '#E056FD', '#3D5AFE', '#F15BB5', '#00BBF9'];

function play(list: Promise<BaseItem[]>) {
  list.then((t) => (t.length ? ipc.audioPlayTracks(t, 0).then((a) => useAppStore.setState({ audio: a })) : undefined)).catch(() => {});
}

/** Music Home: the DJ, what you played lately, stations, mixes made from your favourite artists, new music, genres. */
export function MusicHome() {
  const { openMusicDetail, pushNotice, session } = useAppStore();
  const [data, setData] = useState<HomeData | null>(cached);
  const baseUrl = session?.activeUrl ?? '';

  useEffect(() => {
    let live = true;
    loadHome().then((d) => {
      cached = d;
      if (live) setData(d);
    });
    return () => {
      live = false;
    };
  }, []);

  const startStation = async (id: string) => {
    try {
      const lib = await musicLibraryId();
      useAppStore.setState({ audio: await ipc.audioPlayStation(id, lib) });
    } catch (e) {
      pushNotice('Music', e instanceof Error ? e.message : String(e));
    }
  };
  const openAlbumOrPlaylist = (it: BaseItem) =>
    openMusicDetail({ kind: it.type === 'Playlist' ? 'playlist' : 'album', id: it.id, item: it });
  const playAlbumOrPlaylist = (it: BaseItem) =>
    play(it.type === 'Playlist' ? ipc.getPlaylistItems(it.id) : ipc.getAlbumTracks(it.id));
  const tileRow = 'flex gap-5 pb-2';

  return (
    <div className="space-y-9">
      {/* The DJ */}
      <div className="hf-page-pad">
        <div className="relative overflow-hidden rounded-[26px] p-8 min-h-[220px] flex items-end"
          style={{ background: 'linear-gradient(120deg, #2B1055 0%, #7597DE 55%, #FF4D6D 100%)' }}>
          <div className="absolute -right-10 -top-16 w-[360px] h-[360px] rounded-full bg-white/10 blur-2xl" />
          <div className="absolute right-12 top-1/2 -translate-y-1/2 hidden md:flex items-center justify-center w-40 h-40 rounded-full bg-black/25 border border-white/20">
            <Disc3 className="w-20 h-20 text-white/85 hf-spin-slow" />
          </div>
          <div className="relative space-y-3 max-w-xl">
            <div className="text-xs font-bold uppercase tracking-[0.2em] text-white/80 flex items-center gap-1.5"><Sparkles className="w-3.5 h-3.5" /> Huefin DJ</div>
            <div className="text-3xl font-extrabold text-white leading-tight">Your music, mixed for you</div>
            <div className="text-sm text-white/85">Heavy rotation, favourites, throwbacks and new finds, with a voice between sets.</div>
            <div className="flex gap-2 pt-1">
              <button type="button" onClick={() => startStation('dj')}
                className="px-5 py-2.5 rounded-full bg-white text-black text-sm font-bold flex items-center gap-1.5 hover:scale-[1.03] transition-transform">
                <Play className="w-4 h-4 fill-current" /> Start the DJ
              </button>
              <button type="button" onClick={() => startStation('shuffle')}
                className="px-5 py-2.5 rounded-full bg-black/30 text-white text-sm font-semibold flex items-center gap-1.5 border border-white/25 hover:bg-black/40">
                <Shuffle className="w-4 h-4" /> Shuffle everything
              </button>
            </div>
          </div>
        </div>
      </div>

      {!data && <div className="hf-page-pad py-10 text-xs text-[#9CA3B2]">Loading your music…</div>}

      {data && data.recent.length > 0 && (
        <HorizontalShelf title="Jump back in" containerClass={tileRow}>
          {data.recent.map((it) => (
            <Tile key={it.id} item={it} width={180} subtitle={it.type === 'Playlist' ? 'Playlist' : it.albumArtist}
              onOpen={() => openAlbumOrPlaylist(it)} onPlay={() => playAlbumOrPlaylist(it)} />
          ))}
        </HorizontalShelf>
      )}

      {data && data.stations.length > 0 && (
        <HorizontalShelf title="Your stations" containerClass="flex gap-4 pb-2">
          {data.stations.map((s, i) => (
            <button key={s.id} type="button" onClick={() => startStation(s.id)}
              className="group shrink-0 w-[250px] h-[130px] rounded-[20px] p-5 text-left relative overflow-hidden border border-white/10 hover:border-white/30 transition-colors"
              style={{ background: `linear-gradient(135deg, ${GENRE_COLOURS[(i * 2) % GENRE_COLOURS.length]}55, #12141A 80%)` }}>
              <Radio className="w-5 h-5 text-white/80" />
              <div className="mt-3 text-base font-bold text-white">{s.name}</div>
              <div className="text-xs text-white/65 line-clamp-2">{s.subtitle}</div>
              <span className="absolute right-4 bottom-4 w-9 h-9 rounded-full bg-white text-black flex items-center justify-center opacity-0 group-hover:opacity-100 transition-opacity">
                <Play className="w-4 h-4 fill-current ml-0.5" />
              </span>
            </button>
          ))}
        </HorizontalShelf>
      )}

      {data && data.mixes.length > 0 && (
        <HorizontalShelf title="Made for you" containerClass="flex gap-5 pb-2">
          {data.mixes.map((m, i) => {
            const [a, b] = MIX_COLOURS[i % MIX_COLOURS.length];
            return (
              <button key={m.seed.id} type="button"
                onClick={() => ipc.audioPlayRadio(`${m.seed.name} Mix`, m.seed.id).then((s) => useAppStore.setState({ audio: s })).catch(() => {})}
                className="group shrink-0 w-[200px] text-left">
                <div className="relative aspect-square rounded-[18px] overflow-hidden" style={{ background: `linear-gradient(145deg, ${a}, ${b})` }}>
                  <img src={huefinCacheImageUrl(baseUrl, m.seed.id, 'Primary', 400)} alt="" loading="lazy"
                    className="absolute inset-0 w-full h-full object-cover mix-blend-luminosity opacity-45 group-hover:scale-[1.04] transition-transform duration-300" />
                  <div className="absolute inset-0 p-4 flex flex-col justify-end bg-gradient-to-t from-black/50 to-transparent">
                    <div className="text-xl font-extrabold text-white leading-tight">{m.seed.name}<br />Mix</div>
                  </div>
                  <span className="absolute right-3 top-3 w-9 h-9 rounded-full bg-white text-black flex items-center justify-center opacity-0 group-hover:opacity-100 transition-opacity">
                    <Play className="w-4 h-4 fill-current ml-0.5" />
                  </span>
                </div>
                <div className="mt-2 text-xs text-[#9CA3B2] truncate">{[m.seed.name, ...m.others].join(', ')}</div>
              </button>
            );
          })}
        </HorizontalShelf>
      )}

      {data && data.recentlyAdded.length > 0 && (
        <HorizontalShelf title="Recently added" containerClass={tileRow}>
          {data.recentlyAdded.map((it) => (
            <Tile key={it.id} item={it} width={180} subtitle={it.albumArtist}
              onOpen={() => openAlbumOrPlaylist(it)} onPlay={() => playAlbumOrPlaylist(it)} />
          ))}
        </HorizontalShelf>
      )}

      {data && data.topArtists.length > 0 && (
        <HorizontalShelf title="Your top artists" containerClass={tileRow}>
          {data.topArtists.map((it) => (
            <Tile key={it.id} item={it} width={160} round onOpen={() => openMusicDetail({ kind: 'artist', id: it.id, item: it })} />
          ))}
        </HorizontalShelf>
      )}

      {data && data.playlists.length > 0 && (
        <HorizontalShelf title="Playlists" containerClass={tileRow}>
          {data.playlists.map((it) => (
            <Tile key={it.id} item={it} width={180} subtitle={it.childCount ? `${it.childCount} songs` : 'Playlist'}
              onOpen={() => openAlbumOrPlaylist(it)} onPlay={() => playAlbumOrPlaylist(it)} />
          ))}
        </HorizontalShelf>
      )}

      {data && data.genres.length > 0 && (
        <section className="hf-page-pad space-y-3">
          <h2 className="text-lg font-semibold text-[#F4F5F7]">Genres</h2>
          <div className="grid gap-3" style={{ gridTemplateColumns: 'repeat(auto-fill, minmax(180px, 1fr))' }}>
            {data.genres.map((g, i) => (
              <button key={g} type="button"
                onClick={async () => {
                  const lib = await musicLibraryId();
                  play(ipc.getItems({ parentId: lib, types: 'Audio', recursive: true, genres: g, sortBy: 'Random', limit: 150 }).then((r) => shuffled(r.items)));
                }}
                className="h-[76px] rounded-[16px] px-4 flex items-end pb-3 text-left font-bold text-white hover:brightness-110 transition"
                style={{ background: `linear-gradient(135deg, ${GENRE_COLOURS[i % GENRE_COLOURS.length]}, ${GENRE_COLOURS[(i + 3) % GENRE_COLOURS.length]}88)` }}
                title={`Shuffle ${g}`}>
                {g}
              </button>
            ))}
          </div>
        </section>
      )}
    </div>
  );
}
