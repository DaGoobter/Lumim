"use strict";
function homeScreen() {
    const page = scrollPage('home');
    const body = h('div', null, loadingEl());
    page.inner.appendChild(body);
    let loadedAt = 0;
    let loading = false;
    function hero(f) {
        const logo = api.logo(f.Type === 'Episode' && f.SeriesId ? Object.assign({}, f, { ImageTags: {} }) : f);
        const meta = [episodeLabel(f), f.ProductionYear ? String(f.ProductionYear) : null, f.OfficialRating, runtimeText(f.RunTimeTicks)].filter(Boolean).join('   ·   ');
        const p = progressOf(f);
        return h('div', { class: 'hero', 'data-top': '1' }, h('img', { class: 'bd', src: api.backdrop(f, 1920) || '' }), h('div', { class: 'shade' }), h('div', { class: 'shade2' }), h('div', { class: 'info' }, logo ? h('img', { class: 'logo', src: logo }) : h('div', { class: 'title' }, itemTitle(f)), h('div', { class: 'meta' }, meta), h('div', { class: 'ov' }, f.Overview || ''), h('div', { class: 'buttons' }, button(p > 0 ? 'Resume' : 'Play', () => play(f), { icon: '▶', primary: true }), button('Details', () => openItem(f.Type === 'Episode' && f.SeriesId ? { Id: f.SeriesId, Type: 'Series', Name: f.SeriesName } : f), { icon: 'ⓘ' })), p > 0 ? progressBar(p, 'progress') : null));
    }
    function load() {
        if (loading)
            return;
        loading = true;
        const views = api.views().catch(() => []);
        Promise.all([api.resume().catch(() => []), api.nextUp().catch(() => []), api.favorites().catch(() => []), views]).then(([resume, nextUp, favs, vs]) => {
            const libs = vs.filter(v => ['movies', 'tvshows', 'homevideos', 'mixed', undefined].includes(v.CollectionType));
            const latest = [];
            return each(libs, 2, lib => api.latest(lib.Id).then(items => { if (items && items.length)
                latest.push({ lib, items }); })).then(() => {
                latest.sort((a, b) => libs.indexOf(a.lib) - libs.indexOf(b.lib));
                const keep = Nav.top() === screen ? Nav.current() : null;
                const keepId = keep ? keep.getAttribute('data-id') : null;
                clear(body);
                const featured = resume[0] || nextUp[0] || (latest[0] && latest[0].items.find(i => !!(i.BackdropImageTags && i.BackdropImageTags.length)));
                if (featured)
                    body.appendChild(hero(featured));
                else
                    body.appendChild(h('div', { style: { height: '160px' } }));
                const tag = (els, items) => { els.forEach((e, k) => e.setAttribute('data-id', items[k].Id)); return els; };
                if (resume.length)
                    body.appendChild(shelf('Continue Watching', tag(resume.map(i => landCard(i, () => play(i))), resume)));
                if (nextUp.length)
                    body.appendChild(shelf('Up Next', tag(nextUp.map(i => landCard(i, () => play(i))), nextUp)));
                if (favs.length)
                    body.appendChild(shelf('My List', tag(favs.map(i => posterCard(i)), favs)));
                for (const l of latest)
                    body.appendChild(shelf('New in ' + (l.lib.Name || 'Library'), tag(l.items.map(i => posterCard(i)), l.items)));
                if (!featured && !resume.length && !latest.length)
                    body.appendChild(h('div', { class: 'center-msg' }, 'Nothing here yet. Add some movies or shows to your server.'));
                const brandsBox = h('div');
                body.appendChild(brandsBox);
                StudioBrands.load().then(all => {
                    for (const kind of ['studio', 'network']) {
                        const list = all.filter(b => b.kind === kind).slice(0, 14);
                        if (list.length)
                            brandsBox.appendChild(shelf(kind === 'studio' ? 'Studios' : 'Networks', list.map(b => { const c = studioCard(b); c.setAttribute('data-id', 'brand:' + b.name); return c; })));
                    }
                }).catch(() => undefined);
                loadedAt = Date.now();
                loading = false;
                if (Nav.top() === screen && !Nav.hasModal()) {
                    const again = keepId ? body.querySelector('[data-id="' + keepId + '"]') : null;
                    Nav.focus(again || body.querySelector('.f'));
                }
            });
        }).catch(() => { loading = false; clear(body); body.appendChild(h('div', { class: 'center-msg' }, "Couldn't load your home screen. Check the server is on.")); });
    }
    const screen = {
        el: page.el, keep: true,
        start: () => body.querySelector('.f'),
        onShow: () => { if (!loadedAt || Date.now() - loadedAt > 20000)
            load(); },
    };
    return screen;
}
