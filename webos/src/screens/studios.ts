// Studios & Networks: the same brands as the Apple TV, iPhone, Android and Windows apps. Jellyfin tags every movie
// with its studios and every show with its networks; Huefin folds the many company names into brands people know
// (Walt Disney Pictures + Walt Disney Animation Studios = Disney) and splits them into studios and networks.

interface StudioBrand {
    name: string; kind: 'studio' | 'network';
    members: { id: string; name: string; count: number }[];
    movies: number; shows: number;
    /** The tile's picture: the studio's own card (thumb) or logo from the server, else a backdrop from one of its
     *  best-rated titles, so every studio and network has a picture. */
    art?: { kind: 'thumb' | 'logo' | 'backdrop'; id: string; tag: string };
}

const StudioBrands = (() => {
    const S = 'studio', N = 'network';
    const catalog: [string, string, string[]][] = [
        ['Disney', S, ['Walt Disney Pictures', 'Walt Disney Animation Studios', 'Walt Disney Feature Animation', 'Walt Disney Productions', 'Disneytoon Studios', 'Disney Television Animation', 'Walt Disney Studios']],
        ['Pixar', S, ['Pixar', 'Pixar Animation Studios']],
        ['Marvel', S, ['Marvel Studios', 'Marvel Entertainment', 'Marvel Animation', 'Marvel Television', 'Marvel Enterprises']],
        ['Star Wars', S, ['Lucasfilm Ltd.', 'Lucasfilm', 'Lucasfilm Animation']],
        ['DC', S, ['DC', 'DC Comics', 'DC Entertainment', 'DC Studios', 'DC Films']],
        ['Warner Bros.', S, ['Warner Bros. Pictures', 'Warner Bros.', 'Warner Bros. Animation', 'Warner Bros. Television', 'Warner Bros. Pictures Animation', 'New Line Cinema', 'Castle Rock Entertainment']],
        ['DreamWorks', S, ['DreamWorks Animation', 'DreamWorks Pictures', 'DreamWorks', 'DreamWorks SKG']],
        ['Universal', S, ['Universal Pictures', 'Universal Television', 'Universal Studios', 'Focus Features']],
        ['Illumination', S, ['Illumination', 'Illumination Entertainment']],
        ['Sony', S, ['Columbia Pictures', 'Sony Pictures', 'Sony Pictures Animation', 'Sony Pictures Television', 'TriStar Pictures', 'Screen Gems', 'Sony Pictures Classics']],
        ['20th Century', S, ['20th Century Fox', '20th Century Studios', '20th Century Fox Animation', 'Twentieth Century Fox', 'Fox Searchlight Pictures', 'Searchlight Pictures', 'Blue Sky Studios']],
        ['Paramount', S, ['Paramount Pictures', 'Paramount Animation', 'Paramount Television', 'Paramount Players']],
        ['Lionsgate', S, ['Lionsgate', 'Lions Gate Films', 'Summit Entertainment']],
        ['MGM', S, ['Metro-Goldwyn-Mayer', 'United Artists', 'Amazon MGM Studios', 'MGM']],
        ['A24', S, ['A24']],
        ['Studio Ghibli', S, ['Studio Ghibli']],
        ['James Bond', S, ['EON Productions', 'Eon Productions', 'Danjaq']],
        ['Legendary', S, ['Legendary Pictures', 'Legendary Entertainment']],
        ['Laika', S, ['Laika', 'LAIKA']],
        ['Aardman', S, ['Aardman', 'Aardman Animations']],
        ['Blumhouse', S, ['Blumhouse Productions']],
        ['Disney Channel', N, ['Disney Channel', 'Disney Junior', 'Disney XD', 'Toon Disney']],
        ['Disney+', N, ['Disney+']],
        ['Netflix', N, ['Netflix']],
        ['Apple TV', N, ['Apple TV', 'Apple TV+']],
        ['HBO', N, ['HBO', 'HBO Max', 'Max', 'Cinemax']],
        ['Prime Video', N, ['Prime Video', 'Amazon', 'Amazon Prime Video', 'Amazon Studios', 'Freevee']],
        ['Hulu', N, ['Hulu']],
        ['Peacock', N, ['Peacock']],
        ['Paramount+', N, ['Paramount+', 'CBS All Access']],
        ['Cartoon Network', N, ['Cartoon Network', 'Cartoon Network Studios', 'Boomerang']],
        ['Adult Swim', N, ['Adult Swim', '[adult swim]', 'Williams Street']],
        ['Nickelodeon', N, ['Nickelodeon', 'Nickelodeon Animation Studio', 'Nickelodeon Productions', 'Nick Jr.', 'Nicktoons', 'Nick at Nite', 'Nickelodeon Movies']],
        ['PBS', N, ['PBS', 'PBS Kids', 'PBS KIDS']],
        ['NBC', N, ['NBC']], ['ABC', N, ['ABC', 'ABC Family']], ['CBS', N, ['CBS']],
        ['FOX', N, ['FOX', 'Fox Broadcasting Company', 'Fox', '20th Television', '20th Century Fox Television']],
        ['FX', N, ['FX', 'FXX', 'FX Productions', 'FX Networks']],
        ['Comedy Central', N, ['Comedy Central']], ['AMC', N, ['AMC', 'AMC+']], ['Showtime', N, ['Showtime']], ['Starz', N, ['Starz', 'STARZ']],
        ['BBC', N, ['BBC', 'BBC One', 'BBC Two', 'BBC Three', 'BBC America']], ['Crunchyroll', N, ['Crunchyroll']],
        ['Syfy', N, ['Syfy', 'SyFy', 'Sci-Fi Channel']], ['TBS', N, ['TBS']], ['TNT', N, ['TNT']], ['Freeform', N, ['Freeform']],
        ['MTV', N, ['MTV']], ['Discovery', N, ['Discovery', 'Discovery Channel', 'Discovery+']],
    ];
    const ignored = ['tsgentertainment', 'duneentertainment', 'ratpacdunetentertainment', 'ratpacentertainment', 'domainentertainment',
        'villageroadshowpictures', 'pascalpictures', 'dentsu', '3artsentertainment', 'heydayfilms', 'syncopy',
        'amblinentertainment', 'originalfilm', 'scottfreeproductions', 'planbentertainment', 'relativitymedia',
        'regencyenterprises', 'newregencypictures', 'lightstormentertainment', 'skydance', 'skydancemedia',
        'badrobot', 'imagineentertainment', 'dualstarentertainment', 'atlasentertainment',
        'nippontelevisionnetworkcorporation', 'shueisha', 'kodansha', 'aniplex', 'tohoanimation', 'fujitelevision'];
    const key = (s: string) => s.toLowerCase().replace(/[^a-z0-9]/g, '');

    type Pics = { [studioId: string]: { thumb?: string; primary?: string } };
    function pick(kind: string, members: { id: string }[], titles: Item[], pics: Pics): StudioBrand['art'] {
        for (const m of members) { const p = pics[m.id]; if (p && p.thumb) return { kind: 'thumb', id: m.id, tag: p.thumb }; }
        for (const m of members) { const p = pics[m.id]; if (p && p.primary) return { kind: 'logo', id: m.id, tag: p.primary }; }
        const preferred = kind === N ? 'Series' : 'Movie';
        let best: Item | null = null;
        for (const t of titles) {
            if (!t.BackdropImageTags || !t.BackdropImageTags.length) continue;
            if (!best) { best = t; continue; }
            const a = t.Type === preferred ? 1 : 0, b = best.Type === preferred ? 1 : 0;
            if (a > b || (a === b && (t.CommunityRating || 0) > (best.CommunityRating || 0))) best = t;
        }
        return best ? { kind: 'backdrop', id: best.Id, tag: (best.BackdropImageTags as string[])[0] } : undefined;
    }

    function build(items: Item[], pics: Pics): StudioBrand[] {
        const tallies: { [k: string]: { id: string; name: string; movies: number; shows: number } } = {};
        for (const it of items) {
            for (const tag of (it.Studios || []) as any[]) {
                if (!tag || !tag.Name || !tag.Id) continue;
                const k = key(tag.Name);
                const t = tallies[k] || (tallies[k] = { id: tag.Id, name: tag.Name, movies: 0, shows: 0 });
                if (it.Type === 'Series') t.shows++; else t.movies++;
            }
        }
        const lookup: { [k: string]: [string, string] } = {};
        for (const c of catalog) for (const n of c[2]) lookup[key(n)] = [c[0], c[1]];
        const groups: { [brand: string]: { kind: string; keys: string[] } } = {};
        for (const k in tallies) {
            const t = tallies[k];
            const hit = lookup[k];
            if (hit) { const g = groups[hit[0]] || (groups[hit[0]] = { kind: hit[1], keys: [] }); g.keys.push(k); }
            else if (ignored.indexOf(k) < 0 && t.movies + t.shows >= 10) groups[t.name] = { kind: t.shows > t.movies ? N : S, keys: [k] };
        }
        const out: StudioBrand[] = [];
        for (const name in groups) {
            const g = groups[name];
            let movies = 0, shows = 0;
            const titles: Item[] = [];
            for (const it of items) {
                if (((it.Studios || []) as any[]).some(s => !!s && !!s.Name && g.keys.indexOf(key(s.Name)) >= 0)) { if (it.Type === 'Series') shows++; else movies++; titles.push(it); }
            }
            const members = g.keys.map(k => ({ id: tallies[k].id, name: tallies[k].name, count: tallies[k].movies + tallies[k].shows })).sort((a, b) => b.count - a.count);
            if (movies + shows > 0) out.push({ name, kind: g.kind as any, members, movies, shows, art: pick(g.kind, members, titles, pics) });
        }
        return out.sort((a, b) => (b.movies + b.shows) - (a.movies + a.shows) || (a.name < b.name ? -1 : 1));
    }

    let brands: StudioBrand[] | null = null;
    let loading: Promise<StudioBrand[]> | null = null;
    let forUser = '';
    function load(): Promise<StudioBrand[]> {
        const who = api.server + '|' + api.userId;
        if (brands && forUser === who) return Promise.resolve(brands);
        if (loading && forUser === who) return loading;
        forUser = who;
        // Which studios have their own pictures on the server; a failure here just means backdrops instead.
        const pics: Promise<Pics> = api.get('Studios', { userId: api.userId, includeItemTypes: 'Movie,Series', recursive: true, enableImageTypes: 'Thumb,Primary', enableUserData: false })
            .then(r => {
                const out: Pics = {};
                for (const s of ((r && r.Items) || []) as Item[]) {
                    const t = s.ImageTags || {};
                    if (t.Thumb || t.Primary) out[s.Id] = { thumb: t.Thumb, primary: t.Primary };
                }
                return out;
            }, () => ({} as Pics));
        loading = api.get('Items', { userId: api.userId, recursive: true, includeItemTypes: 'Movie,Series', fields: 'Studios', enableImageTypes: 'Backdrop', imageTypeLimit: 1, enableUserData: false })
            .then(r => pics.then(p => { brands = build((r && r.Items) || [], p); loading = null; return brands; }))
            .catch(e => { loading = null; throw e; });
        return loading;
    }

    function countText(b: StudioBrand): string {
        const p: string[] = [];
        if (b.movies) p.push(b.movies + (b.movies === 1 ? ' movie' : ' movies'));
        if (b.shows) p.push(b.shows + (b.shows === 1 ? ' show' : ' shows'));
        return p.join(' · ');
    }
    /** Two of the six hues, steady per brand (same sum as the other apps). */
    function hues(name: string): [number, number] {
        let h = 7;
        for (let i = 0; i < name.length; i++) h = (Math.imul ? Math.imul(h, 31) : (h * 31) | 0) + name.charCodeAt(i) >>> 0;
        const a = h % 6;
        return [a, (a + 1 + Math.floor(h / 6) % 4) % 6];
    }
    return { load, countText, hues };
})();

const HUES = ['#FF4D6D', '#FFA62B', '#FFE45C', '#3EF0A0', '#3DA9FF', '#9B5CFF'];

/** A wide card for a studio or network: the studio's own picture from the server, else a glow tile with its name. */
function studioCard(b: StudioBrand): HTMLElement {
    const hh = StudioBrands.hues(b.name);
    const tile = h('div', { class: 'studio-tile', style: {
        backgroundImage: 'radial-gradient(circle at 25% 20%, ' + HUES[hh[0]] + ', rgba(20,18,48,0) 62%), radial-gradient(circle at 85% 95%, ' + HUES[hh[1]] + ', rgba(20,18,48,0) 60%)',
    } }, b.art ? null : h('div', { class: 'nm' }, b.name));
    const art = b.art;
    if (art) {
        const type = art.kind === 'thumb' ? 'Thumb' : art.kind === 'logo' ? 'Primary' : 'Backdrop';
        const pic = h('img', { src: api.image(art.id, type, art.tag, 520) || '', alt: '', class: art.kind === 'logo' ? 'logo' : '' }) as HTMLImageElement;
        // If the picture won't load, fall back to the name on the glow.
        pic.onerror = () => { if (pic.parentNode) pic.parentNode.removeChild(pic); if (!tile.querySelector('.nm')) tile.appendChild(h('div', { class: 'nm' }, b.name)); };
        tile.appendChild(pic);
        // A backdrop from one of its titles doesn't say which studio it is: name it on the picture.
        if (art.kind === 'backdrop') tile.appendChild(h('div', { class: 'cap' }, b.name));
    }
    return h('div', { class: 'card land f', onclick: () => Nav.push(brandScreen(b)) },
        h('div', { class: 'art' }, tile),
        h('div', { class: 't' }, b.name),
        h('div', { class: 's' }, StudioBrands.countText(b)));
}

/** Everything from one studio or network, as a grid of posters. */
function brandScreen(b: StudioBrand): Page {
    const page = scrollPage('grid');
    const sorts = SORTS;
    let sort = 1, kind = 0, member = -1;
    let items: Item[] = [], total = Infinity, loading = false, run = 0;
    const kinds = [{ label: 'All', types: 'Movie,Series' }, { label: 'Movies', types: 'Movie' }, { label: 'Shows', types: 'Series' }];
    const count = h('span', { class: 'dim', style: { fontSize: '28px', fontWeight: '400', marginLeft: '24px' } });
    const sortPill = h('div', { class: 'pill f', onclick: () => menu('Sort by', sorts.map((s, k) => ({ label: s.label, on: k === sort, action: () => { sort = k; reload(); } }))) });
    const kindPill = h('div', { class: 'pill f', onclick: () => menu('Show', kinds.map((x, k) => ({ label: x.label, on: k === kind, action: () => { kind = k; reload(); } }))) });
    const memberPill = b.members.length > 1 ? h('div', { class: 'pill f', onclick: () => menu('From', [{ label: 'All of ' + b.name, sub: undefined as string | undefined, on: member < 0, action: () => { member = -1; reload(); } }]
        .concat(b.members.map((m, k) => ({ label: m.name, sub: m.count + (m.count === 1 ? ' title' : ' titles'), on: k === member, action: () => { member = k; reload(); } })))) }) : null;
    const grid = h('div', { class: 'grid' });
    page.inner.appendChild(h('div', { class: 'page-title' }, b.name, count));
    page.inner.appendChild(h('div', { class: 'pills', 'data-top': '1' }, sortPill, kindPill, memberPill));
    page.inner.appendChild(grid);

    function labels(): void {
        sortPill.textContent = 'Sort: ' + sorts[sort].label;
        kindPill.textContent = 'Show: ' + kinds[kind].label;
        if (memberPill) memberPill.textContent = 'From: ' + (member < 0 ? 'All' : b.members[member].name);
    }
    function more(): void {
        if (loading || items.length >= total) return;
        loading = true;
        const r = run;
        api.items({
            studioIds: member < 0 ? b.members.map(m => m.id).join(',') : b.members[member].id, includeItemTypes: kinds[kind].types, recursive: true,
            sortBy: sorts[sort].by, sortOrder: sorts[sort].order, startIndex: items.length, limit: 96,
        }).then(res => {
            if (r !== run) return;
            loading = false;
            total = res.TotalRecordCount;
            count.textContent = total ? total + (total === 1 ? ' title' : ' titles') : '';
            const first = items.length === 0;
            if (first) clear(grid);
            items = items.concat(res.Items);
            for (const i of res.Items) {
                const card = posterCard(i);
                (card as any).onfocused = () => { if (items.indexOf(i) > items.length - 18) more(); };
                grid.appendChild(card);
            }
            if (first && !res.Items.length) grid.appendChild(h('div', { class: 'center-msg', style: { position: 'static', marginTop: '120px' } }, 'Nothing here.'));
            if (first && Nav.top() === screen && !Nav.hasModal()) Nav.focus((grid.querySelector('.f') as HTMLElement) || sortPill);
        }).catch(() => { loading = false; });
    }
    function reload(): void {
        run++; items = []; total = Infinity; loading = false; labels();
        clear(grid); grid.appendChild(loadingEl());
        page.inner.setAttribute('data-ty', '0'); page.inner.style.transform = page.inner.style.webkitTransform = 'translateY(0)';
        more();
    }
    const screen: Page = { el: page.el, start: () => (grid.querySelector('.f') as HTMLElement) || sortPill };
    labels(); grid.appendChild(loadingEl()); more();
    return screen;
}
