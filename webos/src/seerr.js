"use strict";
function serviceFetch(url, method, headers, body) {
    const w = window;
    if (w.PalmServiceBridge) {
        return new Promise(resolve => {
            const bridge = new w.PalmServiceBridge();
            const keep = serviceFetch;
            keep._live = keep._live || [];
            keep._live.push(bridge);
            const done = (r) => { const k = keep._live.indexOf(bridge); if (k >= 0)
                keep._live.splice(k, 1); resolve(r); };
            bridge.onservicecallback = (msg) => {
                let r = {};
                try {
                    r = JSON.parse(msg);
                }
                catch (e) { }
                if (r.returnValue === false)
                    done({ status: 0, body: '', error: r.errorText || 'The TV refused the request.' });
                else
                    done({ status: r.status || 0, body: r.body || '', cookie: r.cookie, error: r.error });
            };
            bridge.call('luna://com.huefin.app.service/fetch', JSON.stringify({ url, method, headers, body }));
        });
    }
    return new Promise(resolve => {
        const x = new XMLHttpRequest();
        x.open(method, url, true);
        x.timeout = 15000;
        for (const k in headers)
            if (k.toLowerCase() !== 'cookie')
                x.setRequestHeader(k, headers[k]);
        if (body !== undefined)
            x.setRequestHeader('Content-Type', 'application/json');
        x.onload = () => resolve({ status: x.status, body: x.responseText || '' });
        x.onerror = () => resolve({ status: 0, body: '', error: 'network error' });
        x.ontimeout = () => resolve({ status: 0, body: '', error: 'timeout' });
        x.send(body === undefined ? null : JSON.stringify(body));
    });
}
const Seerr = (() => {
    const PREFS = 'huefin-requests';
    let base = null;
    let cookie = null;
    let forUser = '';
    let signedIn = false;
    let canManage = false;
    let userName = '';
    let status = '';
    function storeKey() { return 'seerr.' + (session ? session.key : ''); }
    function call(method, path, body) {
        if (!base)
            return Promise.reject(new Error('No requests address yet.'));
        const headers = { Accept: 'application/json' };
        if (cookie)
            headers.Cookie = cookie;
        return serviceFetch(base + '/api/v1/' + path, method, headers, body).then(r => {
            if (r.cookie) {
                cookie = r.cookie;
                Store.set(storeKey(), { base, cookie });
            }
            if (!r.status)
                throw new HttpError(0, r.error === 'timeout' ? 'The requests server took too long to answer.' : "Couldn't reach the requests server" + (r.error ? ' (' + r.error + ').' : '.'));
            if (r.status < 200 || r.status >= 300)
                throw new HttpError(r.status, r.status === 401 || r.status === 403 ? 'Wrong username or password.' : 'The requests server answered ' + r.status + '.');
            if (!r.body)
                return null;
            try {
                return JSON.parse(r.body);
            }
            catch (e) {
                return null;
            }
        });
    }
    function loadShared() {
        return api.get('DisplayPreferences/' + PREFS, { userId: api.userId, client: 'huefin' }).then(obj => {
            const p = (obj && obj.CustomPrefs) || {};
            if (!p.seerrAddress) {
                status = 'None of your other devices has connected to requests yet.';
                return null;
            }
            return { address: String(p.seerrAddress).replace(/\/+$/, ''), cookie: p.seerrSession ? String(p.seerrSession) : null };
        }).catch(() => { status = "Couldn't check your other devices."; return null; });
    }
    function saveShared() {
        if (!base)
            return Promise.resolve();
        return api.get('DisplayPreferences/' + PREFS, { userId: api.userId, client: 'huefin' }).catch(() => ({})).then((obj) => {
            obj = obj || {};
            const p = obj.CustomPrefs || {};
            p.seerrAddress = base;
            p.seerrSession = cookie || '';
            obj.CustomPrefs = p;
            obj.Id = PREFS;
            obj.Client = 'huefin';
            const defaults = { SortBy: 'SortName', SortOrder: 'Ascending', ScrollDirection: 'Horizontal', RememberIndexing: false, RememberSorting: false, ShowBackdrop: true, ShowSidebar: false, PrimaryImageHeight: 0, PrimaryImageWidth: 0 };
            for (const k in defaults)
                if (obj[k] === undefined)
                    obj[k] = defaults[k];
            return api.send('DisplayPreferences/' + PREFS, obj, 'POST', { userId: api.userId, client: 'huefin' }).then(() => undefined);
        }).catch(() => undefined);
    }
    function isSeerr(url) {
        return serviceFetch(url + '/api/v1/settings/public', 'GET', { Accept: 'application/json' }).then(r => {
            if (r.status !== 200)
                return false;
            try {
                const o = JSON.parse(r.body);
                return o.initialized === true && o.mediaServerType === 2;
            }
            catch (e) {
                return false;
            }
        });
    }
    function discover() {
        const m = /^https?:\/\/([^/:]+)/i.exec(api.server);
        const host = m ? m[1] : '';
        if (!host)
            return Promise.resolve(null);
        const tries = ['http://' + host + ':5055'];
        if (host.indexOf('.') > 0 && !/^\d+(\.\d+){3}$/.test(host)) {
            const parts = host.split('.');
            const root = parts.length > 2 && parts[0] !== 'www' ? parts.slice(1).join('.') : host;
            ['requests.' + host, 'requests.' + root, 'seerr.' + root, 'jellyseerr.' + root, 'request.' + root].forEach(x => { if (tries.indexOf('https://' + x) < 0)
                tries.push('https://' + x); });
        }
        let i = 0;
        const next = () => i >= tries.length ? Promise.resolve(null) : isSeerr(tries[i]).then(ok => ok ? tries[i] : (i++, next()));
        return next();
    }
    function refreshMe() {
        return call('GET', 'auth/me').then(o => {
            signedIn = !!(o && o.id !== undefined);
            if (signedIn) {
                userName = o.displayName || o.jellyfinUsername || '';
                const perms = o.permissions || 0;
                canManage = (perms & 2) !== 0 || (perms & 16) !== 0;
            }
            return signedIn;
        }).catch(() => { signedIn = false; return false; });
    }
    function activate() {
        const who = session ? session.key : '';
        if (who === forUser && signedIn)
            return Promise.resolve(true);
        forUser = who;
        signedIn = false;
        base = null;
        cookie = null;
        status = '';
        const saved = Store.get(storeKey(), null);
        const tryLocal = saved && saved.base ? (base = saved.base, cookie = saved.cookie, refreshMe()) : Promise.resolve(false);
        return tryLocal.then(ok => {
            if (ok)
                return true;
            return loadShared().then(shared => {
                if (!shared)
                    return false;
                base = shared.address;
                cookie = shared.cookie;
                return refreshMe().then(ok2 => {
                    if (ok2) {
                        Store.set(storeKey(), { base, cookie });
                        status = 'Connected using the sign-in from your other devices.';
                    }
                    else
                        status = 'Your other devices’ sign-in has expired. Sign in once here and they’ll pick it up too.';
                    return ok2;
                });
            });
        }).then(ok => {
            if (ok || base)
                return ok;
            return discover().then(found => { if (found)
                base = found; return false; });
        });
    }
    function signIn(address, user, password) {
        let raw = address.trim().replace(/\/+$/, '');
        if (!raw)
            return Promise.reject(new Error('Type the requests address first.'));
        if (!/^https?:\/\//i.test(raw))
            raw = (/^(\d+\.){3}\d+(:\d+)?$/.test(raw) || raw.indexOf(':') > 0 ? 'http://' : 'https://') + raw;
        base = raw;
        cookie = null;
        return call('POST', 'auth/jellyfin', { username: user, password }).then(() => refreshMe()).then(ok => {
            if (!ok)
                throw new Error('Signed in, but the requests server didn’t keep the sign-in. Try again.');
            Store.set(storeKey(), { base, cookie });
            return saveShared();
        });
    }
    function signOut() {
        return call('POST', 'auth/logout').catch(() => null).then(() => {
            cookie = null;
            signedIn = false;
            Store.set(storeKey(), undefined);
            return saveShared();
        });
    }
    function parse(list) {
        return (list || []).filter(r => r && (r.mediaType === 'movie' || r.mediaType === 'tv')).map(r => {
            const date = r.releaseDate || r.firstAirDate;
            return { id: r.id, mediaType: r.mediaType, title: r.title || r.name || 'Untitled', year: date ? date.substring(0, 4) : undefined,
                overview: r.overview, posterPath: r.posterPath, status: r.mediaInfo ? r.mediaInfo.status : undefined };
        });
    }
    return {
        activate, signIn, signOut, discover,
        state: () => ({ base, signedIn, canManage, userName, status }),
        trending: () => call('GET', 'discover/trending?page=1').then(o => parse(o && o.results)),
        search: (q) => call('GET', 'search?query=' + encodeURIComponent(q) + '&page=1').then(o => parse(o && o.results)),
        request: (r) => call('POST', 'request', r.mediaType === 'tv' ? { mediaType: 'tv', mediaId: r.id, seasons: 'all' } : { mediaType: 'movie', mediaId: r.id }),
        requests: () => call('GET', 'request?take=40&skip=0&sort=added&filter=all').then(o => ((o && o.results) || []).filter((r) => r && r.media && r.media.tmdbId).map((r) => ({
            id: r.id, status: r.status || 1, mediaType: r.media.mediaType || 'movie', tmdbId: r.media.tmdbId,
            requestedBy: (r.requestedBy && (r.requestedBy.displayName || r.requestedBy.jellyfinUsername)) || '', mediaStatus: r.media.status,
        }))),
        details: (r) => call('GET', (r.mediaType === 'tv' ? 'tv/' : 'movie/') + r.tmdbId).then(o => { r.title = o && (o.title || o.name); r.posterPath = o && o.posterPath; return r; }).catch(() => r),
        approve: (id) => call('POST', 'request/' + id + '/approve'),
        decline: (id) => call('POST', 'request/' + id + '/decline'),
    };
})();
function seerrStatus(s) {
    switch (s) {
        case 5: return 'On your server';
        case 4: return 'Partly on your server';
        case 3: return 'Requested · on its way';
        case 2: return 'Requested · waiting for approval';
        default: return '';
    }
}
function tmdbPoster(path, w) { return path ? 'https://image.tmdb.org/t/p/w' + (w || 342) + path : null; }
