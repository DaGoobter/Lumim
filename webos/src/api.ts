// Talking to Jellyfin. Same endpoints and client name as the Apple TV and Android apps, so the server shows this
// TV as "Huefin" and its own device list knows it.

interface Item {
    Id: string; Name?: string; Type?: string; CollectionType?: string; MediaType?: string;
    SeriesId?: string; SeriesName?: string; SeasonId?: string; SeasonName?: string; ParentIndexNumber?: number; IndexNumber?: number;
    ProductionYear?: number; OfficialRating?: string; CommunityRating?: number; RunTimeTicks?: number; Overview?: string;
    ImageTags?: { [k: string]: string }; BackdropImageTags?: string[]; ParentBackdropItemId?: string; ParentBackdropImageTags?: string[];
    ParentLogoItemId?: string; ParentLogoImageTag?: string; ParentThumbItemId?: string; ParentThumbImageTag?: string;
    SeriesPrimaryImageTag?: string; PrimaryImageAspectRatio?: number;
    UserData?: { PlaybackPositionTicks?: number; PlayedPercentage?: number; Played?: boolean; IsFavorite?: boolean; UnplayedItemCount?: number };
    MediaSources?: MediaSource[]; ChildCount?: number; Genres?: string[]; Studios?: { Name: string }[];
    People?: { Name: string; Role?: string; Type?: string; Id: string; PrimaryImageTag?: string }[];
    Chapters?: { StartPositionTicks: number; Name?: string }[]; Trickplay?: any; Taglines?: string[];
    PremiereDate?: string; EndDate?: string; Status?: string; AlbumArtist?: string; Artists?: string[]; AlbumId?: string;
    ChannelNumber?: string; CurrentProgram?: Item; StartDate?: string; ChannelId?: string; ChannelName?: string;
    TimerId?: string; SeriesTimerId?: string; IsSeries?: boolean; Album?: string; AlbumPrimaryImageTag?: string;
}
interface MediaStream {
    Type: string; Index: number; Codec?: string; Language?: string; Title?: string; DisplayTitle?: string; IsDefault?: boolean;
    IsForced?: boolean; IsExternal?: boolean; Channels?: number; Width?: number; Height?: number; VideoRange?: string; VideoRangeType?: string;
    Profile?: string; BitRate?: number; DeliveryUrl?: string; DeliveryMethod?: string; IsTextSubtitleStream?: boolean; ChannelLayout?: string;
    DvProfile?: number; AverageFrameRate?: number; RealFrameRate?: number;
}
interface MediaSource {
    Id: string; Name?: string; Container?: string; Size?: number; Bitrate?: number; RunTimeTicks?: number; Path?: string;
    MediaStreams?: MediaStream[]; SupportsDirectPlay?: boolean; SupportsDirectStream?: boolean; SupportsTranscoding?: boolean;
    TranscodingUrl?: string; TranscodingSubProtocol?: string; TranscodeReasons?: string[]; DefaultAudioStreamIndex?: number;
    DefaultSubtitleStreamIndex?: number; ETag?: string; LiveStreamId?: string;
}
interface Session { key: string; server: string; serverName: string; userId: string; userName: string; token: string; imageTag?: string; }

const CLIENT = 'Huefin';
const VERSION = '0.4.0';
const LIST_FIELDS = 'PrimaryImageAspectRatio,Overview,MediaSources,ProductionYear,OfficialRating,CommunityRating,ChildCount,Genres';

function deviceId(): string {
    let id = Store.get<string>('deviceId', '');
    if (!id) { id = uuid(); Store.set('deviceId', id); }
    return id;
}

/** "http://192.168.1.20:8096" from whatever was typed ("192.168.1.20", "jelly.example.com", with or without the port). */
function normalizeServer(input: string): string[] {
    let s = input.trim().replace(/\/+$/, '');
    if (!s) return [];
    if (/^https?:\/\//i.test(s)) return [s];
    const hasPort = /:\d+$/.test(s.replace(/^\[.*\]/, ''));
    const local = /^(\d+\.){3}\d+(:\d+)?$/.test(s) || /\.local(:\d+)?$/.test(s) || s.indexOf('.') < 0;
    if (local) return hasPort ? ['http://' + s] : ['http://' + s + ':8096', 'http://' + s];
    return hasPort ? ['https://' + s, 'http://' + s] : ['https://' + s, 'http://' + s + ':8096', 'http://' + s];
}

class Client {
    server: string; token: string | null; userId: string | null;
    constructor(server: string, token?: string, userId?: string) { this.server = server; this.token = token || null; this.userId = userId || null; }

    static forSession(s: Session): Client { return new Client(s.server, s.token, s.userId); }

    auth(): string {
        let a = 'MediaBrowser Client="' + CLIENT + '", Device="' + Device.name().replace(/["',]/g, '') + '", DeviceId="' + deviceId() + '", Version="' + VERSION + '"';
        if (this.token) a += ', Token="' + this.token + '"';
        return a;
    }

    url(path: string, query?: { [k: string]: any }): string {
        let u = this.server + '/' + path.replace(/^\//, '');
        const parts: string[] = [];
        if (query) for (const k in query) { const v = query[k]; if (v !== undefined && v !== null && v !== '') parts.push(encodeURIComponent(k) + '=' + encodeURIComponent(String(v))); }
        if (parts.length) u += (u.indexOf('?') >= 0 ? '&' : '?') + parts.join('&');
        return u;
    }

    get(path: string, query?: { [k: string]: any }): Promise<any> { return http('GET', this.url(path, query), { Authorization: this.auth(), Accept: 'application/json' }); }
    send(path: string, body?: any, method?: string, query?: { [k: string]: any }): Promise<any> {
        return http(method || 'POST', this.url(path, query), { Authorization: this.auth(), Accept: 'application/json' }, body === undefined ? '' : body);
    }

    // ---- Signing in ----
    publicInfo(): Promise<any> { return this.get('System/Info/Public'); }
    login(user: string, pw: string): Promise<any> { return this.send('Users/AuthenticateByName', { Username: user, Pw: pw }); }
    quickConnectStart(): Promise<{ Code: string; Secret: string }> { return this.send('QuickConnect/Initiate'); }
    quickConnectState(secret: string): Promise<{ Authenticated: boolean }> { return this.get('QuickConnect/Connect', { secret }); }
    quickConnectFinish(secret: string): Promise<any> { return this.send('Users/AuthenticateWithQuickConnect', { Secret: secret }); }
    logout(): Promise<any> { return this.send('Sessions/Logout').catch(() => null); }
    me(): Promise<any> { return this.get('Users/Me'); }

    // ---- Browsing ----
    views(): Promise<Item[]> { return this.get('UserViews', { userId: this.userId }).then(r => r.Items || []); }
    resume(): Promise<Item[]> {
        return this.get('UserItems/Resume', { userId: this.userId, limit: 20, mediaTypes: 'Video', fields: LIST_FIELDS, enableImageTypes: 'Primary,Backdrop,Thumb,Logo' })
            .then(r => r.Items || []);
    }
    nextUp(seriesId?: string): Promise<Item[]> {
        return this.get('Shows/NextUp', { userId: this.userId, limit: 20, seriesId, fields: LIST_FIELDS, enableResumable: false }).then(r => r.Items || []);
    }
    latest(parentId: string): Promise<Item[]> { return this.get('Items/Latest', { userId: this.userId, parentId, limit: 24, fields: LIST_FIELDS }); }
    items(q: { [k: string]: any }): Promise<{ Items: Item[]; TotalRecordCount: number }> {
        const query = Object.assign({ userId: this.userId, fields: LIST_FIELDS, enableImageTypes: 'Primary,Backdrop,Thumb,Logo' }, q);
        return this.get('Items', query).then(r => ({ Items: r.Items || [], TotalRecordCount: r.TotalRecordCount || 0 }));
    }
    item(id: string): Promise<Item> {
        return this.get('Users/' + this.userId + '/Items/' + id, { fields: LIST_FIELDS + ',People,Studios,Taglines,Chapters,Trickplay,MediaStreams' });
    }
    favorites(): Promise<Item[]> {
        return this.items({ filters: 'IsFavorite', includeItemTypes: 'Movie,Series', recursive: true, sortBy: 'DateCreated', sortOrder: 'Descending', limit: 40 }).then(r => r.Items);
    }
    similar(id: string): Promise<Item[]> { return this.get('Items/' + id + '/Similar', { userId: this.userId, limit: 16, fields: LIST_FIELDS }).then(r => r.Items || []); }
    seasons(seriesId: string): Promise<Item[]> {
        return this.get('Shows/' + seriesId + '/Seasons', { userId: this.userId, fields: 'PrimaryImageAspectRatio', enableUserData: true }).then(r => r.Items || []);
    }
    episodes(seriesId: string, seasonId?: string): Promise<Item[]> {
        return this.get('Shows/' + seriesId + '/Episodes', { userId: this.userId, seasonId, fields: LIST_FIELDS, enableUserData: true }).then(r => r.Items || []);
    }
    episodeAfter(ep: Item): Promise<Item | null> {
        if (!ep.SeriesId) return Promise.resolve(null);
        return this.get('Shows/' + ep.SeriesId + '/Episodes', { userId: this.userId, startItemId: ep.Id, limit: 2, fields: LIST_FIELDS, enableUserData: true })
            .then(r => (r.Items || []).find((i: Item) => i.Id !== ep.Id) || null).catch(() => null);
    }
    /** Where to start a show: the next unwatched episode, or the first one. */
    firstEpisode(seriesId: string): Promise<Item | null> {
        return this.nextUp(seriesId).then(n => n[0] || this.episodes(seriesId).then(e => e[0] || null)).catch(() => null);
    }
    search(term: string): Promise<Item[]> {
        return this.items({ searchTerm: term, recursive: true, includeItemTypes: 'Movie,Series,Episode,BoxSet,MusicArtist,MusicAlbum,Audio,TvChannel,Playlist', limit: 120 })
            .then(r => r.Items);
    }
    setFavorite(id: string, on: boolean): Promise<any> { return this.send('UserFavoriteItems/' + id, undefined, on ? 'POST' : 'DELETE', { userId: this.userId }); }
    setPlayed(id: string, on: boolean): Promise<any> { return this.send('UserPlayedItems/' + id, undefined, on ? 'POST' : 'DELETE', { userId: this.userId }); }
    /** Your playlists (and ones shared with you), newest first. */
    playlists(): Promise<Item[]> {
        return this.items({ includeItemTypes: 'Playlist', recursive: true, sortBy: 'DateCreated,SortName', sortOrder: 'Descending', limit: 100 }).then(r => r.Items);
    }
    /** A playlist's contents in the playlist's own order. */
    playlistItems(id: string): Promise<Item[]> {
        return this.get('Playlists/' + id + '/Items', { userId: this.userId, fields: LIST_FIELDS, enableImageTypes: 'Primary,Backdrop,Thumb', enableUserData: true }).then(r => (r && r.Items) || []);
    }
    segments(id: string): Promise<{ Type: string; StartTicks: number; EndTicks: number }[]> {
        return this.get('MediaSegments/' + id).then(r => r.Items || []).catch(() => []);
    }

    // ---- Playing ----
    playbackInfo(id: string, body: any): Promise<{ MediaSources: MediaSource[]; PlaySessionId: string }> {
        return this.send('Items/' + id + '/PlaybackInfo', body, 'POST', { userId: this.userId });
    }
    report(what: 'start' | 'progress' | 'stop', body: any): Promise<any> {
        const path = what === 'start' ? 'Sessions/Playing' : what === 'progress' ? 'Sessions/Playing/Progress' : 'Sessions/Playing/Stopped';
        return this.send(path, body).catch(() => null);
    }
    /** Tells the server to stop converting for this playback (otherwise it keeps going for a while after we leave). */
    stopEncoding(playSessionId: string): Promise<any> {
        return this.send('Videos/ActiveEncodings', undefined, 'DELETE', { deviceId: deviceId(), playSessionId }).catch(() => null);
    }
    /** Releases a Live TV tuner/stream the server opened for us. */
    closeLiveStream(liveStreamId: string): Promise<any> {
        return this.send('LiveTv/LiveStreams/Close', undefined, 'POST', { liveStreamId }).catch(() => null);
    }
    /** A text report into the server's log folder (Dashboard → Logs, "upload_Huefin_<version>_….log"), like the other Huefin apps. */
    clientLog(text: string): Promise<any> {
        return http('POST', this.url('ClientLog/Document'), { Authorization: this.auth(), 'Content-Type': 'text/plain' }, text);
    }
    capabilities(): Promise<any> {
        return this.send('Sessions/Capabilities/Full', {
            PlayableMediaTypes: ['Video', 'Audio'], SupportsMediaControl: true, SupportsPersistentIdentifier: true,
            SupportedCommands: ['DisplayMessage', 'SetAudioStreamIndex', 'SetSubtitleStreamIndex', 'Play', 'Playstate', 'DisplayContent', 'GoHome', 'Back'],
        }).catch(() => null);
    }

    // ---- Pictures ----
    image(id: string, type: string, tag: string | undefined, maxWidth: number, index?: number): string | null {
        if (!tag) return null;
        return this.url('Items/' + id + '/Images/' + type + (index !== undefined ? '/' + index : ''), { maxWidth, tag, quality: 90 });
    }
    poster(i: Item, w: number): string | null {
        if (i.ImageTags && i.ImageTags.Primary) return this.image(i.Id, 'Primary', i.ImageTags.Primary, w);
        if (i.SeriesId && i.SeriesPrimaryImageTag) return this.image(i.SeriesId, 'Primary', i.SeriesPrimaryImageTag, w);
        return null;
    }
    /** A wide picture for a card: the episode's own still, else the show's thumb or backdrop. */
    thumb(i: Item, w: number): string | null {
        if (i.Type === 'Episode' && i.ImageTags && i.ImageTags.Primary) return this.image(i.Id, 'Primary', i.ImageTags.Primary, w);
        if (i.ImageTags && i.ImageTags.Thumb) return this.image(i.Id, 'Thumb', i.ImageTags.Thumb, w);
        if (i.ParentThumbItemId && i.ParentThumbImageTag) return this.image(i.ParentThumbItemId, 'Thumb', i.ParentThumbImageTag, w);
        return this.backdrop(i, w) || this.poster(i, w);
    }
    backdrop(i: Item, w: number): string | null {
        if (i.BackdropImageTags && i.BackdropImageTags.length) return this.image(i.Id, 'Backdrop', i.BackdropImageTags[0], w, 0);
        if (i.ParentBackdropItemId && i.ParentBackdropImageTags && i.ParentBackdropImageTags.length)
            return this.image(i.ParentBackdropItemId, 'Backdrop', i.ParentBackdropImageTags[0], w, 0);
        return null;
    }
    logo(i: Item): string | null {
        if (i.ImageTags && i.ImageTags.Logo) return this.image(i.Id, 'Logo', i.ImageTags.Logo, 700);
        if (i.ParentLogoItemId && i.ParentLogoImageTag) return this.image(i.ParentLogoItemId, 'Logo', i.ParentLogoImageTag, 700);
        return null;
    }
    userImage(userId: string, tag?: string): string | null { return tag ? this.url('Users/' + userId + '/Images/Primary', { tag, maxWidth: 300 }) : null; }
}

// ---- Item helpers ----

function itemTitle(i: Item): string { return i.Type === 'Episode' && i.SeriesName ? i.SeriesName : (i.Name || ''); }
function episodeLabel(i: Item): string | null {
    if (i.Type !== 'Episode') return null;
    const se = (i.ParentIndexNumber !== undefined ? 'S' + i.ParentIndexNumber : '') + (i.IndexNumber !== undefined ? ':E' + i.IndexNumber : '');
    return (se ? se + '  ' : '') + (i.Name || '');
}
function progressOf(i: Item): number { return i.UserData && i.UserData.PlayedPercentage ? i.UserData.PlayedPercentage / 100 : 0; }
function resumeTicks(i: Item): number { return (i.UserData && i.UserData.PlaybackPositionTicks) || 0; }
function isPlayable(i: Item): boolean { return ['Movie', 'Episode', 'Video', 'MusicVideo', 'Trailer', 'TvChannel', 'Audio', 'Recording'].includes(i.Type || ''); }
function isFolderish(i: Item): boolean { return ['CollectionFolder', 'UserView', 'Folder', 'BoxSet', 'Playlist', 'Season'].includes(i.Type || ''); }

/** "4K · Dolby Vision · Atmos" badges for the details screen, from the first version of the file. */
function badges(i: Item): { text: string; cls: string }[] {
    const src = i.MediaSources && i.MediaSources[0];
    const out: { text: string; cls: string }[] = [];
    if (!src || !src.MediaStreams) return out;
    const v = src.MediaStreams.find(s => s.Type === 'Video');
    const audio = src.MediaStreams.filter(s => s.Type === 'Audio');
    if (v) {
        if ((v.Width || 0) >= 3800) out.push({ text: '4K', cls: '' }); else if ((v.Width || 0) >= 1900) out.push({ text: 'HD', cls: '' });
        const r = v.VideoRangeType || '';
        if (r.indexOf('DOVI') === 0) out.push({ text: 'Dolby Vision', cls: 'dv' });
        else if (r === 'HDR10Plus') out.push({ text: 'HDR10+', cls: 'hdr' });
        else if (r === 'HDR10') out.push({ text: 'HDR10', cls: 'hdr' });
        else if (r === 'HLG') out.push({ text: 'HLG', cls: 'hdr' });
    }
    const a = audio[0];
    if (a) {
        const t = ((a.DisplayTitle || '') + ' ' + (a.Profile || '')).toLowerCase();
        if (t.indexOf('atmos') >= 0) out.push({ text: 'Atmos', cls: '' });
        else if (a.Channels && a.Channels >= 6) out.push({ text: (a.Channels === 8 ? '7.1' : '5.1'), cls: '' });
    }
    if (audio.length > 1) out.push({ text: audio.length + ' audio', cls: '' });
    return out;
}
