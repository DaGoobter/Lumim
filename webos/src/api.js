"use strict";
const CLIENT = 'Huefin';
const VERSION = '0.4.0';
const LIST_FIELDS = 'PrimaryImageAspectRatio,Overview,MediaSources,ProductionYear,OfficialRating,CommunityRating,ChildCount,Genres';
function deviceId() {
    let id = Store.get('deviceId', '');
    if (!id) {
        id = uuid();
        Store.set('deviceId', id);
    }
    return id;
}
function normalizeServer(input) {
    let s = input.trim().replace(/\/+$/, '');
    if (!s)
        return [];
    if (/^https?:\/\//i.test(s))
        return [s];
    const hasPort = /:\d+$/.test(s.replace(/^\[.*\]/, ''));
    const local = /^(\d+\.){3}\d+(:\d+)?$/.test(s) || /\.local(:\d+)?$/.test(s) || s.indexOf('.') < 0;
    if (local)
        return hasPort ? ['http://' + s] : ['http://' + s + ':8096', 'http://' + s];
    return hasPort ? ['https://' + s, 'http://' + s] : ['https://' + s, 'http://' + s + ':8096', 'http://' + s];
}
class Client {
    constructor(server, token, userId) { this.server = server; this.token = token || null; this.userId = userId || null; }
    static forSession(s) { return new Client(s.server, s.token, s.userId); }
    auth() {
        let a = 'MediaBrowser Client="' + CLIENT + '", Device="' + Device.name().replace(/["',]/g, '') + '", DeviceId="' + deviceId() + '", Version="' + VERSION + '"';
        if (this.token)
            a += ', Token="' + this.token + '"';
        return a;
    }
    url(path, query) {
        let u = this.server + '/' + path.replace(/^\//, '');
        const parts = [];
        if (query)
            for (const k in query) {
                const v = query[k];
                if (v !== undefined && v !== null && v !== '')
                    parts.push(encodeURIComponent(k) + '=' + encodeURIComponent(String(v)));
            }
        if (parts.length)
            u += (u.indexOf('?') >= 0 ? '&' : '?') + parts.join('&');
        return u;
    }
    get(path, query) { return http('GET', this.url(path, query), { Authorization: this.auth(), Accept: 'application/json' }); }
    send(path, body, method, query) {
        return http(method || 'POST', this.url(path, query), { Authorization: this.auth(), Accept: 'application/json' }, body === undefined ? '' : body);
    }
    publicInfo() { return this.get('System/Info/Public'); }
    login(user, pw) { return this.send('Users/AuthenticateByName', { Username: user, Pw: pw }); }
    quickConnectStart() { return this.send('QuickConnect/Initiate'); }
    quickConnectState(secret) { return this.get('QuickConnect/Connect', { secret }); }
    quickConnectFinish(secret) { return this.send('Users/AuthenticateWithQuickConnect', { Secret: secret }); }
    logout() { return this.send('Sessions/Logout').catch(() => null); }
    me() { return this.get('Users/Me'); }
    views() { return this.get('UserViews', { userId: this.userId }).then(r => r.Items || []); }
    resume() {
        return this.get('UserItems/Resume', { userId: this.userId, limit: 20, mediaTypes: 'Video', fields: LIST_FIELDS, enableImageTypes: 'Primary,Backdrop,Thumb,Logo' })
            .then(r => r.Items || []);
    }
    nextUp(seriesId) {
        return this.get('Shows/NextUp', { userId: this.userId, limit: 20, seriesId, fields: LIST_FIELDS, enableResumable: false }).then(r => r.Items || []);
    }
    latest(parentId) { return this.get('Items/Latest', { userId: this.userId, parentId, limit: 24, fields: LIST_FIELDS }); }
    items(q) {
        const query = Object.assign({ userId: this.userId, fields: LIST_FIELDS, enableImageTypes: 'Primary,Backdrop,Thumb,Logo' }, q);
        return this.get('Items', query).then(r => ({ Items: r.Items || [], TotalRecordCount: r.TotalRecordCount || 0 }));
    }
    item(id) {
        return this.get('Users/' + this.userId + '/Items/' + id, { fields: LIST_FIELDS + ',People,Studios,Taglines,Chapters,Trickplay,MediaStreams' });
    }
    favorites() {
        return this.items({ filters: 'IsFavorite', includeItemTypes: 'Movie,Series', recursive: true, sortBy: 'DateCreated', sortOrder: 'Descending', limit: 40 }).then(r => r.Items);
    }
    similar(id) { return this.get('Items/' + id + '/Similar', { userId: this.userId, limit: 16, fields: LIST_FIELDS }).then(r => r.Items || []); }
    seasons(seriesId) {
        return this.get('Shows/' + seriesId + '/Seasons', { userId: this.userId, fields: 'PrimaryImageAspectRatio', enableUserData: true }).then(r => r.Items || []);
    }
    episodes(seriesId, seasonId) {
        return this.get('Shows/' + seriesId + '/Episodes', { userId: this.userId, seasonId, fields: LIST_FIELDS, enableUserData: true }).then(r => r.Items || []);
    }
    episodeAfter(ep) {
        if (!ep.SeriesId)
            return Promise.resolve(null);
        return this.get('Shows/' + ep.SeriesId + '/Episodes', { userId: this.userId, startItemId: ep.Id, limit: 2, fields: LIST_FIELDS, enableUserData: true })
            .then(r => (r.Items || []).find((i) => i.Id !== ep.Id) || null).catch(() => null);
    }
    firstEpisode(seriesId) {
        return this.nextUp(seriesId).then(n => n[0] || this.episodes(seriesId).then(e => e[0] || null)).catch(() => null);
    }
    search(term) {
        return this.items({ searchTerm: term, recursive: true, includeItemTypes: 'Movie,Series,Episode,BoxSet,MusicArtist,MusicAlbum,Audio,TvChannel,Playlist', limit: 120 })
            .then(r => r.Items);
    }
    setFavorite(id, on) { return this.send('UserFavoriteItems/' + id, undefined, on ? 'POST' : 'DELETE', { userId: this.userId }); }
    setPlayed(id, on) { return this.send('UserPlayedItems/' + id, undefined, on ? 'POST' : 'DELETE', { userId: this.userId }); }
    playlists() {
        return this.items({ includeItemTypes: 'Playlist', recursive: true, sortBy: 'DateCreated,SortName', sortOrder: 'Descending', limit: 100 }).then(r => r.Items);
    }
    playlistItems(id) {
        return this.get('Playlists/' + id + '/Items', { userId: this.userId, fields: LIST_FIELDS, enableImageTypes: 'Primary,Backdrop,Thumb', enableUserData: true }).then(r => (r && r.Items) || []);
    }
    segments(id) {
        return this.get('MediaSegments/' + id).then(r => r.Items || []).catch(() => []);
    }
    playbackInfo(id, body) {
        return this.send('Items/' + id + '/PlaybackInfo', body, 'POST', { userId: this.userId });
    }
    report(what, body) {
        const path = what === 'start' ? 'Sessions/Playing' : what === 'progress' ? 'Sessions/Playing/Progress' : 'Sessions/Playing/Stopped';
        return this.send(path, body).catch(() => null);
    }
    stopEncoding(playSessionId) {
        return this.send('Videos/ActiveEncodings', undefined, 'DELETE', { deviceId: deviceId(), playSessionId }).catch(() => null);
    }
    closeLiveStream(liveStreamId) {
        return this.send('LiveTv/LiveStreams/Close', undefined, 'POST', { liveStreamId }).catch(() => null);
    }
    capabilities() {
        return this.send('Sessions/Capabilities/Full', {
            PlayableMediaTypes: ['Video', 'Audio'], SupportsMediaControl: true, SupportsPersistentIdentifier: true,
            SupportedCommands: ['DisplayMessage', 'SetAudioStreamIndex', 'SetSubtitleStreamIndex', 'Play', 'Playstate', 'DisplayContent', 'GoHome', 'Back'],
        }).catch(() => null);
    }
    image(id, type, tag, maxWidth, index) {
        if (!tag)
            return null;
        return this.url('Items/' + id + '/Images/' + type + (index !== undefined ? '/' + index : ''), { maxWidth, tag, quality: 90 });
    }
    poster(i, w) {
        if (i.ImageTags && i.ImageTags.Primary)
            return this.image(i.Id, 'Primary', i.ImageTags.Primary, w);
        if (i.SeriesId && i.SeriesPrimaryImageTag)
            return this.image(i.SeriesId, 'Primary', i.SeriesPrimaryImageTag, w);
        return null;
    }
    thumb(i, w) {
        if (i.Type === 'Episode' && i.ImageTags && i.ImageTags.Primary)
            return this.image(i.Id, 'Primary', i.ImageTags.Primary, w);
        if (i.ImageTags && i.ImageTags.Thumb)
            return this.image(i.Id, 'Thumb', i.ImageTags.Thumb, w);
        if (i.ParentThumbItemId && i.ParentThumbImageTag)
            return this.image(i.ParentThumbItemId, 'Thumb', i.ParentThumbImageTag, w);
        return this.backdrop(i, w) || this.poster(i, w);
    }
    backdrop(i, w) {
        if (i.BackdropImageTags && i.BackdropImageTags.length)
            return this.image(i.Id, 'Backdrop', i.BackdropImageTags[0], w, 0);
        if (i.ParentBackdropItemId && i.ParentBackdropImageTags && i.ParentBackdropImageTags.length)
            return this.image(i.ParentBackdropItemId, 'Backdrop', i.ParentBackdropImageTags[0], w, 0);
        return null;
    }
    logo(i) {
        if (i.ImageTags && i.ImageTags.Logo)
            return this.image(i.Id, 'Logo', i.ImageTags.Logo, 700);
        if (i.ParentLogoItemId && i.ParentLogoImageTag)
            return this.image(i.ParentLogoItemId, 'Logo', i.ParentLogoImageTag, 700);
        return null;
    }
    userImage(userId, tag) { return tag ? this.url('Users/' + userId + '/Images/Primary', { tag, maxWidth: 300 }) : null; }
}
function itemTitle(i) { return i.Type === 'Episode' && i.SeriesName ? i.SeriesName : (i.Name || ''); }
function episodeLabel(i) {
    if (i.Type !== 'Episode')
        return null;
    const se = (i.ParentIndexNumber !== undefined ? 'S' + i.ParentIndexNumber : '') + (i.IndexNumber !== undefined ? ':E' + i.IndexNumber : '');
    return (se ? se + '  ' : '') + (i.Name || '');
}
function progressOf(i) { return i.UserData && i.UserData.PlayedPercentage ? i.UserData.PlayedPercentage / 100 : 0; }
function resumeTicks(i) { return (i.UserData && i.UserData.PlaybackPositionTicks) || 0; }
function isPlayable(i) { return ['Movie', 'Episode', 'Video', 'MusicVideo', 'Trailer', 'TvChannel', 'Audio', 'Recording'].includes(i.Type || ''); }
function isFolderish(i) { return ['CollectionFolder', 'UserView', 'Folder', 'BoxSet', 'Playlist', 'Season'].includes(i.Type || ''); }
function badges(i) {
    const src = i.MediaSources && i.MediaSources[0];
    const out = [];
    if (!src || !src.MediaStreams)
        return out;
    const v = src.MediaStreams.find(s => s.Type === 'Video');
    const audio = src.MediaStreams.filter(s => s.Type === 'Audio');
    if (v) {
        if ((v.Width || 0) >= 3800)
            out.push({ text: '4K', cls: '' });
        else if ((v.Width || 0) >= 1900)
            out.push({ text: 'HD', cls: '' });
        const r = v.VideoRangeType || '';
        if (r.indexOf('DOVI') === 0)
            out.push({ text: 'Dolby Vision', cls: 'dv' });
        else if (r === 'HDR10Plus')
            out.push({ text: 'HDR10+', cls: 'hdr' });
        else if (r === 'HDR10')
            out.push({ text: 'HDR10', cls: 'hdr' });
        else if (r === 'HLG')
            out.push({ text: 'HLG', cls: 'hdr' });
    }
    const a = audio[0];
    if (a) {
        const t = ((a.DisplayTitle || '') + ' ' + (a.Profile || '')).toLowerCase();
        if (t.indexOf('atmos') >= 0)
            out.push({ text: 'Atmos', cls: '' });
        else if (a.Channels && a.Channels >= 6)
            out.push({ text: (a.Channels === 8 ? '7.1' : '5.1'), cls: '' });
    }
    if (audio.length > 1)
        out.push({ text: audio.length + ' audio', cls: '' });
    return out;
}
