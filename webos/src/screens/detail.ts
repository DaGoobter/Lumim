// A title's page: artwork, what it is (with Dolby Vision / HDR / Atmos badges), Play / Resume, watched and
// favourite, seasons and episodes for shows, and More Like This.

function detailScreen(start: Item): Page {
    const page = scrollPage('detail');
    const head = h('div');
    const seasonsRow = h('div', { class: 'pills' });
    const episodesWrap = h('div', { class: 'shelf' });
    const extra = h('div');
    page.inner.appendChild(head);
    page.inner.appendChild(h('div', null, seasonsRow, episodesWrap));
    page.inner.appendChild(extra);

    let item: Item = start;
    let seasons: Item[] = [];
    let season: Item | null = null;
    let version = 0;
    let shown = false;

    const showId = () => item.Type === 'Series' ? item.Id : (item.Type === 'Season' || item.Type === 'Episode' ? item.SeriesId : undefined);

    function renderHead(): void {
        const keepFocus = Nav.current() && head.contains(Nav.current()!) ? Nav.current()!.getAttribute('data-k') : null;
        clear(head);
        const src = item.MediaSources && item.MediaSources[version];
        const b = badges(Object.assign({}, item, { MediaSources: src ? [src] : item.MediaSources }));
        const meta = h('div', { class: 'meta' },
            [item.ProductionYear ? String(item.ProductionYear) : null, item.OfficialRating, runtimeText(item.RunTimeTicks),
                item.CommunityRating ? '★ ' + item.CommunityRating.toFixed(1) : null].filter(Boolean).join('   ·   '),
            b.length ? '   ' : '', b.map(x => h('span', { class: 'badge ' + x.cls }, x.text)));
        const logo = item.Type === 'Episode' ? null : api.logo(item);
        const p = progressOf(item);
        const fav = !!(item.UserData && item.UserData.IsFavorite), watched = !!(item.UserData && item.UserData.Played);
        const buttons: HTMLElement[] = [];
        const add = (k: string, el: HTMLElement) => { el.setAttribute('data-k', k); buttons.push(el); };
        if (isPlayable(item) || item.Type === 'Series' || item.Type === 'Season') add('play', button(p > 0 ? 'Resume' : 'Play', () => playThis(), { icon: '▶', primary: true }));
        if (p > 0) add('restart', button('From Start', () => Player.open(item, 0, src && src.Id), { icon: '↺' }));
        if (item.MediaSources && item.MediaSources.length > 1) add('version', button(src && src.Name ? src.Name : 'Version', () => menu('Version', (item.MediaSources || []).map((m, k) => ({
            label: m.Name || ('Version ' + (k + 1)), sub: badges(Object.assign({}, item, { MediaSources: [m] })).map(x => x.text).join(' · '),
            on: k === version, action: () => { version = k; renderHead(); },
        })))));
        add('watched', button(watched ? 'Watched' : 'Mark Watched', () => api.setPlayed(item.Id, !watched).then(refresh), { icon: '✓' }));
        add('fav', button(fav ? 'In My List' : 'My List', () => api.setFavorite(item.Id, !fav).then(refresh), { icon: fav ? '♥' : '♡' }));
        head.appendChild(h('div', { class: 'hero', 'data-top': '1' },
            h('img', { class: 'bd', src: api.backdrop(item, 1920) || '' }),
            h('div', { class: 'shade' }), h('div', { class: 'shade2' }),
            h('div', { class: 'info' },
                logo ? h('img', { class: 'logo', src: logo }) : h('div', { class: 'title' }, item.Type === 'Episode' ? (item.SeriesName || '') : (item.Name || '')),
                item.Type === 'Episode' ? h('div', { style: { fontSize: '32px', fontWeight: '700', marginBottom: '12px' } }, episodeLabel(item)) : null,
                meta,
                h('div', { class: 'ov' }, item.Overview || ''),
                h('div', { class: 'buttons' }, buttons),
                p > 0 ? progressBar(p, 'progress') : null)));
        if (keepFocus) { const again = head.querySelector('[data-k="' + keepFocus + '"]') as HTMLElement; if (again) Nav.focus(again, { noScroll: true }); }
    }

    function playThis(): void {
        const src = item.MediaSources && item.MediaSources[version];
        if (item.Type === 'Series' || item.Type === 'Season') play(item);
        else Player.open(item, resumeTicks(item), src && src.Id);
    }

    function renderSeasons(): void {
        clear(seasonsRow);
        if (seasons.length < 2) { seasonsRow.classList.add('hidden'); } else seasonsRow.classList.remove('hidden');
        for (const s of seasons) {
            const p = h('div', { class: 'pill f' + (season && s.Id === season.Id ? ' on' : ''), onclick: () => { season = s; renderSeasons(); loadEpisodes(); } }, s.Name || 'Season');
            seasonsRow.appendChild(p);
        }
    }

    function loadEpisodes(): void {
        const sid = showId();
        if (!sid || !season) return;
        const forSeason = season.Id;
        api.episodes(sid, season.Id).then(eps => {
            if (!season || season.Id !== forSeason) return;
            const cur = Nav.current();
            const keepId = cur && episodesWrap.contains(cur) ? cur.getAttribute('data-id') : null;
            clear(episodesWrap);
            const cards = eps.map(e => {
                const c = landCard(e, () => Player.open(e, resumeTicks(e)), (e.IndexNumber !== undefined ? e.IndexNumber + '. ' : '') + (e.Name || ''),
                    [runtimeText(e.RunTimeTicks), e.PremiereDate ? e.PremiereDate.substring(0, 4) : null].filter(Boolean).join(' · '));
                c.setAttribute('data-id', e.Id);
                return c;
            });
            episodesWrap.appendChild(h('h2', null, (seasons.length > 1 ? (season.Name || 'Episodes') : 'Episodes')));
            const row = h('div', { class: 'row' }, cards);
            episodesWrap.appendChild(row);
            // Viewing an episode, or a show with progress: start the row at the episode that's up next.
            const at = item.Type === 'Episode' ? eps.findIndex(e => e.Id === item.Id) : eps.findIndex(e => !(e.UserData && e.UserData.Played));
            if (at > 0) (row as any)._last = cards[at];
            if (keepId) { const again = row.querySelector('[data-id="' + keepId + '"]') as HTMLElement; if (again) Nav.focus(again); }
        }).catch(() => undefined);
    }

    function refresh(): Promise<void> {
        return api.item(start.Id).then(full => {
            item = full;
            renderHead();
            const sid = showId();
            if (sid && !seasons.length) {
                return api.seasons(sid).then(ss => {
                    seasons = ss;
                    season = item.Type === 'Season' ? ss.find(s => s.Id === item.Id) || null
                        : item.Type === 'Episode' ? ss.find(s => s.Id === item.SeasonId) || null
                        : ss.find(s => !!(s.UserData && s.UserData.UnplayedItemCount) && (s.IndexNumber || 0) > 0) || null;
                    season = season || ss[0] || null;
                    renderSeasons(); loadEpisodes();
                });
            } else if (sid) loadEpisodes();
        }).catch(() => { if (!shown) toast("Couldn't load this title."); });
    }

    function loadExtra(): void {
        api.similar(item.SeriesId || item.Id).then(sim => {
            if (sim.length) extra.appendChild(shelf('More Like This', sim.map(i => posterCard(i))));
        }).catch(() => undefined);
    }

    renderHead();
    refresh().then(() => { shown = true; loadExtra(); });

    return {
        el: page.el,
        start: () => head.querySelector('.btn.primary') as HTMLElement || head.querySelector('.f') as HTMLElement,
        // Back from the player: progress, watched ticks and the next episode change.
        // Wait for the player's goodbye to reach the server, or the episode would resume from its old spot.
        onShow: () => { if (shown) Player.settled().then(refresh); },
    };
}
