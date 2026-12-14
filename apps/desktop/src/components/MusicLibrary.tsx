import { useEffect, useState } from 'react';
import { ChevronLeft, Play, Shuffle } from 'lucide-react';
import { huefinCacheImageUrl, ipc, isTauri } from '../ipc/bridge';
import type { BaseItem } from '../ipc/types';
import { useAppStore } from '../state/useAppStore';

/** Your music library (or the first one), for Albums, Artists and Songs. */
export async function musicLibraryId(): Promise<string | undefined> {
  if (!isTauri()) return 'lib-music';
  const views = await ipc.getUserViews().catch(() => []);
  return views.find((v) => v.collectionType === 'music')?.id;
}

const shuffled = <T,>(a: T[]) => {
  const b = [...a];
  for (let i = b.length - 1; i > 0; i--) { const j = Math.floor(Math.random() * (i + 1)); [b[i], b[j]] = [b[j], b[i]]; }
  return b;
};

function Tile({ item, round, subtitle, onOpen }: { item: BaseItem; round?: boolean; subtitle?: string; onOpen: () => void }) {
  const { session } = useAppStore();
  const src = huefinCacheImageUrl(session?.activeUrl ?? '', item.id, 'Primary', 400, item.imageTags?.Primary);
  return (
    <button type="button" onClick={onOpen} className="text-left group min-w-0">
      <div className={`aspect-square overflow-hidden bg-[#12141A] border border-white/[0.08] ${round ? 'rounded-full' : 'rounded-[14px]'}`}>
        {(item.imageTags?.Primary || !isTauri()) && <img src={src} alt="" loading="lazy" className="w-full h-full object-cover group-hover:scale-[1.03] transition-transform" />}
      </div>
      <div className={`mt-2 text-sm font-semibold text-[#F4F5F7] truncate ${round ? 'text-center' : ''}`}>{item.name}</div>
      {subtitle && <div className="text-xs text-[#9CA3B2] truncate">{subtitle}</div>}
    </button>
  );
}

function TrackList({ tracks }: { tracks: BaseItem[] }) {
  return (
    <div className="rounded-[18px] bg-[#12141A] border border-white/[0.08] divide-y divide-white/[0.06]">
      {tracks.map((t, i) => (
        <button key={t.id} type="button" onClick={() => ipc.audioPlayTracks(tracks, i)}
          className="w-full px-4 py-3 flex items-center gap-3 text-left hover:bg-white/[0.04]">
          <span className="w-6 text-xs text-[#7C8496] tabular">{t.indexNumber ?? i + 1}</span>
          <div className="min-w-0 flex-1">
            <div className="text-sm font-medium text-[#F4F5F7] truncate">{t.name}</div>
            <div className="text-xs text-[#9CA3B2] truncate">{t.artists?.join(', ') ?? t.albumArtist ?? ''}</div>
          </div>
        </button>
      ))}
    </div>
  );
}

function Album({ album, onBack }: { album: BaseItem; onBack: () => void }) {
  const [tracks, setTracks] = useState<BaseItem[]>([]);
  useEffect(() => { ipc.getAlbumTracks(album.id).then(setTracks).catch(() => setTracks([])); }, [album.id]);
  return (
    <div className="space-y-5">
      <button type="button" onClick={onBack} className="glass-control px-3 py-1.5 rounded-full text-xs text-[#F4F5F7] flex items-center gap-1">
        <ChevronLeft className="w-3.5 h-3.5" /> Back
      </button>
      <div className="flex items-end gap-5">
        <div className="w-40 shrink-0"><Tile item={album} onOpen={() => {}} /></div>
        <div className="space-y-2 pb-6">
          <div className="text-2xl font-bold text-[#F4F5F7]">{album.name}</div>
          <div className="text-sm text-[#9CA3B2]">{[album.albumArtist, album.productionYear].filter(Boolean).join(' · ')}</div>
          <div className="flex gap-2 pt-1">
            <button type="button" disabled={!tracks.length} onClick={() => ipc.audioPlayTracks(tracks, 0)}
              className="px-4 py-2 rounded-full text-xs font-bold flex items-center gap-1.5 bg-[#F4F5F7] text-[#090A0D]">
              <Play className="w-3.5 h-3.5 fill-current" /> Play
            </button>
            <button type="button" disabled={!tracks.length} onClick={() => ipc.audioPlayTracks(shuffled(tracks), 0)}
              className="glass-control px-4 py-2 rounded-full text-xs font-semibold flex items-center gap-1.5 text-[#F4F5F7]">
              <Shuffle className="w-3.5 h-3.5" /> Shuffle
            </button>
          </div>
        </div>
      </div>
      <TrackList tracks={tracks} />
    </div>
  );
}

/** Albums or Artists from your music library; open one to see and play what's in it. */
export function MusicBrowser({ kind }: { kind: 'albums' | 'artists' }) {
  const [list, setList] = useState<BaseItem[] | null>(null);
  const [album, setAlbum] = useState<BaseItem | null>(null);
  const [artist, setArtist] = useState<BaseItem | null>(null);
  const [artistAlbums, setArtistAlbums] = useState<BaseItem[]>([]);
  const { pushNotice } = useAppStore();

  useEffect(() => {
    setList(null); setAlbum(null); setArtist(null);
    musicLibraryId().then(async (parentId) => {
      const res = kind === 'albums'
        ? await ipc.getItems({ parentId, types: 'MusicAlbum', recursive: true, sortBy: 'SortName', limit: 500 })
        : await ipc.getAlbumArtists(parentId ?? '');
      setList(res.items);
    }).catch((e) => { setList([]); pushNotice("Couldn't load your music", e instanceof Error ? e.message : String(e)); });
  }, [kind]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    if (artist) ipc.getArtistAlbums(artist.id).then(setArtistAlbums).catch(() => setArtistAlbums([]));
  }, [artist]);

  if (album) return <Album album={album} onBack={() => setAlbum(null)} />;
  if (artist)
    return (
      <div className="space-y-5">
        <button type="button" onClick={() => setArtist(null)} className="glass-control px-3 py-1.5 rounded-full text-xs text-[#F4F5F7] flex items-center gap-1">
          <ChevronLeft className="w-3.5 h-3.5" /> Artists
        </button>
        <div className="text-2xl font-bold text-[#F4F5F7]">{artist.name}</div>
        <div className="grid gap-5" style={{ gridTemplateColumns: 'repeat(auto-fill, minmax(150px, 1fr))' }}>
          {artistAlbums.map((a) => <Tile key={a.id} item={a} subtitle={a.productionYear ? String(a.productionYear) : undefined} onOpen={() => setAlbum(a)} />)}
        </div>
      </div>
    );
  if (list === null) return <div className="py-16 text-center text-xs text-[#9CA3B2]">Loading your music…</div>;
  if (list.length === 0) return <div className="py-16 text-center text-sm text-[#9CA3B2]">No music found in your library.</div>;
  return (
    <div className="grid gap-5" style={{ gridTemplateColumns: 'repeat(auto-fill, minmax(150px, 1fr))' }}>
      {list.map((it) =>
        kind === 'albums'
          ? <Tile key={it.id} item={it} subtitle={it.albumArtist} onOpen={() => setAlbum(it)} />
          : <Tile key={it.id} item={it} round onOpen={() => setArtist(it)} />,
      )}
    </div>
  );
}
