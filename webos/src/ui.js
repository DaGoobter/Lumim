"use strict";
let session = null;
let api = new Client('');
function img(url, alt) {
    if (!url)
        return h('div', { class: 'ph' }, alt || '');
    const i = h('img', { src: url, alt: '' });
    i.onerror = () => { const p = i.parentNode; if (p) {
        p.removeChild(i);
        if (alt)
            p.appendChild(h('div', { class: 'ph' }, alt));
    } };
    return i;
}
function progressBar(p, cls) {
    return h('div', { class: cls || 'bar' }, h('i', { style: { width: Math.max(2, Math.min(100, p * 100)) + '%' } }));
}
function cardBadges(i) {
    const out = [];
    const p = progressOf(i);
    if (p > 0 && p < 0.98)
        out.push(progressBar(p));
    if (i.UserData && i.UserData.Played && i.Type !== 'Series')
        out.push(h('div', { class: 'tick' }, '✓'));
    else if (i.UserData && i.UserData.UnplayedItemCount && (i.Type === 'Series' || i.Type === 'Season'))
        out.push(h('div', { class: 'count' }, i.UserData.UnplayedItemCount));
    return out;
}
function posterCard(i, onSelect) {
    const sub = i.Type === 'Episode' ? episodeLabel(i) : (i.ProductionYear ? String(i.ProductionYear) : (i.Type === 'Series' && i.ChildCount ? i.ChildCount + ' seasons' : ''));
    return h('div', { class: 'card poster f', onclick: onSelect || (() => openItem(i)) }, h('div', { class: 'art' }, img(api.poster(i, 300), itemTitle(i)), cardBadges(i)), h('div', { class: 't' }, itemTitle(i)), sub ? h('div', { class: 's' }, sub) : null);
}
function landCard(i, onSelect, title, subtitle) {
    return h('div', { class: 'card land f', onclick: onSelect || (() => openItem(i)) }, h('div', { class: 'art' }, img(api.thumb(i, 520), itemTitle(i)), cardBadges(i)), h('div', { class: 't' }, title || itemTitle(i)), h('div', { class: 's' }, subtitle !== undefined ? subtitle : (episodeLabel(i) || (i.ProductionYear ? String(i.ProductionYear) : ''))));
}
function shelf(title, cards, height) {
    return h('div', { class: 'shelf' }, h('h2', null, title), h('div', { class: 'row', style: height ? { height: height + 'px' } : null }, cards));
}
function button(label, onClick, opts) {
    const o = opts || {};
    return h('div', { class: 'btn f' + (o.primary ? ' primary' : '') + (o.iconOnly ? ' icon' : ''), onclick: onClick }, o.icon ? h('span', { class: 'ic' }, o.icon) : null, o.iconOnly ? null : label);
}
function loadingEl() { return h('div', { class: 'loading' }); }
function menu(title, options) {
    let close = () => undefined;
    const list = h('div', { class: 'vlist' }, options.map(o => h('div', {
        class: 'mi f' + (o.on ? ' on' : ''),
        onclick: () => { close(); o.action(); },
    }, o.label, o.sub ? h('div', { class: 'sub' }, o.sub) : null)));
    const el = h('div', { class: 'overlay' }, h('div', { class: 'menu' }, h('h3', null, title), h('div', { class: 'items' }, list)));
    el.onclick = (e) => { if (e.target === el)
        close(); };
    close = Nav.openModal(el);
}
function confirmBox(title, text, yes, onYes) {
    menu(title, [{ label: yes, sub: text, action: onYes }, { label: 'Cancel', action: () => undefined }]);
}
function scrollPage(cls, ...children) {
    const inner = h('div', { class: 'scroll-inner' }, children);
    const el = h('div', { class: 'screen ' + cls }, h('div', { class: 'scroll' }, inner));
    return { el, inner };
}
function openItem(i) {
    switch (i.Type) {
        case 'Playlist':
            Nav.push(playlistScreen(i));
            return;
        case 'CollectionFolder':
        case 'UserView':
        case 'Folder':
        case 'BoxSet':
            Nav.push(gridScreen(i));
            return;
        case 'TvChannel':
        case 'Audio':
        case 'MusicVideo':
        case 'Trailer':
        case 'Video':
            play(i, 0);
            return;
        case 'MusicAlbum':
        case 'MusicArtist':
            Nav.push(gridScreen(i));
            return;
        default:
            Nav.push(detailScreen(i));
    }
}
function play(i, startTicks) {
    if (i.Type === 'Series' || i.Type === 'Season') {
        const sid = i.Type === 'Series' ? i.Id : i.SeriesId;
        api.firstEpisode(sid).then(ep => { if (ep)
            Player.open(ep, resumeTicks(ep));
        else
            toast('No episodes to play.'); });
        return;
    }
    Player.open(i, startTicks === undefined ? resumeTicks(i) : startTicks);
}
