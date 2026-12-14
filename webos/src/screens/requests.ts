// Requests: ask for movies and shows that aren't on the server yet (through Seerr / Jellyseerr). If you've connected
// on any other device, the TV is already connected. Otherwise sign in once here, and your other devices pick it up.

function requestsScreen(): Page {
    const page = scrollPage('requests');
    const body = h('div');
    page.inner.appendChild(h('div', { class: 'page-title' }, 'Requests'));
    page.inner.appendChild(body);
    let shownFor = '';
    let busy = false;

    function card(r: SeerrResult): HTMLElement {
        const st = seerrStatus(r.status);
        return h('div', { class: 'card poster f', onclick: () => open(r) },
            h('div', { class: 'art' }, img(tmdbPoster(r.posterPath), r.title), r.status && r.status >= 4 ? h('div', { class: 'tick' }, '✓') : null),
            h('div', { class: 't' }, r.title),
            h('div', { class: 's' }, st || r.year || (r.mediaType === 'tv' ? 'Show' : 'Movie')));
    }

    function open(r: SeerrResult): void {
        const opts: MenuOption[] = [];
        const what = r.mediaType === 'tv' ? 'all seasons of ' + r.title : r.title;
        if (!r.status || r.status < 2) opts.push({ label: r.mediaType === 'tv' ? 'Request all seasons' : 'Request it', sub: (r.overview || '').substring(0, 220), action: () => {
            Seerr.request(r).then(() => { r.status = 2; toast('Requested ' + what + '.'); render(); }).catch(e => toast((e && e.message) || "Couldn't request that."));
        } });
        else opts.push({ label: seerrStatus(r.status), sub: (r.overview || '').substring(0, 220), action: () => undefined });
        if (r.status && r.status >= 4) opts.push({ label: 'Find it on your server', action: () => {
            api.search(r.title).then(items => {
                const hit = items.find(i => (i.Type === 'Movie' || i.Type === 'Series') && (!r.year || String(i.ProductionYear) === r.year)) || items[0];
                if (hit) openItem(hit); else toast("It isn't showing on your server yet.");
            });
        } });
        opts.push({ label: 'Close', action: () => undefined });
        menu(r.title + (r.year ? ' (' + r.year + ')' : ''), opts);
    }

    function requestCard(q: SeerrRequest): HTMLElement {
        const label = q.status === 3 ? 'Declined' : q.mediaStatus && q.mediaStatus >= 4 ? 'On your server' : q.status === 1 ? 'Waiting for approval' : 'Approved · on its way';
        const el = h('div', { class: 'card poster f', onclick: () => {
            const opts: MenuOption[] = [];
            if (Seerr.state().canManage && q.status === 1) {
                opts.push({ label: 'Approve', sub: 'Requested by ' + (q.requestedBy || 'someone'), action: () => Seerr.approve(q.id).then(() => { toast('Approved.'); render(); }).catch(() => toast("Couldn't approve it.")) });
                opts.push({ label: 'Decline', action: () => Seerr.decline(q.id).then(() => { toast('Declined.'); render(); }).catch(() => toast("Couldn't decline it.")) });
            } else opts.push({ label, sub: q.requestedBy ? 'Requested by ' + q.requestedBy : undefined, action: () => undefined });
            opts.push({ label: 'Close', action: () => undefined });
            menu(q.title || 'Request', opts);
        } },
            h('div', { class: 'art' }, img(tmdbPoster(q.posterPath), q.title || '')),
            h('div', { class: 't' }, q.title || '…'),
            h('div', { class: 's' }, label));
        return el;
    }

    function connectForm(): void {
        const st = Seerr.state();
        const addr = h('input', { type: 'text', class: 'f', value: st.base || '', placeholder: 'e.g. requests.example.com or 192.168.1.20:5055', autocomplete: 'off', autocapitalize: 'off', spellcheck: 'false' }) as HTMLInputElement;
        const user = h('input', { type: 'text', class: 'f', value: session ? session.userName : '', placeholder: 'Username', autocomplete: 'off', autocapitalize: 'off', spellcheck: 'false' }) as HTMLInputElement;
        const pass = h('input', { type: 'password', class: 'f', placeholder: 'Your Jellyfin password' }) as HTMLInputElement;
        const err = h('div', { class: 'err' });
        const go = () => {
            if (busy) return;
            busy = true; err.textContent = 'Connecting…';
            Seerr.signIn(addr.value, user.value.trim(), pass.value).then(() => { busy = false; pass.value = ''; render(); })
                .catch(e => { busy = false; err.textContent = (e && e.message) || "Couldn't connect."; });
        };
        (addr as any).onsubmit = () => Nav.focus(user);
        (user as any).onsubmit = () => Nav.focus(pass);
        (pass as any).onsubmit = go;
        clear(body);
        body.appendChild(h('div', { class: 'set' },
            h('div', { class: 'note', style: { fontSize: '28px', margin: '10px 0 30px' } },
                'Ask for movies and shows that aren’t on your server yet. Already connected on your phone or another TV? Choose Check Again. Otherwise connect once here with your Jellyfin username and password; your other devices then connect by themselves.'),
            st.status ? h('div', { class: 'note', style: { margin: '0 0 24px' } }, st.status) : null,
            h('div', { class: 'field' }, h('label', null, 'Requests address (Seerr or Jellyseerr)'), addr),
            h('div', { class: 'field' }, h('label', null, 'Username'), user),
            h('div', { class: 'field' }, h('label', null, 'Password'), pass),
            h('div', { 'data-top': '1' }, button('Connect', go, { primary: true }), button('Check Again', () => { shownFor = ''; activateAndRender(true); })),
            err));
    }

    function render(): void {
        const st = Seerr.state();
        if (!st.signedIn) { connectForm(); return; }
        const keep = Nav.current();
        const keepInside = !!keep && body.contains(keep);
        const search = h('input', { type: 'text', class: 'f', placeholder: 'Find a movie or show to request…', autocomplete: 'off', spellcheck: 'false' }) as HTMLInputElement;
        const results = h('div');
        const mine = h('div');
        const trend = h('div', null, loadingEl());
        clear(body);
        body.appendChild(h('div', { class: 'search-box', style: { padding: '10px 80px 10px' }, 'data-top': '1' }, search,
            h('span', { class: 'dim', style: { fontSize: '24px', marginLeft: '30px' } }, 'Connected' + (st.userName ? ' as ' + st.userName : '')),
            st.viaServer ? null : h('div', { class: 'pill f', style: { marginLeft: '30px' }, onclick: () => confirmBox('Disconnect requests?', 'This disconnects your other devices too.', 'Disconnect', () => Seerr.signOut().then(render)) }, 'Disconnect')));
        body.appendChild(results);
        body.appendChild(mine);
        body.appendChild(trend);
        let timer = 0, run = 0, last = '';
        const find = () => {
            const term = search.value.trim();
            if (term === last) return;
            last = term;
            const r = ++run;
            clear(results);
            if (term.length < 2) return;
            results.appendChild(loadingEl());
            Seerr.search(term).then(list => {
                if (r !== run) return;
                clear(results);
                results.appendChild(list.length ? shelf('Results', list.map(card)) : h('div', { class: 'note', style: { fontSize: '28px', margin: '20px 80px 40px' } }, 'Nothing found for “' + term + '”.'));
            }).catch(() => { if (r === run) clear(results); });
        };
        search.addEventListener('input', () => { clearTimeout(timer); timer = window.setTimeout(find, 500); });
        (search as any).onsubmit = () => { clearTimeout(timer); find(); };
        Seerr.requests().then(list => {
            if (!list.length) return;
            const shown = list.slice(0, 24);
            return each(shown, 3, q => Seerr.details(q).then(() => undefined)).then(() => {
                mine.appendChild(shelf(st.canManage ? 'Recent requests' : 'Your requests', shown.map(requestCard)));
            });
        }).catch(() => undefined);
        Seerr.trending().then(list => { clear(trend); if (list.length) trend.appendChild(shelf('Trending', list.map(card))); })
            .catch(() => { clear(trend); trend.appendChild(h('div', { class: 'note' }, "Couldn't load what's trending.")); });
        if (keepInside) Nav.focus(search);
    }

    function activateAndRender(focusInside: boolean): void {
        const who = session ? session.key : '';
        if (shownFor === who) return;
        shownFor = who;
        clear(body); body.appendChild(loadingEl());
        Seerr.activate().then(() => { render(); if (focusInside) { const f = body.querySelector('.f') as HTMLElement; if (f) Nav.focus(f); } })
            .catch(() => { render(); });
    }

    return {
        el: page.el, keep: true,
        start: () => body.querySelector('.f') as HTMLElement,
        onShow: () => activateAndRender(false),
    };
}
