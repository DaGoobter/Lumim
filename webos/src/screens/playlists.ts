// Playlists: what's in one, in its own order. Play (or Shuffle) plays the lot; choosing an item plays from there.
// In the player ⏮ ⏭ (and CH+ CH−) move along the playlist, and the next item starts by itself.

function shuffled<T>(list: T[]): T[] {
    const a = list.slice();
    for (let i = a.length - 1; i > 0; i--) { const j = Math.floor(Math.random() * (i + 1)); const t = a[i]; a[i] = a[j]; a[j] = t; }
    return a;
}

/** A song as a row: number, title, artist, length. */
function trackRow(i: Item, n: number, onSelect: () => void): HTMLElement {
    const artist = (i.Artists && i.Artists.length ? i.Artists.join(', ') : i.AlbumArtist) || '';
    const len = i.RunTimeTicks ? clockText(i.RunTimeTicks / 1e7) : '';
    return h('div', { class: 'trow f', onclick: onSelect },
        h('span', { class: 'n' }, String(n)),
        h('span', { class: 'tt' }, i.Name || ''),
        h('span', { class: 'ar' }, artist),
        h('span', { class: 'len' }, len));
}

function playlistScreen(pl: Item): Page {
    const page = scrollPage('playlist');
    const title = h('div', { class: 'page-title' }, pl.Name || 'Playlist');
    const count = h('span', { class: 'dim', style: { fontSize: '28px', fontWeight: '400', marginLeft: '24px' } });
    title.appendChild(count);
    const btns = h('div', { class: 'pills', 'data-top': '1', style: { paddingBottom: '30px' } });
    const list = h('div', { class: 'grid' }, loadingEl());
    page.inner.appendChild(title);
    page.inner.appendChild(btns);
    page.inner.appendChild(list);
    let items: Item[] = [];

    function playFrom(all: Item[], k: number): void {
        if (!all.length) return;
        Player.open(all[k], 0, undefined, { items: all, index: k, name: pl.Name });
    }

    function render(): void {
        clear(list); clear(btns);
        const total = items.reduce((a, i) => a + (i.RunTimeTicks || 0), 0);
        count.textContent = items.length + (items.length === 1 ? ' item' : ' items') + (total ? ' · ' + runtimeText(total) : '');
        if (!items.length) { list.appendChild(h('div', { class: 'center-msg', style: { position: 'static', marginTop: '120px' } }, 'This playlist is empty.')); return; }
        btns.appendChild(button('Play', () => playFrom(items, 0), { primary: true, icon: '▶' }));
        btns.appendChild(button('Shuffle', () => playFrom(shuffled(items), 0), { icon: '⤮' }));
        items.forEach((i, k) => {
            const pick = () => playFrom(items, k);
            if (i.Type === 'Audio') list.appendChild(trackRow(i, k + 1, pick));
            else list.appendChild(landCard(i, pick, itemTitle(i), episodeLabel(i) || (i.ProductionYear ? String(i.ProductionYear) : '')));
        });
        if (Nav.top() === screen && !Nav.hasModal()) Nav.focus(btns.querySelector('.f') as HTMLElement);
    }

    api.playlistItems(pl.Id).then(r => { items = r.filter(isPlayable); render(); })
        .catch(() => { clear(list); list.appendChild(h('div', { class: 'center-msg', style: { position: 'static', marginTop: '120px' } }, "Couldn't load this playlist.")); });

    const screen: Page = { el: page.el, start: () => (btns.querySelector('.f') as HTMLElement) || (list.querySelector('.f') as HTMLElement) };
    return screen;
}
