// Home: a big picture of what you were watching, then Continue Watching, Up Next, My List and what's new in each
// library, like the Apple TV app.

function homeScreen(): Page {
    const page = scrollPage('home');
    const body = h('div', null, loadingEl());
    page.inner.appendChild(body);
    let loadedAt = 0;
    let loading = false;

    function hero(f: Item): HTMLElement {
        const logo = api.logo(f.Type === 'Episode' && f.SeriesId ? Object.assign({}, f, { ImageTags: {} }) : f);
        const meta = [episodeLabel(f), f.ProductionYear ? String(f.ProductionYear) : null, f.OfficialRating, runtimeText(f.RunTimeTicks)].filter(Boolean).join('   ·   ');
        const p = progressOf(f);
        return h('div', { class: 'hero', 'data-top': '1' },
            h('img', { class: 'bd', src: api.backdrop(f, 1920) || '' }),
            h('div', { class: 'shade' }), h('div', { class: 'shade2' }),
            h('div', { class: 'info' },
                logo ? h('img', { class: 'logo', src: logo }) : h('div', { class: 'title' }, itemTitle(f)),
                h('div', { class: 'meta' }, meta),
                h('div', { class: 'ov' }, f.Overview || ''),
                h('div', { class: 'buttons' },
                    button(p > 0 ? 'Resume' : 'Play', () => play(f), { icon: '▶', primary: true }),
                    button('Details', () => openItem(f.Type === 'Episode' && f.SeriesId ? { Id: f.SeriesId, Type: 'Series', Name: f.SeriesName } : f), { icon: 'ⓘ' })),
                p > 0 ? progressBar(p, 'progress') : null));
    }

    function load(): void {
        if (loading) return;
        loading = true;
        const views = api.views().catch(() => [] as Item[]);
        Promise.all([api.resume().catch(() => [] as Item[]), api.nextUp().catch(() => [] as Item[]), api.favorites().catch(() => [] as Item[]), views]).then(([resume, nextUp, favs, vs]) => {
            const libs = vs.filter(v => ['movies', 'tvshows', 'homevideos', 'mixed', undefined].includes(v.CollectionType));
            const latest: { lib: Item; items: Item[] }[] = [];
            return each(libs, 2, lib => api.latest(lib.Id).then(items => { if (items && items.length) latest.push({ lib, items }); })).then(() => {
                latest.sort((a, b) => libs.indexOf(a.lib) - libs.indexOf(b.lib));
                const keep = Nav.top() === screen ? Nav.current() : null;
                const keepId = keep ? keep.getAttribute('data-id') : null;
                clear(body);
                const featured = resume[0] || nextUp[0] || (latest[0] && latest[0].items.find(i => !!(i.BackdropImageTags && i.BackdropImageTags.length)));
                if (featured) body.appendChild(hero(featured));
                else body.appendChild(h('div', { style: { height: '160px' } }));
                const tag = (els: HTMLElement[], items: Item[]) => { els.forEach((e, k) => e.setAttribute('data-id', items[k].Id)); return els; };
                if (resume.length) body.appendChild(shelf('Continue Watching', tag(resume.map(i => landCard(i, () => play(i))), resume)));
                if (nextUp.length) body.appendChild(shelf('Up Next', tag(nextUp.map(i => landCard(i, () => play(i))), nextUp)));
                const rwb = rewindBanner();
                if (rwb) body.appendChild(rwb);
                if (favs.length) body.appendChild(shelf('My List', tag(favs.map(i => posterCard(i)), favs)));
                for (const l of latest) body.appendChild(shelf('New in ' + (l.lib.Name || 'Library'), tag(l.items.map(i => posterCard(i)), l.items)));
                if (!featured && !resume.length && !latest.length) body.appendChild(h('div', { class: 'center-msg' }, 'Nothing here yet. Add some movies or shows to your server.'));
                // Studios and networks at the bottom, biggest first (same as the other apps).
                const brandsBox = h('div');
                body.appendChild(brandsBox);
                StudioBrands.load().then(all => {
                    for (const kind of ['studio', 'network']) {
                        const list = all.filter(b => b.kind === kind).slice(0, 14);
                        if (list.length) brandsBox.appendChild(shelf(kind === 'studio' ? 'Studios' : 'Networks', list.map(b => { const c = studioCard(b); c.setAttribute('data-id', 'brand:' + b.name); return c; })));
                    }
                }).catch(() => undefined);
                loadedAt = Date.now();
                loading = false;
                if (Nav.top() === screen && !Nav.hasModal()) {
                    const again = keepId ? body.querySelector('[data-id="' + keepId + '"]') as HTMLElement : null;
                    Nav.focus(again || (body.querySelector('.f') as HTMLElement));
                }
            });
        }).catch(() => { loading = false; clear(body); body.appendChild(h('div', { class: 'center-msg' }, "Couldn't load your home screen. Check the server is on.")); });
    }

    const screen: Page = {
        el: page.el, keep: true,
        start: () => body.querySelector('.f') as HTMLElement,
        // Coming back from the player (or the TV waking up): refresh Continue Watching and Up Next.
        // Fresh after watching something (once the server has where you stopped), otherwise every 20 s at most.
        onShow: () => { Player.settled().then(() => { if (!loadedAt || Date.now() - loadedAt > 20000 || Player.closedAt() > loadedAt) load(); }); },
    };
    return screen;
}
