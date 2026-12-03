/** The channel list, shared by the guide and the player (▲ ▼ change channel while watching). */
const LiveChannels = (() => {
    let cache: Item[] | null = null, at = 0, forUser = '';
    function set(list: Item[]): void { cache = list; at = Date.now(); forUser = api.server + '|' + api.userId; }
    function list(): Promise<Item[]> {
        if (cache && forUser === api.server + '|' + api.userId && Date.now() - at < 5 * 60000) return Promise.resolve(cache);
        return api.get('LiveTv/Channels', { userId: api.userId, addCurrentProgram: true, enableImageTypes: 'Primary', limit: 1000 })
            .then(r => { set((r && r.Items) || []); return cache!; });
    }
    return { list, set };
})();

/** Recording on the server's DVR: what's recorded, what's scheduled, and setting up / cancelling a recording. */
const Dvr = {
    recordings(): Promise<Item[]> {
        return api.get('LiveTv/Recordings', { userId: api.userId, fields: LIST_FIELDS, enableImages: true, enableImageTypes: 'Primary,Backdrop,Thumb', enableUserData: true })
            .then((r: any) => (r && r.Items) || []);
    },
    timers(): Promise<Item[]> {
        return api.get('LiveTv/Timers').then((r: any) => (r && r.Items) || []).catch(() => [] as Item[]);
    },
    /** Records one programme with the server's default padding. */
    record(programId: string): Promise<any> {
        return api.get('LiveTv/Timers/Defaults', { programId }).then((d: any) => api.send('LiveTv/Timers', Object.assign({}, d, { ProgramId: programId })));
    },
    recordSeries(programId: string): Promise<any> {
        return api.get('LiveTv/Timers/Defaults', { programId }).then((d: any) => api.send('LiveTv/SeriesTimers', Object.assign({}, d, { ProgramId: programId })));
    },
    cancel(timerId: string): Promise<any> { return api.send('LiveTv/Timers/' + timerId, undefined, 'DELETE'); },
    cancelSeries(seriesTimerId: string): Promise<any> { return api.send('LiveTv/SeriesTimers/' + seriesTimerId, undefined, 'DELETE'); },
    failed(e: any): void { toast(e && e.status === 403 ? "Your account isn't allowed to record. An admin can allow it under Users → (you) → Live TV." : "The server couldn't do that. Is a recording folder set up under Dashboard → Live TV?", 7000); },
};

/** Record / cancel for one programme in the guide. */
function recordMenu(p: Item, c: Item, timerId: string | undefined, after: () => void): void {
    const when = timeOfDay(new Date(p.StartDate || '')) + ' on ' + (c.Name || 'this channel');
    const opts: MenuOption[] = [];
    const live = !!p.StartDate && !!p.EndDate && new Date(p.StartDate).getTime() <= Date.now() && new Date(p.EndDate).getTime() > Date.now();
    if (live) opts.push({ label: 'Watch now', action: () => Player.open(c, 0) });
    if (timerId) opts.push({ label: 'Cancel recording', sub: (p.Name || 'This programme') + ' · ' + when, action: () => Dvr.cancel(timerId).then(() => { toast('Recording cancelled.'); after(); }).catch(Dvr.failed) });
    else opts.push({ label: live ? 'Record the rest of it' : 'Record', sub: (p.Name || 'This programme') + ' · ' + when, action: () => Dvr.record(p.Id).then(() => { toast('Recording ' + (p.Name || 'it') + '.'); after(); }).catch(Dvr.failed) });
    if (p.SeriesTimerId) opts.push({ label: 'Stop recording the series', action: () => Dvr.cancelSeries(p.SeriesTimerId!).then(() => { toast('Series recording cancelled.'); after(); }).catch(Dvr.failed) });
    else if (p.IsSeries) opts.push({ label: 'Record every episode', sub: 'New episodes of ' + (p.Name || 'this show') + ' on ' + (c.Name || 'this channel'), action: () => Dvr.recordSeries(p.Id).then(() => { toast('Recording every episode of ' + (p.Name || 'it') + '.'); after(); }).catch(Dvr.failed) });
    menu(p.Name || 'Programme', opts);
}

/** What the server has recorded; OK plays one (from where you stopped). */
function recordingsScreen(): Page {
    const page = scrollPage('grid');
    const grid = h('div', { class: 'grid' }, loadingEl());
    page.inner.appendChild(h('div', { class: 'page-title' }, 'Recordings'));
    page.inner.appendChild(grid);
    const screen: Page = { el: page.el, start: () => grid.querySelector('.f') as HTMLElement };
    function load(): void {
        Dvr.recordings().then(list => {
            const keep = Nav.current() && grid.contains(Nav.current()!) ? Nav.current()!.getAttribute('data-id') : null;
            clear(grid);
            if (!list.length) { grid.appendChild(h('div', { class: 'center-msg', style: { position: 'static', marginTop: '120px' } }, 'No recordings yet. Record from the guide: OK on a later programme, or the red button on any.')); return; }
            for (const r of list) {
                const sub = [r.Status === 'InProgress' ? '● Recording now' : null, r.ChannelName, r.StartDate ? new Date(r.StartDate).toLocaleDateString() : null].filter(Boolean).join(' · ');
                const c = landCard(r, () => Player.open(r, resumeTicks(r)), r.Name || '', sub || (episodeLabel(r) || ''));
                c.setAttribute('data-id', r.Id);
                grid.appendChild(c);
            }
            if (Nav.top() === screen && !Nav.hasModal()) {
                const again = keep ? grid.querySelector('[data-id="' + keep + '"]') as HTMLElement : null;
                Nav.focus(again || grid.querySelector('.f') as HTMLElement);
            }
        }).catch(() => { clear(grid); grid.appendChild(h('div', { class: 'center-msg', style: { position: 'static', marginTop: '120px' } }, "Couldn't load the recordings.")); });
    }
    screen.onShow = load;   // back from the player: progress changes
    return screen;
}

/** Recordings the server will make; OK cancels one. */
function scheduledScreen(): Page {
    const page = scrollPage('grid');
    const list = h('div', { class: 'grid' }, loadingEl());
    page.inner.appendChild(h('div', { class: 'page-title' }, 'Scheduled'));
    page.inner.appendChild(list);
    const screen: Page = { el: page.el, start: () => list.querySelector('.f') as HTMLElement };
    function load(): void {
        Dvr.timers().then(timers => {
            clear(list);
            if (!timers.length) { list.appendChild(h('div', { class: 'center-msg', style: { position: 'static', marginTop: '120px' } }, 'Nothing scheduled.')); return; }
            timers.forEach((t: any, k: number) => {
                const start = t.StartDate ? new Date(t.StartDate) : null;
                const when = start ? start.toLocaleDateString() + '  ' + timeOfDay(start) : '';
                const name = (t.ProgramInfo && t.ProgramInfo.Name) || t.Name || 'Recording';
                list.appendChild(h('div', { class: 'trow f', onclick: () => confirmBox('Cancel this recording?', name + ' · ' + when, 'Cancel recording', () => Dvr.cancel(t.Id).then(() => { toast('Recording cancelled.'); load(); }).catch(Dvr.failed)) },
                    h('span', { class: 'n' }, String(k + 1)),
                    h('span', { class: 'tt' }, name + (t.Status === 'InProgress' ? '  ● now' : '')),
                    h('span', { class: 'ar' }, t.ChannelName || ''),
                    h('span', { class: 'len' }, when)));
            });
            if (Nav.top() === screen && !Nav.hasModal()) Nav.focus(list.querySelector('.f') as HTMLElement);
        }).catch(() => { clear(list); list.appendChild(h('div', { class: 'center-msg', style: { position: 'static', marginTop: '120px' } }, "Couldn't load the schedule.")); });
    }
    screen.onShow = load;
    return screen;
}

// Live TV: the guide for the next three hours, one row per channel. OK on a channel or on what's on now plays it;
// OK on a later programme (or the red button on any) records it. The guide refreshes itself every few minutes.

function liveTvScreen(): Page {
    const page = scrollPage('live');
    const body = h('div', null, loadingEl());
    page.inner.appendChild(h('div', { class: 'page-title' }, 'Live TV'));
    page.inner.appendChild(h('div', { class: 'pills', 'data-top': '1', style: { paddingBottom: '20px' } },
        h('div', { class: 'pill f', onclick: () => Nav.push(recordingsScreen()) }, 'Recordings'),
        h('div', { class: 'pill f', onclick: () => Nav.push(scheduledScreen()) }, 'Scheduled'),
        h('span', { class: 'dim', style: { fontSize: '22px', marginLeft: '20px' } }, 'OK on a later programme records it · red button: record what’s on')));
    page.inner.appendChild(body);
    page.inner.setAttribute('data-topmargin', '200');

    const HOURS = 3, LEFT = 400, TRACK = 1440;
    const PX_PER_MIN = TRACK / (HOURS * 60);
    let loadedAt = 0, loading = false;

    function at(d: string | undefined): number { return d ? new Date(d).getTime() : 0; }

    function load(): void {
        if (loading) return;
        loading = true;
        const start = new Date();
        start.setMinutes(start.getMinutes() < 30 ? 0 : 30, 0, 0);
        const t0 = start.getTime(), t1 = t0 + HOURS * 3600000;
        Promise.all([
            api.get('LiveTv/Channels', { userId: api.userId, addCurrentProgram: true, enableImageTypes: 'Primary,Thumb', fields: 'PrimaryImageAspectRatio,ChannelInfo', limit: 1000 }),
            api.get('LiveTv/Programs', { userId: api.userId, minEndDate: new Date(t0).toISOString(), maxStartDate: new Date(t1).toISOString(), sortBy: 'StartDate', limit: 3000, enableImages: false })
                .catch(() => ({ Items: [] })),
            Dvr.timers(),
        ]).then(([ch, pr, timers]) => {
            // Which programmes will be recorded (the red dot), by programme id.
            const timerFor: { [programId: string]: string } = {};
            for (const t of timers as any[]) if (t.ProgramId) timerFor[t.ProgramId] = t.Id;
            loading = false;
            loadedAt = Date.now();
            const channels: Item[] = (ch && ch.Items) || [];
            LiveChannels.set(channels);
            const byChannel: { [id: string]: Item[] } = {};
            for (const p of ((pr && pr.Items) || []) as Item[]) (byChannel[p.ChannelId || ''] = byChannel[p.ChannelId || ''] || []).push(p);
            // Focus inside the guide (this is a tab, so the screen on top is the tab bar's) comes back to the same programme.
            const keep = Nav.current() && body.contains(Nav.current()!) ? Nav.current() : null;
            const keepId = keep ? keep.getAttribute('data-id') : null;
            clear(body);
            if (!channels.length) {
                body.appendChild(h('div', { class: 'note', style: { fontSize: '30px', margin: '80px' } }, 'No channels. Live TV is set up on the server, under Dashboard → Live TV.'));
                return;
            }
            // Time ruler: half-hour marks.
            const ruler = h('div', { class: 'ruler' });
            for (let m = 0; m < HOURS * 60; m += 30) ruler.appendChild(h('span', { style: { left: (LEFT + m * PX_PER_MIN) + 'px' } }, timeOfDay(new Date(t0 + m * 60000))));
            const nowX = LEFT + (Date.now() - t0) / 60000 * PX_PER_MIN;
            const guide = h('div', { class: 'guide' }, ruler, h('div', { class: 'nowline', style: { left: nowX + 'px' } }));
            for (const c of channels) {
                const logo = api.image(c.Id, 'Primary', c.ImageTags && c.ImageTags.Primary, 240);
                const chEl = h('div', { class: 'ch f', 'data-id': 'ch:' + c.Id, onclick: () => play(c) },
                    logo ? h('img', { src: logo }) : null,
                    h('div', { class: 'num' }, c.ChannelNumber || ''), h('div', { class: 'nm' }, c.Name || ''));
                const track = h('div', { class: 'track' });
                const progs = byChannel[c.Id] || (c.CurrentProgram ? [c.CurrentProgram] : []);
                for (const p of progs) {
                    const a = Math.max(t0, at(p.StartDate)), z = Math.min(t1, at(p.EndDate));
                    if (z <= a) continue;
                    const live = at(p.StartDate) <= Date.now() && at(p.EndDate) > Date.now();
                    const timerId = timerFor[p.Id] || p.TimerId;
                    const x = (a - t0) / 60000 * PX_PER_MIN, w = (z - a) / 60000 * PX_PER_MIN;
                    const pe = h('div', {
                        class: 'prog f' + (live ? ' live' : ''), 'data-id': 'p:' + p.Id, style: { left: x + 'px', width: Math.max(8, w - 8) + 'px' },
                        onclick: () => live ? play(c) : recordMenu(p, c, timerId, refresh),
                    }, h('div', { class: 'pt' }, timerId || p.SeriesTimerId ? h('span', { class: 'rec' }, '●') : null, p.Name || ''), h('div', { class: 'ps' }, timeOfDay(new Date(at(p.StartDate))) + ' – ' + timeOfDay(new Date(at(p.EndDate)))));
                    (pe as any)._record = () => recordMenu(p, c, timerId, refresh);
                    track.appendChild(pe);
                }
                if (!progs.length) track.appendChild(h('div', { class: 'prog f', style: { left: '0px', width: (TRACK - 8) + 'px' }, onclick: () => play(c) }, h('div', { class: 'pt' }, c.Name || ''), h('div', { class: 'ps' }, 'No guide information')));
                guide.appendChild(h('div', { class: 'gl' }, chEl, track));
            }
            body.appendChild(guide);
            if (!Nav.hasModal() && keep && Nav.current() === keep && !document.body.contains(keep)) {
                const again = keepId ? body.querySelector('[data-id="' + keepId + '"]') as HTMLElement : null;
                Nav.focus(again || (body.querySelector('.prog.live') as HTMLElement) || (body.querySelector('.f') as HTMLElement));
            }
        }).catch(() => {
            loading = false;
            clear(body);
            body.appendChild(h('div', { class: 'note', style: { fontSize: '30px', margin: '80px' } }, "Couldn't load the guide. Check the server is on."));
        });
    }

    function play(c: Item): void { Player.open(c, 0); }
    function refresh(): void { loadedAt = 0; load(); }

    const screen: Page = {
        el: page.el, keep: true,
        start: () => (body.querySelector('.prog.live') as HTMLElement) || (body.querySelector('.f') as HTMLElement),
        onShow: () => { if (!loadedAt || Date.now() - loadedAt > 5 * 60000) load(); },
        // Red button on a programme: record it (or cancel), whatever time it's on.
        onKey: (code: number) => {
            const cur = Nav.current();
            const rec = cur && (cur as any)._record;
            if (code === Key.RED && typeof rec === 'function') { rec(); return true; }
            return false;
        },
    };
    return screen;
}
