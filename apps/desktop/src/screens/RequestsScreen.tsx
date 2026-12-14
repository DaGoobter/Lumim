import { useEffect, useState } from 'react';
import { Check, Plus, Search, Sparkles, X } from 'lucide-react';
import { ipc } from '../ipc/bridge';
import type { SeerrRequestItem, SeerrResult, SeerrSessionState } from '../ipc/types';
import { useAppStore } from '../state/useAppStore';

export function RequestsScreen() {
  const { appearance, pushNotice } = useAppStore();
  const [seerr, setSeerr] = useState<SeerrSessionState | null>(null);
  const [addr, setAddr] = useState('');
  const [user, setUser] = useState('');
  const [pass, setPass] = useState('');
  const [tab, setTab] = useState<'trending' | 'requests'>('trending');
  const [query, setQuery] = useState('');
  const [items, setItems] = useState<SeerrResult[]>([]);
  const [requests, setRequests] = useState<SeerrRequestItem[]>([]);

  const loadData = async () => {
    const st = await ipc.seerrSnapshot();
    setSeerr(st);
    if (!st.address) {
      const discovered = await ipc.seerrDiscover().catch(() => null);
      if (discovered) setAddr(discovered);
    } else {
      const [trend, reqs] = await Promise.all([
        ipc.seerrTrending().catch(() => []),
        ipc.seerrRequests().catch(() => []),
      ]);
      setItems(trend);
      setRequests(reqs);
    }
  };

  useEffect(() => {
    loadData();
  }, []);

  const topPad = appearance.navMode === 'topbar' ? 'pt-[78px]' : 'pt-7';
  const canManage = ((seerr?.user?.permissions ?? 0) & 2) !== 0 || ((seerr?.user?.permissions ?? 0) & 16) !== 0;

  return (
    <div className={`h-full overflow-y-auto hf-scroll ${topPad} pb-14 hf-page-pad space-y-6`}>
      <div className="flex flex-wrap items-center justify-between gap-4">
        <div>
          <h1 className="text-2xl font-bold text-[#F4F5F7]">Requests</h1>
          <p className="text-xs text-[#9CA3B2] mt-0.5">
            Discover and request movies & shows via Seerr / Jellyseerr
          </p>
        </div>

        {seerr?.sessionCookie && (
          <div className="flex items-center gap-3">
            <div className="hf-segmented">
              <button
                type="button"
                onClick={() => setTab('trending')}
                aria-pressed={tab === 'trending'}
                className="hf-seg-btn"
              >
                Discover
              </button>
              <button
                type="button"
                onClick={() => setTab('requests')}
                aria-pressed={tab === 'requests'}
                className="hf-seg-btn"
              >
                Requests ({requests.length})
              </button>
            </div>
            <button
              type="button"
              onClick={async () => {
                await ipc.seerrSignOut();
                await loadData();
              }}
              className="glass-control px-3 py-1.5 rounded-full text-xs text-[#9CA3B2]"
            >
              Disconnect
            </button>
          </div>
        )}
      </div>

      {!seerr?.sessionCookie ? (
        <form
          onSubmit={async (e) => {
            e.preventDefault();
            try {
              await ipc.seerrSignIn(addr, user, pass);
              await loadData();
              pushNotice('Requests', 'Connected to Seerr / Jellyseerr.');
            } catch (err) {
              pushNotice('Requests Error', String(err));
            }
          }}
          className="rounded-[18px] bg-[#12141A] border border-white/[0.08] p-6 max-w-md space-y-4"
        >
          <div className="flex items-center gap-2 text-base font-semibold">
            <Sparkles className="w-4 h-4" style={{ color: 'var(--hf-accent)' }} />
            <span>Connect Seerr / Jellyseerr</span>
          </div>
          <input
            type="url"
            value={addr}
            onChange={(e) => setAddr(e.target.value)}
            placeholder="https://requests.example.com or http://192.168.1.50:5055"
            className="w-full rounded-[10px] bg-white/[0.07] border border-white/15 px-3 py-2 text-sm text-[#F4F5F7]"
            required
          />
          <input
            type="text"
            value={user}
            onChange={(e) => setUser(e.target.value)}
            placeholder="Jellyfin username"
            className="w-full rounded-[10px] bg-white/[0.07] border border-white/15 px-3 py-2 text-sm text-[#F4F5F7]"
            required
          />
          <input
            type="password"
            value={pass}
            onChange={(e) => setPass(e.target.value)}
            placeholder="Jellyfin password"
            className="w-full rounded-[10px] bg-white/[0.07] border border-white/15 px-3 py-2 text-sm text-[#F4F5F7]"
          />
          <button
            type="submit"
            className="px-5 py-2.5 rounded-full text-xs font-semibold"
            style={{ background: 'var(--hf-accent)', color: 'var(--hf-accent-fg)' }}
          >
            Sign In with Jellyfin
          </button>
        </form>
      ) : tab === 'trending' ? (
        <div className="space-y-5">
          <form
            onSubmit={async (e) => {
              e.preventDefault();
              if (!query.trim()) {
                setItems(await ipc.seerrTrending());
              } else {
                setItems(await ipc.seerrSearch(query.trim()));
              }
            }}
            className="flex gap-2 max-w-md"
          >
            <div className="relative flex-1">
              <Search className="w-4 h-4 text-[#9CA3B2] absolute left-3 top-1/2 -translate-y-1/2" />
              <input
                type="search"
                value={query}
                onChange={(e) => setQuery(e.target.value)}
                placeholder="Search TMDB to request…"
                className="w-full rounded-full bg-white/[0.07] border border-white/12 pl-9 pr-4 py-2 text-xs text-[#F4F5F7] focus:outline-none"
              />
            </div>
            <button
              type="submit"
              className="glass-control px-4 py-2 rounded-full text-xs font-semibold text-[#F4F5F7]"
            >
              Search
            </button>
          </form>

          <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-4">
            {items.map((r) => {
              const title = r.title ?? r.name ?? 'Untitled';
              const yr = (r.releaseDate ?? r.firstAirDate ?? '').slice(0, 4);
              const mt = r.mediaType ?? (r.name && !r.title ? 'tv' : 'movie');
              const requested = (r.mediaInfo?.status ?? 0) >= 2;
              return (
                <div
                  key={`${mt}-${r.id}`}
                  className="rounded-[16px] bg-[#12141A] border border-white/[0.08] p-4 flex gap-3.5 justify-between"
                >
                  <div className="min-w-0 flex-1 space-y-1.5">
                    <div className="text-sm font-semibold text-[#F4F5F7] truncate">{title}</div>
                    <div className="text-xs text-[#9CA3B2] uppercase">
                      {mt} {yr ? `· ${yr}` : ''}
                    </div>
                    {r.overview && (
                      <p className="text-xs text-[#9CA3B2] line-clamp-2">{r.overview}</p>
                    )}
                    <button
                      type="button"
                      disabled={requested}
                      onClick={async () => {
                        await ipc.seerrRequest(mt, r.id);
                        pushNotice('Requests', `Requested ${title}`);
                        await loadData();
                      }}
                      className="mt-2 inline-flex items-center gap-1.5 px-3.5 py-1.5 rounded-full text-xs font-semibold disabled:opacity-50"
                      style={{
                        background: requested ? 'rgba(255,255,255,0.10)' : 'var(--hf-accent)',
                        color: requested ? '#9CA3B2' : 'var(--hf-accent-fg)',
                      }}
                    >
                      {requested ? <Check className="w-3.5 h-3.5" /> : <Plus className="w-3.5 h-3.5" />}
                      <span>{requested ? 'Already Requested / Available' : 'Request'}</span>
                    </button>
                  </div>
                </div>
              );
            })}
          </div>
        </div>
      ) : (
        <div className="rounded-[18px] bg-[#12141A] border border-white/[0.08] divide-y divide-white/[0.06]">
          {requests.map((req) => (
            <div key={req.id} className="p-4 flex items-center justify-between gap-4">
              <div>
                <div className="text-sm font-semibold text-[#F4F5F7]">
                  {(req.type ?? 'Media').toUpperCase()} #{req.media?.tmdbId ?? req.id}
                </div>
                <div className="text-xs text-[#9CA3B2]">
                  Requested by {req.requestedBy?.displayName ?? req.requestedBy?.jellyfinUsername ?? 'User'}
                </div>
              </div>
              {canManage && req.status === 1 && (
                <div className="flex items-center gap-2">
                  <button
                    type="button"
                    onClick={async () => {
                      await ipc.seerrApprove(req.id);
                      await loadData();
                    }}
                    className="w-8 h-8 rounded-full bg-emerald-500/20 text-emerald-300 flex items-center justify-center"
                    aria-label="Approve request"
                  >
                    <Check className="w-4 h-4" />
                  </button>
                  <button
                    type="button"
                    onClick={async () => {
                      await ipc.seerrDecline(req.id);
                      await loadData();
                    }}
                    className="w-8 h-8 rounded-full bg-rose-500/20 text-rose-300 flex items-center justify-center"
                    aria-label="Decline request"
                  >
                    <X className="w-4 h-4" />
                  </button>
                </div>
              )}
            </div>
          ))}
        </div>
      )}
    </div>
  );
}
