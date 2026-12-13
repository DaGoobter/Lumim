import React, { useEffect, useRef, useState } from 'react';
import { Film, Play, Search, Sparkles, Tv, X } from 'lucide-react';
import { huefinCacheImageUrl, ipc } from '../ipc/bridge';
import type { BaseItem } from '../ipc/types';
import { useAppStore } from '../state/useAppStore';

type SearchScope = 'all' | 'Movie' | 'Series' | 'Episode' | 'Audio' | 'Book';

export function SpotlightModal() {
  const {
    searchOpen,
    searchInitialChar,
    appearance,
    session,
    closeSpotlight,
    navigate,
    playItem,
    openBook,
  } = useAppStore();

  const dialogRef = useRef<HTMLDialogElement>(null);
  const inputRef = useRef<HTMLInputElement>(null);
  const pressedOutsideRef = useRef(false);
  const pendingInitCharRef = useRef<{ char: string; ts: number } | null>(null);

  const [query, setQuery] = useState('');
  const [scope, setScope] = useState<SearchScope>('all');
  const [results, setResults] = useState<BaseItem[]>([]);
  const [recents, setRecents] = useState<string[]>([]);
  const [loading, setLoading] = useState(false);

  useEffect(() => {
    const dlg = dialogRef.current;
    if (!dlg) return;
    if (searchOpen && !dlg.open) {
      if (searchInitialChar) {
        setQuery(searchInitialChar);
        pendingInitCharRef.current = { char: searchInitialChar, ts: performance.now() };
      } else {
        pendingInitCharRef.current = null;
      }
      dlg.showModal();
      requestAnimationFrame(() => inputRef.current?.focus());
      ipc.recentSearches().then(setRecents).catch(() => {});
    } else if (!searchOpen && dlg.open) {
      pendingInitCharRef.current = null;
      dlg.close();
    }
  }, [searchOpen, searchInitialChar]);

  useEffect(() => {
    if (!searchOpen) return;
    const onKeyUp = (e: KeyboardEvent) => {
      if (pendingInitCharRef.current && e.key === pendingInitCharRef.current.char) {
        pendingInitCharRef.current = null;
      }
    };
    window.addEventListener('keyup', onKeyUp);
    return () => window.removeEventListener('keyup', onKeyUp);
  }, [searchOpen]);

  useEffect(() => {
    if (!searchOpen) return;
    const trimmed = query.trim();
    if (!trimmed) {
      setResults([]);
      return;
    }
    setLoading(true);
    const t = setTimeout(() => {
      ipc
        .searchItems(trimmed, false)
        .then((items) => setResults(items))
        .catch(() => setResults([]))
        .finally(() => setLoading(false));
    }, 160);
    return () => clearTimeout(t);
  }, [query, searchOpen]);

  const filtered = results.filter((it) => scope === 'all' || it.type === scope);

  const handleOpenItem = (it: BaseItem) => {
    if (query.trim()) {
      ipc.searchItems(query.trim(), true).catch(() => {});
    }
    closeSpotlight();
    if (it.type === 'Book') {
      openBook(it);
    } else if (it.type === 'Audio' || it.type === 'MusicAlbum' || it.type === 'MusicArtist') {
      navigate('music');
    } else if (it.type === 'TvChannel') {
      playItem(it);
    } else {
      navigate('detail', { detailItemId: it.seriesId ?? it.id });
    }
  };

  const handleKeyDown = (e: React.KeyboardEvent<HTMLInputElement>) => {
    if (e.key === 'Enter' && !e.nativeEvent.isComposing && e.nativeEvent.keyCode !== 229) {
      e.preventDefault();
      if (filtered[0]) {
        handleOpenItem(filtered[0]);
      }
    }
  };

  const outsideDialog = (e: React.PointerEvent<HTMLDialogElement>) => {
    const dlg = dialogRef.current;
    if (!dlg) return false;
    const panel = dlg.querySelector('#spotlight-panel');
    if (!panel) return false;
    const r = panel.getBoundingClientRect();
    return e.clientX < r.left || e.clientX > r.right || e.clientY < r.top || e.clientY > r.bottom;
  };

  const topOffset = appearance.navMode === 'topbar' ? 'mt-[74px]' : 'mt-[56px]';
  const baseUrl = session?.activeUrl ?? '';

  return (
    <dialog
      ref={dialogRef}
      closedby="any"
      aria-label="Search"
      onClose={() => closeSpotlight()}
      onPointerDown={(e) => {
        pressedOutsideRef.current = outsideDialog(e);
      }}
      onPointerUp={(e) => {
        if (pressedOutsideRef.current && outsideDialog(e)) {
          closeSpotlight();
        }
      }}
      className="m-0 p-0 bg-transparent border-0 max-w-none max-h-none w-screen h-screen overflow-hidden"
    >
      <div className="w-full h-full flex justify-center items-start px-4">
        <div
          id="spotlight-panel"
          className={`${topOffset} w-[min(680px,100%)] rounded-[22px] liquid-glass-strong overflow-hidden flex flex-col`}
        >
          {/* Search input header — ZERO keyboard shortcut hints */}
          <div className="h-[56px] px-4 flex items-center gap-3 border-b border-white/[0.09]">
            <Search className="w-5 h-5 text-[#9CA3B2] shrink-0" />
            <label htmlFor="spotlight-input" className="sr-only">
              Search media library
            </label>
            <input
              ref={inputRef}
              id="spotlight-input"
              type="text"
              value={query}
              onChange={(e) => {
                const next = e.target.value;
                const pending = pendingInitCharRef.current;
                if (
                  pending &&
                  performance.now() - pending.ts < 80 &&
                  query === pending.char &&
                  next === pending.char + pending.char
                ) {
                  pendingInitCharRef.current = null;
                  return;
                }
                pendingInitCharRef.current = null;
                setQuery(next);
              }}
              onKeyDown={handleKeyDown}
              placeholder="Search movies, shows, episodes, music, books, or genres…"
              className="flex-1 bg-transparent text-base text-[#F4F5F7] placeholder:text-[#7C8496] focus:outline-none"
            />
            {query && (
              <button
                type="button"
                onClick={() => {
                  setQuery('');
                  inputRef.current?.focus();
                }}
                className="px-2.5 py-1 rounded-full bg-white/[0.08] hover:bg-white/[0.14] text-xs font-medium text-[#9CA3B2] hover:text-[#F4F5F7]"
              >
                Clear
              </button>
            )}
            <button
              type="button"
              onClick={closeSpotlight}
              className="w-8 h-8 rounded-full hover:bg-white/[0.10] flex items-center justify-center text-[#9CA3B2] hover:text-[#F4F5F7]"
              aria-label="Close search"
            >
              <X className="w-4 h-4" />
            </button>
          </div>

          {/* Scope filters */}
          <div className="px-4 py-2 border-b border-white/[0.08] flex flex-wrap items-center justify-between gap-2 bg-white/[0.02]">
            <div className="hf-segmented" role="group" aria-label="Search scope">
              {(
                [
                  ['all', 'All'],
                  ['Movie', 'Movies'],
                  ['Series', 'Shows'],
                  ['Episode', 'Episodes'],
                  ['Audio', 'Music'],
                  ['Book', 'Books'],
                ] as const
              ).map(([id, label]) => (
                <button
                  key={id}
                  type="button"
                  onClick={() => setScope(id)}
                  aria-pressed={scope === id}
                  className="hf-seg-btn"
                >
                  {label}
                </button>
              ))}
            </div>
            <button
              type="button"
              onClick={() => {
                closeSpotlight();
                navigate('requests');
              }}
              className="px-3 py-1 rounded-full text-xs font-medium glass-control text-[#9CA3B2] hover:text-[#F4F5F7] flex items-center gap-1.5"
            >
              <Sparkles className="w-3.5 h-3.5" style={{ color: 'var(--hf-accent)' }} />
              <span>Requests</span>
            </button>
          </div>

          {/* Scrollable results body — NO keyboard shortcut footer bar */}
          <div className="max-h-[450px] overflow-y-auto hf-scroll p-3 space-y-2">
            {!query.trim() ? (
              <div className="space-y-4 p-1">
                {recents.length > 0 && (
                  <div className="space-y-2">
                    <div className="flex items-center justify-between px-1">
                      <span className="text-xs font-semibold uppercase tracking-wider text-[#7C8496]">
                        Recent Searches
                      </span>
                      <button
                        type="button"
                        onClick={() => {
                          ipc.clearRecentSearches().then(() => setRecents([])).catch(() => {});
                        }}
                        className="text-xs text-[#7C8496] hover:text-[#F4F5F7]"
                      >
                        Clear
                      </button>
                    </div>
                    <div className="flex flex-wrap gap-2">
                      {recents.map((r) => (
                        <button
                          key={r}
                          type="button"
                          onClick={() => setQuery(r)}
                          className="glass-control px-3 py-1.5 rounded-full text-xs text-[#F4F5F7]"
                        >
                          {r}
                        </button>
                      ))}
                    </div>
                  </div>
                )}

                <div className="space-y-2">
                  <div className="px-1 text-xs font-semibold uppercase tracking-wider text-[#7C8496]">
                    Browse by Genre
                  </div>
                  <div className="grid grid-cols-2 sm:grid-cols-4 gap-2">
                    {['Sci-Fi', 'Thriller', 'Drama', 'Animation'].map((g) => (
                      <button
                        key={g}
                        type="button"
                        onClick={() => setQuery(g)}
                        className="rounded-[12px] bg-white/[0.06] hover:bg-white/[0.11] border border-white/[0.08] px-3 py-2.5 text-left text-xs font-semibold text-[#F4F5F7] transition-colors"
                      >
                        {g}
                      </button>
                    ))}
                  </div>
                </div>
              </div>
            ) : loading ? (
              <div className="py-10 text-center text-xs text-[#9CA3B2]">Searching library…</div>
            ) : filtered.length === 0 ? (
              <div className="py-10 text-center space-y-3">
                <div className="text-sm font-medium text-[#F4F5F7]">No matches in your library</div>
                <button
                  type="button"
                  onClick={() => {
                    closeSpotlight();
                    navigate('requests');
                  }}
                  className="glass-control px-4 py-2 rounded-full text-xs font-semibold text-[#F4F5F7]"
                >
                  Search on Requests (Seerr)
                </button>
              </div>
            ) : (
              <div className="divide-y divide-white/[0.06]">
                {filtered.slice(0, 24).map((it) => {
                  const thumb = huefinCacheImageUrl(baseUrl, it.id, 'Primary', 160, it.imageTags?.Primary);
                  return (
                    <div
                      key={it.id}
                      className="flex items-center justify-between gap-3 py-2 px-2 rounded-[12px] hover:bg-white/[0.06] transition-colors"
                    >
                      <button
                        type="button"
                        onClick={() => handleOpenItem(it)}
                        className="flex items-center gap-3 min-w-0 flex-1 text-left"
                      >
                        <img
                          src={thumb}
                          alt={it.name ?? 'Item'}
                          className="w-10 h-14 rounded-[7px] object-cover bg-[#12141A] shrink-0"
                        />
                        <div className="min-w-0 flex-1">
                          <div className="text-sm font-semibold text-[#F4F5F7] truncate">
                            {it.seriesName && it.type === 'Episode' ? `${it.seriesName} · ${it.name}` : it.name}
                          </div>
                          <div className="text-xs text-[#9CA3B2] flex items-center gap-1.5 mt-0.5">
                            {it.type === 'Movie' ? <Film className="w-3 h-3" /> : <Tv className="w-3 h-3" />}
                            <span>{it.type}</span>
                            {it.productionYear && <span>· {it.productionYear}</span>}
                          </div>
                        </div>
                      </button>
                      {(it.type === 'Movie' || it.type === 'Episode' || it.type === 'TvChannel') && (
                        <button
                          type="button"
                          onClick={() => {
                            closeSpotlight();
                            playItem(it);
                          }}
                          className="w-8 h-8 rounded-full bg-[#F4F5F7] text-[#090A0D] flex items-center justify-center hover:scale-105 shrink-0"
                          aria-label={`Play ${it.name}`}
                        >
                          <Play className="w-3.5 h-3.5 fill-current ml-0.5" />
                        </button>
                      )}
                    </div>
                  );
                })}
              </div>
            )}
          </div>
        </div>
      </div>
    </dialog>
  );
}
