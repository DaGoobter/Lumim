import { invoke as tauriInvoke } from '@tauri-apps/api/core';
import { listen as tauriListen } from '@tauri-apps/api/event';
import type {
  AppInfo,
  AudioSnapshot,
  BaseItem,
  DiscoveredServer,
  DjVoiceSettings,
  DownloadRecord,
  FullSettingsSnapshot,
  HomeSectionsPayload,
  ItemsResult,
  MusicSettings,
  OpenedBook,
  PlayerSnapshot,
  ProgramInfo,
  PublicSystemInfo,
  RewindSummary,
  SeerrRequestItem,
  SeerrResult,
  SeerrSessionState,
  SessionSnapshot,
  SmartRule,
  StationInfo,
  StoredSession,
  StudioBrand,
  SubtitleStyleSettings,
  UiAppearanceSettings,
} from './types';
import { MOCK_DATA, mockArtworkSvgDataUri } from './mockData';
import licensesComponents from '../assets/licenses/components.json';


export const isTauri = (): boolean =>
  typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window;

export function huefinCacheOrigin(): string {
  if (typeof navigator !== 'undefined' && /windows/i.test(navigator.userAgent)) {
    return 'http://huefin-cache.localhost';
  }
  return 'huefin-cache://localhost';
}

export function huefinCacheImageUrl(
  baseUrl: string,
  itemId: string,
  type: 'Primary' | 'Backdrop' | 'Thumb' | 'Logo' = 'Primary',
  maxWidth = 600,
  tag?: string,
): string {
  if (!isTauri()) {
    return mockArtworkSvgDataUri(itemId, type === 'Backdrop' || type === 'Thumb');
  }
  const cleanBase = baseUrl.replace(/\/+$/, '');
  if (!cleanBase) return '';
  const q = new URLSearchParams({ maxWidth: String(maxWidth), quality: '96' });
  if (tag) q.set('tag', tag);
  const raw = `${cleanBase}/Items/${encodeURIComponent(itemId)}/Images/${type}?${q.toString()}`;
  return `${huefinCacheOrigin()}/img?u=${encodeURIComponent(raw)}`;
}

export function huefinBackdropUrl(
  baseUrl: string,
  item: BaseItem,
  maxWidth = 1280,
): string {
  if (item.backdropImageTags?.length) {
    return huefinCacheImageUrl(baseUrl, item.id, 'Backdrop', maxWidth, item.backdropImageTags[0]);
  }
  if (item.parentBackdropItemId && item.parentBackdropImageTags?.length) {
    return huefinCacheImageUrl(
      baseUrl,
      item.parentBackdropItemId,
      'Backdrop',
      maxWidth,
      item.parentBackdropImageTags[0],
    );
  }
  if (item.imageTags?.Thumb) {
    return huefinCacheImageUrl(baseUrl, item.id, 'Thumb', maxWidth, item.imageTags.Thumb);
  }
  if (item.imageTags?.Primary) {
    return huefinCacheImageUrl(baseUrl, item.id, 'Primary', maxWidth, item.imageTags.Primary);
  }
  if (item.seriesId && item.seriesPrimaryImageTag) {
    return huefinCacheImageUrl(
      baseUrl,
      item.seriesId,
      'Primary',
      maxWidth,
      item.seriesPrimaryImageTag,
    );
  }
  return huefinCacheImageUrl(baseUrl, item.id, 'Primary', maxWidth, undefined);
}

export function huefinTrickplayUrl(itemId: string, ms: number): string {
  if (!isTauri()) return mockArtworkSvgDataUri(itemId, true);
  return `${huefinCacheOrigin()}/trickplay/${encodeURIComponent(itemId)}/${Math.max(0, Math.round(ms))}`;
}

export function huefinCbzPageUrl(itemId: string, entryName: string): string {
  return `${huefinCacheOrigin()}/cbz/${encodeURIComponent(itemId)}/${encodeURIComponent(entryName)}`;
}

export function huefinEpubAssetUrl(itemId: string, relPath: string): string {
  return `${huefinCacheOrigin()}/epub/${encodeURIComponent(itemId)}/${relPath}`;
}

export async function subscribeEvents(handler: (ev: { type: string; payload: unknown }) => void): Promise<() => void> {
  if (!isTauri()) return () => {};
  const unlisten = await tauriListen<{ type: string; payload: unknown }>('huefin://event', (event) => {
    handler(event.payload);
  });
  return unlisten;
}

// Browser-preview mock state (allows visual QA & unit testing without live Jellyfin)
const mockState: {
  session: SessionSnapshot;
  settings: FullSettingsSnapshot;
  downloads: DownloadRecord[];
  rules: SmartRule[];
  player: PlayerSnapshot;
  audio: AudioSnapshot;
  music: MusicSettings;
} = {
  music: { quality: 'auto', cacheMb: 2048, smartCache: true, usedBytes: 412_000_000 },
  session: {
    activeSession: {
      serverURL: 'https://demo.huefin.local',
      serverName: 'Home Server',
      userId: 'u-alex',
      userName: 'Alex',
      token: 'preview-token',
      serverId: 'srv-demo',
      localURL: 'http://192.168.1.50:8096',
    },
    accounts: [
      {
        serverURL: 'https://demo.huefin.local',
        serverName: 'Home Server',
        userId: 'u-alex',
        userName: 'Alex',
        token: 'preview-token',
        serverId: 'srv-demo',
        localURL: 'http://192.168.1.50:8096',
      },
      {
        serverURL: 'https://demo.huefin.local',
        serverName: 'Home Server',
        userId: 'u-maya',
        userName: 'Maya',
        token: 'preview-maya',
        serverId: 'srv-demo',
      },
    ],
    activeUrl: 'http://192.168.1.50:8096',
    isLocalRoute: true,
    measuredBitrate: 420_000_000,
    effectiveBitrate: 120_000_000,
    askWho: false,
    preferLocal: true,
    autoQuality: true,
    maxBitrate: 120_000_000,
  },
  settings: {
    appearance: {
      navMode: 'sidebar',
      sidebarStyle: 'floating',
      sidebarWidth: 224,
      sidebarCollapsed: false,
      glassDepth: 'balanced',
      reduceTransparency: false,
      accent: 'ice',
      sectionColors: true,
      useChildHwndFallback: false,
    },
    maxBitrate: 120_000_000,
    autoQuality: true,
    preferLocal: true,
    askWho: false,
    autoSkipIntro: true,
    autoSkipRecap: false,
    autoSkipCredits: true,
    autoSkipDelay: 3,
    skipBackSecs: 10,
    skipForwardSecs: 10,
    nightMode: false,
    passthrough: true,
    problemReports: true,
    trackAudioLang: 'eng',
    trackSubLang: 'eng',
    trackSubMode: 'forced',
    liveLayout: 'guide',
    libraryMode: 'libraries',
    videoQualityPreset: 'high',
    videoDeband: false,
    imageCacheBytes: 148 * 1024 * 1024,
  },
  downloads: [
    {
      itemId: 'dune-2',
      item: MOCK_DATA.items[0],
      state: 'completed',
      progress: 1,
      sizeBytes: 18_400_000_000,
      queuedAt: Date.now() - 86_400_000,
      localPlayed: false,
      needsSync: false,
    },
    {
      itemId: 'sev-s2e1',
      item: MOCK_DATA.items[1],
      state: 'downloading',
      progress: 0.64,
      sizeBytes: 3_200_000_000,
      queuedAt: Date.now() - 120_000,
      localPlayed: false,
      needsSync: false,
    },
  ],
  rules: [{ seriesId: 'sev-1', name: 'Severance', count: 3 }],
  player: {
    active: false,
    title: '',
    isLive: false,
    isPlaying: false,
    isPaused: false,
    isBuffering: false,
    positionSecs: 1820,
    durationSecs: 9960,
    bufferedSecs: 240,
    rate: 1,
    volume: 100,
    muted: false,
    aspectMode: 'fit',
    videoZoom: 0,
    deinterlace: false,
    nightMode: false,
    passthrough: true,
    audioDelayMs: 0,
    subDelayMs: 0,
    audioTracks: [
      { id: 1, title: 'English · TrueHD Atmos 7.1', language: 'eng', codec: 'truehd', channels: 8, isDefault: true, isForced: false, isExternal: false },
      { id: 2, title: 'English · Commentary', language: 'eng', codec: 'ac3', channels: 2, isDefault: false, isForced: false, isExternal: false },
    ],
    subTracks: [
      { id: 1, title: 'English (Forced)', language: 'eng', codec: 'srt', isDefault: false, isForced: true, isExternal: false },
      { id: 2, title: 'English SDH', language: 'eng', codec: 'subrip', isDefault: true, isForced: false, isExternal: false },
    ],
    selectedAudioId: 1,
    selectedSubId: 1,
    chapters: [
      { startPositionTicks: 0, name: 'Prologue' },
      { startPositionTicks: 450_000_000, name: 'Title Sequence' },
      { startPositionTicks: 38_000_000_000, name: 'Arrakis Desert' },
    ],
    segments: [{ type: 'Intro', startTicks: 150_000_000, endTicks: 1_100_000_000 }],
    stillWatchingPrompt: false,
    isDirectPlay: true,
    playbackMethod: 'Direct Play',
    hwdec: 'd3d11va',
    videoCodec: 'hevc',
    videoRange: 'DOVI',
    colorspaceHint: true,
    useChildHwndFallback: false,
    videoAspect: 2.39,
    videoWidth: 3840,
    videoHeight: 1608,
    outputGamma: 'pq',
    outputPrimaries: 'bt.2020',
    outputColormatrix: 'bt.2020-ncl',
    sigPeak: 10.0,
    estimatedFps: 23.976,
    droppedFrames: 0,
    qualityPreset: 'high',
    deband: false,
    qualityMaxBitrate: null,
  },
  audio: {
    active: false,
    queue: [],
    currentIndex: 0,
    shuffle: false,
    repeatMode: 'off',
    isPlaying: false,
    isPaused: false,
    positionSecs: 0,
    durationSecs: 0,
    volume: 90,
    djSpeaking: false,
    lyrics: [],
  },
};

export async function call<T>(cmd: string, args?: Record<string, unknown>): Promise<T> {
  if (isTauri()) {
    return tauriInvoke<T>(cmd, args);
  }
  return mockCall<T>(cmd, args ?? {});
}

async function mockCall<T>(cmd: string, args: Record<string, unknown>): Promise<T> {
  switch (cmd) {
    case 'session_snapshot':
    case 'refresh_route':
      return structuredClone(mockState.session) as T;
    case 'get_all_settings':
      return structuredClone(mockState.settings) as T;
    case 'set_appearance': {
      mockState.settings.appearance = args.appearance as UiAppearanceSettings;
      return structuredClone(mockState.settings.appearance) as T;
    }
    case 'set_stream_prefs': {
      if (args.maxBitrate !== undefined) mockState.session.maxBitrate = Number(args.maxBitrate);
      if (args.autoQuality !== undefined) mockState.session.autoQuality = Boolean(args.autoQuality);
      if (args.preferLocal !== undefined) mockState.session.preferLocal = Boolean(args.preferLocal);
      if (args.askWho !== undefined) mockState.session.askWho = Boolean(args.askWho);
      return structuredClone(mockState.session) as T;
    }
    case 'set_playback_prefs': {
      Object.assign(mockState.settings, args);
      return undefined as T;
    }
    case 'get_home_sections':
      return structuredClone(MOCK_DATA.home) as T;
    case 'get_user_views':
      return structuredClone(MOCK_DATA.home.views) as T;
    case 'get_items': {
      const parentId = args.parentId as string | undefined;
      const filtered = MOCK_DATA.items.filter((it) => {
        if (!parentId) return true;
        if (parentId === 'lib-movies') return it.type === 'Movie';
        if (parentId === 'lib-shows') return it.type === 'Series' || it.type === 'Episode';
        if (parentId === 'lib-music') return it.type === 'MusicAlbum' || it.type === 'Audio';
        if (parentId === 'lib-books') return it.type === 'Book';
        return true;
      });
      return { items: structuredClone(filtered), totalRecordCount: filtered.length } as T;
    }
    case 'browse_items':
      return { items: structuredClone(MOCK_DATA.items), totalRecordCount: MOCK_DATA.items.length } as T;
    case 'get_genres':
      return ['Sci-Fi', 'Thriller', 'Drama', 'Animation', 'Documentary'] as T;
    case 'search_items': {
      const term = String(args.term ?? '').toLowerCase();
      return MOCK_DATA.items.filter(
        (i) =>
          (i.name ?? '').toLowerCase().includes(term) ||
          (i.seriesName ?? '').toLowerCase().includes(term) ||
          (i.genres ?? []).some((g) => g.toLowerCase().includes(term)),
      ) as T;
    }
    case 'recent_searches':
      return ['Dune', 'Severance', 'Sci-Fi'] as T;
    case 'get_item': {
      const found =
        MOCK_DATA.items.find((i) => i.id === args.itemId) ??
        [...MOCK_DATA.episodes, ...MOCK_DATA.seasonOneEpisodes].find((i) => i.id === args.itemId) ??
        MOCK_DATA.items[0];
      return structuredClone(found) as T;
    }
    case 'get_seasons':
      return [
        { id: 'sn-1', name: 'Season 1', indexNumber: 1, type: 'Season' },
        { id: 'sn-2', name: 'Season 2', indexNumber: 2, type: 'Season' },
      ] as T;
    case 'get_episodes':
      return structuredClone(args.seasonId === 'sn-1' ? MOCK_DATA.seasonOneEpisodes : MOCK_DATA.episodes) as T;
    case 'get_similar':
    case 'get_special_features':
    case 'get_additional_parts':
      return MOCK_DATA.items.slice(0, 4) as T;
    case 'get_live_channels':
      return structuredClone(MOCK_DATA.liveChannels) as T;
    case 'get_live_guide':
      return structuredClone(MOCK_DATA.liveGuide) as T;
    case 'get_studio_catalog':
      return structuredClone(MOCK_DATA.studios) as T;
    case 'get_rewind':
      return structuredClone(MOCK_DATA.rewind) as T;
    case 'list_downloads':
      return structuredClone(mockState.downloads) as T;
    case 'list_smart_rules':
      return structuredClone(mockState.rules) as T;
    case 'start_download': {
      const item = args.item as BaseItem;
      if (!mockState.downloads.some((d) => d.itemId === item.id)) {
        mockState.downloads.unshift({
          itemId: item.id,
          item,
          state: 'completed',
          progress: 1,
          sizeBytes: 4_200_000_000,
          queuedAt: Date.now(),
          localPlayed: false,
          needsSync: false,
        });
      }
      return undefined as T;
    }
    case 'audio_stations':
      return MOCK_DATA.stations as T;
    case 'get_album_tracks':
    case 'get_songs':
    case 'get_playlist_items':
      return structuredClone(MOCK_DATA.songs) as T;
    case 'audio_play_tracks':
    case 'audio_play_station':
    case 'audio_play_radio': {
      mockState.audio = {
        ...mockState.audio,
        active: true,
        queue: structuredClone(MOCK_DATA.songs),
        currentIndex: Number(args.startIndex ?? 0),
        currentItem: MOCK_DATA.songs[Number(args.startIndex ?? 0)] ?? MOCK_DATA.songs[0],
        stationName: args.stationId ? 'Huefin DJ' : undefined,
        isPlaying: true,
        isPaused: false,
        durationSecs: 245,
        positionSecs: 14,
        lyrics: [
          { start: 0, text: 'Sunlight through the glass' },
          { start: 120_000_000, text: 'Frames align in deep obsidian' },
          { start: 260_000_000, text: 'Sound moves into midnight orbits' },
        ],
      };
      return structuredClone(mockState.audio) as T;
    }
    case 'audio_snapshot':
      return structuredClone(mockState.audio) as T;
    case 'audio_play_index': {
      const i = Number(args.index);
      mockState.audio.currentIndex = i;
      mockState.audio.currentItem = mockState.audio.queue[i];
      return undefined as T;
    }
    case 'audio_remove_at': {
      const i = Number(args.index);
      if (i === mockState.audio.currentIndex) return undefined as T;
      mockState.audio.queue.splice(i, 1);
      if (i < mockState.audio.currentIndex) mockState.audio.currentIndex -= 1;
      return undefined as T;
    }
    case 'audio_move_item': {
      const from = Number(args.from), to = Number(args.to);
      const q = mockState.audio.queue;
      const cur = q[mockState.audio.currentIndex];
      const [x] = q.splice(from, 1);
      q.splice(to, 0, x);
      mockState.audio.currentIndex = q.indexOf(cur);
      return undefined as T;
    }
    case 'audio_enqueue': {
      const items = structuredClone(args.items as BaseItem[]);
      if (args.next) mockState.audio.queue.splice(mockState.audio.currentIndex + 1, 0, ...items);
      else mockState.audio.queue.push(...items);
      return structuredClone(mockState.audio) as T;
    }
    case 'music_settings':
    case 'music_clear_cache':
      return structuredClone(mockState.music) as T;
    case 'music_set_settings':
      mockState.music = { ...(args.settings as MusicSettings), usedBytes: mockState.music.usedBytes };
      return structuredClone(mockState.music) as T;
    case 'audio_clear_upcoming':
      mockState.audio.queue = mockState.audio.queue.slice(0, mockState.audio.currentIndex + 1);
      return undefined as T;
    case 'audio_toggle_pause':
      mockState.audio.isPaused = !mockState.audio.isPaused;
      return undefined as T;
    case 'audio_stop':
      mockState.audio.active = false;
      mockState.audio.isPlaying = false;
      return undefined as T;
    case 'get_dj_voice_settings':
      return { provider: 'system', endpoint: '', apiKey: '', voice: '' } as T;
    case 'play_video': {
      const it = args.item as BaseItem;
      mockState.player = {
        ...mockState.player,
        active: true,
        itemId: it.id,
        title: it.seriesName || it.name || 'Playing Video',
        subtitle: it.type === 'TvChannel' ? 'Live Broadcast' : `${it.productionYear ?? 2025} · ${it.officialRating ?? 'PG-13'}`,
        isLive: it.type === 'TvChannel',
        isPlaying: true,
        isPaused: false,
        positionSecs: it.type === 'TvChannel' ? 0 : 48,
        durationSecs: it.runTimeTicks ? it.runTimeTicks / 10_000_000 : 7200,
      };
      return structuredClone(mockState.player) as T;
    }
    case 'player_snapshot':
      return structuredClone(mockState.player) as T;
    case 'player_toggle_pause':
      mockState.player.isPaused = !mockState.player.isPaused;
      return undefined as T;
    case 'player_set_paused':
      mockState.player.isPaused = Boolean(args.paused);
      return undefined as T;
    case 'player_seek':
      mockState.player.positionSecs = Number(args.secs ?? 0);
      return undefined as T;
    case 'player_skip_relative':
      mockState.player.positionSecs = Math.max(0, mockState.player.positionSecs + Number(args.deltaSecs ?? 0));
      return undefined as T;
    case 'player_set_rate':
      mockState.player.rate = Number(args.rate ?? 1);
      return undefined as T;
    case 'player_set_quality':
      mockState.player.qualityMaxBitrate = args.bitrate == null ? null : Number(args.bitrate);
      mockState.player.playbackMethod = args.bitrate == null ? 'Direct Play' : 'Transcode';
      return undefined as T;
    case 'player_send_report':
      return undefined as T;
    case 'player_set_volume':
      mockState.player.volume = Math.max(0, Math.min(100, Number(args.volume ?? 100)));
      return undefined as T;
    case 'player_toggle_mute':
      mockState.player.muted = !mockState.player.muted;
      return undefined as T;
    case 'player_set_aspect':
      mockState.player.aspectMode = String(args.mode ?? 'fit');
      return undefined as T;
    case 'player_set_zoom':
      mockState.player.videoZoom = Number(args.zoom ?? 0);
      return undefined as T;
    case 'player_toggle_deinterlace':
      mockState.player.deinterlace = !mockState.player.deinterlace;
      return undefined as T;
    case 'player_toggle_night_mode':
      mockState.player.nightMode = !mockState.player.nightMode;
      mockState.settings.nightMode = mockState.player.nightMode;
      return undefined as T;
    case 'player_toggle_passthrough':
      mockState.player.passthrough = !mockState.player.passthrough;
      mockState.settings.passthrough = mockState.player.passthrough;
      return undefined as T;
    case 'player_stop':
      mockState.player.active = false;
      mockState.player.isPlaying = false;
      return undefined as T;
    case 'get_subtitle_style':
      return { size: 'medium', color: 'white', background: 'shadow', position: 'bottom' } as T;
    case 'seerr_snapshot':
      return {
        address: 'https://requests.home.arpa',
        sessionCookie: 'sid=preview',
        user: { id: 1, displayName: 'Alex', permissions: 2 },
      } as T;
    case 'seerr_trending':
    case 'seerr_search':
      return structuredClone(MOCK_DATA.seerrResults) as T;
    case 'seerr_requests':
      return structuredClone(MOCK_DATA.seerrRequests) as T;
    case 'admin_is_admin':
      return true as T;
    case 'admin_server_info':
      return { ServerName: 'Home Server', Version: '10.10.7', OperatingSystem: 'Linux', HasPendingRestart: false } as T;
    case 'admin_storage_info':
      return {
        ProgramDataFolder: { Path: 'C:\\ProgramData\\Jellyfin', DeviceId: 'c', FreeSpace: 240_000_000_000, UsedSpace: 760_000_000_000 },
        Libraries: [{ Name: 'Movies', Folders: [{ Path: 'S:\\Movies', DeviceId: 's', FreeSpace: 9_000_000_000_000, UsedSpace: 31_000_000_000_000 }] }],
      } as T;
    case 'admin_item_counts':
      return { MovieCount: 412, SeriesCount: 86, EpisodeCount: 2840, SongCount: 4190, BookCount: 38 } as T;
    case 'admin_sessions':
      return [
        { Id: 's1', UserName: 'Alex', Client: 'Huefin for Windows', DeviceName: 'Living Room HTPC', NowPlayingItem: { Name: 'Dune: Part Two', Type: 'Movie', RunTimeTicks: 99_600_000_000 }, PlayState: { IsPaused: false, PlayMethod: 'DirectPlay', PositionTicks: 41_000_000_000 } },
        { Id: 's2', UserName: 'Maya', Client: 'Huefin for Roku', DeviceName: 'Bedroom Roku', NowPlayingItem: { Name: 'The Rains of Castamere', Type: 'Episode', SeriesName: 'Game of Thrones', ParentIndexNumber: 3, IndexNumber: 9, RunTimeTicks: 30_600_000_000 }, PlayState: { IsPaused: true, PlayMethod: 'Transcode', PositionTicks: 12_000_000_000 }, TranscodingInfo: { Bitrate: 8_000_000, TranscodeReasons: ['VideoCodecNotSupported', 'AudioCodecNotSupported'] } },
        { Id: 's3', UserName: 'Alex', Client: 'Huefin for iOS', DeviceName: 'iPhone', LastActivityDate: new Date(Date.now() - 600_000).toISOString() },
      ] as T;
    case 'admin_libraries':
      return [{ Name: 'Movies', ItemId: 'lib-movies', CollectionType: 'movies', Locations: ['S:\\Movies'] }, { Name: 'TV Shows', ItemId: 'lib-tv', CollectionType: 'tvshows', Locations: ['S:\\TV'] }] as T;
    case 'admin_users':
      return [{ Id: 'u-alex', Name: 'Alex', Policy: { IsAdministrator: true } }, { Id: 'u-maya', Name: 'Maya', Policy: { IsAdministrator: false } }] as T;
    case 'admin_scheduled_tasks':
      return [{ Id: 't1', Name: 'Scan Media Library', State: 'Running', CurrentProgressPercentage: 42, Category: 'Library' }, { Id: 't3', Name: 'Clean Cache Directory', State: 'Idle', Category: 'Maintenance', LastExecutionResult: { Status: 'Completed', EndTimeUtc: new Date(Date.now() - 7_200_000).toISOString() } }, { Id: 't2', Name: 'Extract Trickplay Images', State: 'Idle', Category: 'Media' }] as T;
    case 'admin_activity_log':
      return { Items: [{ Id: 1, Name: 'Alex started playing Dune: Part Two', Date: new Date().toISOString() }] } as T;
    case 'admin_devices':
      return { Items: [{ Id: 'd1', Name: 'Living Room HTPC', AppName: 'Huefin for Windows', LastUserName: 'Alex' }] } as T;
    case 'admin_plugins':
      return [{ Id: 'p1', Name: 'Playback Reporting', Version: '15.0.0' }, { Id: 'p2', Name: 'TMDb', Version: '10.10.0' }] as T;
    case 'admin_activity_page':
      return {
        TotalRecordCount: 3,
        Items: [
          { Id: 3, Name: 'Maya is playing Severance S2:E4', Type: 'VideoPlayback', Severity: 'Information', Date: new Date(Date.now() - 6e5).toISOString() },
          { Id: 2, Name: 'Alex signed in from Huefin for Windows', ShortOverview: 'IP 192.168.1.20', Type: 'AuthenticationSucceeded', Severity: 'Information', Date: new Date(Date.now() - 36e5).toISOString() },
          { Id: 1, Name: 'Failed sign-in attempt for maya', Type: 'AuthenticationFailed', Severity: 'Warning', Date: new Date(Date.now() - 864e5).toISOString() },
        ],
      } as T;
    case 'admin_server_logs':
      return [{ Name: 'log_20261215.log', Size: 284_000, DateModified: new Date().toISOString() }] as T;
    case 'admin_server_log_text':
      return '[10:01:02] [INF] [12] Main: Jellyfin version: 10.10.7\n[10:01:05] [WRN] [8] Slow request: GET /Items\n[10:02:11] [ERR] [14] FFmpeg exited with code 1\n[10:02:12] [INF] [14] Playback stopped' as T;
    case 'admin_feedback':
      return [
        { Id: 'f1', Date: new Date(Date.now() - 72e5).toISOString(), UserName: 'Maya', Text: 'Subtitles were a second late on Severance.', App: 'Huefin for iPhone', Version: '0.5.62', Done: false },
        { Id: 'f2', Date: new Date(Date.now() - 2e8).toISOString(), UserName: 'Victor', Text: 'Roku app froze on the Home row once.', App: 'Huefin for Roku', Done: true },
      ] as T;
    case 'admin_parental_ratings':
      return [{ Name: 'TV-Y', Value: 1 }, { Name: 'TV-PG', Value: 7 }, { Name: 'PG-13', Value: 13 }, { Name: 'R', Value: 17 }] as T;
    case 'admin_server_configuration':
      return { ServerName: 'Home Server', MetadataPath: 'C:\\ProgramData\\Jellyfin\\metadata', CachePath: 'C:\\ProgramData\\Jellyfin\\cache' } as T;
    case 'admin_playback_reporting':
      return {
        available: true,
        dailyHours: [{ day: 'Mon', hours: 2.1 }, { day: 'Tue', hours: 3.4 }, { day: 'Wed', hours: 1.5 }, { day: 'Thu', hours: 4.2 }],
        methods: [{ PlaybackMethod: 'DirectPlay', plays: 184 }, { PlaybackMethod: 'Transcode', plays: 14 }],
        topUsers: [{ UserId: 'Alex', plays: 120, hours: 84.5 }],
        topTitles: [{ ItemName: 'Dune: Part Two', ItemType: 'Movie', plays: 6 }],
      } as T;
    case 'get_licenses_components':
      return JSON.stringify(licensesComponents) as T;
    case 'app_info':
      return { version: '0.4.63', clientName: 'Huefin Desktop (Preview)', platform: 'web', libmpvAvailable: true } as T;
    case 'discover_servers':
      return [{ id: 'srv-demo', name: 'Home Server', address: 'http://192.168.1.50:8096' }] as T;
    case 'profile_has_pin':
      return false as T;
    case 'syncplay_status':
      return { group: null, clockOffsetMs: 4 } as T;
    case 'syncplay_list_groups':
      return [{ GroupId: 'grp-1', GroupName: 'Movie Night', Participants: ['Alex', 'Maya'] }] as T;
    case 'window_is_maximized':
    case 'window_toggle_maximize':
    case 'window_is_fullscreen':
      return false as T;
    case 'window_set_aspect_lock':
      return Boolean(args.locked) as T;
    case 'reader_open_book':
      return {
        itemId: String((args.item as BaseItem)?.id ?? 'book-1'),
        format: 'epub',
        title: (args.item as BaseItem)?.name ?? 'The Architecture of Light',
        pages: [],
        spine: [{ id: 'c1', href: 'ch1.xhtml', resolvedPath: 'ch1.xhtml', mediaType: 'application/xhtml+xml', title: 'Chapter 1 · Glass & Darkness' }],
        initialPage: 0,
        initialFraction: 0.25,
      } as T;
    case 'reader_font_scale':
      return 1.1 as T;
    default:
      return undefined as T;
  }
}

export const ipc = {
  discoverServers: (waitMs?: number) => call<DiscoveredServer[]>('discover_servers', { waitMs }),
  probeServer: (rawUrl: string) => call<[string, PublicSystemInfo]>('probe_server', { rawUrl }),
  login: (serverUrl: string, username: string, password: string) =>
    call<StoredSession>('login', { serverUrl, username, password }),
  quickConnectEnabled: (serverUrl: string) => call<boolean>('quick_connect_enabled', { serverUrl }),
  quickConnectStart: (serverUrl: string) => call<{ secret: string; code?: string }>('quick_connect_start', { serverUrl }),
  quickConnectPoll: (serverUrl: string, secret: string) =>
    call<StoredSession | null>('quick_connect_poll', { serverUrl, secret }),
  quickConnectAuthorize: (code: string) => call<void>('quick_connect_authorize', { code }),
  switchAccount: (key: string) => call<StoredSession>('switch_account', { key }),
  removeAccount: (key: string) => call<void>('remove_account', { key }),
  logout: () => call<void>('logout'),
  sessionSnapshot: () => call<SessionSnapshot>('session_snapshot'),
  setManualLocalUrl: (localUrl: string | null) => call<SessionSnapshot>('set_manual_local_url', { localUrl }),
  refreshRoute: () => call<SessionSnapshot>('refresh_route'),
  checkSpeed: (force = true) => call<number | null>('check_speed', { force }),
  profileHasPin: (key: string) => call<boolean>('profile_has_pin', { key }),
  setProfilePin: (key: string, pin: string) => call<void>('set_profile_pin', { key, pin }),
  verifyProfilePin: (key: string, pin: string) => call<boolean>('verify_profile_pin', { key, pin }),
  removeProfilePin: (key: string) => call<void>('remove_profile_pin', { key }),
  getHomeSections: () => call<HomeSectionsPayload>('get_home_sections'),
  getUserViews: () => call<BaseItem[]>('get_user_views'),
  getItems: (opts: {
    parentId?: string;
    types?: string;
    recursive?: boolean;
    sortBy?: string;
    sortOrder?: string;
    startIndex?: number;
    limit?: number;
    filters?: string;
    genres?: string;
  }) => call<ItemsResult>('get_items', opts),
  browseItems: (params: Record<string, string>) => call<ItemsResult>('browse_items', { params }),
  getGenres: (parentId?: string) => call<string[]>('get_genres', { parentId }),
  searchItems: (term: string, recordHistory = false) =>
    call<BaseItem[]>('search_items', { term, recordHistory }),
  recentSearches: () => call<string[]>('recent_searches'),
  clearRecentSearches: () => call<void>('clear_recent_searches'),
  getItem: (itemId: string) => call<BaseItem>('get_item', { itemId }),
  getSeasons: (seriesId: string) => call<BaseItem[]>('get_seasons', { seriesId }),
  getEpisodes: (seriesId: string, seasonId: string) => call<BaseItem[]>('get_episodes', { seriesId, seasonId }),
  getSimilar: (itemId: string) => call<BaseItem[]>('get_similar', { itemId }),
  getSpecialFeatures: (itemId: string) => call<BaseItem[]>('get_special_features', { itemId }),
  getAdditionalParts: (itemId: string) => call<BaseItem[]>('get_additional_parts', { itemId }),
  setFavorite: (itemId: string, on: boolean) => call<boolean>('set_favorite', { itemId, on }),
  markPlayed: (itemId: string, played: boolean) => call<void>('mark_played', { itemId, played }),
  getAlbumTracks: (albumId: string) => call<BaseItem[]>('get_album_tracks', { albumId }),
  getArtistAlbums: (artistId: string) => call<BaseItem[]>('get_artist_albums', { artistId }),
  getAlbumArtists: (parentId: string, start = 0) => call<ItemsResult>('get_album_artists', { parentId, start }),
  getSongs: (parentId?: string, sortBy?: string, sortOrder?: string, filters?: string, limit = 100) =>
    call<BaseItem[]>('get_songs', { parentId, sortBy, sortOrder, filters, limit }),
  getLiveChannels: () => call<BaseItem[]>('get_live_channels'),
  getLiveGuide: (hours = 6) => call<Record<string, ProgramInfo[]>>('get_live_guide', { hours }),
  getStudioCatalog: () => call<StudioBrand[]>('get_studio_catalog'),
  getRewind: (year: number) => call<RewindSummary>('get_rewind', { year }),
  playVideo: (item: BaseItem, startTicks?: number, mediaSourceId?: string) =>
    call<PlayerSnapshot>('play_video', { item, startTicks, mediaSourceId }),
  applyPlayerSurface: (useChildHwndFallback: boolean) =>
    call<void>('apply_player_surface', { useChildHwndFallback }),
  playerSnapshot: () => call<PlayerSnapshot>('player_snapshot'),
  playerTogglePause: () => call<void>('player_toggle_pause'),
  playerSetPaused: (paused: boolean) => call<void>('player_set_paused', { paused }),
  playerSeek: (secs: number) => call<void>('player_seek', { secs }),
  playerSkipRelative: (deltaSecs: number) => call<void>('player_skip_relative', { deltaSecs }),
  playerSetRate: (rate: number) => call<void>('player_set_rate', { rate }),
  /** null = "Maximum (original file)". Restarts the video where it is; Settings stay as they are. */
  playerSetQuality: (bitrate: number | null) => call<void>('player_set_quality', { bitrate }),
  playerSendReport: () => call<void>('player_send_report'),
  playerSetVolume: (volume: number) => call<void>('player_set_volume', { volume }),
  playerToggleMute: () => call<void>('player_toggle_mute'),
  playerSetAudioTrack: (id: number) => call<void>('player_set_audio_track', { id }),
  playerSetSubtitleTrack: (id: number | null) => call<void>('player_set_subtitle_track', { id }),
  playerSetAudioDelay: (ms: number) => call<void>('player_set_audio_delay', { ms }),
  playerSetSubDelay: (ms: number) => call<void>('player_set_sub_delay', { ms }),
  playerSetAspect: (mode: string) => call<void>('player_set_aspect', { mode }),
  playerSetZoom: (zoom: number) => call<void>('player_set_zoom', { zoom }),
  playerToggleDeinterlace: () => call<void>('player_toggle_deinterlace'),
  playerToggleNightMode: () => call<void>('player_toggle_night_mode'),
  playerTogglePassthrough: () => call<void>('player_toggle_passthrough'),
  playerSetSleepTimer: (mins: number | null) => call<void>('player_set_sleep_timer', { mins }),
  playerDismissStillWatching: () => call<void>('player_dismiss_still_watching'),
  playerUserActivity: () => call<void>('player_user_activity'),
  playerSkipSegment: () => call<void>('player_skip_segment'),
  playerPlayNextEpisode: () => call<void>('player_play_next_episode'),
  playerPlayPreviousEpisode: () => call<void>('player_play_previous_episode'),
  playerStop: () => call<void>('player_stop'),
  searchRemoteSubtitles: (itemId: string, language: string) =>
    call<Array<{ id: string; name?: string; providerName?: string; format?: string }>>('search_remote_subtitles', { itemId, language }),
  downloadRemoteSubtitle: (itemId: string, subtitleId: string) =>
    call<void>('download_remote_subtitle', { itemId, subtitleId }),
  getSubtitleStyle: () => call<SubtitleStyleSettings>('get_subtitle_style'),
  saveSubtitleStyle: (style: SubtitleStyleSettings) => call<void>('save_subtitle_style', { style }),
  audioStations: () => call<StationInfo[]>('audio_stations'),
  audioPlayTracks: (items: BaseItem[], startIndex = 0) => call<AudioSnapshot>('audio_play_tracks', { items, startIndex }),
  audioPlayStation: (stationId: string, libraryId?: string) =>
    call<AudioSnapshot>('audio_play_station', { stationId, libraryId }),
  audioPlayRadio: (name: string, seedId: string) => call<AudioSnapshot>('audio_play_radio', { name, seedId }),
  audioSnapshot: () => call<AudioSnapshot>('audio_snapshot'),
  audioNext: () => call<void>('audio_next'),
  audioPrevious: () => call<void>('audio_previous'),
  audioTogglePause: () => call<void>('audio_toggle_pause'),
  audioSeek: (secs: number) => call<void>('audio_seek', { secs }),
  audioSetVolume: (volume: number) => call<void>('audio_set_volume', { volume }),
  audioSetShuffle: (on: boolean) => call<void>('audio_set_shuffle', { on }),
  audioCycleRepeat: () => call<void>('audio_cycle_repeat'),
  audioStop: () => call<void>('audio_stop'),
  /** Queue: jump to a song, remove one, move one, "Play next" / "Add to queue", clear what's coming up. */
  audioPlayIndex: (index: number) => call<void>('audio_play_index', { index }),
  audioRemoveAt: (index: number) => call<void>('audio_remove_at', { index }),
  audioMoveItem: (from: number, to: number) => call<void>('audio_move_item', { from, to }),
  audioEnqueue: (items: BaseItem[], next: boolean) => call<AudioSnapshot>('audio_enqueue', { items, next }),
  audioClearUpcoming: () => call<void>('audio_clear_upcoming'),
  musicSettings: () => call<MusicSettings>('music_settings'),
  musicSetSettings: (settings: MusicSettings) => call<MusicSettings>('music_set_settings', { settings }),
  musicClearCache: () => call<MusicSettings>('music_clear_cache'),
  getPlaylistItems: (playlistId: string) => call<BaseItem[]>('get_playlist_items', { playlistId }),
  getDjVoiceSettings: () => call<DjVoiceSettings>('get_dj_voice_settings'),
  saveDjVoiceSettings: (settings: DjVoiceSettings) => call<void>('save_dj_voice_settings', { settings }),
  testDjVoice: (sample?: string) => call<void>('test_dj_voice', { sample }),
  listDownloads: () => call<DownloadRecord[]>('list_downloads'),
  startDownload: (item: BaseItem) => call<void>('start_download', { item }),
  retryDownload: (itemId: string) => call<void>('retry_download', { itemId }),
  pauseDownload: (itemId: string) => call<void>('pause_download', { itemId }),
  resumeDownload: (itemId: string) => call<void>('resume_download', { itemId }),
  removeDownload: (itemId: string) => call<void>('remove_download', { itemId }),
  listSmartRules: () => call<SmartRule[]>('list_smart_rules'),
  setSmartRule: (seriesId: string, name: string, count: number) =>
    call<void>('set_smart_rule', { seriesId, name, count }),
  syncOfflineProgress: () => call<void>('sync_offline_progress'),
  seerrSnapshot: () => call<SeerrSessionState>('seerr_snapshot'),
  seerrDiscover: () => call<string | null>('seerr_discover'),
  seerrSignIn: (seerrAddress: string, username: string, password: string) =>
    call<SeerrSessionState>('seerr_sign_in', { seerrAddress, username, password }),
  seerrSignOut: () => call<void>('seerr_sign_out'),
  seerrSearch: (query: string) => call<SeerrResult[]>('seerr_search', { query }),
  seerrTrending: () => call<SeerrResult[]>('seerr_trending'),
  seerrRequest: (mediaType: string, mediaId: number) => call<unknown>('seerr_request', { mediaType, mediaId }),
  seerrRequests: () => call<SeerrRequestItem[]>('seerr_requests'),
  seerrDetails: (mediaType: string, tmdbId: number) => call<SeerrResult>('seerr_details', { mediaType, tmdbId }),
  seerrApprove: (requestId: number) => call<unknown>('seerr_approve', { requestId }),
  seerrDecline: (requestId: number) => call<unknown>('seerr_decline', { requestId }),
  adminIsAdmin: () => call<boolean>('admin_is_admin'),
  adminSessions: () => call<Array<Record<string, unknown>>>('admin_sessions'),
  adminRemotePlaystate: (sessionId: string, command: string) =>
    call<void>('admin_remote_playstate', { sessionId, command }),
  adminSendMessage: (sessionId: string, header: string, text: string) =>
    call<void>('admin_send_message', { sessionId, header, text }),
  adminServerInfo: () => call<Record<string, unknown>>('admin_server_info'),
  adminStorageInfo: () => call<Record<string, unknown>>('admin_storage_info'),
  adminItemCounts: () => call<Record<string, unknown>>('admin_item_counts'),
  adminLibraries: () => call<Array<Record<string, unknown>>>('admin_libraries'),
  adminScanLibraries: () => call<void>('admin_scan_libraries'),
  adminUsers: () => call<Array<Record<string, unknown>>>('admin_users'),
  adminUpdateUserPolicy: (userId: string, policy: Record<string, unknown>) =>
    call<void>('admin_update_user_policy', { userId, policy }),
  adminScheduledTasks: () => call<Array<Record<string, unknown>>>('admin_scheduled_tasks'),
  adminRunTask: (taskId: string) => call<void>('admin_run_task', { taskId }),
  adminStopTask: (taskId: string) => call<void>('admin_stop_task', { taskId }),
  adminActivityLog: () => call<Record<string, unknown>>('admin_activity_log'),
  adminServerLogs: () => call<Array<Record<string, unknown>>>('admin_server_logs'),
  adminServerLogText: (name: string) => call<string>('admin_server_log_text', { name }),
  adminDevices: () => call<Record<string, unknown>>('admin_devices'),
  adminDeleteDevice: (id: string) => call<void>('admin_delete_device', { id }),
  adminPlugins: () => call<Array<Record<string, unknown>>>('admin_plugins'),
  adminRestartServer: () => call<void>('admin_restart_server'),
  adminShutdownServer: () => call<void>('admin_shutdown_server'),
  adminRefreshItem: (itemId: string, replaceAllMetadata: boolean) =>
    call<void>('admin_refresh_item', { itemId, replaceAllMetadata }),
  adminActivityPage: (start: number, limit: number) => call<Record<string, unknown>>('admin_activity_page', { start, limit }),
  adminQuickConnect: (code: string) => call<void>('admin_quick_connect', { code }),
  adminCreateUser: (name: string, password: string) => call<Record<string, unknown>>('admin_create_user', { name, password }),
  adminDeleteUser: (userId: string) => call<void>('admin_delete_user', { userId }),
  adminSetUserPassword: (userId: string, password: string) => call<void>('admin_set_user_password', { userId, password }),
  adminParentalRatings: () => call<Array<Record<string, unknown>>>('admin_parental_ratings'),
  adminSetPluginEnabled: (pluginId: string, version: string, enabled: boolean) =>
    call<void>('admin_set_plugin_enabled', { pluginId, version, enabled }),
  adminFeedback: () => call<Array<Record<string, unknown>>>('admin_feedback'),
  adminFeedbackDone: (id: string, done: boolean) => call<void>('admin_feedback_done', { id, done }),
  adminServerConfiguration: () => call<Record<string, unknown>>('admin_server_configuration'),
  openInBrowser: (url: string) => call<void>('open_in_browser', { url }),
  adminPlaybackReporting: () =>
    call<{ available: boolean; dailyHours: Array<{ day: string; hours: number }>; methods: Array<{ PlaybackMethod: string; plays: number }>; topUsers: Array<{ UserId: string; plays: number; hours: number }>; topTitles: Array<{ ItemName: string; ItemType: string; plays: number }> }>('admin_playback_reporting'),
  metaRawItem: (itemId: string) => call<Record<string, unknown>>('meta_raw_item', { itemId }),
  metaSaveDiff: (itemId: string, oldForm: Record<string, unknown>, newForm: Record<string, unknown>) =>
    call<void>('meta_save_diff', { itemId, oldForm, newForm }),
  metaRemoteSearch: (itemType: string, query: Record<string, unknown>) =>
    call<Array<Record<string, unknown>>>('meta_remote_search', { itemType, query }),
  metaListImages: (itemId: string) => call<Array<Record<string, unknown>>>('meta_list_images', { itemId }),
  metaRemoteImages: (itemId: string, imageType?: string) => call<Record<string, unknown>>('meta_remote_images', { itemId, imageType }),
  metaDownloadRemoteImage: (itemId: string, imageType: string, imageUrl: string) =>
    call<void>('meta_download_remote_image', { itemId, imageType, imageUrl }),
  metaDeleteImage: (itemId: string, imageType: string, index: number) => call<void>('meta_delete_image', { itemId, imageType, index }),
  metaApplyRemoteSearch: (itemId: string, searchResult: Record<string, unknown>, replaceAllImages: boolean) =>
    call<void>('meta_apply_remote_search', { itemId, searchResult, replaceAllImages }),
  syncplayStatus: () => call<{ group: Record<string, unknown> | null; clockOffsetMs: number }>('syncplay_status'),
  syncplayListGroups: () => call<Array<Record<string, unknown>>>('syncplay_list_groups'),
  syncplayCreateGroup: (groupName: string) => call<void>('syncplay_create_group', { groupName }),
  syncplaySetQueue: (itemIds: string[], playingItemPosition: number, startPositionTicks: number) =>
    call<void>('syncplay_set_queue', { itemIds, playingItemPosition, startPositionTicks }),
  syncplayJoin: (groupId: string) => call<void>('syncplay_join', { groupId }),
  syncplayLeave: () => call<void>('syncplay_leave'),
  getAllSettings: () => call<FullSettingsSnapshot>('get_all_settings'),
  setAppearance: (appearance: UiAppearanceSettings) => call<UiAppearanceSettings>('set_appearance', { appearance }),
  setStreamPrefs: (opts: { maxBitrate?: number; autoQuality?: boolean; preferLocal?: boolean; askWho?: boolean }) =>
    call<SessionSnapshot>('set_stream_prefs', opts),
  setPlaybackPrefs: (opts: Record<string, unknown>) => call<void>('set_playback_prefs', opts),
  setTrackPrefs: (audioLang: string, subLang: string, subMode: string) =>
    call<void>('set_track_prefs', { audioLang, subLang, subMode }),
  clearImageCache: () => call<number>('clear_image_cache'),
  getLicensesComponents: () => call<string>('get_licenses_components'),
  readerOpenBook: (item: BaseItem) => call<OpenedBook>('reader_open_book', { item }),
  readerSavePosition: (itemId: string, pageIndex: number, fraction: number) =>
    call<void>('reader_save_position', { itemId, pageIndex, fraction }),
  readerFontScale: () => call<number>('reader_font_scale'),
  readerSetFontScale: (scale: number) => call<void>('reader_set_font_scale', { scale }),
  windowSetFullscreen: (fullscreen: boolean) => call<void>('window_set_fullscreen', { fullscreen }),
  windowIsFullscreen: () => call<boolean>('window_is_fullscreen'),
  windowMinimize: () => call<void>('window_minimize'),
  windowToggleMaximize: () => call<boolean>('window_toggle_maximize'),
  windowIsMaximized: () => call<boolean>('window_is_maximized'),
  windowClose: () => call<void>('window_close'),
  windowStartDragging: () => call<void>('window_start_dragging'),
  windowOuterPosition: () => call<[number, number]>('window_outer_position'),
  windowSetPosition: (x: number, y: number) => call<void>('window_set_position', { x, y }),
  windowSetAspectLock: (locked: boolean) => call<boolean>('window_set_aspect_lock', { locked }),
  appInfo: () => call<AppInfo>('app_info'),
};
