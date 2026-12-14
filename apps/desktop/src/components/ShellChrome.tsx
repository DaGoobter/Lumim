import React, { useEffect, useRef } from 'react';
import {
  BookOpen,
  Download,
  Film,
  Home,
  LayoutGrid,
  Music,
  PanelLeft,
  Radio,
  Search,
  Settings,
  Shield,
  Sparkles,
  Tv,
  Users,
} from 'lucide-react';
import huefinIcon from '../assets/huefin.png';
import { ipc } from '../ipc/bridge';
import { useAppStore, type RouteView } from '../state/useAppStore';
import { WindowControls } from './WindowControls';

interface NavDest {
  id: string;
  label: string;
  icon: React.ReactNode;
  active: boolean;
  onClick: () => void;
}

export function ShellChrome({ children }: { children: React.ReactNode }) {
  const {
    view,
    libraryKind,
    searchOpen,
    appearance,
    session,
    isAdmin,
    navigate,
    openSpotlight,
    updateAppearance,
  } = useAppStore();

  const isSidebarMode = appearance.navMode === 'sidebar';
  const isAttached = appearance.sidebarStyle === 'attached';
  const collapsed = appearance.sidebarCollapsed;
  const widthPx = collapsed ? 68 : appearance.sidebarWidth;

  const draggingRef = useRef(false);

  useEffect(() => {
    const onPointerMove = (e: PointerEvent) => {
      if (!draggingRef.current) return;
      const offset = isAttached ? 0 : 12;
      const w = Math.max(180, Math.min(340, Math.round(e.clientX - offset)));
      updateAppearance({ sidebarWidth: w, sidebarCollapsed: false });
    };
    const onPointerUp = () => {
      if (draggingRef.current) document.body.style.userSelect = '';
      draggingRef.current = false;
    };
    window.addEventListener('pointermove', onPointerMove);
    window.addEventListener('pointerup', onPointerUp);
    return () => {
      window.removeEventListener('pointermove', onPointerMove);
      window.removeEventListener('pointerup', onPointerUp);
    };
  }, [isAttached, updateAppearance]);

  const primaryDests: NavDest[] = [
    {
      id: 'home',
      label: 'Home',
      icon: <Home className="w-[17px] h-[17px]" />,
      active: !searchOpen && view === 'home',
      onClick: () => navigate('home'),
    },
    {
      id: 'livetv',
      label: 'Live TV',
      icon: <Radio className="w-[17px] h-[17px]" />,
      active: !searchOpen && view === 'livetv',
      onClick: () => navigate('livetv'),
    },
  ];

  const libraryDests: NavDest[] = [
    {
      id: 'movies',
      label: 'Movies',
      icon: <Film className="w-[17px] h-[17px]" />,
      active: !searchOpen && view === 'library' && libraryKind === 'movies',
      onClick: () =>
        navigate('library', {
          libraryId: 'lib-movies',
          libraryTitle: 'Movies',
          libraryKind: 'movies',
        }),
    },
    {
      id: 'shows',
      label: 'TV Shows',
      icon: <Tv className="w-[17px] h-[17px]" />,
      active: !searchOpen && view === 'library' && libraryKind === 'shows',
      onClick: () =>
        navigate('library', {
          libraryId: 'lib-shows',
          libraryTitle: 'TV Shows',
          libraryKind: 'shows',
        }),
    },
    {
      id: 'music',
      label: 'Music',
      icon: <Music className="w-[17px] h-[17px]" />,
      active: !searchOpen && view === 'music',
      onClick: () => navigate('music', { libraryKind: 'music' }),
    },
    {
      id: 'books',
      label: 'Books',
      icon: <BookOpen className="w-[17px] h-[17px]" />,
      active: !searchOpen && view === 'books',
      onClick: () => navigate('books', { libraryKind: 'books' }),
    },
    {
      id: 'studios',
      label: 'Studios',
      icon: <LayoutGrid className="w-[17px] h-[17px]" />,
      active: !searchOpen && view === 'studios',
      onClick: () => navigate('studios'),
    },
  ];

  const extraDests: NavDest[] = [
    {
      id: 'rewind',
      label: 'Rewind',
      icon: <Sparkles className="w-[17px] h-[17px]" />,
      active: !searchOpen && view === 'rewind',
      onClick: () => navigate('rewind'),
    },
    {
      id: 'family',
      label: 'Profiles',
      icon: <Users className="w-[17px] h-[17px]" />,
      active: !searchOpen && view === 'family',
      onClick: () => navigate('family'),
    },
    ...(isAdmin
      ? [
          {
            id: 'admin',
            label: 'Admin',
            icon: <Shield className="w-[17px] h-[17px]" />,
            active: !searchOpen && view === 'admin',
            onClick: () => navigate('admin'),
          },
        ]
      : []),
  ];

  const downloadsActive = !searchOpen && view === 'downloads';
  const settingsActive = !searchOpen && view === 'settings';
  const userName = session?.activeSession?.userName ?? 'Alex';
  const serverName = session?.activeSession?.serverName ?? 'Home Server';
  const initial = userName.slice(0, 1).toUpperCase();

  const renderSidebarBtn = (d: NavDest) => (
    <button
      key={d.id}
      type="button"
      onClick={d.onClick}
      aria-current={d.active ? 'page' : undefined}
      title={d.label}
      aria-label={d.label}
      className={`${
        collapsed
          ? 'w-10 h-10 mx-auto flex items-center justify-center'
          : 'w-full flex items-center gap-2.5 px-2.5 py-2 text-sm font-medium'
      } rounded-[10px] transition-colors ${
        d.active
          ? 'hf-nav-eclipse text-[#F4F5F7]'
          : 'text-[#9CA3B2] hover:text-[#F4F5F7] hover:bg-white/[0.06]'
      }`}
    >
      <span
        className="flex items-center justify-center shrink-0"
        style={d.active ? { color: 'var(--hf-accent)' } : undefined}
      >
        {d.icon}
      </span>
      {!collapsed && <span className="truncate">{d.label}</span>}
    </button>
  );

  const sidebarContent = (
    <>
      <div className="p-2.5 space-y-4 overflow-y-auto hf-scroll">
        {collapsed ? (
          <div className="space-y-1.5">
            {/* Non-clickable icon-only Huefin logo */}
            <div className="flex items-center justify-center pt-1">
              <div
                className="w-10 h-10 rounded-[11px] flex items-center justify-center pointer-events-none select-none"
                title="Huefin"
              >
                <img src={huefinIcon} alt="Huefin" className="w-8 h-8 object-contain" />
              </div>
            </div>
            <div className="flex justify-center">
              <button
                type="button"
                onClick={() => updateAppearance({ sidebarCollapsed: false })}
                className="w-10 h-10 mx-auto rounded-[10px] flex items-center justify-center text-[#9CA3B2] hover:text-[#F4F5F7] hover:bg-white/[0.08] transition-colors"
                aria-label="Expand sidebar"
                title="Expand sidebar"
              >
                <PanelLeft className="w-[17px] h-[17px]" />
              </button>
            </div>
            <div className="flex justify-center">
              <button
                type="button"
                onClick={() => openSpotlight('')}
                className={`w-10 h-10 mx-auto rounded-[10px] flex items-center justify-center transition-colors ${
                  searchOpen
                    ? 'hf-nav-eclipse text-[#F4F5F7]'
                    : 'text-[#9CA3B2] hover:text-[#F4F5F7] hover:bg-white/[0.08]'
                }`}
                title="Search"
                aria-label="Search"
                aria-expanded={searchOpen}
              >
                <span
                  className="flex items-center justify-center shrink-0"
                  style={searchOpen ? { color: 'var(--hf-accent)' } : undefined}
                >
                  <Search className="w-[17px] h-[17px]" />
                </span>
              </button>
            </div>
            <div className="flex justify-center">
              <button
                type="button"
                onClick={() => navigate('downloads')}
                className={`w-10 h-10 mx-auto rounded-[10px] flex items-center justify-center transition-colors ${
                  downloadsActive
                    ? 'hf-nav-eclipse text-[#F4F5F7]'
                    : 'text-[#9CA3B2] hover:text-[#F4F5F7] hover:bg-white/[0.08]'
                }`}
                aria-current={downloadsActive ? 'page' : undefined}
                title="Downloads"
                aria-label="Downloads"
              >
                <span
                  className="flex items-center justify-center shrink-0"
                  style={downloadsActive ? { color: 'var(--hf-accent)' } : undefined}
                >
                  <Download className="w-[17px] h-[17px]" />
                </span>
              </button>
            </div>
            <div className="flex justify-center">
              <button
                type="button"
                onClick={() => navigate('settings')}
                className={`w-10 h-10 mx-auto rounded-[10px] flex items-center justify-center transition-colors ${
                  settingsActive
                    ? 'hf-nav-eclipse text-[#F4F5F7]'
                    : 'text-[#9CA3B2] hover:text-[#F4F5F7] hover:bg-white/[0.08]'
                }`}
                aria-current={settingsActive ? 'page' : undefined}
                title="Settings"
                aria-label="Settings"
              >
                <span
                  className="flex items-center justify-center shrink-0"
                  style={settingsActive ? { color: 'var(--hf-accent)' } : undefined}
                >
                  <Settings className="w-[17px] h-[17px]" />
                </span>
              </button>
            </div>
          </div>
        ) : (
          <div className="flex items-center justify-between px-0.5 pt-1 gap-1">
            {/* Non-clickable icon-only Huefin mark (no wordmark) */}
            <div
              className="rounded-[10px] p-0.5 flex items-center justify-center shrink-0 pointer-events-none select-none"
              title="Huefin"
            >
              <img src={huefinIcon} alt="Huefin" className="w-8 h-8 object-contain" />
            </div>
            <div className="flex items-center gap-0.5">
              <button
                type="button"
                onClick={() => openSpotlight('')}
                className={`w-7 h-7 rounded-[8px] flex items-center justify-center transition-colors ${
                  searchOpen
                    ? 'hf-nav-eclipse text-[#F4F5F7]'
                    : 'text-[#9CA3B2] hover:text-[#F4F5F7] hover:bg-white/[0.08]'
                }`}
                title="Search"
                aria-label="Search"
                aria-expanded={searchOpen}
              >
                <span
                  className="flex items-center justify-center shrink-0"
                  style={searchOpen ? { color: 'var(--hf-accent)' } : undefined}
                >
                  <Search className="w-4 h-4" />
                </span>
              </button>
              <button
                type="button"
                onClick={() => navigate('downloads')}
                className={`w-7 h-7 rounded-[8px] flex items-center justify-center transition-colors ${
                  downloadsActive
                    ? 'hf-nav-eclipse text-[#F4F5F7]'
                    : 'text-[#9CA3B2] hover:text-[#F4F5F7] hover:bg-white/[0.08]'
                }`}
                aria-current={downloadsActive ? 'page' : undefined}
                title="Downloads"
                aria-label="Downloads"
              >
                <span
                  className="flex items-center justify-center shrink-0"
                  style={downloadsActive ? { color: 'var(--hf-accent)' } : undefined}
                >
                  <Download className="w-4 h-4" />
                </span>
              </button>
              <button
                type="button"
                onClick={() => navigate('settings')}
                className={`w-7 h-7 rounded-[8px] flex items-center justify-center transition-colors ${
                  settingsActive
                    ? 'hf-nav-eclipse text-[#F4F5F7]'
                    : 'text-[#9CA3B2] hover:text-[#F4F5F7] hover:bg-white/[0.08]'
                }`}
                aria-current={settingsActive ? 'page' : undefined}
                title="Settings"
                aria-label="Settings"
              >
                <span
                  className="flex items-center justify-center shrink-0"
                  style={settingsActive ? { color: 'var(--hf-accent)' } : undefined}
                >
                  <Settings className="w-4 h-4" />
                </span>
              </button>
              <button
                type="button"
                onClick={() => updateAppearance({ sidebarCollapsed: true })}
                className="w-7 h-7 rounded-[8px] flex items-center justify-center text-[#9CA3B2] hover:text-[#F4F5F7] hover:bg-white/[0.08] transition-colors"
                aria-label="Collapse sidebar"
                title="Collapse sidebar"
              >
                <PanelLeft className="w-4 h-4" />
              </button>
            </div>
          </div>
        )}

        <nav className="space-y-0.5" aria-label="Primary navigation">
          {primaryDests.map(renderSidebarBtn)}
        </nav>

        <div className={`h-px bg-white/[0.08] ${collapsed ? 'mx-2' : ''}`} />

        <div className="space-y-1.5">
          {!collapsed && (
            <div className="px-2.5 text-xs font-semibold uppercase tracking-wider text-[#7C8496]">
              Libraries
            </div>
          )}
          <nav className="space-y-0.5" aria-label="Libraries">
            {libraryDests.map(renderSidebarBtn)}
          </nav>
        </div>

        <div className={`h-px bg-white/[0.08] ${collapsed ? 'mx-2' : ''}`} />

        <nav className="space-y-0.5" aria-label="Discover and tools">
          {extraDests.map(renderSidebarBtn)}
        </nav>
      </div>

      {/* Non-navigating Account Badge kept at bottom of Sidebar */}
      <div className="p-2.5 border-t border-white/[0.08]">
        <div
          className={`${
            collapsed ? 'w-10 h-10 mx-auto flex items-center justify-center' : 'w-full flex items-center gap-2.5 p-2 text-left'
          } rounded-[10px] select-none`}
          title={`${userName} · ${serverName}`}
          aria-label={`Signed in as ${userName}`}
        >
          <span
            className="w-7 h-7 rounded-full flex items-center justify-center text-xs font-semibold shrink-0"
            style={{ background: 'var(--hf-accent)', color: 'var(--hf-accent-fg)' }}
          >
            {initial}
          </span>
          {!collapsed && (
            <div className="min-w-0 flex-1">
              <div className="text-xs font-semibold text-[#F4F5F7] truncate">{userName}</div>
              <div className="text-xs text-[#7C8496] truncate">{serverName}</div>
            </div>
          )}
        </div>
      </div>
    </>
  );

  const topBarTab = (label: string, active: boolean, onClick: () => void, key: string) => (
    <button
      key={key}
      type="button"
      onClick={onClick}
      aria-current={active ? 'page' : undefined}
      className={`px-3 py-1.5 rounded-full text-xs font-medium transition-colors whitespace-nowrap ${
        active
          ? 'hf-nav-eclipse text-[#F4F5F7] font-semibold'
          : 'text-[#9CA3B2] hover:text-[#F4F5F7]'
      }`}
    >
      <span>{label}</span>
    </button>
  );

  const hideShellForFullscreenView = view === 'player' || view === 'login' || view === 'profiles';
  const isPlayerView = view === 'player';
  const isFullBleedChromeView =
    view === 'home' || view === 'detail' || view === 'login' || view === 'profiles';

  return (
    <div
      className={`huefin-shell h-screen w-screen overflow-hidden flex ${
        isPlayerView ? 'bg-transparent' : 'bg-[#0B0C0F]'
      }`}
      data-nav={appearance.navMode}
      data-sidebar-style={appearance.sidebarStyle}
      data-accent={appearance.accent}
      data-glass={appearance.glassDepth}
      data-reduce-transparency={appearance.reduceTransparency ? 'true' : 'false'}
    >
      {!hideShellForFullscreenView && isSidebarMode && (
        <div
          className={
            isAttached
              ? 'relative h-full shrink-0 flex'
              : 'relative h-full shrink-0 p-3 flex items-stretch'
          }
        >
          <aside
            id="app-sidebar"
            style={{ width: `${widthPx}px` }}
            className={
              isAttached
                ? 'h-full hf-sidebar-attached flex flex-col justify-between transition-[width] duration-200 select-none overflow-hidden'
                : 'h-full rounded-[18px] liquid-glass flex flex-col justify-between transition-[width] duration-200 select-none overflow-hidden'
            }
          >
            {sidebarContent}
          </aside>
          <div
            role="separator"
            aria-orientation="vertical"
            aria-label="Resize sidebar"
            title="Drag to resize sidebar · Double-click to reset"
            onPointerDown={(e) => {
              // Don't start selecting the page's text while dragging the edge.
              e.preventDefault();
              document.body.style.userSelect = 'none';
              draggingRef.current = true;
            }}
            onDoubleClick={() => updateAppearance({ sidebarWidth: 224, sidebarCollapsed: false })}
            className={
              isAttached
                ? 'absolute top-0 bottom-0 -right-1.5 w-3 cursor-col-resize z-20 flex items-center justify-center group'
                : 'absolute top-5 bottom-5 right-0 w-3 cursor-col-resize z-20 flex items-center justify-center group'
            }
          >
            <span className="w-[3px] h-14 rounded-full bg-transparent group-hover:bg-white/25 transition-colors pointer-events-none" />
          </div>
        </div>
      )}

      <main className="relative flex-1 min-w-0 h-full overflow-hidden flex flex-col">
        {/* Frameless window drag strip & controls: overlay full-bleed screens, dedicated bar otherwise */}
        {!isPlayerView && (isSidebarMode || hideShellForFullscreenView) ? (
          isFullBleedChromeView ? (
            <>
              <div
                data-tauri-drag-region
                onDoubleClick={() => ipc.windowToggleMaximize().catch(() => {})}
                className="absolute top-0 inset-x-0 h-12 z-30"
              />
              <div className="absolute top-3 right-4 z-40 pointer-events-none">
                <WindowControls variant="chrome" />
              </div>
            </>
          ) : (
            <div
              data-tauri-drag-region
              onDoubleClick={() => ipc.windowToggleMaximize().catch(() => {})}
              className="h-12 shrink-0 flex items-center justify-end px-4 select-none z-30"
            >
              <WindowControls variant="chrome" />
            </div>
          )
        ) : null}

        {!hideShellForFullscreenView && !isSidebarMode && (
          <>
            <div className="absolute top-0 inset-x-0 h-24 bg-gradient-to-b from-[#090A0D]/80 to-transparent pointer-events-none z-20" />
            <header
              id="unified-topbar"
              data-tauri-drag-region
              onDoubleClick={(e) => {
                if ((e.target as HTMLElement).closest('button, a')) return;
                ipc.windowToggleMaximize().catch(() => {});
              }}
              className="absolute top-3.5 inset-x-[36px] z-30 flex items-center justify-between gap-3 pointer-events-auto select-none"
            >
              {/* Icon-only non-clickable Huefin mark */}
              <div
                data-tauri-drag-region
                className="flex items-center justify-center pointer-events-auto drop-shadow-[0_6px_18px_rgba(0,0,0,0.55)] shrink-0"
                title="Huefin"
              >
                <img src={huefinIcon} alt="Huefin" className="w-9 h-9 object-contain pointer-events-none" />
              </div>

              {/* Unified Liquid Glass Pill Bar */}
              <nav
                className="flex items-center h-[46px] rounded-full liquid-glass px-2 py-1.5 gap-1 pointer-events-auto max-w-full overflow-x-auto hf-scroll"
                aria-label="Main navigation"
              >
                {topBarTab('Home', !searchOpen && view === 'home', () => navigate('home'), 'tb-home')}
                {topBarTab(
                  'Movies',
                  !searchOpen && view === 'library' && libraryKind === 'movies',
                  () =>
                    navigate('library', {
                      libraryId: 'lib-movies',
                      libraryTitle: 'Movies',
                      libraryKind: 'movies',
                    }),
                  'tb-movies',
                )}
                {topBarTab(
                  'TV Shows',
                  !searchOpen && view === 'library' && libraryKind === 'shows',
                  () =>
                    navigate('library', {
                      libraryId: 'lib-shows',
                      libraryTitle: 'TV Shows',
                      libraryKind: 'shows',
                    }),
                  'tb-shows',
                )}
                {topBarTab('Live TV', !searchOpen && view === 'livetv', () => navigate('livetv'), 'tb-livetv')}
                {topBarTab('Music', !searchOpen && view === 'music', () => navigate('music', { libraryKind: 'music' }), 'tb-music')}
                {topBarTab('Books', !searchOpen && view === 'books', () => navigate('books', { libraryKind: 'books' }), 'tb-books')}
                {isAdmin &&
                  topBarTab('Admin', !searchOpen && view === 'admin', () => navigate('admin'), 'tb-admin')}

                <span className="w-px h-5 bg-white/[0.12] mx-1 shrink-0" aria-hidden="true" />

                <button
                  type="button"
                  onClick={() => openSpotlight('')}
                  className={`w-[32px] h-[32px] rounded-full flex items-center justify-center transition-colors shrink-0 ${
                    searchOpen
                      ? 'hf-nav-eclipse text-[#F4F5F7]'
                      : 'bg-white/[0.08] hover:bg-white/[0.14] text-[#9CA3B2] hover:text-[#F4F5F7]'
                  }`}
                  title="Search"
                  aria-label="Search"
                  aria-expanded={searchOpen}
                >
                  <span
                    className="flex items-center justify-center shrink-0"
                    style={searchOpen ? { color: 'var(--hf-accent)' } : undefined}
                  >
                    <Search className="w-4 h-4" />
                  </span>
                </button>
                <button
                  type="button"
                  onClick={() => navigate('settings')}
                  className={`w-[32px] h-[32px] rounded-full flex items-center justify-center transition-colors shrink-0 ${
                    settingsActive
                      ? 'hf-nav-eclipse text-[#F4F5F7]'
                      : 'bg-white/[0.08] hover:bg-white/[0.14] text-[#9CA3B2] hover:text-[#F4F5F7]'
                  }`}
                  aria-current={settingsActive ? 'page' : undefined}
                  title="Settings"
                  aria-label="Settings"
                >
                  <span
                    className="flex items-center justify-center shrink-0"
                    style={settingsActive ? { color: 'var(--hf-accent)' } : undefined}
                  >
                    <Settings className="w-4 h-4" />
                  </span>
                </button>
              </nav>

              {/* Top-Right Downloads + Non-navigating Account Badge + Frameless Window Controls */}
              <div className="flex items-center gap-2 shrink-0 pointer-events-auto">
                <button
                  type="button"
                  onClick={() => navigate('downloads')}
                  className={`w-10 h-10 rounded-full liquid-glass flex items-center justify-center transition-colors ${
                    downloadsActive
                      ? 'hf-nav-eclipse text-[#F4F5F7]'
                      : 'text-[#9CA3B2] hover:text-[#F4F5F7] hover:bg-white/[0.12]'
                  }`}
                  aria-current={downloadsActive ? 'page' : undefined}
                  title="Downloads"
                  aria-label="Downloads"
                >
                  <span
                    className="flex items-center justify-center shrink-0"
                    style={downloadsActive ? { color: 'var(--hf-accent)' } : undefined}
                  >
                    <Download className="w-4 h-4" />
                  </span>
                </button>

                <div
                  className="w-10 h-10 rounded-full liquid-glass flex items-center justify-center pointer-events-auto"
                  title={`${userName} · ${serverName}`}
                  aria-label={`Signed in as ${userName}`}
                >
                  <span
                    className="w-7 h-7 rounded-full flex items-center justify-center text-xs font-bold"
                    style={{ background: 'var(--hf-accent)', color: 'var(--hf-accent-fg)' }}
                  >
                    {initial}
                  </span>
                </div>

                <WindowControls variant="chrome" />
              </div>
            </header>
          </>
        )}

        <div className="relative flex-1 min-h-0 overflow-hidden">{children}</div>
      </main>
    </div>
  );
}

export type { RouteView };
