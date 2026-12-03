// Watch Together, using Jellyfin's SyncPlay (same as the Android and Apple apps): everyone in a group plays, pauses
// and seeks together. Start a group from the player (▼ → Watch Together) or join one from there or from Settings.
// The server talks back over its websocket: group changes, and "pause / play at this moment / seek" commands.

/** What SyncPlay needs from the player that's showing the group's video. */
interface SyncTarget {
    itemId: string;
    play(): void;
    pause(): void;
    seekTicks(ticks: number): void;
    positionTicks(): number;
    /** Resolves once the video is showing pictures (or gives up after a while). */
    whenReady(): Promise<void>;
}

interface SyncGroup { GroupId: string; GroupName?: string; Participants?: string[]; State?: string; }

const SyncPlay = (() => {
    let ws: WebSocket | null = null;
    let wsFor = '';
    let keepTimer = 0, retryTimer = 0, clockTimer = 0, cmdTimer = 0;
    let groupId: string | null = null, groupName = '', participants: string[] = [], status = '';
    let target: SyncTarget | null = null;
    let offset = 0;                       // server clock ≈ local + offset (ms)
    let playlistItemId: string | null = null;
    let currentItemId: string | null = null;

    const norm = (s: string | null | undefined) => (s || '').replace(/-/g, '').toLowerCase();

    /** Jellyfin's dates have 7-digit fractions, which old TV browsers can't parse: done by hand. */
    function parseDate(s: string | undefined): number {
        if (!s) return NaN;
        const m = /^(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d):(\d\d)(?:\.(\d+))?(Z|[+-]\d\d:?\d\d)?$/.exec(s);
        if (!m) return Date.parse(s);
        let ms = Date.UTC(+m[1], +m[2] - 1, +m[3], +m[4], +m[5], +m[6], m[7] ? +(m[7] + '00').substring(0, 3) : 0);
        if (m[8] && m[8] !== 'Z') {
            const sign = m[8].charAt(0) === '-' ? -1 : 1, d = m[8].replace(/[+:-]/g, '');
            ms -= sign * (+d.substring(0, 2) * 60 + +d.substring(2, 4)) * 60000;
        }
        return ms;
    }
    function serverNow(): number { return Date.now() + offset; }

    // ---- The websocket ----

    function socketUrl(): string {
        return api.server.replace(/^http/i, 'ws') + '/socket?api_key=' + encodeURIComponent(session!.token) + '&deviceId=' + encodeURIComponent(deviceId());
    }

    function connect(): Promise<void> {
        const key = api.server + '|' + (session ? session.token : '');
        if (ws && wsFor === key && ws.readyState === 1) return Promise.resolve();
        disconnect();
        wsFor = key;
        return new Promise<void>((resolve, reject) => {
            let settled = false;
            const sock = new WebSocket(socketUrl());
            ws = sock;
            const giveUp = window.setTimeout(() => { if (!settled) { settled = true; reject(new Error("Couldn't connect to the server for Watch Together.")); } }, 8000);
            sock.onopen = () => {
                if (settled) return;
                settled = true; clearTimeout(giveUp);
                keepTimer = window.setInterval(() => send({ MessageType: 'KeepAlive' }), 30000);
                resolve();
            };
            sock.onmessage = (e: MessageEvent) => { let m: any; try { m = JSON.parse(String(e.data)); } catch (x) { return; } handle(m); };
            sock.onclose = () => {
                if (ws !== sock) return;
                ws = null; clearInterval(keepTimer);
                if (!settled) { settled = true; clearTimeout(giveUp); reject(new Error("Couldn't connect to the server for Watch Together.")); return; }
                // Lost the line while in a group: try again in a moment.
                if (groupId) {
                    status = 'Connection lost. Reconnecting…';
                    clearTimeout(retryTimer);
                    retryTimer = window.setTimeout(() => { if (groupId) connect().then(() => { status = ''; }).catch(() => undefined); }, 5000);
                }
            };
        });
    }
    function disconnect(): void {
        clearInterval(keepTimer); clearTimeout(retryTimer);
        if (ws) { const s = ws; ws = null; try { s.close(); } catch (e) { /* */ } }
    }
    function send(o: any): void { try { if (ws && ws.readyState === 1) ws.send(JSON.stringify(o)); } catch (e) { /* */ } }

    function handle(m: any): void {
        const data = m && m.Data;
        switch (m && m.MessageType) {
            case 'SyncPlayGroupUpdate': groupUpdate(data); break;
            case 'SyncPlayCommand': command(data); break;
            case 'GeneralCommand':
                if (data && data.Name === 'DisplayMessage' && data.Arguments && data.Arguments.Text) toast((data.Arguments.Header ? data.Arguments.Header + ': ' : '') + data.Arguments.Text, 8000);
                break;
        }
    }

    // ---- Clock: SyncPlay schedules "play at 20:15:03.250", so the TV needs the server's time ----

    function syncClock(): Promise<void> {
        let best: { rtt: number; off: number } | null = null;
        const once = (): Promise<void> => {
            const t0 = Date.now();
            return api.get('GetUtcTime').then((o: any) => {
                const t3 = Date.now();
                const r1 = parseDate(o && o.RequestReceptionTime), r2 = parseDate(o && o.ResponseTransmissionTime);
                if (isNaN(r1) || isNaN(r2)) return;
                const rtt = (t3 - t0) - (r2 - r1), off = ((r1 - t0) + (r2 - t3)) / 2;
                if (!best || rtt < best.rtt) best = { rtt, off };
            }).catch(() => undefined);
        };
        return once().then(once).then(once).then(() => {
            const b = best as { rtt: number; off: number } | null;
            if (!b) return;
            offset = b.off;
            api.send('SyncPlay/Ping', { Ping: Math.max(0, Math.round(b.rtt)) }).catch(() => undefined);
        });
    }

    // ---- Joining and leaving ----

    function friendly(e: any): Error {
        if (e && e.status === 403) return new Error("Your account isn't allowed to use SyncPlay. An admin can turn it on under Users → (you) → SyncPlay.");
        return e instanceof Error ? e : new Error("Couldn't reach Watch Together.");
    }

    function start(): Promise<void> {
        return connect().then(syncClock).then(() => {
            clearInterval(clockTimer);
            clockTimer = window.setInterval(() => { if (groupId) syncClock(); }, 60000);
        });
    }

    function list(): Promise<SyncGroup[]> {
        return api.get('SyncPlay/List').then((r: any) => (Array.isArray(r) ? r : []) as SyncGroup[]).catch(e => { throw friendly(e); });
    }

    function waitForGroup(): Promise<void> {
        return new Promise<void>((resolve, reject) => {
            let n = 0;
            const t = window.setInterval(() => { if (groupId) { clearInterval(t); resolve(); } else if (++n > 40) { clearInterval(t); reject(new Error("The server didn't start the group.")); } }, 200);
        });
    }

    /** Starts a group with what's playing now. */
    function create(t: SyncTarget, name: string): Promise<void> {
        target = t;
        return start().then(() => api.send('SyncPlay/New', { GroupName: name })).then(waitForGroup).then(() => {
            currentItemId = t.itemId;
            return api.send('SyncPlay/SetNewQueue', { PlayingQueue: [t.itemId], PlayingItemPosition: 0, StartPositionTicks: Math.round(t.positionTicks()) });
        }).then(() => undefined).catch(e => { throw friendly(e); });
    }

    /** Joins someone's group; the group's video opens (or the open one follows it). */
    function join(g: SyncGroup, t: SyncTarget | null): Promise<void> {
        if (t) target = t;
        return start().then(() => api.send('SyncPlay/Join', { GroupId: g.GroupId })).then(waitForGroup).catch(e => { throw friendly(e); });
    }

    function leave(): void {
        if (groupId) api.send('SyncPlay/Leave').catch(() => undefined);
        reset();
        disconnect();
    }

    function reset(): void {
        groupId = null; groupName = ''; participants = []; status = ''; playlistItemId = null; currentItemId = null;
        clearTimeout(cmdTimer); clearInterval(clockTimer);
    }

    // ---- What the server tells the group ----

    function groupUpdate(u: any): void {
        if (!u) return;
        const d = u.Data;
        switch (u.Type) {
            case 'GroupJoined':
                groupId = (d && d.GroupId) || u.GroupId; groupName = (d && d.GroupName) || 'Watch Together';
                participants = (d && d.Participants) || []; status = '';
                toast('Watching together: ' + groupName);
                break;
            case 'UserJoined': if (typeof d === 'string' && participants.indexOf(d) < 0) participants.push(d); toast((d || 'Someone') + ' joined'); break;
            case 'UserLeft': participants = participants.filter(p => p !== d); toast((d || 'Someone') + ' left'); break;
            case 'GroupLeft': case 'NotInGroup': case 'GroupDoesNotExist':
                if (groupId) toast('You left the Watch Together group.');
                reset(); disconnect(); break;
            case 'LibraryAccessDenied': toast("Someone in the group can't access this video.", 6000); break;
            case 'StateUpdate':
                status = d && d.State === 'Waiting' ? 'Waiting for everyone…' : '';
                break;
            case 'PlayQueue': playQueue(d); break;
        }
    }

    function playQueue(q: any): void {
        const items = (q && q.Playlist) || [];
        if (!items.length) return;
        const idx = Math.max(0, Math.min(items.length - 1, q.PlayingItemIndex || 0));
        const itemId: string = items[idx].ItemId;
        playlistItemId = items[idx].PlaylistItemId;
        const startTicks: number = q.StartPositionTicks || 0;
        currentItemId = itemId;
        const t = target;
        if (t && norm(t.itemId) === norm(itemId)) {
            t.pause(); t.seekTicks(startTicks);
            t.whenReady().then(sendReady);
            return;
        }
        // Another video (or nothing open): open it; the new player checks in with playerOpened().
        api.item(itemId).then(item => { if (currentItemId === itemId) Player.open(item, startTicks); }).catch(() => toast("Couldn't open the group's video."));
    }

    function sendReady(): void {
        const t = target;
        if (!t || !playlistItemId || !groupId) return;
        api.send('SyncPlay/Ready', { When: new Date(serverNow()).toISOString(), PositionTicks: Math.round(t.positionTicks()), IsPlaying: false, PlaylistItemId: playlistItemId })
            .catch(() => undefined);
    }

    function command(c: any): void {
        const t = target;
        if (!t || !c || !groupId) return;
        const ticks: number | undefined = typeof c.PositionTicks === 'number' ? c.PositionTicks : undefined;
        let when = parseDate(c.When);
        if (isNaN(when)) when = serverNow();
        clearTimeout(cmdTimer);
        switch (c.Command) {
            case 'Unpause': {
                // Everyone starts at the same moment; if that moment has passed, jump ahead by the difference.
                const late = serverNow() - when;
                if (ticks !== undefined) t.seekTicks(ticks + (late > 0 ? late * 10000 : 0));
                const wait = when - serverNow();
                if (wait > 0) cmdTimer = window.setTimeout(() => t.play(), wait); else t.play();
                break;
            }
            case 'Pause': t.pause(); if (ticks !== undefined) t.seekTicks(ticks); break;
            case 'Seek': t.pause(); if (ticks !== undefined) t.seekTicks(ticks); t.whenReady().then(sendReady); break;
            case 'Stop': t.pause(); break;
        }
    }

    // ---- The player ----

    /** Every new player checks in: the one showing the group's video joins in. */
    function playerOpened(t: SyncTarget): void {
        if (!groupId || norm(currentItemId) !== norm(t.itemId)) return;
        target = t;
        t.whenReady().then(() => { if (target === t) { t.pause(); sendReady(); } });
    }
    function playerClosed(t: SyncTarget): void { if (target === t) target = null; }
    function controls(t: SyncTarget): boolean { return !!groupId && target === t; }
    function request(what: 'Pause' | 'Unpause' | 'Seek', ticks?: number): void {
        const p = what === 'Seek' ? api.send('SyncPlay/Seek', { PositionTicks: Math.round(ticks || 0) }) : api.send('SyncPlay/' + what);
        p.catch(() => toast("Couldn't reach Watch Together."));
    }

    /** The Watch Together menu: start a group with what's playing, join one, or leave. */
    function openMenu(t: SyncTarget | null, title?: string): void {
        if (groupId) {
            menu('Watch Together', [
                { label: groupName || 'Watch Together', sub: (participants.length ? participants.join(', ') : 'Just you so far') + (status ? ' · ' + status : ''), action: () => undefined },
                { label: 'Leave the group', sub: 'Play, pause and seeking are shared while you’re in it', action: () => leave() },
            ]);
            return;
        }
        toast('Looking for groups…', 1500);
        list().then(groups => {
            const opts: MenuOption[] = [];
            if (t) opts.push({
                label: 'Start a group', sub: 'With ' + (title || 'this video') + '. Others join from Huefin or Jellyfin’s SyncPlay button.',
                action: () => create(t, ((session && session.userName) || 'Huefin') + '’s room').catch(e => toast(e.message, 7000)),
            });
            for (const g of groups) opts.push({ label: 'Join ' + (g.GroupName || 'a group'), sub: (g.Participants || []).join(', ') || undefined, action: () => join(g, t).catch(e => toast(e.message, 7000)) });
            if (!groups.length) opts.push({ label: 'No groups right now', sub: 'Refresh', action: () => openMenu(t, title) });
            menu('Watch Together', opts);
        }).catch(e => toast(e.message, 7000));
    }

    return { openMenu, playerOpened, playerClosed, controls, request, leave, inGroup: () => !!groupId };
})();
