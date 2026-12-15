import { create } from 'zustand';
import { ipc, subscribeEvents } from '../ipc/bridge';
import type {
  AppInfo,
  AudioSnapshot,
  BaseItem,
  FullSettingsSnapshot,
  HomeSectionsPayload,
  PlayerSnapshot,
  SessionSnapshot,
  UiAppearanceSettings,
} from '../ipc/types';

export type RouteView =
  | 'login'
  | 'profiles'
  | 'home'
  | 'library'
  | 'studios'
  | 'detail'
  | 'livetv'
  | 'music'
  | 'books'
  | 'downloads'
  | 'requests'
  | 'rewind'
  | 'family'
  | 'quickconnect'
  | 'admin'
  | 'player'
  | 'settings';

export type SettingsTab =
  | 'appearance'
  | 'playback'
  | 'subtitles'
  | 'connection'
  | 'accounts'
  | 'downloads'
  | 'licenses';

interface NoticeItem {
  id: number;
  title: string;
  message: string;
}

interface AppStoreState {
  booted: boolean;
  view: RouteView;
  libraryId?: string;
  libraryTitle?: string;
  libraryKind: 'movies' | 'shows' | 'music' | 'books' | 'all';
  detailItemId?: string;
  readerBookItem?: BaseItem;
  settingsTab: SettingsTab;
  heroIndex: number;
  searchOpen: boolean;
  searchInitialChar: string;
  activeVideoItem?: BaseItem;
  watchTogetherItem?: BaseItem;
  pinPromptAccount?: { key: string; name: string };
  notices: NoticeItem[];

  session: SessionSnapshot | null;
  settings: FullSettingsSnapshot | null;
  appearance: UiAppearanceSettings;
  home: HomeSectionsPayload | null;
  player: PlayerSnapshot | null;
  audio: AudioSnapshot | null;
  appInfo: AppInfo | null;
  isAdmin: boolean;

  boot: () => Promise<void>;
  refreshHome: () => Promise<void>;
  navigate: (view: RouteView, opts?: {
    libraryId?: string;
    libraryTitle?: string;
    libraryKind?: 'movies' | 'shows' | 'music' | 'books' | 'all';
    detailItemId?: string;
    readerBookItem?: BaseItem;
    settingsTab?: SettingsTab;
  }) => void;
  setHeroIndex: (idx: number) => void;
  openSpotlight: (initialChar?: string) => void;
  closeSpotlight: () => void;
  updateAppearance: (patch: Partial<UiAppearanceSettings>) => Promise<void>;
  refreshSettings: () => Promise<void>;
  playItem: (item: BaseItem, startTicks?: number, mediaSourceId?: string) => Promise<void>;
  stopVideo: () => Promise<void>;
  openWatchTogether: (item?: BaseItem) => void;
  openBook: (item: BaseItem) => void;
  pushNotice: (title: string, message: string) => void;
  dismissNotice: (id: number) => void;
  setPinPromptAccount: (acc?: { key: string; name: string }) => void;

  /** The full-window Now Playing screen, and its Queue panel. */
  nowPlayingOpen: boolean;
  queueOpen: boolean;
  openNowPlaying: (opts?: { queue?: boolean }) => void;
  closeNowPlaying: () => void;
  setQueueOpen: (open: boolean) => void;
  /** An album, artist or playlist open on the Music page (from anywhere: a song's menu, Now Playing, Home). */
  musicDetail: MusicDetail | null;
  openMusicDetail: (detail: MusicDetail | null) => void;
}

export interface MusicDetail {
  kind: 'album' | 'artist' | 'playlist';
  id: string;
  /** Shown while the full item loads. */
  item?: BaseItem;
}

const DEFAULT_APPEARANCE: UiAppearanceSettings = {
  navMode: 'sidebar',
  sidebarStyle: 'floating',
  sidebarWidth: 224,
  sidebarCollapsed: false,
  glassDepth: 'balanced',
  reduceTransparency: false,
  accent: 'ice',
  sectionColors: true,
  useChildHwndFallback: false,
};

let unsubEvents: (() => void) | null = null;
let noticeSeq = 1;

export const useAppStore = create<AppStoreState>((set, get) => ({
  booted: false,
  view: 'home',
  nowPlayingOpen: false,
  queueOpen: false,
  musicDetail: null,
  openNowPlaying: (opts) => set((s) => ({ nowPlayingOpen: true, searchOpen: false, queueOpen: opts?.queue ?? s.queueOpen })),
  closeNowPlaying: () => set({ nowPlayingOpen: false }),
  setQueueOpen: (open) => set({ queueOpen: open }),
  openMusicDetail: (detail) => set({ musicDetail: detail, nowPlayingOpen: false, view: 'music', searchOpen: false }),
  libraryKind: 'movies',
  settingsTab: 'appearance',
  heroIndex: 0,
  searchOpen: false,
  searchInitialChar: '',
  notices: [],
  session: null,
  settings: null,
  appearance: DEFAULT_APPEARANCE,
  home: null,
  player: null,
  audio: null,
  appInfo: null,
  isAdmin: false,

  boot: async () => {
    if (!unsubEvents) {
      unsubEvents = await subscribeEvents((ev) => {
        if (ev.type === 'sessionChanged') {
          set({ session: ev.payload as SessionSnapshot });
        } else if (ev.type === 'playerTick') {
          const p = ev.payload as PlayerSnapshot;
          set({ player: p });
        } else if (ev.type === 'audioTick') {
          set({ audio: ev.payload as AudioSnapshot });
        } else if (ev.type === 'notice') {
          const { title, message } = ev.payload as { title: string; message: string };
          get().pushNotice(title, message);
        }
      });
    }

    const [session, settings, info] = await Promise.all([
      ipc.sessionSnapshot(),
      ipc.getAllSettings(),
      ipc.appInfo(),
    ]);
    const appearance = settings.appearance ?? DEFAULT_APPEARANCE;

    if (!session.activeSession) {
      set({
        booted: true,
        session,
        settings,
        appearance,
        appInfo: info,
        view: session.accounts.length > 0 ? 'profiles' : 'login',
      });
      return;
    }

    const targetView: RouteView = session.askWho && session.accounts.length > 1 ? 'profiles' : 'home';
    set({
      booted: true,
      session,
      settings,
      appearance,
      appInfo: info,
      view: targetView,
    });

    await get().refreshHome();
    ipc.adminIsAdmin().then((isAdmin) => set({ isAdmin })).catch(() => {});
  },

  refreshHome: async () => {
    try {
      const home = await ipc.getHomeSections();
      set({ home });
    } catch {
      // ignore initial offline home fetch errors
    }
  },

  navigate: (view, opts = {}) => {
    set((s) => ({
      view,
      searchOpen: false,
      libraryId: opts.libraryId ?? s.libraryId,
      libraryTitle: opts.libraryTitle ?? s.libraryTitle,
      libraryKind: opts.libraryKind ?? s.libraryKind,
      detailItemId: opts.detailItemId ?? s.detailItemId,
      readerBookItem: opts.readerBookItem ?? s.readerBookItem,
      settingsTab: opts.settingsTab ?? s.settingsTab,
    }));
  },

  setHeroIndex: (idx) => set({ heroIndex: idx }),

  openSpotlight: (initialChar = '') =>
    set({
      searchOpen: true,
      searchInitialChar: initialChar,
    }),

  closeSpotlight: () => set({ searchOpen: false, searchInitialChar: '' }),

  updateAppearance: async (patch) => {
    const next = { ...get().appearance, ...patch };
    next.sidebarWidth = Math.max(180, Math.min(340, next.sidebarWidth));
    set((s) => ({
      appearance: next,
      settings: s.settings ? { ...s.settings, appearance: next } : s.settings,
    }));
    try {
      await ipc.setAppearance(next);
      if (patch.useChildHwndFallback !== undefined) {
        await ipc.applyPlayerSurface(patch.useChildHwndFallback);
      }
    } catch {
      // handled silently in preview
    }
  },

  refreshSettings: async () => {
    const settings = await ipc.getAllSettings();
    const session = await ipc.sessionSnapshot();
    set({ settings, session, appearance: settings.appearance });
  },

  playItem: async (item, startTicks, mediaSourceId) => {
    const prevView = get().view === 'player' ? 'home' : get().view;
    set({ view: 'player', searchOpen: false, activeVideoItem: item });
    try {
      const player = await ipc.playVideo(item, startTicks, mediaSourceId);
      set({ player });
    } catch (e) {
      get().pushNotice('Playback failed', e instanceof Error ? e.message : String(e));
      set({ view: prevView, activeVideoItem: undefined });
    }
  },

  stopVideo: async () => {
    await ipc.playerStop();
    set((s) => ({
      player: s.player ? { ...s.player, active: false, isPlaying: false } : null,
      activeVideoItem: undefined,
      view: s.view === 'player' ? 'home' : s.view,
    }));
  },

  openWatchTogether: (item) => set({ watchTogetherItem: item }),
  openBook: (item) => set({ readerBookItem: item, view: 'books', searchOpen: false }),

  pushNotice: (title, message) => {
    const id = noticeSeq++;
    set((s) => ({ notices: [...s.notices, { id, title, message }] }));
    setTimeout(() => {
      get().dismissNotice(id);
    }, 6500);
  },

  dismissNotice: (id) =>
    set((s) => ({ notices: s.notices.filter((n) => n.id !== id) })),

  setPinPromptAccount: (acc) => set({ pinPromptAccount: acc }),
}));
