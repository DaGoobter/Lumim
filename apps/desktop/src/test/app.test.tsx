import { act, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { beforeEach, describe, expect, it } from 'vitest';
import App from '../App';
import { HomeScreen } from '../screens/HomeScreen';
import { LiveTvScreen } from '../screens/LiveTvScreen';
import { PlayerScreen } from '../screens/PlayerScreen';
import { SettingsScreen } from '../screens/SettingsScreen';
import { useAppStore } from '../state/useAppStore';

async function renderBootedApp() {
  const res = render(<App />);
  await waitFor(() => {
    expect(useAppStore.getState().booted).toBe(true);
  });
  await act(async () => {
    await useAppStore.getState().updateAppearance({
      navMode: 'sidebar',
      sidebarStyle: 'floating',
      sidebarWidth: 224,
      sidebarCollapsed: false,
      glassDepth: 'balanced',
      reduceTransparency: false,
      accent: 'ice',
      sectionColors: true,
      useChildHwndFallback: false,
    });
    useAppStore.getState().navigate('home');
  });
  return res;
}

describe('Huefin Desktop UI parity & v0.4.63 upgrades', () => {
  beforeEach(() => {
    useAppStore.setState({
      booted: false,
      view: 'home',
      libraryKind: 'movies',
      settingsTab: 'appearance',
      heroIndex: 0,
      searchOpen: false,
      searchInitialChar: '',
      activeVideoItem: undefined,
      watchTogetherItem: undefined,
      pinPromptAccount: undefined,
      notices: [],
    });
  });

  it('switches between Floating Sidebar, Attached Sidebar, and Unified Top Bar, collapses to 68px, and clamps width to 180-340px', async () => {
    const { container } = await renderBootedApp();

    const shell = container.querySelector('.huefin-shell') as HTMLElement;
    expect(shell).toHaveAttribute('data-nav', 'sidebar');
    expect(shell).toHaveAttribute('data-sidebar-style', 'floating');

    const sidebar = container.querySelector('#app-sidebar') as HTMLElement;
    expect(sidebar).toBeInTheDocument();
    expect(sidebar.className).toContain('liquid-glass');
    expect(sidebar.style.width).toBe('224px');

    // Clamp below 180 and above 340
    await act(async () => {
      await useAppStore.getState().updateAppearance({ sidebarWidth: 90 });
    });
    expect(useAppStore.getState().appearance.sidebarWidth).toBe(180);
    expect((container.querySelector('#app-sidebar') as HTMLElement).style.width).toBe('180px');

    await act(async () => {
      await useAppStore.getState().updateAppearance({ sidebarWidth: 500 });
    });
    expect(useAppStore.getState().appearance.sidebarWidth).toBe(340);
    expect((container.querySelector('#app-sidebar') as HTMLElement).style.width).toBe('340px');

    // Collapse to 68px
    fireEvent.click(screen.getByRole('button', { name: 'Collapse sidebar' }));
    expect((container.querySelector('#app-sidebar') as HTMLElement).style.width).toBe('68px');

    // Switch to Attached Sidebar
    await act(async () => {
      await useAppStore
        .getState()
        .updateAppearance({ sidebarStyle: 'attached', sidebarCollapsed: false });
    });
    expect(shell).toHaveAttribute('data-sidebar-style', 'attached');
    expect((container.querySelector('#app-sidebar') as HTMLElement).className).toContain(
      'hf-sidebar-attached',
    );

    // Switch to Unified Top Bar
    await act(async () => {
      await useAppStore.getState().updateAppearance({ navMode: 'topbar' });
    });
    expect(shell).toHaveAttribute('data-nav', 'topbar');
    expect(container.querySelector('#app-sidebar')).not.toBeInTheDocument();
    expect(container.querySelector('#unified-topbar')).toBeInTheDocument();
  });

  it('applies .hf-nav-eclipse strictly to the single active nav item in sidebar and topbar modes', async () => {
    const { container } = await renderBootedApp();

    let eclipseNodes = container.querySelectorAll('.hf-nav-eclipse');
    expect(eclipseNodes).toHaveLength(1);
    expect(eclipseNodes[0]).toHaveAccessibleName('Home');

    await act(async () => {
      fireEvent.click(screen.getByRole('button', { name: 'Movies' }));
    });
    eclipseNodes = container.querySelectorAll('.hf-nav-eclipse');
    expect(eclipseNodes).toHaveLength(1);
    expect(eclipseNodes[0]).toHaveAccessibleName('Movies');

    // Switch to topbar mode and verify TopBar eclipse transfers strictly to active item
    await act(async () => {
      await useAppStore.getState().updateAppearance({ navMode: 'topbar' });
    });
    eclipseNodes = container.querySelectorAll('.hf-nav-eclipse');
    expect(eclipseNodes).toHaveLength(1);
    expect(eclipseNodes[0]).toHaveAccessibleName('Movies');

    await act(async () => {
      fireEvent.click(screen.getByRole('button', { name: 'Settings' }));
    });
    eclipseNodes = container.querySelectorAll('.hf-nav-eclipse');
    expect(eclipseNodes).toHaveLength(1);
    expect(eclipseNodes[0]).toHaveAccessibleName('Settings');
  });

  it('places Books in nav, removes Requests/Downloads tabs, keeps Account in sidebar footer, and renders integrated window controls', async () => {
    const { container } = await renderBootedApp();

    // Window controls present in frameless shell
    expect(screen.getByRole('button', { name: 'Minimize' })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Maximize' })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Close window' })).toBeInTheDocument();

    const sidebar = container.querySelector('#app-sidebar') as HTMLElement;
    expect(sidebar.textContent).not.toContain('Requests');
    expect(sidebar.textContent).toContain('Books');
    // Downloads icon button sits beside Search inside sidebar header
    const searchBtn = sidebar.querySelector('button[aria-label="Search"]') as HTMLElement;
    const dlBtn = sidebar.querySelector('button[aria-label="Downloads"]') as HTMLElement;
    expect(searchBtn).toBeInTheDocument();
    expect(dlBtn).toBeInTheDocument();
    expect(dlBtn.parentElement).toBe(searchBtn.parentElement);
    // Account stays in sidebar footer
    expect(sidebar.querySelector('[aria-label^="Signed in as "]')).toBeInTheDocument();

    // Switch to Top Bar
    await act(async () => {
      await useAppStore.getState().updateAppearance({ navMode: 'topbar' });
    });
    const topbar = container.querySelector('#unified-topbar') as HTMLElement;
    const nav = topbar.querySelector('nav') as HTMLElement;
    expect(nav.textContent).toContain('Books');
    expect(nav.textContent).not.toContain('Requests');
    expect(nav.textContent).not.toContain('Downloads');

    // Icon-only Downloads button sits next to top-right Account badge
    const topDownloads = topbar.querySelector('button[aria-label="Downloads"]') as HTMLElement;
    const topAccount = topbar.querySelector('[aria-label^="Signed in as "]') as HTMLElement;
    expect(topDownloads).toBeInTheDocument();
    expect(topAccount).toBeInTheDocument();
    expect(topDownloads.parentElement).toBe(topAccount.parentElement);

    await act(async () => {
      fireEvent.click(topDownloads);
    });
    expect(useAppStore.getState().view).toBe('downloads');
    expect(container.querySelectorAll('.hf-nav-eclipse')).toHaveLength(1);
    expect(container.querySelectorAll('.hf-nav-eclipse')[0]).toHaveAccessibleName('Downloads');
  });

  it('renders icon-only non-clickable logo without Huefin wordmark and non-navigating account badge', async () => {
    const { container } = await renderBootedApp();

    const sidebar = container.querySelector('#app-sidebar') as HTMLElement;
    const logoImg = sidebar.querySelector('img[alt="Huefin"]') as HTMLImageElement;
    expect(logoImg).toBeInTheDocument();
    expect(logoImg.closest('button')).toBeNull();
    expect(logoImg.closest('a')).toBeNull();
    // No visible "Huefin" text wordmark adjacent to the logo
    expect(sidebar.textContent).not.toContain('Huefin');

    const badge = screen.getByLabelText(/Signed in as /i);
    expect(badge.closest('button')).toBeNull();
    fireEvent.click(badge);
    expect(useAppStore.getState().view).toBe('home');
  });

  it('opens Spotlight on typing any printable character, supports inline Requests scope, and renders zero <kbd> hints', async () => {
    const { container } = await renderBootedApp();

    expect(container.querySelectorAll('kbd')).toHaveLength(0);

    fireEvent.keyDown(window, { key: 'd' });

    const input = await screen.findByPlaceholderText(/Search movies, shows, episodes/i);
    expect(input).toHaveAttribute('id', 'spotlight-input');
    expect((input as HTMLInputElement).value).toBe('d');
    expect(document.querySelectorAll('kbd')).toHaveLength(0);

    // Inline Requests scope searches Seerr directly inside Spotlight
    fireEvent.click(screen.getByRole('button', { name: 'Requests' }));
    const reqBtn = await screen.findAllByRole('button', { name: 'Request' });
    expect(reqBtn.length).toBeGreaterThan(0);
    fireEvent.click(reqBtn[0]);
    await waitFor(() => {
      expect(screen.getByText('Requested')).toBeInTheDocument();
    });
  });

  it('uses frosted GlassSelect dropdowns (zero native <select>), exposes HDR & subtitle style settings, and has no back button in Settings', async () => {
    await act(async () => {
      await useAppStore.getState().boot();
    });
    let container!: HTMLElement;
    await act(async () => {
      container = render(<SettingsScreen />).container;
    });
    const buttons = Array.from(container.querySelectorAll('button'));
    const backBtn = buttons.find((b) =>
      /\bback\b/i.test(`${b.textContent ?? ''} ${b.getAttribute('aria-label') ?? ''}`),
    );
    expect(backBtn).toBeUndefined();

    // Check Playback & HDR tab: zero native <select>, GlassSelect opens portal listbox
    fireEvent.click(screen.getByText('Playback'));
    expect(container.querySelectorAll('select')).toHaveLength(0);
    expect(screen.getByText('Video Renderer Quality')).toBeInTheDocument();
    expect(screen.getByText('Debanding Filter')).toBeInTheDocument();

    const bitrateCombo = screen.getByRole('combobox', { name: 'Maximum Bitrate' });
    fireEvent.click(bitrateCombo);
    const listbox = await screen.findByRole('listbox', { name: 'Maximum Bitrate' });
    expect(listbox).toHaveClass('liquid-glass-strong');
    fireEvent.click(screen.getByRole('option', { name: '80 Mbps' }));
    expect(screen.queryByRole('listbox')).not.toBeInTheDocument();

    // Check Audio & Subtitles tab exposes Size, Color, Background, Position
    fireEvent.click(screen.getByText('Audio & Subtitles'));
    expect(container.querySelectorAll('select')).toHaveLength(0);
    expect(screen.getByText('Subtitle Color')).toBeInTheDocument();
    expect(screen.getByText('Subtitle Background')).toBeInTheDocument();
    expect(screen.getByText('Subtitle Position')).toBeInTheDocument();

    // Open-Source Licenses tab should safely render the { header, intro, components } payload
    await act(async () => {
      fireEvent.click(screen.getByText('Open-Source Licenses'));
    });
    await waitFor(() => {
      expect(screen.getByText(/mpv \(libmpv\)/i)).toBeInTheDocument();
      expect(screen.getByText(/LGPL libraries/i)).toBeInTheDocument();
    });
  });

  it('hides horizontal scrollbars underneath HomeScreen shelves and provides frosted scroll chevrons', async () => {
    await act(async () => {
      await useAppStore.getState().boot();
    });
    let container!: HTMLElement;
    await act(async () => {
      container = render(<HomeScreen />).container;
    });
    const recentShelf = container.querySelector('[data-testid="recently-added-2row"]') as HTMLElement;
    expect(recentShelf).toBeInTheDocument();
    expect(recentShelf.className).toContain('hf-shelf-scroll');
    expect(screen.getByRole('button', { name: 'Scroll Recently Added right' })).toBeInTheDocument();
  });

  it('auto-scales LiveTvScreen horizontal timeline to the next 2 hours', async () => {
    await act(async () => {
      await useAppStore.getState().boot();
    });
    await act(async () => {
      render(<LiveTvScreen />);
    });
    const scroller = await screen.findByTestId('livetv-guide-scroller');
    // Default 1148px viewport - 188px channel col = 960px / 120m = 8.00 px/min
    expect(scroller).toHaveAttribute('data-px-per-min', '8.00');
  });

  it('unmounts #player-hud-layer + window controls when idle and exposes Watch Together, aspect lock checkbox, and HDR telemetry when active', async () => {
    await act(async () => {
      await useAppStore.getState().boot();
    });
    let idleRender!: ReturnType<typeof render>;
    await act(async () => {
      idleRender = render(<PlayerScreen initialHudVisible={false} />);
    });
    expect(idleRender.container.querySelector('#player-viewport')).toBeInTheDocument();
    expect(idleRender.container.querySelector('#player-hud-layer')).toBeNull();
    expect(idleRender.container.querySelector('button[aria-label="Close window"]')).toBeNull();
    idleRender.unmount();

    let activeContainer!: HTMLElement;
    await act(async () => {
      activeContainer = render(<PlayerScreen initialHudVisible={true} />).container;
    });
    expect(activeContainer.querySelector('#player-hud-layer')).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Minimize' })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Watch Together' })).toBeInTheDocument();

    // Open Watch Together from player
    await act(async () => {
      fireEvent.click(screen.getByRole('button', { name: 'Watch Together' }));
    });
    expect(useAppStore.getState().watchTogetherItem).toBeDefined();

    // Aspect Ratio & Zoom popover -> Lock Window checkbox
    fireEvent.click(screen.getByRole('button', { name: 'Aspect Ratio & Zoom' }));
    const aspectLockCheckbox = screen.getByRole('checkbox', {
      name: 'Lock Window to Content Aspect Ratio',
    }) as HTMLInputElement;
    // On by default (the window keeps the video's shape), and the choice is remembered.
    expect(aspectLockCheckbox.checked).toBe(true);
    await act(async () => {
      fireEvent.click(aspectLockCheckbox);
    });
    expect(aspectLockCheckbox.checked).toBe(false);
    expect(localStorage.getItem('huefin.aspectLock')).toBe('false');
    localStorage.removeItem('huefin.aspectLock');

    // Diagnostics popover renders extended live HDR metrics
    fireEvent.click(screen.getByText(/Direct Play/i));
    expect(screen.getByText('Playback & HDR Diagnostics')).toBeInTheDocument();
    expect(screen.getByText(/libplacebo High Quality/i)).toBeInTheDocument();
  });

  it('uses http://huefin-cache.localhost on Windows WebView2 and resolves parent backdrop tags', async () => {
    const { huefinBackdropUrl, huefinCacheImageUrl, huefinCacheOrigin } = await import('../ipc/bridge');
    const origUA = navigator.userAgent;
    const origTauri = (window as unknown as Record<string, unknown>).__TAURI_INTERNALS__;
    try {
      (window as unknown as Record<string, unknown>).__TAURI_INTERNALS__ = {};
      Object.defineProperty(navigator, 'userAgent', {
        value: 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
        configurable: true,
      });
      expect(huefinCacheOrigin()).toBe('http://huefin-cache.localhost');
      const winUrl = huefinCacheImageUrl('http://192.168.1.50:8096', 'item-1', 'Primary', 420, 'tag1');
      expect(winUrl.startsWith('http://huefin-cache.localhost/img?u=')).toBe(true);

      const epUrl = huefinBackdropUrl(
        'http://192.168.1.50:8096',
        {
          id: 'ep-1',
          type: 'Episode',
          parentBackdropItemId: 'series-1',
          parentBackdropImageTags: ['parent-bd-tag'],
          imageTags: { Primary: 'ep-primary' },
        },
        540,
      );
      expect(decodeURIComponent(epUrl)).toContain('/Items/series-1/Images/Backdrop?maxWidth=540&quality=96&tag=parent-bd-tag');

      Object.defineProperty(navigator, 'userAgent', {
        value: 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36',
        configurable: true,
      });
      expect(huefinCacheOrigin()).toBe('huefin-cache://localhost');
    } finally {
      Object.defineProperty(navigator, 'userAgent', { value: origUA, configurable: true });
      if (origTauri === undefined) {
        delete (window as unknown as Record<string, unknown>).__TAURI_INTERNALS__;
      } else {
        (window as unknown as Record<string, unknown>).__TAURI_INTERNALS__ = origTauri;
      }
    }
  });

  it('lets you browse every season and jump to a chapter from inside the player', async () => {
    await act(async () => {
      await useAppStore.getState().boot();
    });
    const { ipc } = await import('../ipc/bridge');
    const base = useAppStore.getState().player ?? (await ipc.playerSnapshot());
    await act(async () => {
      useAppStore.setState({ player: { ...base, active: true, itemId: 'sev-s2e1', isEpisode: true, positionSecs: 1820 } });
    });
    await act(async () => {
      render(<PlayerScreen initialHudVisible={true} />);
    });

    fireEvent.click(screen.getByRole('button', { name: 'Episodes' }));
    expect(await screen.findByText('Playing now')).toBeInTheDocument();
    expect(screen.getByRole('tab', { name: /Season 2/ })).toHaveAttribute('aria-selected', 'true');
    fireEvent.click(screen.getByRole('tab', { name: /Season 1/ }));
    expect(await screen.findByText('1. Good News About Hell')).toBeInTheDocument();
    expect(screen.queryByText('Playing now')).toBeNull();

    fireEvent.click(screen.getByRole('button', { name: 'Chapters' }));
    const title = await screen.findByRole('button', { name: /Title Sequence/ });
    expect(title).toHaveAttribute('aria-current', 'true');
    await act(async () => {
      fireEvent.click(screen.getByRole('button', { name: /Arrakis Desert/ }));
    });
    await waitFor(async () => {
      expect((await ipc.playerSnapshot()).positionSecs).toBe(3800);
    });
  });

  it('picks a streaming quality from the player and sends a playback report', async () => {
    await act(async () => {
      await useAppStore.getState().boot();
    });
    const { ipc } = await import('../ipc/bridge');
    const base = useAppStore.getState().player ?? (await ipc.playerSnapshot());
    await act(async () => {
      useAppStore.setState({ player: { ...base, active: true, qualityMaxBitrate: null } });
    });
    await act(async () => {
      render(<PlayerScreen initialHudVisible={true} />);
    });

    fireEvent.click(screen.getByRole('button', { name: 'Quality' }));
    const labels = screen.getAllByRole('menuitemradio').map((b) => b.textContent);
    expect(labels).toEqual([
      'Maximum (original file)',
      '40 Mbps',
      '20 Mbps',
      '10 Mbps',
      '8 Mbps',
      '4 Mbps',
      '2 Mbps',
    ]);
    expect(screen.getByRole('menuitemradio', { name: 'Maximum (original file)' })).toHaveAttribute('aria-checked', 'true');
    await act(async () => {
      fireEvent.click(screen.getByRole('menuitemradio', { name: '8 Mbps' }));
    });
    await waitFor(async () => {
      expect((await ipc.playerSnapshot()).qualityMaxBitrate).toBe(8_000_000);
    });

    fireEvent.click(screen.getByText(base.playbackMethod ?? 'Direct Play', { exact: false }));
    await act(async () => {
      fireEvent.click(screen.getByRole('button', { name: /Send a playback report/ }));
    });
    expect(await screen.findByText('Report sent')).toBeInTheDocument();
  });
});
