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

// Live TV: the guide for the next three hours, one row per channel. OK on a channel or on what's on now plays it;
// a later programme shows when it starts. The guide refreshes itself every few minutes while it's open.

function liveTvScreen(): Page {
    const page = scrollPage('live');
    const body = h('div', null, loadingEl());
    page.inner.appendChild(h('div', { class: 'page-title' }, 'Live TV'));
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
        ]).then(([ch, pr]) => {
            loading = false;
            loadedAt = Date.now();
            const channels: Item[] = (ch && ch.Items) || [];
            LiveChannels.set(channels);
            const byChannel: { [id: string]: Item[] } = {};
            for (const p of ((pr && pr.Items) || []) as Item[]) (byChannel[p.ChannelId || ''] = byChannel[p.ChannelId || ''] || []).push(p);
            const keep = Nav.top() === screen ? Nav.current() : null;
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
                    const x = (a - t0) / 60000 * PX_PER_MIN, w = (z - a) / 60000 * PX_PER_MIN;
                    track.appendChild(h('div', {
                        class: 'prog f' + (live ? ' live' : ''), 'data-id': 'p:' + p.Id, style: { left: x + 'px', width: Math.max(8, w - 8) + 'px' },
                        onclick: () => live ? play(c) : toast((p.Name || 'This programme') + ' starts at ' + timeOfDay(new Date(at(p.StartDate))) + ' on ' + (c.Name || 'this channel') + '.'),
                    }, h('div', { class: 'pt' }, p.Name || ''), h('div', { class: 'ps' }, timeOfDay(new Date(at(p.StartDate))) + ' – ' + timeOfDay(new Date(at(p.EndDate))))));
                }
                if (!progs.length) track.appendChild(h('div', { class: 'prog f', style: { left: '0px', width: (TRACK - 8) + 'px' }, onclick: () => play(c) }, h('div', { class: 'pt' }, c.Name || ''), h('div', { class: 'ps' }, 'No guide information')));
                guide.appendChild(h('div', { class: 'gl' }, chEl, track));
            }
            body.appendChild(guide);
            if (Nav.top() === screen && !Nav.hasModal() && keep && body.ownerDocument && !document.body.contains(keep)) {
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

    const screen: Page = {
        el: page.el, keep: true,
        start: () => (body.querySelector('.prog.live') as HTMLElement) || (body.querySelector('.f') as HTMLElement),
        onShow: () => { if (!loadedAt || Date.now() - loadedAt > 5 * 60000) load(); },
    };
    return screen;
}
