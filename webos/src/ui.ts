// Building blocks shared by the screens: cards, shelves, buttons and pop-up menus.

/** The signed-in account and its connection; set by main.ts. */
let session: Session | null = null;
let api: Client = new Client('');

function img(url: string | null, alt?: string): HTMLElement {
    if (!url) return h('div', { class: 'ph' }, alt || '');
    const i = h('img', { src: url, alt: '' }) as HTMLImageElement;
    i.onerror = () => { const p = i.parentNode; if (p) { p.removeChild(i); if (alt) p.appendChild(h('div', { class: 'ph' }, alt)); } };
    return i;
}

function progressBar(p: number, cls?: string): HTMLElement {
    return h('div', { class: cls || 'bar' }, h('i', { style: { width: Math.max(2, Math.min(100, p * 100)) + '%' } }));
}

function cardBadges(i: Item): Child[] {
    const out: Child[] = [];
    const p = progressOf(i);
    if (p > 0 && p < 0.98) out.push(progressBar(p));
    if (i.UserData && i.UserData.Played && i.Type !== 'Series') out.push(h('div', { class: 'tick' }, '✓'));
    else if (i.UserData && i.UserData.UnplayedItemCount && (i.Type === 'Series' || i.Type === 'Season')) out.push(h('div', { class: 'count' }, i.UserData.UnplayedItemCount));
    return out;
}

/** A poster (2:3). Selecting it opens the title. */
function posterCard(i: Item, onSelect?: () => void): HTMLElement {
    const sub = i.Type === 'Episode' ? episodeLabel(i) : (i.ProductionYear ? String(i.ProductionYear) : (i.Type === 'Series' && i.ChildCount ? i.ChildCount + ' seasons' : ''));
    return h('div', { class: 'card poster f', onclick: onSelect || (() => openItem(i)) },
        h('div', { class: 'art' }, img(api.poster(i, 300), itemTitle(i)), cardBadges(i)),
        h('div', { class: 't' }, itemTitle(i)),
        sub ? h('div', { class: 's' }, sub) : null);
}

/** A wide card (16:9): Continue Watching, Up Next, episodes. */
function landCard(i: Item, onSelect?: () => void, title?: string, subtitle?: string): HTMLElement {
    return h('div', { class: 'card land f', onclick: onSelect || (() => openItem(i)) },
        h('div', { class: 'art' }, img(api.thumb(i, 520), itemTitle(i)), cardBadges(i)),
        h('div', { class: 't' }, title || itemTitle(i)),
        h('div', { class: 's' }, subtitle !== undefined ? subtitle : (episodeLabel(i) || (i.ProductionYear ? String(i.ProductionYear) : ''))));
}

function shelf(title: string, cards: HTMLElement[], height?: number): HTMLElement {
    return h('div', { class: 'shelf' }, h('h2', null, title), h('div', { class: 'row', style: height ? { height: height + 'px' } : null }, cards));
}

function button(label: string, onClick: () => void, opts?: { icon?: string; primary?: boolean; iconOnly?: boolean }): HTMLElement {
    const o = opts || {};
    return h('div', { class: 'btn f' + (o.primary ? ' primary' : '') + (o.iconOnly ? ' icon' : ''), onclick: onClick },
        o.icon ? h('span', { class: 'ic' }, o.icon) : null, o.iconOnly ? null : label);
}

function loadingEl(): HTMLElement { return h('div', { class: 'loading' }); }

interface MenuOption { label: string; sub?: string; on?: boolean; action: () => void; }

/** A list that slides in from the right (audio, subtitles, sort, settings choices). Back closes it. */
function menu(title: string, options: MenuOption[]): void {
    let close: () => void = () => undefined;
    const list = h('div', { class: 'vlist' }, options.map(o => h('div', {
        class: 'mi f' + (o.on ? ' on' : ''),
        onclick: () => { close(); o.action(); },
    }, o.label, o.sub ? h('div', { class: 'sub' }, o.sub) : null)));
    const el = h('div', { class: 'overlay' }, h('div', { class: 'menu' }, h('h3', null, title), h('div', { class: 'items' }, list)));
    el.onclick = (e: MouseEvent) => { if (e.target === el) close(); };
    close = Nav.openModal(el);
}

/** A yes/no question. */
function confirmBox(title: string, text: string, yes: string, onYes: () => void): void {
    menu(title, [{ label: yes, sub: text, action: onYes }, { label: 'Cancel', action: () => undefined }]);
}

/** A page whose content scrolls up and down as focus moves (the remote never scrolls the page directly). */
function scrollPage(cls: string, ...children: Child[]): { el: HTMLElement; inner: HTMLElement } {
    const inner = h('div', { class: 'scroll-inner' }, children);
    const el = h('div', { class: 'screen ' + cls }, h('div', { class: 'scroll' }, inner));
    return { el, inner };
}

/** Opens whatever was selected: a title's details, a library's grid, a channel, a song. */
function openItem(i: Item): void {
    switch (i.Type) {
        case 'Playlist':
            Nav.push(playlistScreen(i)); return;
        case 'CollectionFolder': case 'UserView': case 'Folder': case 'BoxSet':
            Nav.push(gridScreen(i)); return;
        case 'TvChannel': case 'Audio': case 'MusicVideo': case 'Trailer': case 'Video':
            play(i, 0); return;
        case 'MusicAlbum': case 'MusicArtist':
            Nav.push(gridScreen(i)); return;
        default:
            Nav.push(detailScreen(i));
    }
}

/** Starts playing a title (a show starts at its next episode). */
function play(i: Item, startTicks?: number): void {
    if (i.Type === 'Series' || i.Type === 'Season') {
        const sid = i.Type === 'Series' ? i.Id : i.SeriesId!;
        api.firstEpisode(sid).then(ep => { if (ep) Player.open(ep, resumeTicks(ep)); else toast('No episodes to play.'); });
        return;
    }
    Player.open(i, startTicks === undefined ? resumeTicks(i) : startTicks);
}
