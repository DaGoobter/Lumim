"use strict";
const SyncPlay = (() => {
    let ws = null;
    let wsFor = '';
    let keepTimer = 0, retryTimer = 0, clockTimer = 0, cmdTimer = 0;
    let groupId = null, groupName = '', participants = [], status = '';
    let target = null;
    let offset = 0;
    let playlistItemId = null;
    let currentItemId = null;
    const norm = (s) => (s || '').replace(/-/g, '').toLowerCase();
    function parseDate(s) {
        if (!s)
            return NaN;
        const m = /^(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d):(\d\d)(?:\.(\d+))?(Z|[+-]\d\d:?\d\d)?$/.exec(s);
        if (!m)
            return Date.parse(s);
        let ms = Date.UTC(+m[1], +m[2] - 1, +m[3], +m[4], +m[5], +m[6], m[7] ? +(m[7] + '00').substring(0, 3) : 0);
        if (m[8] && m[8] !== 'Z') {
            const sign = m[8].charAt(0) === '-' ? -1 : 1, d = m[8].replace(/[+:-]/g, '');
            ms -= sign * (+d.substring(0, 2) * 60 + +d.substring(2, 4)) * 60000;
        }
        return ms;
    }
    function serverNow() { return Date.now() + offset; }
    function socketUrl() {
        return api.server.replace(/^http/i, 'ws') + '/socket?api_key=' + encodeURIComponent(session.token) + '&deviceId=' + encodeURIComponent(deviceId());
    }
    function connect() {
        const key = api.server + '|' + (session ? session.token : '');
        if (ws && wsFor === key && ws.readyState === 1)
            return Promise.resolve();
        disconnect();
        wsFor = key;
        return new Promise((resolve, reject) => {
            let settled = false;
            const sock = new WebSocket(socketUrl());
            ws = sock;
            const giveUp = window.setTimeout(() => { if (!settled) {
                settled = true;
                reject(new Error("Couldn't connect to the server for Watch Together."));
            } }, 8000);
            sock.onopen = () => {
                if (settled)
                    return;
                settled = true;
                clearTimeout(giveUp);
                keepTimer = window.setInterval(() => send({ MessageType: 'KeepAlive' }), 30000);
                resolve();
            };
            sock.onmessage = (e) => { let m; try {
                m = JSON.parse(String(e.data));
            }
            catch (x) {
                return;
            } handle(m); };
            sock.onclose = () => {
                if (ws !== sock)
                    return;
                ws = null;
                clearInterval(keepTimer);
                if (!settled) {
                    settled = true;
                    clearTimeout(giveUp);
                    reject(new Error("Couldn't connect to the server for Watch Together."));
                    return;
                }
                if (groupId) {
                    status = 'Connection lost. Reconnecting…';
                    clearTimeout(retryTimer);
                    retryTimer = window.setTimeout(() => { if (groupId)
                        connect().then(() => { status = ''; }).catch(() => undefined); }, 5000);
                }
            };
        });
    }
    function disconnect() {
        clearInterval(keepTimer);
        clearTimeout(retryTimer);
        if (ws) {
            const s = ws;
            ws = null;
            try {
                s.close();
            }
            catch (e) { }
        }
    }
    function send(o) { try {
        if (ws && ws.readyState === 1)
            ws.send(JSON.stringify(o));
    }
    catch (e) { } }
    function handle(m) {
        const data = m && m.Data;
        switch (m && m.MessageType) {
            case 'SyncPlayGroupUpdate':
                groupUpdate(data);
                break;
            case 'SyncPlayCommand':
                command(data);
                break;
            case 'GeneralCommand':
                if (data && data.Name === 'DisplayMessage' && data.Arguments && data.Arguments.Text)
                    toast((data.Arguments.Header ? data.Arguments.Header + ': ' : '') + data.Arguments.Text, 8000);
                break;
        }
    }
    function syncClock() {
        let best = null;
        const once = () => {
            const t0 = Date.now();
            return api.get('GetUtcTime').then((o) => {
                const t3 = Date.now();
                const r1 = parseDate(o && o.RequestReceptionTime), r2 = parseDate(o && o.ResponseTransmissionTime);
                if (isNaN(r1) || isNaN(r2))
                    return;
                const rtt = (t3 - t0) - (r2 - r1), off = ((r1 - t0) + (r2 - t3)) / 2;
                if (!best || rtt < best.rtt)
                    best = { rtt, off };
            }).catch(() => undefined);
        };
        return once().then(once).then(once).then(() => {
            const b = best;
            if (!b)
                return;
            offset = b.off;
            api.send('SyncPlay/Ping', { Ping: Math.max(0, Math.round(b.rtt)) }).catch(() => undefined);
        });
    }
    function friendly(e) {
        if (e && e.status === 403)
            return new Error("Your account isn't allowed to use SyncPlay. An admin can turn it on under Users → (you) → SyncPlay.");
        return e instanceof Error ? e : new Error("Couldn't reach Watch Together.");
    }
    function start() {
        return connect().then(syncClock).then(() => {
            clearInterval(clockTimer);
            clockTimer = window.setInterval(() => { if (groupId)
                syncClock(); }, 60000);
        });
    }
    function list() {
        return api.get('SyncPlay/List').then((r) => (Array.isArray(r) ? r : [])).catch(e => { throw friendly(e); });
    }
    function waitForGroup() {
        return new Promise((resolve, reject) => {
            let n = 0;
            const t = window.setInterval(() => { if (groupId) {
                clearInterval(t);
                resolve();
            }
            else if (++n > 40) {
                clearInterval(t);
                reject(new Error("The server didn't start the group."));
            } }, 200);
        });
    }
    function create(t, name) {
        target = t;
        return start().then(() => api.send('SyncPlay/New', { GroupName: name })).then(waitForGroup).then(() => {
            currentItemId = t.itemId;
            return api.send('SyncPlay/SetNewQueue', { PlayingQueue: [t.itemId], PlayingItemPosition: 0, StartPositionTicks: Math.round(t.positionTicks()) });
        }).then(() => undefined).catch(e => { throw friendly(e); });
    }
    function join(g, t) {
        if (t)
            target = t;
        return start().then(() => api.send('SyncPlay/Join', { GroupId: g.GroupId })).then(waitForGroup).catch(e => { throw friendly(e); });
    }
    function leave() {
        if (groupId)
            api.send('SyncPlay/Leave').catch(() => undefined);
        reset();
        disconnect();
    }
    function reset() {
        groupId = null;
        groupName = '';
        participants = [];
        status = '';
        playlistItemId = null;
        currentItemId = null;
        clearTimeout(cmdTimer);
        clearInterval(clockTimer);
    }
    function groupUpdate(u) {
        if (!u)
            return;
        const d = u.Data;
        switch (u.Type) {
            case 'GroupJoined':
                groupId = (d && d.GroupId) || u.GroupId;
                groupName = (d && d.GroupName) || 'Watch Together';
                participants = (d && d.Participants) || [];
                status = '';
                toast('Watching together: ' + groupName);
                break;
            case 'UserJoined':
                if (typeof d === 'string' && participants.indexOf(d) < 0)
                    participants.push(d);
                toast((d || 'Someone') + ' joined');
                break;
            case 'UserLeft':
                participants = participants.filter(p => p !== d);
                toast((d || 'Someone') + ' left');
                break;
            case 'GroupLeft':
            case 'NotInGroup':
            case 'GroupDoesNotExist':
                if (groupId)
                    toast('You left the Watch Together group.');
                reset();
                disconnect();
                break;
            case 'LibraryAccessDenied':
                toast("Someone in the group can't access this video.", 6000);
                break;
            case 'StateUpdate':
                status = d && d.State === 'Waiting' ? 'Waiting for everyone…' : '';
                break;
            case 'PlayQueue':
                playQueue(d);
                break;
        }
    }
    function playQueue(q) {
        const items = (q && q.Playlist) || [];
        if (!items.length)
            return;
        const idx = Math.max(0, Math.min(items.length - 1, q.PlayingItemIndex || 0));
        const itemId = items[idx].ItemId;
        playlistItemId = items[idx].PlaylistItemId;
        const startTicks = q.StartPositionTicks || 0;
        currentItemId = itemId;
        const t = target;
        if (t && norm(t.itemId) === norm(itemId)) {
            t.pause();
            t.seekTicks(startTicks);
            t.whenReady().then(sendReady);
            return;
        }
        api.item(itemId).then(item => { if (currentItemId === itemId)
            Player.open(item, startTicks); }).catch(() => toast("Couldn't open the group's video."));
    }
    function sendReady() {
        const t = target;
        if (!t || !playlistItemId || !groupId)
            return;
        api.send('SyncPlay/Ready', { When: new Date(serverNow()).toISOString(), PositionTicks: Math.round(t.positionTicks()), IsPlaying: false, PlaylistItemId: playlistItemId })
            .catch(() => undefined);
    }
    function command(c) {
        const t = target;
        if (!t || !c || !groupId)
            return;
        const ticks = typeof c.PositionTicks === 'number' ? c.PositionTicks : undefined;
        let when = parseDate(c.When);
        if (isNaN(when))
            when = serverNow();
        clearTimeout(cmdTimer);
        switch (c.Command) {
            case 'Unpause': {
                const late = serverNow() - when;
                if (ticks !== undefined)
                    t.seekTicks(ticks + (late > 0 ? late * 10000 : 0));
                const wait = when - serverNow();
                if (wait > 0)
                    cmdTimer = window.setTimeout(() => t.play(), wait);
                else
                    t.play();
                break;
            }
            case 'Pause':
                t.pause();
                if (ticks !== undefined)
                    t.seekTicks(ticks);
                break;
            case 'Seek':
                t.pause();
                if (ticks !== undefined)
                    t.seekTicks(ticks);
                t.whenReady().then(sendReady);
                break;
            case 'Stop':
                t.pause();
                break;
        }
    }
    function playerOpened(t) {
        if (!groupId || norm(currentItemId) !== norm(t.itemId))
            return;
        target = t;
        t.whenReady().then(() => { if (target === t) {
            t.pause();
            sendReady();
        } });
    }
    function playerClosed(t) { if (target === t)
        target = null; }
    function controls(t) { return !!groupId && target === t; }
    function request(what, ticks) {
        const p = what === 'Seek' ? api.send('SyncPlay/Seek', { PositionTicks: Math.round(ticks || 0) }) : api.send('SyncPlay/' + what);
        p.catch(() => toast("Couldn't reach Watch Together."));
    }
    function openMenu(t, title) {
        if (groupId) {
            menu('Watch Together', [
                { label: groupName || 'Watch Together', sub: (participants.length ? participants.join(', ') : 'Just you so far') + (status ? ' · ' + status : ''), action: () => undefined },
                { label: 'Leave the group', sub: 'Play, pause and seeking are shared while you’re in it', action: () => leave() },
            ]);
            return;
        }
        toast('Looking for groups…', 1500);
        list().then(groups => {
            const opts = [];
            if (t)
                opts.push({
                    label: 'Start a group', sub: 'With ' + (title || 'this video') + '. Others join from Huefin or Jellyfin’s SyncPlay button.',
                    action: () => create(t, ((session && session.userName) || 'Huefin') + '’s room').catch(e => toast(e.message, 7000)),
                });
            for (const g of groups)
                opts.push({ label: 'Join ' + (g.GroupName || 'a group'), sub: (g.Participants || []).join(', ') || undefined, action: () => join(g, t).catch(e => toast(e.message, 7000)) });
            if (!groups.length)
                opts.push({ label: 'No groups right now', sub: 'Refresh', action: () => openMenu(t, title) });
            menu('Watch Together', opts);
        }).catch(e => toast(e.message, 7000));
    }
    return { openMenu, playerOpened, playerClosed, controls, request, leave, inGroup: () => !!groupId };
})();
