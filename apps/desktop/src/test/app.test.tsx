import { act, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { beforeEach, describe, expect, it } from 'vitest';
import App from '../App';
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

describe('Huefin Desktop UI parity & interactions', () => {
  beforeEach(() => {
    useAppStore.setState({
      booted: false,
      view: 'home',
      libraryKind: 'movies',
      settingsTab: 'appearance',
      heroIndex: 0,
      searchOpen: false,
      searchInitialChar: '',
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

    fireEvent.click(screen.getByRole('button', { name: 'Movies' }));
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

    fireEvent.click(screen.getByRole('button', { name: 'Settings' }));
    eclipseNodes = container.querySelectorAll('.hf-nav-eclipse');
    expect(eclipseNodes).toHaveLength(1);
    expect(eclipseNodes[0]).toHaveAccessibleName('Settings');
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

  it('opens Spotlight on typing any printable character and renders zero <kbd> hints', async () => {
    const { container } = await renderBootedApp();

    expect(container.querySelectorAll('kbd')).toHaveLength(0);

    fireEvent.keyDown(window, { key: 'd' });

    const input = await screen.findByPlaceholderText(/Search movies, shows, episodes/i);
    expect(input).toHaveAttribute('id', 'spotlight-input');
    expect((input as HTMLInputElement).value).toBe('d');
    expect(document.querySelectorAll('kbd')).toHaveLength(0);
  });

  it('renders SettingsScreen with zero back buttons and parses Open-Source Licenses object', async () => {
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

    // Open-Source Licenses tab should safely render the { header, intro, components } payload
    await act(async () => {
      fireEvent.click(screen.getByText('Open-Source Licenses'));
    });
    await waitFor(() => {
      expect(screen.getByText(/mpv \(libmpv\)/i)).toBeInTheDocument();
      expect(screen.getByText(/LGPL libraries/i)).toBeInTheDocument();
    });
  });

  it('unmounts #player-hud-layer when idle for Zero-Interference Idle HDR', async () => {
    await act(async () => {
      await useAppStore.getState().boot();
    });
    let idleContainer!: HTMLElement;
    await act(async () => {
      idleContainer = render(<PlayerScreen initialHudVisible={false} />).container;
    });
    expect(idleContainer.querySelector('#player-viewport')).toBeInTheDocument();
    expect(idleContainer.querySelector('#player-hud-layer')).toBeNull();

    let activeContainer!: HTMLElement;
    await act(async () => {
      activeContainer = render(<PlayerScreen initialHudVisible={true} />).container;
    });
    expect(activeContainer.querySelector('#player-hud-layer')).toBeInTheDocument();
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
});
