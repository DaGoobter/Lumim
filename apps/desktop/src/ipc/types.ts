export type AccentKey = 'ice' | 'azure' | 'emerald' | 'amber' | 'rose' | 'violet';
export type NavMode = 'sidebar' | 'topbar';
export type SidebarStyle = 'floating' | 'attached';
export type GlassDepth = 'subtle' | 'balanced' | 'deep';

export interface UiAppearanceSettings {
  navMode: NavMode;
  sidebarStyle: SidebarStyle;
  sidebarWidth: number;
  sidebarCollapsed: boolean;
  glassDepth: GlassDepth;
  reduceTransparency: boolean;
  accent: AccentKey;
  sectionColors: boolean;
  useChildHwndFallback: boolean;
}

export interface DiscoveredServer {
  id: string;
  name: string;
  address: string;
}

export interface PublicSystemInfo {
  serverName?: string;
  version?: string;
  id?: string;
}

export interface StoredSession {
  serverURL: string;
  serverName?: string;
  userId: string;
  userName: string;
  token: string;
  serverId?: string;
  localURL?: string;
  localURLIsManual?: boolean;
}

export interface SessionSnapshot {
  activeSession?: StoredSession;
  accounts: StoredSession[];
  activeUrl: string;
  isLocalRoute: boolean;
  measuredBitrate?: number;
  effectiveBitrate: number;
  askWho: boolean;
  preferLocal: boolean;
  autoQuality: boolean;
  maxBitrate: number;
}

export interface UserItemData {
  playbackPositionTicks?: number;
  played?: boolean;
  playedPercentage?: number;
  isFavorite?: boolean;
  unplayedItemCount?: number;
  playCount?: number;
  lastPlayedDate?: string;
}

export interface MediaStream {
  type?: string;
  index?: number;
  codec?: string;
  profile?: string;
  displayTitle?: string;
  title?: string;
  language?: string;
  channels?: number;
  width?: number;
  height?: number;
  videoRange?: string;
  videoRangeType?: string;
  isDefault?: boolean;
  isForced?: boolean;
  isExternal?: boolean;
}

export interface MediaSource {
  id: string;
  name?: string;
  container?: string;
  size?: number;
  bitrate?: number;
  runTimeTicks?: number;
  supportsDirectPlay?: boolean;
  mediaStreams?: MediaStream[];
}

export interface ProgramInfo {
  id: string;
  name?: string;
  overview?: string;
  startDate?: string;
  endDate?: string;
  episodeTitle?: string;
  isLive?: boolean;
  isSeries?: boolean;
  channelId?: string;
}

export interface NameId {
  id: string;
  name?: string;
}

export interface BaseItem {
  id: string;
  name?: string;
  type?: string;
  overview?: string;
  productionYear?: number;
  runTimeTicks?: number;
  officialRating?: string;
  communityRating?: number;
  seriesName?: string;
  seriesId?: string;
  seasonId?: string;
  indexNumber?: number;
  parentIndexNumber?: number;
  collectionType?: string;
  imageTags?: Record<string, string>;
  backdropImageTags?: string[];
  parentBackdropItemId?: string;
  parentBackdropImageTags?: string[];
  seriesPrimaryImageTag?: string;
  userData?: UserItemData;
  mediaSources?: MediaSource[];
  genres?: string[];
  album?: string;
  albumId?: string;
  albumArtist?: string;
  artists?: string[];
  artistItems?: NameId[];
  childCount?: number;
  channelNumber?: string;
  currentProgram?: ProgramInfo;
  path?: string;
  /** Cast and crew; only on a single item from getItem. */
  people?: BaseItemPerson[];
}

export interface BaseItemPerson {
  id: string;
  name?: string;
  role?: string;
  type?: string;
  primaryImageTag?: string;
}

export interface ItemsResult {
  items: BaseItem[];
  totalRecordCount?: number;
}

export interface LibraryShelf {
  library: BaseItem;
  items: BaseItem[];
}

export interface HomeSectionsPayload {
  views: BaseItem[];
  resume: BaseItem[];
  nextUp: BaseItem[];
  recentlyAdded: BaseItem[];
  shelves: LibraryShelf[];
  collections: BaseItem[];
  favorites: BaseItem[];
}

export interface TrackOption {
  id: number;
  jellyfinIndex?: number;
  title: string;
  language?: string;
  codec?: string;
  channels?: number;
  isDefault: boolean;
  isForced: boolean;
  isExternal: boolean;
}

export interface MediaSegment {
  type?: string;
  startTicks?: number;
  endTicks?: number;
}

export interface ChapterMarker {
  startPositionTicks?: number;
  name?: string;
}

export interface PlayerSnapshot {
  active: boolean;
  itemId?: string;
  title: string;
  subtitle?: string;
  isLive: boolean;
  isPlaying: boolean;
  isPaused: boolean;
  isBuffering: boolean;
  positionSecs: number;
  durationSecs: number;
  bufferedSecs: number;
  rate: number;
  volume: number;
  muted: boolean;
  aspectMode: string;
  videoZoom: number;
  deinterlace: boolean;
  nightMode: boolean;
  passthrough: boolean;
  audioDelayMs: number;
  subDelayMs: number;
  audioTracks: TrackOption[];
  subTracks: TrackOption[];
  selectedAudioId?: number;
  selectedSubId?: number;
  chapters: ChapterMarker[];
  segments: MediaSegment[];
  activeSegment?: MediaSegment;
  upNextItem?: BaseItem;
  /** An episode is playing (show ⏮ / ⏭ episode buttons). */
  isEpisode?: boolean;
  /** There's an episode before this one. */
  hasPrevious?: boolean;
  upNextCountdownSecs?: number;
  sleepRemainingSecs?: number;
  stillWatchingPrompt: boolean;
  isDirectPlay: boolean;
  playbackMethod: string;
  hwdec?: string;
  videoCodec?: string;
  videoRange?: string;
  colorspaceHint: boolean;
  useChildHwndFallback: boolean;
  videoAspect?: number;
  videoWidth?: number;
  videoHeight?: number;
  outputGamma?: string;
  outputPrimaries?: string;
  outputColormatrix?: string;
  sigPeak?: number;
  estimatedFps?: number;
  droppedFrames?: number;
  qualityPreset?: 'high' | 'standard' | string;
  deband?: boolean;
  /** Quality picked in the player (bits per second); null/undefined = "Maximum (original file)". */
  qualityMaxBitrate?: number | null;
  error?: string;
}

export interface LyricLine {
  text?: string;
  start?: number;
}

export interface AudioSnapshot {
  active: boolean;
  queue: BaseItem[];
  currentIndex: number;
  currentItem?: BaseItem;
  stationId?: string;
  stationName?: string;
  shuffle: boolean;
  repeatMode: 'off' | 'all' | 'one' | string;
  isPlaying: boolean;
  isPaused: boolean;
  positionSecs: number;
  durationSecs: number;
  volume: number;
  djSpeaking: boolean;
  lyrics: LyricLine[];
  error?: string;
  /** e.g. "128 kbps" when the song isn't the untouched original. */
  playingQuality?: string;
  /** The song plays from a copy saved on this computer. */
  playingSaved?: boolean;
  /** A short note when the connection struggles ("Reconnecting…"). */
  connectionNote?: string;
}

export interface MusicSettings {
  quality: 'auto' | 'lossless' | 'high' | 'normal' | 'saver' | string;
  cacheMb: number;
  smartCache: boolean;
  usedBytes: number;
}

export interface StationInfo {
  id: string;
  name: string;
  subtitle: string;
}

export interface DjVoiceSettings {
  provider: 'system' | 'kokoro' | 'openai' | 'elevenlabs' | string;
  endpoint: string;
  apiKey: string;
  voice: string;
}

export type DownloadState = 'queued' | 'downloading' | 'paused' | 'completed' | 'failed';

export interface DownloadRecord {
  itemId: string;
  item: BaseItem;
  state: DownloadState;
  progress: number;
  localPath?: string;
  sizeBytes?: number;
  errorText?: string;
  queuedAt: number;
  positionTicks?: number;
  localPlayed: boolean;
  needsSync: boolean;
}

export interface SmartRule {
  seriesId: string;
  name: string;
  count: number;
}

export interface SeerrResult {
  id: number;
  mediaType?: string;
  title?: string;
  name?: string;
  releaseDate?: string;
  firstAirDate?: string;
  posterPath?: string;
  overview?: string;
  mediaInfo?: { status?: number; jellyfinMediaId?: string };
}

export interface SeerrRequestItem {
  id: number;
  status?: number;
  type?: string;
  media?: { tmdbId?: number; mediaType?: string; status?: number; jellyfinMediaId?: string };
  requestedBy?: { displayName?: string; jellyfinUsername?: string };
  createdAt?: string;
  seasons?: Array<{ seasonNumber?: number }>;
}

export interface SeerrSessionState {
  address?: string;
  sessionCookie?: string;
  user?: { id?: number; displayName?: string; jellyfinUsername?: string; permissions?: number };
}

export interface StudioBrand {
  id: string;
  name: string;
  kind: 'studio' | 'network';
  members: Array<{ id: string; name: string; count: number }>;
  studioIds: string;
  movieCount: number;
  showCount: number;
  total: number;
  countText: string;
  hues: [number, number];
  art?: { kind: string; itemId: string; tag: string; imageUrl?: string };
}

export interface RewindSummary {
  year: number;
  hours: number;
  movies: number;
  episodes: number;
  titles: number;
  persona: string;
  shows: Array<{ name: string; count: number }>;
  showIds: Record<string, string>;
  genres: Array<{ name: string; count: number }>;
  months: number[];
  busiestMonth?: number;
  topMovies: Array<{ item: BaseItem; label: string }>;
  biggestDay?: { date: string; count: number };
  firstOfYear?: BaseItem;
}

export interface OpenedBook {
  itemId: string;
  format: 'cbz' | 'epub' | 'pdf';
  title: string;
  pages: string[];
  spine: Array<{ id: string; href: string; resolvedPath: string; mediaType: string; title?: string }>;
  pdfBytesBase64?: string;
  initialPage: number;
  initialFraction: number;
}

export interface FullSettingsSnapshot {
  appearance: UiAppearanceSettings;
  maxBitrate: number;
  autoQuality: boolean;
  preferLocal: boolean;
  askWho: boolean;
  autoSkipIntro: boolean;
  autoSkipRecap: boolean;
  autoSkipCredits: boolean;
  autoSkipDelay: number;
  skipBackSecs: number;
  skipForwardSecs: number;
  nightMode: boolean;
  passthrough: boolean;
  problemReports: boolean;
  trackAudioLang: string;
  trackSubLang: string;
  trackSubMode: string;
  liveLayout: string;
  libraryMode: string;
  videoQualityPreset: 'high' | 'standard' | string;
  videoDeband: boolean;
  imageCacheBytes: number;
}

export interface SubtitleStyleSettings {
  size: 'small' | 'medium' | 'large' | 'huge' | string;
  color: 'white' | 'yellow' | 'cyan' | string;
  background: 'none' | 'shadow' | 'box' | string;
  position: 'bottom' | 'raised' | string;
}

export interface AppInfo {
  version: string;
  clientName: string;
  platform: string;
  libmpvAvailable: boolean;
}
