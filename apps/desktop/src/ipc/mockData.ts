import type {
  BaseItem,
  HomeSectionsPayload,
  ProgramInfo,
  RewindSummary,
  SeerrRequestItem,
  SeerrResult,
  StationInfo,
  StudioBrand,
} from './types';

const PALETTES: Record<string, [string, string, string]> = {
  'dune-2': ['#110F14', '#6E4C2B', '#E5B273'],
  'sev-1': ['#0E141C', '#2B4A66', '#9BC5E8'],
  'sev-s2e1': ['#0E141C', '#2B4A66', '#9BC5E8'],
  'andor-1': ['#141218', '#4A364F', '#C79CD1'],
  'bladerunner': ['#140F12', '#703D31', '#E0976E'],
  'arrival': ['#0F151A', '#375361', '#A6CBD9'],
  'fallout': ['#141310', '#4D5C36', '#B5CC7A'],
  'shogun': ['#121214', '#5A3A3A', '#D69F9F'],
  'frieren': ['#10151C', '#34586E', '#A8D8EE'],
  'book-1': ['#13121A', '#3E4668', '#A5B4E0'],
};

export function mockArtworkSvgDataUri(id: string, landscape = false): string {
  const [c1, c2, c3] = PALETTES[id] ?? ['#11131A', '#2D3A4F', '#A7BDDB'];
  const w = landscape ? 640 : 300;
  const h = landscape ? 360 : 450;
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${w} ${h}">
    <defs>
      <linearGradient id="g" x1="0" y1="0" x2="1" y2="1">
        <stop offset="0%" stop-color="${c1}"/>
        <stop offset="55%" stop-color="${c2}"/>
        <stop offset="100%" stop-color="${c1}"/>
      </linearGradient>
      <radialGradient id="r" cx="65%" cy="32%" r="55%">
        <stop offset="0%" stop-color="${c3}" stop-opacity="0.45"/>
        <stop offset="100%" stop-color="${c1}" stop-opacity="0"/>
      </radialGradient>
    </defs>
    <rect width="${w}" height="${h}" fill="url(#g)"/>
    <rect width="${w}" height="${h}" fill="url(#r)"/>
    <circle cx="${Math.round(w * 0.65)}" cy="${Math.round(h * 0.32)}" r="${Math.round(h * 0.22)}" fill="none" stroke="${c3}" stroke-opacity="0.35" stroke-width="2"/>
  </svg>`;
  return `data:image/svg+xml;utf8,${encodeURIComponent(svg)}`;
}

const items: BaseItem[] = [
  {
    id: 'dune-2',
    name: 'Dune: Part Two',
    type: 'Movie',
    productionYear: 2024,
    officialRating: 'PG-13',
    communityRating: 8.6,
    runTimeTicks: 99_600_000_000,
    genres: ['Sci-Fi', 'Adventure'],
    overview: 'Paul Atreides unites with Chani and the Fremen while seeking revenge against the conspirators who destroyed his family.',
    userData: { playbackPositionTicks: 24_000_000_000, played: false, isFavorite: true },
    mediaSources: [{
      id: 'ms-dune',
      supportsDirectPlay: true,
      container: 'mkv',
      mediaStreams: [
        { type: 'Video', width: 3840, height: 2160, videoRangeType: 'DOVI', codec: 'hevc' },
        { type: 'Audio', displayTitle: 'English · TrueHD Atmos', profile: 'Dolby TrueHD + Dolby Atmos', language: 'eng', channels: 8 },
      ],
    }],
  },
  {
    id: 'sev-1',
    name: 'Severance',
    type: 'Series',
    productionYear: 2022,
    officialRating: 'TV-MA',
    communityRating: 8.7,
    runTimeTicks: 31_200_000_000,
    genres: ['Thriller', 'Sci-Fi'],
    overview: 'Mark leads a team of office workers whose memories have been surgically divided between their work and personal lives.',
    userData: { unplayedItemCount: 4, isFavorite: true },
  },
  {
    id: 'andor-1',
    name: 'Andor',
    type: 'Series',
    productionYear: 2022,
    officialRating: 'TV-14',
    communityRating: 8.4,
    runTimeTicks: 29_400_000_000,
    genres: ['Sci-Fi', 'Drama'],
    overview: 'In an era filled with danger, deception and intrigue, Cassian Andor embarks on a path that is destined to turn him into a rebel hero.',
    userData: { unplayedItemCount: 6, isFavorite: false },
  },
  {
    id: 'bladerunner',
    name: 'Blade Runner 2049',
    type: 'Movie',
    productionYear: 2017,
    officialRating: 'R',
    communityRating: 8.0,
    runTimeTicks: 98_400_000_000,
    genres: ['Sci-Fi', 'Neo-Noir'],
    overview: 'Young Blade Runner K’s discovery of a long-buried secret leads him to track down former Blade Runner Rick Deckard.',
    userData: { playbackPositionTicks: 42_000_000_000, played: false, isFavorite: true },
    mediaSources: [{
      id: 'ms-br',
      supportsDirectPlay: true,
      mediaStreams: [
        { type: 'Video', width: 3840, height: 2160, videoRangeType: 'HDR10', codec: 'hevc' },
        { type: 'Audio', displayTitle: 'English · Atmos', profile: 'Dolby TrueHD + Dolby Atmos', channels: 8 },
      ],
    }],
  },
  {
    id: 'arrival',
    name: 'Arrival',
    type: 'Movie',
    productionYear: 2016,
    officialRating: 'PG-13',
    communityRating: 7.9,
    runTimeTicks: 69_600_000_000,
    genres: ['Sci-Fi', 'Drama'],
    overview: 'A linguist works with the military to communicate with alien lifeforms after twelve mysterious spacecraft appear around the world.',
    userData: { played: true, isFavorite: false },
  },
  {
    id: 'fallout',
    name: 'Fallout',
    type: 'Series',
    productionYear: 2024,
    officialRating: 'TV-MA',
    communityRating: 8.3,
    runTimeTicks: 34_800_000_000,
    genres: ['Sci-Fi', 'Action'],
    overview: 'In a future, post-apocalyptic Los Angeles brought about by nuclear decimation, citizens must live in underground bunkers.',
    userData: { unplayedItemCount: 3, isFavorite: false },
  },
  {
    id: 'shogun',
    name: 'Shogun',
    type: 'Series',
    productionYear: 2024,
    officialRating: 'TV-MA',
    communityRating: 8.6,
    runTimeTicks: 36_000_000_000,
    genres: ['Drama', 'History'],
    overview: 'When a mysterious European ship is found marooned in a nearby fishing village, Lord Yoshii Toranaga discovers secrets that could tip the scales of power.',
    userData: { played: true, isFavorite: true },
  },
  {
    id: 'frieren',
    name: 'Frieren: Beyond Journey’s End',
    type: 'Series',
    productionYear: 2023,
    officialRating: 'TV-14',
    communityRating: 8.9,
    runTimeTicks: 14_400_000_000,
    genres: ['Animation', 'Fantasy'],
    overview: 'After a ten-year quest to defeat the Demon King, elven mage Frieren embarks on a new journey to understand humanity.',
    userData: { unplayedItemCount: 8, isFavorite: true },
  },
  {
    id: 'alb-1',
    name: 'Midnight Horizons',
    type: 'MusicAlbum',
    albumArtist: 'Kiasmos',
    productionYear: 2024,
    runTimeTicks: 28_800_000_000,
    genres: ['Electronic'],
    overview: 'Deep atmospheric piano and analog synthesizers recorded live in Reykjavik.',
  },
  {
    id: 'book-1',
    name: 'The Architecture of Light',
    type: 'Book',
    productionYear: 2023,
    path: '/books/architecture_of_light.epub',
    overview: 'Visual essays on cinematography, nocturnal spaces, and glass acoustics.',
  },
];

const episodes: BaseItem[] = [
  { id: 'sev-s2e1', name: 'Hello, Ms. Cobel', seriesName: 'Severance', seriesId: 'sev-1', seasonId: 'sn-2', type: 'Episode', parentIndexNumber: 2, indexNumber: 1, runTimeTicks: 28_800_000_000, overview: 'Mark returns to Lumon under unfamiliar conditions.', userData: { playbackPositionTicks: 9_000_000_000 } },
  { id: 'sev-s2e2', name: 'Goodbye, Mrs. Selvig', seriesName: 'Severance', seriesId: 'sev-1', seasonId: 'sn-2', type: 'Episode', parentIndexNumber: 2, indexNumber: 2, runTimeTicks: 29_400_000_000, overview: 'Outie Mark grapples with the aftermath of the Overtime Contingency.' },
  { id: 'sev-s2e3', name: 'Who Is Alive?', seriesName: 'Severance', seriesId: 'sev-1', seasonId: 'sn-2', type: 'Episode', parentIndexNumber: 2, indexNumber: 3, runTimeTicks: 31_200_000_000, overview: 'MDR ventures into an unmapped wing of the floor.' },
];

// Season 1 of the mock show, so the in-player season switcher has something to switch to.
const seasonOneEpisodes: BaseItem[] = [
  { id: 'sev-s1e1', name: 'Good News About Hell', seriesName: 'Severance', seriesId: 'sev-1', seasonId: 'sn-1', type: 'Episode', parentIndexNumber: 1, indexNumber: 1, runTimeTicks: 34_200_000_000, overview: 'Mark is promoted to department chief.', userData: { played: true } },
  { id: 'sev-s1e2', name: 'Half Loop', seriesName: 'Severance', seriesId: 'sev-1', seasonId: 'sn-1', type: 'Episode', parentIndexNumber: 1, indexNumber: 2, runTimeTicks: 32_400_000_000, overview: 'Mark trains the new hire.', userData: { played: true } },
  { id: 'sev-s1e3', name: 'In Perpetuity', seriesName: 'Severance', seriesId: 'sev-1', seasonId: 'sn-1', type: 'Episode', parentIndexNumber: 1, indexNumber: 3, runTimeTicks: 30_600_000_000, overview: 'The team visits the Perpetuity Wing.', userData: { played: true } },
];

const songs: BaseItem[] = [
  { id: 'song-1', name: 'Luminance', type: 'Audio', album: 'Midnight Horizons', albumArtist: 'Kiasmos', runTimeTicks: 2_450_000_000, indexNumber: 1 },
  { id: 'song-2', name: 'Nocturnal Drift', type: 'Audio', album: 'Midnight Horizons', albumArtist: 'Kiasmos', runTimeTicks: 2_680_000_000, indexNumber: 2 },
  { id: 'song-3', name: 'Parallax Overdrive', type: 'Audio', album: 'Solar Flare', albumArtist: 'Rival Consoles', runTimeTicks: 2_910_000_000, indexNumber: 3 },
  { id: 'song-4', name: 'Solstice Bell', type: 'Audio', album: 'Glass Gardens', albumArtist: 'Ólafur Arnalds', runTimeTicks: 2_120_000_000, indexNumber: 4 },
];

const nowMs = Date.now();
const liveChannels: BaseItem[] = [
  { id: 'ch-4k', name: 'Huefin Cinema 4K', type: 'TvChannel', channelNumber: '101' },
  { id: 'ch-scifi', name: 'Nebula Sci-Fi', type: 'TvChannel', channelNumber: '104' },
  { id: 'ch-news', name: 'World Desk HD', type: 'TvChannel', channelNumber: '108' },
  { id: 'ch-doc', name: 'Earth & Cosmos', type: 'TvChannel', channelNumber: '112' },
];

const liveGuide: Record<string, ProgramInfo[]> = {
  'ch-4k': [
    { id: 'p-1', name: 'Interstellar (2014)', episodeTitle: '4K HDR Showcase', startDate: new Date(nowMs - 30 * 60_000).toISOString(), endDate: new Date(nowMs + 90 * 60_000).toISOString(), isLive: true },
    { id: 'p-2', name: 'Mad Max: Fury Road', episodeTitle: 'Black & Chrome Cut', startDate: new Date(nowMs + 90 * 60_000).toISOString(), endDate: new Date(nowMs + 210 * 60_000).toISOString() },
    { id: 'p-9', name: 'Blade Runner: The Final Cut', episodeTitle: 'Dolby Vision Master', startDate: new Date(nowMs + 210 * 60_000).toISOString(), endDate: new Date(nowMs + 340 * 60_000).toISOString() },
  ],
  'ch-scifi': [
    { id: 'p-3', name: 'The Expanse', episodeTitle: 'S3E5 · Triple Point', startDate: new Date(nowMs - 15 * 60_000).toISOString(), endDate: new Date(nowMs + 45 * 60_000).toISOString(), isLive: true },
    { id: 'p-4', name: 'Foundation', episodeTitle: 'S2E9 · Long Ago', startDate: new Date(nowMs + 45 * 60_000).toISOString(), endDate: new Date(nowMs + 105 * 60_000).toISOString() },
    { id: 'p-10', name: 'Severance', episodeTitle: 'S1E9 · The We We Are', startDate: new Date(nowMs + 105 * 60_000).toISOString(), endDate: new Date(nowMs + 165 * 60_000).toISOString() },
    { id: 'p-11', name: 'Dark Matter', episodeTitle: 'S1E4 · The Corridor', startDate: new Date(nowMs + 165 * 60_000).toISOString(), endDate: new Date(nowMs + 255 * 60_000).toISOString() },
    { id: 'p-12', name: 'Battlestar Galactica', episodeTitle: '33', startDate: new Date(nowMs + 255 * 60_000).toISOString(), endDate: new Date(nowMs + 345 * 60_000).toISOString() },
  ],
  'ch-news': [
    { id: 'p-5', name: 'Evening Briefing', episodeTitle: 'Live Global Coverage', startDate: new Date(nowMs - 20 * 60_000).toISOString(), endDate: new Date(nowMs + 40 * 60_000).toISOString(), isLive: true },
    { id: 'p-6', name: 'Tech Horizon', episodeTitle: 'Silicon & Displays', startDate: new Date(nowMs + 40 * 60_000).toISOString(), endDate: new Date(nowMs + 100 * 60_000).toISOString() },
    { id: 'p-13', name: 'Markets & Innovation', episodeTitle: 'Global Desk Live', startDate: new Date(nowMs + 100 * 60_000).toISOString(), endDate: new Date(nowMs + 190 * 60_000).toISOString() },
    { id: 'p-14', name: 'Cinema Tonight', episodeTitle: 'Festival Special', startDate: new Date(nowMs + 190 * 60_000).toISOString(), endDate: new Date(nowMs + 280 * 60_000).toISOString() },
    { id: 'p-15', name: 'Nightly Wrap', episodeTitle: 'Roundtable', startDate: new Date(nowMs + 280 * 60_000).toISOString(), endDate: new Date(nowMs + 350 * 60_000).toISOString() },
  ],
  'ch-doc': [
    { id: 'p-7', name: 'Deep Ocean II', episodeTitle: 'Abyssal Plains', startDate: new Date(nowMs - 40 * 60_000).toISOString(), endDate: new Date(nowMs + 20 * 60_000).toISOString(), isLive: true },
    { id: 'p-8', name: 'James Webb Discoveries', episodeTitle: 'Early Galaxies', startDate: new Date(nowMs + 20 * 60_000).toISOString(), endDate: new Date(nowMs + 110 * 60_000).toISOString() },
    { id: 'p-16', name: 'Our Living Planet', episodeTitle: 'Arctic Freeze', startDate: new Date(nowMs + 110 * 60_000).toISOString(), endDate: new Date(nowMs + 200 * 60_000).toISOString() },
    { id: 'p-17', name: 'Architecture of Cinema', episodeTitle: 'Light & Glass', startDate: new Date(nowMs + 200 * 60_000).toISOString(), endDate: new Date(nowMs + 340 * 60_000).toISOString() },
  ],
};

const home: HomeSectionsPayload = {
  views: [
    { id: 'lib-movies', name: 'Movies', collectionType: 'movies' },
    { id: 'lib-shows', name: 'TV Shows', collectionType: 'tvshows' },
    { id: 'lib-music', name: 'Music', collectionType: 'music' },
    { id: 'lib-books', name: 'Books', collectionType: 'books' },
  ],
  resume: [items[0], items[3]],
  nextUp: episodes,
  recentlyAdded: [...items.slice(0, 8), ...episodes.slice(0, 2)],
  shelves: [
    { library: { id: 'lib-movies', name: 'Movies', collectionType: 'movies' }, items: items.filter((i) => i.type === 'Movie') },
    { library: { id: 'lib-shows', name: 'TV Shows', collectionType: 'tvshows' }, items: items.filter((i) => i.type === 'Series') },
  ],
  collections: [{ id: 'col-1', name: '4K Dolby Vision Reference', type: 'BoxSet', childCount: 18 }],
  favorites: items.filter((i) => i.userData?.isFavorite),
};

const stations: StationInfo[] = [
  { id: 'dj', name: 'Huefin DJ', subtitle: 'Hosted mixes with spoken intros from your library' },
  { id: 'heavy', name: 'Heavy Rotation', subtitle: 'Tracks you play the most' },
  { id: 'favorites', name: 'Favorites Mix', subtitle: 'Shuffled favorites across your library' },
  { id: 'throwbacks', name: 'Throwbacks', subtitle: "Played tracks you haven't heard in a while" },
  { id: 'discover', name: 'Discover', subtitle: 'Unplayed cuts waiting in your library' },
  { id: 'shuffle', name: 'Shuffle All', subtitle: 'Everything in your music library' },
];

const studios: StudioBrand[] = [
  { id: 'studio:Warner Bros.', name: 'Warner Bros.', kind: 'studio', members: [{ id: 'wb', name: 'Warner Bros. Pictures', count: 42 }], studioIds: 'wb', movieCount: 42, showCount: 6, total: 48, countText: '42 movies · 6 shows', hues: [1, 3] },
  { id: 'studio:A24', name: 'A24', kind: 'studio', members: [{ id: 'a24', name: 'A24', count: 29 }], studioIds: 'a24', movieCount: 29, showCount: 4, total: 33, countText: '29 movies · 4 shows', hues: [4, 5] },
  { id: 'network:Apple TV', name: 'Apple TV', kind: 'network', members: [{ id: 'atv', name: 'Apple TV+', count: 21 }], studioIds: 'atv', movieCount: 3, showCount: 18, total: 21, countText: '3 movies · 18 shows', hues: [4, 2] },
  { id: 'network:HBO', name: 'HBO', kind: 'network', members: [{ id: 'hbo', name: 'HBO', count: 19 }], studioIds: 'hbo', movieCount: 2, showCount: 17, total: 19, countText: '2 movies · 17 shows', hues: [0, 4] },
];

const rewind: RewindSummary = {
  year: 2026,
  hours: 184.6,
  movies: 46,
  episodes: 112,
  titles: 158,
  persona: 'The Cinephile',
  shows: [{ name: 'Severance', count: 19 }, { name: 'Andor', count: 12 }, { name: 'Shogun', count: 10 }],
  showIds: { Severance: 'sev-1', Andor: 'andor-1', Shogun: 'shogun' },
  genres: [{ name: 'Sci-Fi', count: 52 }, { name: 'Drama', count: 38 }, { name: 'Thriller', count: 27 }],
  months: [11, 14, 18, 9, 12, 16, 10, 13, 19, 14, 10, 12],
  busiestMonth: 8,
  topMovies: [{ item: items[0], label: 'Watched 3 times' }, { item: items[3], label: 'Nov 12' }],
  biggestDay: { date: 'Sep 21, 2026', count: 6 },
  firstOfYear: items[4],
};

const seerrResults: SeerrResult[] = [
  { id: 101, mediaType: 'movie', title: 'Dune: Messiah', releaseDate: '2026-12-18', overview: 'Upcoming concluding chapter in the Paul Atreides saga.', mediaInfo: { status: 1 } },
  { id: 102, mediaType: 'tv', name: 'Neuromancer', firstAirDate: '2026-09-01', overview: 'Cyberpunk series adaptation of William Gibson’s novel.', mediaInfo: { status: 3 } },
];

const seerrRequests: SeerrRequestItem[] = [
  { id: 501, status: 1, type: 'tv', media: { tmdbId: 102, mediaType: 'tv', status: 3 }, requestedBy: { displayName: 'Maya' }, createdAt: new Date().toISOString() },
];

export const MOCK_DATA = {
  items,
  episodes,
  seasonOneEpisodes,
  songs,
  liveChannels,
  liveGuide,
  home,
  stations,
  studios,
  rewind,
  seerrResults,
  seerrRequests,
};
