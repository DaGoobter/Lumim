// Library: your libraries as big tiles, and each library as a grid of posters you can sort.

function librariesScreen(): Page {
    const page = scrollPage('libraries');
    const tiles = h('div', { class: 'libs' }, loadingEl());
    page.inner.appendChild(h('div', { class: 'page-title' }, 'Library'));
    page.inner.appendChild(tiles);
    const brands = h('div');
    page.inner.appendChild(brands);
    let loaded = false;
    function load(): void {
        api.views().then(vs => {
            loaded = true;
            clear(tiles);
            for (const v of vs) {
                const own = v.ImageTags && v.ImageTags.Primary;
                const tile = h('div', { class: 'lib f', onclick: () => openItem(v) },
                    own ? img(api.image(v.Id, 'Primary', own, 640)) : null, h('span', null, v.Name || ''));
                tiles.appendChild(tile);
                if (!own) libraryCovers(v, tile);
            }
            if (Nav.top() === screen) Nav.focus(tiles.querySelector('.f') as HTMLElement);
            // Playlists: yours and ones shared with you (open one to play it in order).
            const lists = h('div');
            brands.appendChild(lists);
            api.playlists().then(pls => { if (pls.length) lists.appendChild(shelf('Playlists', pls.map(p => posterCard(p)))); }).catch(() => undefined);
            StudioBrands.load().then(all => {
                for (const kind of ['studio', 'network']) {
                    const list = all.filter(b => b.kind === kind);
                    if (list.length) brands.appendChild(shelf(kind === 'studio' ? 'Studios' : 'Networks', list.map(studioCard)));
                }
            }).catch(() => undefined);
        }).catch(() => { clear(tiles); tiles.appendChild(h('div', { class: 'center-msg' }, "Couldn't load your libraries.")); });
    }
    const screen: Page = { el: page.el, keep: true, onShow: () => { if (!loaded) load(); }, start: () => tiles.querySelector('.f') as HTMLElement };
    return screen;
}

const SORTS = [
    { label: 'Name', by: 'SortName', order: 'Ascending' },
    { label: 'Recently added', by: 'DateCreated,SortName', order: 'Descending' },
    { label: 'Release date', by: 'PremiereDate,ProductionYear,SortName', order: 'Descending' },
    { label: 'Rating', by: 'CommunityRating,SortName', order: 'Descending' },
];
const FILTERS = [
    { label: 'All', filters: '' },
    { label: 'Unwatched', filters: 'IsUnplayed' },
    { label: 'Favourites', filters: 'IsFavorite' },
];

function gridScreen(parent: Item): Page {
    const page = scrollPage('grid');
    let sort = Store.get<number>('sort.' + (parent.CollectionType || parent.Type), 0);
    let filter = 0;
    let items: Item[] = [];
    let total = Infinity;
    let loading = false;
    let run = 0;

    const kinds: { [k: string]: [string, boolean] } = {
        movies: ['Movie', true], tvshows: ['Series', true], boxsets: ['BoxSet', true], musicvideos: ['MusicVideo', true],
        homevideos: ['Video,Photo', true], music: ['MusicAlbum', true], playlists: ['Playlist', false], livetv: ['TvChannel', true],
    };
    const kind = parent.Type === 'MusicArtist' ? ['MusicAlbum', true] as [string, boolean] : (kinds[parent.CollectionType || ''] || [undefined as any, false]);
    const sorts = parent.Type === 'Playlist' || parent.Type === 'BoxSet' || parent.Type === 'MusicAlbum'
        ? [{ label: 'In order', by: parent.Type === 'BoxSet' ? 'PremiereDate,ProductionYear,SortName' : 'ParentIndexNumber,IndexNumber,SortName', order: 'Ascending' }].concat(SORTS)
        : SORTS;
    if (sort >= sorts.length) sort = 0;

    const count = h('span', { class: 'dim', style: { fontSize: '28px', fontWeight: '400', marginLeft: '24px' } });
    const sortPill = h('div', { class: 'pill f', onclick: () => menu('Sort by', sorts.map((s, k) => ({ label: s.label, on: k === sort, action: () => { sort = k; Store.set('sort.' + (parent.CollectionType || parent.Type), k); reload(); } }))) });
    const filterPill = h('div', { class: 'pill f', onclick: () => menu('Show', FILTERS.map((f, k) => ({ label: f.label, on: k === filter, action: () => { filter = k; reload(); } }))) });
    const grid = h('div', { class: 'grid' });
    page.inner.appendChild(h('div', { class: 'page-title' }, parent.Name || '', count));
    page.inner.appendChild(h('div', { class: 'pills', 'data-top': '1' }, sortPill, filterPill));
    page.inner.appendChild(grid);

    function labels(): void {
        sortPill.textContent = 'Sort: ' + sorts[sort].label;
        filterPill.textContent = 'Show: ' + FILTERS[filter].label;
    }

    function more(): void {
        if (loading || items.length >= total) return;
        loading = true;
        const r = run;
        const s = sorts[sort];
        const isAlbum = parent.Type === 'MusicAlbum';
        api.items({
            parentId: parent.Type === 'MusicArtist' ? undefined : parent.Id, artistIds: parent.Type === 'MusicArtist' ? parent.Id : undefined,
            includeItemTypes: isAlbum ? 'Audio' : kind[0], recursive: isAlbum ? true : kind[1], sortBy: s.by, sortOrder: s.order,
            filters: FILTERS[filter].filters || undefined, startIndex: items.length, limit: 96,
        }).then(res => {
            if (r !== run) return;
            loading = false;
            total = res.TotalRecordCount;
            count.textContent = total ? total + (total === 1 ? ' title' : ' titles') : '';
            const first = items.length === 0;
            if (first) clear(grid);
            items = items.concat(res.Items);
            for (const i of res.Items) {
                const card = i.Type === 'Audio' ? trackRow(i, i.IndexNumber || items.indexOf(i) + 1, () => {
                    // A song in an album: the album plays on from it (⏮ ⏭ in the player).
                    const songs = items.filter(x => x.Type === 'Audio');
                    Player.open(i, 0, undefined, { items: songs, index: songs.indexOf(i), name: parent.Name });
                }) : i.Type === 'Episode' || i.Type === 'Video' || i.Type === 'TvChannel' ? landCard(i) : posterCard(i);
                // Nearing the end of what's loaded: fetch the next batch.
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
    labels();
    grid.appendChild(loadingEl());
    more();
    return screen;
}

/** A library without its own picture (music and book libraries often) gets up to three covers from inside it. */
function libraryCovers(lib: Item, tile: HTMLElement): void {
    const types: { [k: string]: string } = {
        music: 'MusicAlbum', books: 'Book,AudioBook', tvshows: 'Series', movies: 'Movie', musicvideos: 'MusicVideo', playlists: 'Playlist', boxsets: 'BoxSet',
    };
    api.get('Items', {
        userId: api.userId, parentId: lib.Id, recursive: true, includeItemTypes: types[lib.CollectionType || ''] || 'Movie,Series,MusicAlbum,Book,AudioBook,Video',
        imageTypes: 'Primary', sortBy: 'DateCreated,SortName', sortOrder: 'Descending', limit: 3, enableImageTypes: 'Primary', enableUserData: false,
    }).then(r => {
        const items = ((r && r.Items) || []) as Item[];
        if (!items.length) return;
        const strip = h('div', { class: 'covers' });
        for (const i of items) {
            const u = api.image(i.Id, 'Primary', i.ImageTags && i.ImageTags.Primary, 300);
            if (u) strip.appendChild(h('div', { style: { width: (100 / items.length) + '%' } }, img(u)));
        }
        tile.insertBefore(strip, tile.firstChild);
    }).catch(() => undefined);
}
