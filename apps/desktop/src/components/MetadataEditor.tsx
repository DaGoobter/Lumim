import { useEffect, useState } from 'react';
import { Check, Loader2, Search, Trash2, X } from 'lucide-react';
import { huefinCacheImageUrl, ipc } from '../ipc/bridge';
import { useAppStore } from '../state/useAppStore';

type Json = Record<string, unknown>;
const str = (v: unknown) => (v == null ? '' : String(v));

const IMAGE_TYPES = ['Primary', 'Backdrop', 'Logo', 'Thumb', 'Banner', 'Art', 'Disc'] as const;
const IMAGE_LABELS: Record<string, string> = { Primary: 'Poster', Backdrop: 'Backdrop', Logo: 'Logo', Thumb: 'Thumbnail', Banner: 'Banner', Art: 'Clear art', Disc: 'Disc' };
const IDENTIFIABLE = ['Movie', 'Series', 'BoxSet', 'MusicAlbum', 'MusicArtist', 'Person', 'MusicVideo', 'Book', 'Trailer'];

/**
 * Admins: change a title's details, fix a wrong match (Identify), and pick new posters, backdrops and logos from
 * the online databases your server uses (TMDB, TVDB, Fanart and so on).
 */
export function MetadataEditor({ itemId, title, onClose }: { itemId: string; title?: string; onClose: () => void }) {
  const { pushNotice } = useAppStore();
  const [raw, setRaw] = useState<Json | null>(null);
  const [tab, setTab] = useState<'details' | 'identify' | 'images'>('images');

  const load = () => ipc.metaRawItem(itemId).then(setRaw).catch((e) => pushNotice("Couldn't load this title", String(e)));
  useEffect(() => { load(); }, [itemId]); // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => { if (e.key === 'Escape') onClose(); };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [onClose]);

  const type = str(raw?.Type);
  const tabs: Array<[typeof tab, string]> = [['details', 'Details'], ...(IDENTIFIABLE.includes(type) ? [['identify', 'Identify'] as [typeof tab, string]] : []), ['images', 'Images']];

  return (
    <div className="fixed inset-0 z-[80] bg-black/60 backdrop-blur-sm flex items-center justify-center p-6" onClick={onClose}>
      <div className="w-full max-w-5xl h-[85vh] rounded-[22px] bg-[#0E1015] border border-white/[0.1] flex flex-col overflow-hidden" onClick={(e) => e.stopPropagation()}>
        <div className="flex items-center gap-4 px-6 py-4 border-b border-white/[0.08]">
          <div className="min-w-0 flex-1">
            <div className="text-xs font-bold tracking-wider text-[#9CA3B2]">EDIT METADATA</div>
            <div className="text-lg font-bold text-[#F4F5F7] truncate">{str(raw?.Name) || title || '…'}</div>
          </div>
          <div className="hf-segmented">
            {tabs.map(([id, label]) => (
              <button key={id} type="button" className="hf-seg-btn" aria-pressed={tab === id} onClick={() => setTab(id)}>{label}</button>
            ))}
          </div>
          <button type="button" onClick={onClose} aria-label="Close" className="w-9 h-9 rounded-full hover:bg-white/10 flex items-center justify-center text-[#F4F5F7]"><X className="w-4 h-4" /></button>
        </div>
        <div className="flex-1 overflow-y-auto hf-scroll p-6">
          {!raw ? <div className="text-sm text-[#9CA3B2]">Loading…</div>
            : tab === 'details' ? <DetailsTab itemId={itemId} raw={raw} onSaved={load} />
            : tab === 'identify' ? <IdentifyTab itemId={itemId} raw={raw} onApplied={load} />
            : <ImagesTab itemId={itemId} />}
        </div>
      </div>
    </div>
  );
}

const field = 'w-full rounded-[10px] bg-white/[0.07] border border-white/12 px-3 py-2 text-sm text-[#F4F5F7]';

function DetailsTab({ itemId, raw, onSaved }: { itemId: string; raw: Json; onSaved: () => void }) {
  const { pushNotice } = useAppStore();
  const pick = (r: Json) => ({
    Name: str(r.Name), OriginalTitle: str(r.OriginalTitle), SortName: str(r.ForcedSortName ?? r.SortName),
    ProductionYear: str(r.ProductionYear), OfficialRating: str(r.OfficialRating), CommunityRating: str(r.CommunityRating),
    Overview: str(r.Overview), Tagline: Array.isArray(r.Taglines) ? str((r.Taglines as unknown[])[0]) : '',
    Genres: Array.isArray(r.Genres) ? (r.Genres as string[]).join(', ') : '',
  });
  const [form, setForm] = useState(pick(raw));
  const [saving, setSaving] = useState(false);
  const set = (k: keyof typeof form) => (e: { target: { value: string } }) => setForm((f) => ({ ...f, [k]: e.target.value }));
  const toServer = (f: typeof form): Json => ({
    Name: f.Name, OriginalTitle: f.OriginalTitle, ForcedSortName: f.SortName,
    ProductionYear: f.ProductionYear ? Number(f.ProductionYear) : null, OfficialRating: f.OfficialRating,
    CommunityRating: f.CommunityRating ? Number(f.CommunityRating) : null, Overview: f.Overview,
    Taglines: f.Tagline ? [f.Tagline] : [], Genres: f.Genres.split(',').map((g) => g.trim()).filter(Boolean),
  });
  return (
    <form className="space-y-3 max-w-3xl" onSubmit={async (e) => {
      e.preventDefault(); setSaving(true);
      try { await ipc.metaSaveDiff(itemId, toServer(pick(raw)), toServer(form)); pushNotice('Saved', 'The new details are on the server.'); onSaved(); }
      catch (err) { pushNotice("Couldn't save", String(err)); }
      setSaving(false);
    }}>
      <label className="block text-xs text-[#9CA3B2]">Title<input className={field} value={form.Name} onChange={set('Name')} /></label>
      <div className="grid grid-cols-2 gap-3">
        <label className="block text-xs text-[#9CA3B2]">Original title<input className={field} value={form.OriginalTitle} onChange={set('OriginalTitle')} /></label>
        <label className="block text-xs text-[#9CA3B2]">Sort title<input className={field} value={form.SortName} onChange={set('SortName')} /></label>
      </div>
      <div className="grid grid-cols-3 gap-3">
        <label className="block text-xs text-[#9CA3B2]">Year<input className={field} value={form.ProductionYear} onChange={set('ProductionYear')} /></label>
        <label className="block text-xs text-[#9CA3B2]">Rating (PG-13, TV-MA…)<input className={field} value={form.OfficialRating} onChange={set('OfficialRating')} /></label>
        <label className="block text-xs text-[#9CA3B2]">Score (0–10)<input className={field} value={form.CommunityRating} onChange={set('CommunityRating')} /></label>
      </div>
      <label className="block text-xs text-[#9CA3B2]">Genres (separated by commas)<input className={field} value={form.Genres} onChange={set('Genres')} /></label>
      <label className="block text-xs text-[#9CA3B2]">Tagline<input className={field} value={form.Tagline} onChange={set('Tagline')} /></label>
      <label className="block text-xs text-[#9CA3B2]">Overview<textarea rows={6} className={field} value={form.Overview} onChange={set('Overview')} /></label>
      <button type="submit" disabled={saving} className="px-5 py-2 rounded-full text-sm font-semibold" style={{ background: 'var(--hf-accent)', color: 'var(--hf-accent-fg)' }}>
        {saving ? 'Saving…' : 'Save'}
      </button>
    </form>
  );
}

function IdentifyTab({ itemId, raw, onApplied }: { itemId: string; raw: Json; onApplied: () => void }) {
  const { pushNotice } = useAppStore();
  const ids = (raw.ProviderIds ?? {}) as Record<string, string>;
  const [name, setName] = useState(str(raw.Name));
  const [year, setYear] = useState(str(raw.ProductionYear));
  const [provIds, setProvIds] = useState<Record<string, string>>({ Tmdb: ids.Tmdb ?? '', Imdb: ids.Imdb ?? '', Tvdb: ids.Tvdb ?? '' });
  const [results, setResults] = useState<Json[] | null>(null);
  const [replaceImages, setReplaceImages] = useState(true);
  const [busy, setBusy] = useState<string | null>(null);
  const search = async () => {
    setBusy('search');
    const pIds = Object.fromEntries(Object.entries(provIds).filter(([, v]) => v.trim()));
    const r = await ipc.metaRemoteSearch(str(raw.Type), {
      ItemId: itemId, IncludeDisabledProviders: true,
      SearchInfo: { Name: name.trim() || undefined, Year: year ? Number(year) : undefined, ProviderIds: pIds },
    }).catch((e) => { pushNotice('Search failed', String(e)); return []; });
    setResults(r); setBusy(null);
  };
  return (
    <div className="space-y-4">
      <div className="grid grid-cols-[1fr_120px] gap-3">
        <label className="block text-xs text-[#9CA3B2]">Name<input className={field} value={name} onChange={(e) => setName(e.target.value)} /></label>
        <label className="block text-xs text-[#9CA3B2]">Year<input className={field} value={year} onChange={(e) => setYear(e.target.value.replace(/\D/g, '').slice(0, 4))} /></label>
      </div>
      <div className="grid grid-cols-3 gap-3">
        {Object.keys(provIds).map((k) => (
          <label key={k} className="block text-xs text-[#9CA3B2]">{k} ID<input className={field} value={provIds[k]} onChange={(e) => setProvIds((p) => ({ ...p, [k]: e.target.value }))} /></label>
        ))}
      </div>
      <div className="flex items-center gap-4">
        <button type="button" onClick={search} className="px-5 py-2 rounded-full text-sm font-semibold flex items-center gap-2" style={{ background: 'var(--hf-accent)', color: 'var(--hf-accent-fg)' }}>
          {busy === 'search' ? <Loader2 className="w-4 h-4 animate-spin" /> : <Search className="w-4 h-4" />} Search
        </button>
        <label className="flex items-center gap-2 text-sm text-[#C9CED8]"><input type="checkbox" checked={replaceImages} onChange={(e) => setReplaceImages(e.target.checked)} /> Replace existing images</label>
      </div>
      {results && results.length === 0 && <div className="text-sm text-[#9CA3B2]">No matches. Try a different name or add an ID.</div>}
      <div className="grid grid-cols-2 gap-3">
        {(results ?? []).map((r, i) => (
          <button key={i} type="button" disabled={busy != null} onClick={async () => {
            setBusy(String(i));
            await ipc.metaApplyRemoteSearch(itemId, r, replaceImages).catch(() => {});
            setBusy(null); pushNotice('Match applied', 'The server is fetching the new details and pictures.'); onApplied();
          }} className="flex gap-3 text-left rounded-[14px] bg-[#12141A] border border-white/[0.08] p-3 hover:border-white/25">
            <div className="w-16 h-24 rounded-lg overflow-hidden bg-white/[0.06] shrink-0">{r.ImageUrl ? <img src={str(r.ImageUrl)} alt="" className="w-full h-full object-cover" /> : null}</div>
            <div className="min-w-0">
              <div className="text-sm font-semibold text-[#F4F5F7]">{str(r.Name)} {r.ProductionYear ? `(${str(r.ProductionYear)})` : ''}</div>
              <div className="text-xs text-[#9CA3B2]">{str(r.SearchProviderName)}</div>
              <div className="text-xs text-[#9CA3B2] line-clamp-3 mt-1">{str(r.Overview)}</div>
              {busy === String(i) && <Loader2 className="w-4 h-4 animate-spin mt-1 text-[#9CA3B2]" />}
            </div>
          </button>
        ))}
      </div>
    </div>
  );
}

function ImagesTab({ itemId }: { itemId: string }) {
  const { session, pushNotice } = useAppStore();
  const [current, setCurrent] = useState<Json[]>([]);
  const [kind, setKind] = useState<string>('Primary');
  const [remote, setRemote] = useState<Json[] | null>(null);
  const [provider, setProvider] = useState('');
  const [allLanguages, setAllLanguages] = useState(false);
  const [busy, setBusy] = useState<string | null>(null);
  const [stamp, setStamp] = useState(Date.now());

  const loadCurrent = () => ipc.metaListImages(itemId).then(setCurrent).catch(() => setCurrent([]));
  useEffect(() => { loadCurrent(); }, [itemId]); // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => {
    setRemote(null); setProvider('');
    ipc.metaRemoteImages(itemId, kind).then((r) => setRemote(((r?.Images as Json[]) ?? []))).catch(() => setRemote([]));
  }, [itemId, kind]);

  const mine = current.filter((c) => c.ImageType === kind);
  const lang = navigator.language.slice(0, 2);
  const shown = (remote ?? []).filter((r) => (!provider || r.ProviderName === provider) && (allLanguages || !r.Language || r.Language === lang || r.Language === 'en'));
  const providers = Array.from(new Set((remote ?? []).map((r) => str(r.ProviderName)).filter(Boolean)));
  const wide = kind !== 'Primary';

  return (
    <div className="space-y-5">
      <div className="hf-segmented flex-wrap">
        {IMAGE_TYPES.map((t) => (
          <button key={t} type="button" className="hf-seg-btn" aria-pressed={kind === t} onClick={() => setKind(t)}>{IMAGE_LABELS[t]}</button>
        ))}
      </div>

      <div>
        <div className="text-xs font-bold tracking-wider text-[#9CA3B2] mb-2">CURRENT</div>
        {mine.length === 0 ? <div className="text-sm text-[#9CA3B2]">No {IMAGE_LABELS[kind].toLowerCase()} yet.</div> : (
          <div className="flex gap-3 flex-wrap">
            {mine.map((img) => {
              const idx = Number(img.ImageIndex ?? 0);
              return (
                <div key={idx} className={`relative rounded-[12px] overflow-hidden bg-[#12141A] border border-white/[0.08] ${wide ? 'w-64 aspect-video' : 'w-32 aspect-[2/3]'}`}>
                  <img src={`${huefinCacheImageUrl(session?.activeUrl ?? '', itemId, kind as 'Primary', 500, str(img.ImageTag))}&_=${stamp}`} alt="" className={`w-full h-full ${kind === 'Logo' ? 'object-contain p-2' : 'object-cover'}`} />
                  <button type="button" title="Remove" onClick={async () => {
                    await ipc.metaDeleteImage(itemId, kind, idx).catch(() => {}); loadCurrent(); setStamp(Date.now());
                  }} className="absolute top-1.5 right-1.5 w-7 h-7 rounded-full bg-black/60 text-white flex items-center justify-center hover:bg-black/80"><Trash2 className="w-3.5 h-3.5" /></button>
                </div>
              );
            })}
          </div>
        )}
      </div>

      <div>
        <div className="flex items-center gap-3 flex-wrap mb-3">
          <div className="text-xs font-bold tracking-wider text-[#9CA3B2]">FROM ONLINE DATABASES</div>
          <div className="flex-1" />
          {providers.length > 1 && (
            <div className="hf-segmented">
              <button type="button" className="hf-seg-btn" aria-pressed={provider === ''} onClick={() => setProvider('')}>All</button>
              {providers.map((p) => <button key={p} type="button" className="hf-seg-btn" aria-pressed={provider === p} onClick={() => setProvider(p)}>{p}</button>)}
            </div>
          )}
          <label className="flex items-center gap-2 text-xs text-[#C9CED8]"><input type="checkbox" checked={allLanguages} onChange={(e) => setAllLanguages(e.target.checked)} /> All languages</label>
        </div>
        {remote === null ? <div className="text-sm text-[#9CA3B2] flex items-center gap-2"><Loader2 className="w-4 h-4 animate-spin" /> Looking online…</div>
          : shown.length === 0 ? <div className="text-sm text-[#9CA3B2]">Nothing found online for this. Try "All languages", or Identify first if the match is wrong.</div>
          : (
            <div className="grid gap-3" style={{ gridTemplateColumns: `repeat(auto-fill, minmax(${wide ? 220 : 130}px, 1fr))` }}>
              {shown.map((r, i) => {
                const url = str(r.Url);
                return (
                  <button key={url + i} type="button" disabled={busy != null} title="Use this one" onClick={async () => {
                    setBusy(url);
                    try {
                      await ipc.metaDownloadRemoteImage(itemId, kind, url);
                      await loadCurrent(); setStamp(Date.now());
                      pushNotice('Picture updated', `New ${IMAGE_LABELS[kind].toLowerCase()} saved on the server.`);
                    } catch (e) { pushNotice("Couldn't use that picture", String(e)); }
                    setBusy(null);
                  }} className="text-left group">
                    <div className={`relative rounded-[12px] overflow-hidden bg-[#12141A] border border-white/[0.08] group-hover:border-white/40 ${wide ? 'aspect-video' : 'aspect-[2/3]'}`}>
                      <img src={str(r.ThumbnailUrl) || url} alt="" loading="lazy" className={`w-full h-full ${kind === 'Logo' ? 'object-contain p-2' : 'object-cover'}`} />
                      {busy === url && <div className="absolute inset-0 bg-black/50 flex items-center justify-center"><Loader2 className="w-6 h-6 animate-spin text-white" /></div>}
                      <div className="absolute inset-0 bg-black/0 group-hover:bg-black/30 flex items-center justify-center opacity-0 group-hover:opacity-100 transition"><Check className="w-7 h-7 text-white" /></div>
                    </div>
                    <div className="text-[11px] text-[#9CA3B2] mt-1 truncate">
                      {[str(r.ProviderName), r.Width && r.Height ? `${str(r.Width)}×${str(r.Height)}` : '', str(r.Language).toUpperCase(), r.CommunityRating ? `★ ${Number(r.CommunityRating).toFixed(1)}` : ''].filter(Boolean).join(' · ')}
                    </div>
                  </button>
                );
              })}
            </div>
          )}
      </div>
    </div>
  );
}
