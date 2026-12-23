// A stand-in Jellyfin server for testing the LG app in a browser: a few movies and a show, pictures drawn on the fly,
// a short test video, subtitles, intro markers. Serves the app itself on :8000 and the "server" on :8096.
//   node tools/mock-server.js [path/to/test.webm]
const http = require('http'), fs = require('fs'), path = require('path'), url = require('url');
const APP = path.join(__dirname, '..', 'app');
const VIDEO = process.argv[2] || '/tmp/test.webm';
const T = 10000000;

const hues = ['#FF4D6D', '#FFA62B', '#FFE45C', '#3EF0A0', '#3DA9FF', '#9B5CFF'];
const stream = (o) => Object.assign({ Index: 0, Type: 'Video', Codec: 'hevc', Width: 3840, Height: 2160, VideoRange: 'HDR', VideoRangeType: 'DOVIWithHDR10', DvProfile: 8, DisplayTitle: '4K Dolby Vision' }, o);
const src = (id, extra) => Object.assign({
  Id: id, Name: 'Original', Container: 'webm', Bitrate: 48000000, RunTimeTicks: 30 * T, ETag: 'e' + id, SupportsDirectPlay: true, SupportsDirectStream: true,
  MediaStreams: [stream({}),
    { Index: 1, Type: 'Audio', Codec: 'truehd', Language: 'eng', DisplayTitle: 'English - Dolby TrueHD Atmos 7.1', Channels: 8, Profile: 'Dolby TrueHD + Dolby Atmos', IsDefault: true },
    { Index: 2, Type: 'Audio', Codec: 'eac3', Language: 'spa', DisplayTitle: 'Spanish - Dolby Digital+ 5.1', Channels: 6 },
    { Index: 3, Type: 'Subtitle', Codec: 'subrip', Language: 'eng', DisplayTitle: 'English - SRT', IsTextSubtitleStream: true },
    { Index: 4, Type: 'Subtitle', Codec: 'PGSSUB', Language: 'eng', DisplayTitle: 'English - PGS', IsTextSubtitleStream: false }],
  DefaultAudioStreamIndex: 1,
}, extra || {});

const movies = ['WALL·E', 'La La Land', 'The Godfather', 'Dune', 'Soul', 'Interstellar', 'Princess Mononoke', 'Oppenheimer', 'Godzilla Minus One', 'Aladdin', 'Whiplash', 'Zootopia']
  .map((n, k) => ({ Id: 'm' + k, Name: n, Type: 'Movie', ProductionYear: 1990 + k * 3, OfficialRating: 'PG-13', CommunityRating: 7 + (k % 3) / 2, RunTimeTicks: (90 + k * 7) * 60 * T,
    Overview: 'A test movie for the LG app. ' + n + ' fills this space with a few lines of overview so the layout can be checked on a 1080p screen.',
    ImageTags: { Primary: 'p' + k, Logo: k % 3 === 0 ? 'l' + k : undefined }, BackdropImageTags: ['b' + k],
    UserData: { PlaybackPositionTicks: k === 0 ? 12 * T : 0, PlayedPercentage: k === 0 ? 40 : 0, Played: k === 3, IsFavorite: k < 3 },
    MediaSources: [src('m' + k)] }));
const show = { Id: 's1', Name: 'Bluey', Type: 'Series', ProductionYear: 2018, OfficialRating: 'TV-Y', ImageTags: { Primary: 'ps' }, BackdropImageTags: ['bs'], ChildCount: 2,
  Overview: 'A test show with two seasons.', UserData: { UnplayedItemCount: 9 } };
const seasons = [1, 2].map(n => ({ Id: 'se' + n, Name: 'Season ' + n, Type: 'Season', IndexNumber: n, SeriesId: 's1', SeriesName: 'Bluey', ImageTags: { Primary: 'pse' + n }, UserData: { UnplayedItemCount: 5 } }));
const episodes = [];
for (const s of [1, 2]) for (let e = 1; e <= 6; e++) episodes.push({ Id: 'e' + s + e, Name: 'Episode ' + e + ' title', Type: 'Episode', SeriesId: 's1', SeriesName: 'Bluey', SeasonId: 'se' + s,
  ParentIndexNumber: s, IndexNumber: e, RunTimeTicks: 7 * 60 * T, ImageTags: { Primary: 'pe' + s + e }, ParentBackdropItemId: 's1', ParentBackdropImageTags: ['bs'],
  Chapters: [{ StartPositionTicks: 0, Name: 'Opening' }, { StartPositionTicks: 8 * T, Name: 'At the Park' }, { StartPositionTicks: 18 * T, Name: 'Bedtime' }],
  Overview: 'Episode overview.', UserData: { Played: s === 1 && e < 3, PlaybackPositionTicks: s === 1 && e === 3 ? 60 * T : 0, PlayedPercentage: s === 1 && e === 3 ? 15 : 0 }, MediaSources: [src('e' + s + e)] });
const studioNames = [['Pixar', 'st1'], ['Walt Disney Pictures', 'st2'], ['Warner Bros. Pictures', 'st3'], ['A24', 'st4']];
movies.forEach((m, k) => { m.Studios = [{ Name: studioNames[k % 4][0], Id: studioNames[k % 4][1] }]; });
show.Studios = [{ Name: 'Netflix', Id: 'st9' }];
const channels = ['KXAS NBC', 'WFAA ABC', 'KDFW FOX', 'PBS Kids', 'Cartoon Network'].map((n, k) => ({ Id: 'c' + k, Name: n, Type: 'TvChannel', ChannelNumber: String(4 + k),
  ImageTags: { Primary: 'cp' + k }, MediaSources: [src('c' + k, { Container: 'webm' })] }));
const album = { Id: 'al1', Name: 'Blue Album', Type: 'MusicAlbum', AlbumArtist: 'The Testers', ProductionYear: 2021, ImageTags: { Primary: 'pal1' } };
const songs = ['Opening', 'Second Song', 'Middle Eight', 'Closing Time'].map((n, k) => ({ Id: 'a' + k, Name: n, Type: 'Audio', MediaType: 'Audio', IndexNumber: k + 1,
  Album: 'Blue Album', AlbumId: 'al1', AlbumArtist: 'The Testers', Artists: ['The Testers'], AlbumPrimaryImageTag: 'pal1', RunTimeTicks: 30 * T,
  MediaSources: [src('a' + k, { MediaStreams: [{ Index: 0, Type: 'Audio', Codec: 'opus', Channels: 2 }] })] }));
const playlists = [{ Id: 'pl1', Name: 'Movie Night', Type: 'Playlist', ImageTags: { Primary: 'ppl1' }, ChildCount: 3 },
  { Id: 'pl2', Name: 'Road Trip', Type: 'Playlist', MediaType: 'Audio', ImageTags: { Primary: 'ppl2' }, ChildCount: 4 }];
const playlistItems = { pl1: [movies[1], episodes[0], movies[2]], pl2: songs };
const recordings = [{ Id: 'r1', Name: 'Evening News', Type: 'Recording', ChannelName: 'KXAS NBC', StartDate: new Date(Date.now() - 86400000).toISOString(), RunTimeTicks: 30 * T, MediaSources: [src('r1')] },
  { Id: 'r2', Name: 'Nature Hour', Type: 'Recording', Status: 'InProgress', ChannelName: 'PBS Kids', StartDate: new Date().toISOString(), RunTimeTicks: 30 * T, MediaSources: [src('r2')] }];
let timers = [];
const all = movies.concat(recordings, [show], seasons, episodes, channels, [album], songs, playlists);
let userConfig = { AudioLanguagePreference: '', SubtitleLanguagePreference: '', SubtitleMode: 'Default', PlayDefaultAudioTrack: true, HidePlayedInLatest: true };
let shared = { CustomPrefs: { seerrAddress: 'http://localhost:5055', seerrSession: 'connect.sid=good' } };
const byId = id => all.find(i => i.Id === id);
const views = [{ Id: 'lib1', Name: 'Movies', Type: 'CollectionFolder', CollectionType: 'movies', ImageTags: { Primary: 'v1' } },
  { Id: 'lib2', Name: 'Shows', Type: 'CollectionFolder', CollectionType: 'tvshows', ImageTags: { Primary: 'v2' } }];

function svg(text, w, h, hue) {
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}"><defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="${hue}"/><stop offset="1" stop-color="#141230"/></linearGradient></defs>`
    + `<rect width="100%" height="100%" fill="url(#g)"/><text x="50%" y="55%" font-family="sans-serif" font-size="${Math.round(w / 9)}" font-weight="700" fill="#fff" text-anchor="middle">${text}</text></svg>`;
}

const log = [];
function api(req, res) {
  const u = url.parse(req.url, true); const p = u.pathname.replace(/^\/+/, ''); const q = u.query;
  const json = (o, code) => { res.writeHead(code || 200, { 'Content-Type': 'application/json' }); res.end(JSON.stringify(o)); };
  let body = ''; req.on('data', d => body += d); req.on('end', () => {
    if (req.method !== 'GET') log.push(req.method + ' ' + p + ' ' + body.slice(0, 300));
    let m;
    if (p === 'System/Info/Public') return json({ Id: 'srv1', ServerName: 'Test Server', Version: '10.10.7' });
    if (p === 'Users/AuthenticateByName') { const b = JSON.parse(body || '{}'); if (b.Pw !== 'pw') return json({}, 401); return json({ AccessToken: 'tok', ServerId: 'srv1', User: { Id: 'u1', Name: b.Username } }); }
    if (p === 'QuickConnect/Initiate') return json({ Code: '482913', Secret: 'sec' });
    if (p === 'QuickConnect/Connect') return json({ Authenticated: false });
    if (p === 'Users/Me') return json({ Id: 'u1', Name: 'Trae' });
    if (p === 'Users/u1') return json({ Id: 'u1', Name: 'Trae', Configuration: userConfig });
    if (p === 'Users/Configuration' && req.method === 'POST') { userConfig = JSON.parse(body || '{}'); res.writeHead(204); return res.end(); }
    if (p === 'UserViews') return json({ Items: views });
    if (p === 'UserItems/Resume') return json({ Items: [movies[0], episodes[2]] });
    if (p === 'Shows/NextUp') return json({ Items: [episodes[3]] });
    if (p === 'Items/Latest') return json(q.parentId === 'lib1' ? movies.slice(0, 10) : [show]);
    if (p === 'Items') {
      if (q.studioIds) { const ids = String(q.studioIds).split(','); const it = movies.concat([show]).filter(i => i.Studios.some(t => ids.includes(t.Id)) && String(q.includeItemTypes || 'Movie,Series').split(',').includes(i.Type)); return json({ Items: it, TotalRecordCount: it.length }); }
      if (q.includeItemTypes === 'Playlist') return json({ Items: playlists, TotalRecordCount: playlists.length });
      if (q.parentId === 'al1') return json({ Items: songs, TotalRecordCount: songs.length });
      let items = q.parentId === 'lib1' ? movies : q.parentId === 'lib2' ? [show] : all.filter(i => i.Type === 'Movie' || i.Type === 'Series');
      if (q.searchTerm) items = all.filter(i => (i.Name + ' ' + (i.SeriesName || '')).toLowerCase().includes(String(q.searchTerm).toLowerCase()));
      if (q.filters === 'IsFavorite') items = items.filter(i => i.UserData && i.UserData.IsFavorite);
      const start = +(q.startIndex || 0), lim = +(q.limit || 100);
      return json({ Items: items.slice(start, start + lim), TotalRecordCount: items.length });
    }
    if ((m = /^Users\/u1\/Items\/(\w+)$/.exec(p))) {
      const it = byId(m[1]);
      // Scrubbing pictures: one 320x180 frame a second, 10x10 per sheet.
      if (it && it.MediaSources && it.Type !== 'TvChannel' && /Trickplay/.test(String(q.fields || q.Fields || ''))) return json(Object.assign({}, it, { Trickplay: { [it.MediaSources[0].Id]: { 320: { Width: 320, Height: 180, TileWidth: 10, TileHeight: 10, ThumbnailCount: 30, Interval: 1000, Bandwidth: 1 } } } }));
      return json(it || {}, it ? 200 : 404);
    }
    if ((m = /^Videos\/(\w+)\/Trickplay\/(\d+)\/(\d+)\.jpg$/.exec(p))) {
      let cells = '';
      for (let k = 0; k < 100; k++) { const x = (k % 10) * 320, y = Math.floor(k / 10) * 180; cells += `<rect x="${x}" y="${y}" width="320" height="180" fill="${hues[k % 6]}"/><text x="${x + 160}" y="${y + 120}" font-size="90" font-family="sans-serif" font-weight="700" text-anchor="middle" fill="#141230">${m[3] * 100 + k}s</text>`; }
      res.writeHead(200, { 'Content-Type': 'image/svg+xml' });
      return res.end(`<svg xmlns="http://www.w3.org/2000/svg" width="3200" height="1800">${cells}</svg>`);
    }
    if ((m = /^Playlists\/(\w+)\/Items$/.exec(p))) return json({ Items: playlistItems[m[1]] || [], TotalRecordCount: (playlistItems[m[1]] || []).length });
    if ((m = /^Items\/(\w+)\/Similar$/.exec(p))) return json({ Items: movies.slice(4, 10) });
    if ((m = /^Shows\/(\w+)\/Seasons$/.exec(p))) return json({ Items: seasons });
    if ((m = /^Shows\/(\w+)\/Episodes$/.exec(p))) {
      let eps = episodes;
      if (q.seasonId) eps = eps.filter(e => e.SeasonId === q.seasonId);
      if (q.startItemId) { const k = eps.findIndex(e => e.Id === q.startItemId); eps = eps.slice(k, k + (+q.limit || 2)); }
      return json({ Items: eps });
    }
    if ((m = /^Items\/(\w+)\/PlaybackInfo$/.exec(p))) {
      const it = byId(m[1]); const b = JSON.parse(body || '{}');
      const s = JSON.parse(JSON.stringify(it.MediaSources[0]));
      if (!b.EnableDirectPlay) { s.SupportsDirectPlay = false; s.TranscodingUrl = '/videos/' + it.Id + '/master.m3u8?StartTimeTicks=' + b.StartTimeTicks + '&MediaSourceId=' + s.Id; s.TranscodeReasons = ['VideoCodecNotSupported']; }
      if (it.Type === 'TvChannel') s.LiveStreamId = 'ls_' + it.Id + '_' + Date.now();
      if (b.SubtitleStreamIndex === 4) { s.TranscodingUrl = '/Videos/' + it.Id + '/stream.webm?static=true&burn=4'; s.SupportsDirectStream = false; s.TranscodeReasons = ['SubtitleCodecNotSupported']; }
      return json({ MediaSources: [s], PlaySessionId: 'ps' + Date.now() });
    }
    if ((m = /^MediaSegments\/(\w+)$/.exec(p))) return json({ Items: m[1].startsWith('e') ? [{ Type: 'Intro', StartTicks: 3 * T, EndTicks: 12 * T }, { Type: 'Outro', StartTicks: 24 * T, EndTicks: 30 * T }]
      : m[1].startsWith('m') ? [{ Type: 'Outro', StartTicks: 22 * T, EndTicks: 30 * T }] : [] });
    if (/Subtitles\/\d+\/0\/Stream\.vtt$/.test(p)) { res.writeHead(200, { 'Content-Type': 'text/vtt' }); return res.end('WEBVTT\n\n00:00:01.000 --> 00:00:20.000\nHello from the subtitles.\n<i>Second line</i>\n'); }
    if (/^(Videos|Audio)\/\w+\/(stream|universal)/.test(p)) {
      const stat = fs.statSync(VIDEO); const range = req.headers.range;
      if (range) { const [a, z] = range.replace('bytes=', '').split('-'); const start = +a, end = z ? +z : stat.size - 1;
        res.writeHead(206, { 'Content-Type': 'video/webm', 'Content-Range': `bytes ${start}-${end}/${stat.size}`, 'Accept-Ranges': 'bytes', 'Content-Length': end - start + 1 });
        return fs.createReadStream(VIDEO, { start, end }).pipe(res); }
      res.writeHead(200, { 'Content-Type': 'video/webm', 'Content-Length': stat.size, 'Accept-Ranges': 'bytes' }); return fs.createReadStream(VIDEO).pipe(res);
    }
    if (p === 'Audio/a0/Lyrics') return json({ Metadata: {}, Lyrics: ['Here comes the opening line', 'Second line of the song', '', 'A line after a pause', 'Chorus, everybody', 'Chorus again', 'The last line'].map((t, k) => ({ Text: t, Start: (2 + k * 4) * T })) });
    if (p === 'Audio/a1/Lyrics') return json({ Metadata: {}, Lyrics: Array.from({ length: 30 }, (_, k) => ({ Text: 'Plain lyric line number ' + (k + 1) })) });
    if (p === 'LiveTv/Recordings') return json({ Items: recordings, TotalRecordCount: recordings.length });
    if (p === 'LiveTv/Timers/Defaults') return json({ ProgramId: q.programId, PrePaddingSeconds: 60, PostPaddingSeconds: 120, ChannelId: 'c0' });
    if (p === 'LiveTv/Timers' && req.method === 'POST') { const b = JSON.parse(body || '{}'); timers.push({ Id: 't' + timers.length + Date.now(), ProgramId: b.ProgramId, Name: 'Recorded show', ChannelName: 'KXAS NBC', StartDate: new Date(Date.now() + 3600000).toISOString(), Status: 'New' }); res.writeHead(204); return res.end(); }
    if (p === 'LiveTv/Timers') return json({ Items: timers, TotalRecordCount: timers.length });
    if ((m = /^LiveTv\/Timers\/(\w+)$/.exec(p)) && req.method === 'DELETE') { timers = timers.filter(t => t.Id !== m[1]); res.writeHead(204); return res.end(); }
    if (p === 'LiveTv/SeriesTimers' && req.method === 'POST') { res.writeHead(204); return res.end(); }
    if (p === 'LiveTv/Channels') return json({ Items: channels.map((c, k) => Object.assign({}, c, { CurrentProgram: { Id: 'cur' + k, Name: 'Now on ' + c.Name } })) });
    if (p === 'LiveTv/Programs') {
      const items = []; const t0 = new Date(); t0.setMinutes(t0.getMinutes() < 30 ? 0 : 30, 0, 0);
      channels.forEach((c, k) => { let t = t0.getTime() - 15 * 60000 * (k % 3); let n = 0; while (t < t0.getTime() + 3.5 * 3600000) { const len = [30, 60, 90][(k + n) % 3] * 60000;
        items.push({ Id: 'pg' + k + '_' + n, IsSeries: n % 2 === 0, Name: ['Evening News', 'Nature Hour', 'Movie of the Week', 'Cartoons', 'Late Show'][(k + n) % 5], ChannelId: c.Id, StartDate: new Date(t).toISOString(), EndDate: new Date(t + len).toISOString() }); t += len; n++; } });
      return json({ Items: items });
    }
    if (p === 'DisplayPreferences/huefin-requests') { if (req.method === 'POST') { shared = JSON.parse(body || '{}'); res.writeHead(204); return res.end(); } return json(shared); }
    if (/^Items\/st1\/Images/.test(p)) { res.writeHead(404); return res.end(); }
    if ((m = /^Items\/(\w+)\/Images\/(\w+)/.exec(p))) {
      const it = byId(m[1]) || views.find(v => v.Id === m[1]) || { Name: m[1] };
      const t = m[2]; const w = t === 'Backdrop' ? 1920 : t === 'Logo' ? 600 : t === 'Thumb' ? 640 : 400; const hh = t === 'Backdrop' ? 1080 : t === 'Logo' ? 160 : t === 'Thumb' ? 360 : 600;
      const hue = hues[(it.Name || '').length % hues.length];
      res.writeHead(200, { 'Content-Type': 'image/svg+xml' });
      return res.end(t === 'Logo' ? `<svg xmlns="http://www.w3.org/2000/svg" width="600" height="160"><text x="0" y="120" font-family="sans-serif" font-size="110" font-weight="900" fill="#fff">${it.Name}</text></svg>` : svg(it.Name, w, it.Type === 'Episode' && t === 'Primary' ? 225 : hh, hue));
    }
    if (p === 'GetUtcTime' || p.startsWith('SyncPlay/')) { const r = syncPlay(p, body); if (r === null) { res.writeHead(204); return res.end(); } return json(r); }
    if (p.startsWith('Sessions') || p.startsWith('UserFavoriteItems') || p.startsWith('UserPlayedItems')) { res.writeHead(204); return res.end(); }
    if (p === '__log') return json(log);
    json({ error: 'not mocked: ' + p }, 404);
  });
}

const jellyfin = http.createServer((req, res) => {
  res.setHeader('Access-Control-Allow-Origin', '*'); res.setHeader('Access-Control-Allow-Headers', 'Authorization, Content-Type, Range'); res.setHeader('Access-Control-Allow-Methods', 'GET, POST, DELETE, OPTIONS');
  if (req.method === 'OPTIONS') { res.writeHead(204); return res.end(); }
  api(req, res);
});
jellyfin.listen(8096);
// The server's websocket, enough for Watch Together (SyncPlay): text frames only.
const sockets = [];
const wsSend = (o) => { const b = Buffer.from(JSON.stringify(o)); const head = b.length < 126 ? Buffer.from([0x81, b.length]) : Buffer.from([0x81, 126, b.length >> 8, b.length & 255]); sockets.forEach(s => { try { s.write(Buffer.concat([head, b])); } catch (e) { /* */ } }); };
jellyfin.on('upgrade', (req, sock) => {
  const accept = require('crypto').createHash('sha1').update(req.headers['sec-websocket-key'] + '258EAFA5-E914-47DA-95CA-C5AB0DC85B11').digest('base64');
  sock.write('HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ' + accept + '\r\n\r\n');
  log.push('WS open ' + req.url); sockets.push(sock);
  sock.on('data', d => { if ((d[0] & 15) === 8) { sock.end(); return; } const len = d[1] & 127, off = len === 126 ? 4 : 2, mask = d.slice(off, off + 4), body = d.slice(off + 4, off + 4 + (len === 126 ? d.readUInt16BE(2) : len)); log.push('WS in ' + Buffer.from(body.map((x, i) => x ^ mask[i % 4])).toString()); });
  sock.on('close', () => sockets.splice(sockets.indexOf(sock), 1)); sock.on('error', () => undefined);
});
const sync = { group: null, item: null, playlistItemId: 'pli1' };
const sp = (Type, Data) => wsSend({ MessageType: 'SyncPlayGroupUpdate', Data: { GroupId: 'g1', Type, Data } });
const cmd = (Command, PositionTicks, inMs) => wsSend({ MessageType: 'SyncPlayCommand', Data: { GroupId: 'g1', Command, PositionTicks, PlaylistItemId: sync.playlistItemId, When: new Date(Date.now() + (inMs || 0)).toISOString().replace('Z', '1234Z'), EmittedAt: new Date().toISOString() } });
function syncPlay(p, body) {
  const b = JSON.parse(body || '{}');
  if (p === 'GetUtcTime') { const t = new Date().toISOString().replace('Z', '1234Z'); return { RequestReceptionTime: t, ResponseTransmissionTime: t }; }
  if (p === 'SyncPlay/List') return sync.group ? [sync.group] : [{ GroupId: 'g0', GroupName: 'Bugshouse’s room', Participants: ['Bugshouse'], State: 'Paused' }];
  if (p === 'SyncPlay/New') { sync.group = { GroupId: 'g1', GroupName: b.GroupName, Participants: ['Trae'] }; setTimeout(() => sp('GroupJoined', sync.group), 100); return null; }
  if (p === 'SyncPlay/Join') { sync.group = { GroupId: b.GroupId, GroupName: 'Bugshouse’s room', Participants: ['Bugshouse', 'Trae'] }; sync.item = sync.item || 'm4';
    setTimeout(() => { sp('GroupJoined', sync.group); sp('PlayQueue', { Reason: 'NewPlaylist', Playlist: [{ ItemId: sync.item, PlaylistItemId: sync.playlistItemId }], PlayingItemIndex: 0, StartPositionTicks: 50000000, IsPlaying: false }); }, 100); return null; }
  if (p === 'SyncPlay/SetNewQueue') { sync.item = b.PlayingQueue[0]; setTimeout(() => sp('PlayQueue', { Reason: 'NewPlaylist', Playlist: [{ ItemId: sync.item, PlaylistItemId: sync.playlistItemId }], PlayingItemIndex: 0, StartPositionTicks: b.StartPositionTicks, IsPlaying: false }), 100); return null; }
  if (p === 'SyncPlay/Pause') { setTimeout(() => cmd('Pause', 80000000), 50); return null; }
  if (p === 'SyncPlay/Unpause') { setTimeout(() => cmd('Unpause', 80000000, 600), 50); return null; }
  if (p === 'SyncPlay/Seek') { setTimeout(() => cmd('Seek', b.PositionTicks), 50); return null; }
  if (p === 'SyncPlay/Leave') { sync.group = null; setTimeout(() => sp('GroupLeft', 'g1'), 50); return null; }
  return null;
}

http.createServer((req, res) => {
  const f = path.join(APP, decodeURIComponent(url.parse(req.url).pathname === '/' ? 'index.html' : url.parse(req.url).pathname));
  if (!f.startsWith(APP) || !fs.existsSync(f)) { res.writeHead(404); return res.end(); }
  const types = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.png': 'image/png', '.ttf': 'font/ttf', '.json': 'application/json' };
  res.writeHead(200, { 'Content-Type': types[path.extname(f)] || 'application/octet-stream' }); fs.createReadStream(f).pipe(res);
}).listen(8000);
// A stand-in Seerr on :5055 (the app reaches it through its webOS service, which the test stands in for).
const seerrMovies = [{ id: 101, mediaType: 'movie', title: 'Paddington in Peru', releaseDate: '2025-01-17', overview: 'A test request.', posterPath: null },
  { id: 102, mediaType: 'tv', name: 'Severance', firstAirDate: '2022-02-18', overview: 'A test show.', posterPath: null, mediaInfo: { status: 5 } },
  { id: 103, mediaType: 'movie', title: 'Wicked', releaseDate: '2024-11-22', overview: 'Already requested.', posterPath: null, mediaInfo: { status: 3 } }];
const seerrReqs = [{ id: 1, status: 1, media: { tmdbId: 103, mediaType: 'movie', status: 3 }, requestedBy: { displayName: 'Bugshouse' } }];
http.createServer((req, res) => {
  const u = url.parse(req.url, true); const p = u.pathname.replace(/^\/api\/v1\//, '');
  const json = (o, code, extra) => { res.writeHead(code || 200, Object.assign({ 'Content-Type': 'application/json' }, extra || {})); res.end(JSON.stringify(o)); };
  let body = ''; req.on('data', d => body += d); req.on('end', () => {
    log.push('SEERR ' + req.method + ' ' + p + ' cookie=' + (req.headers.cookie || '') + ' ' + body.slice(0, 100));
    const ok = /connect\.sid=(good|fresh)/.test(req.headers.cookie || '');
    if (p === 'settings/public') return json({ initialized: true, mediaServerType: 2 });
    if (p === 'auth/jellyfin') { const b = JSON.parse(body || '{}'); return b.password === 'pw' ? json({ id: 1 }, 200, { 'Set-Cookie': 'connect.sid=fresh; Path=/; HttpOnly' }) : json({}, 401); }
    if (!ok) return json({ message: 'Unauthorized' }, 403);
    if (p === 'auth/me') return json({ id: 1, displayName: 'Trae', permissions: 2 });
    if (p === 'auth/logout') return json({});
    if (p === 'discover/trending' || p === 'search') return json({ results: seerrMovies });
    if (p === 'request' && req.method === 'POST') return json({ id: 9 }, 201);
    if (p === 'request') return json({ results: seerrReqs });
    let m; if ((m = /^(movie|tv)\/(\d+)$/.exec(p))) { const it = seerrMovies.find(x => x.id === +m[2]) || {}; return json({ title: it.title || it.name, posterPath: null }); }
    if (/request\/\d+\/(approve|decline)/.test(p)) return json({});
    json({}, 404);
  });
}).listen(5055);
console.log('mock jellyfin :8096, app :8000, seerr :5055');
