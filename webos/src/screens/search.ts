// Search: type with the TV's keyboard (or the remote's voice button, which types into the box); results appear as you go.

function searchScreen(): Page {
    const page = scrollPage('search');
    const input = h('input', { type: 'text', class: 'f', placeholder: 'Search movies, shows, music…', autocomplete: 'off', spellcheck: 'false' }) as HTMLInputElement;
    const results = h('div');
    page.inner.appendChild(h('div', { class: 'search-box', 'data-top': '1' }, input));
    page.inner.appendChild(results);
    let timer = 0, run = 0, last = '';

    function search(): void {
        const term = input.value.trim();
        if (term === last) return;
        last = term;
        const r = ++run;
        clear(results);
        if (term.length < 2) return;
        results.appendChild(loadingEl());
        api.search(term).then(items => {
            if (r !== run) return;
            clear(results);
            if (!items.length) { results.appendChild(h('div', { class: 'note', style: { marginTop: '60px', fontSize: '30px', textAlign: 'center' } }, 'Nothing found for “' + term + '”.')); return; }
            const groups: [string, string[]][] = [
                ['Movies', ['Movie']], ['Shows', ['Series']], ['Episodes', ['Episode']], ['Collections', ['BoxSet', 'Playlist']],
                ['Music', ['MusicArtist', 'MusicAlbum', 'Audio']], ['Channels', ['TvChannel']],
            ];
            for (const [title, types] of groups) {
                const g = items.filter(i => types.includes(i.Type || ''));
                if (!g.length) continue;
                const wide = types[0] === 'Episode' || types[0] === 'TvChannel';
                results.appendChild(shelf(title, g.map(i => wide ? landCard(i) : posterCard(i))));
            }
        }).catch(() => { if (r === run) { clear(results); results.appendChild(h('div', { class: 'note' }, "Search didn't work. Check the server is on.")); } });
    }

    input.addEventListener('input', () => { clearTimeout(timer); timer = window.setTimeout(search, 450); });
    (input as any).onsubmit = () => { clearTimeout(timer); search(); const f = results.querySelector('.f') as HTMLElement; if (f) Nav.focus(f); };

    return { el: page.el, keep: true, start: () => input };
}
