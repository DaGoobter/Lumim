"use strict";
const Accounts = {
    list() { return Store.get('accounts', []); },
    currentKey() { return Store.get('current', null); },
    current() { const k = Accounts.currentKey(); return Accounts.list().find(s => s.key === k) || Accounts.list()[0] || null; },
    add(s) {
        const all = Accounts.list().filter(x => x.key !== s.key);
        all.push(s);
        Store.set('accounts', all);
        Store.set('current', s.key);
    },
    use(s) { Store.set('current', s.key); startApp(s); },
    signOut() {
        const s = session;
        if (!s)
            return;
        Client.forSession(s).logout();
        const rest = Accounts.list().filter(x => x.key !== s.key);
        Store.set('accounts', rest);
        Store.set('current', rest.length ? rest[0].key : null);
        session = null;
        if (rest.length)
            startApp(rest[0]);
        else
            Nav.reset(loginScreen(false));
    },
};
function profilesScreen(atLaunch) {
    const wrap = h('div', { class: 'profiles' });
    const el = h('div', { class: 'screen glow' }, h('div', { class: 'page-title', style: { textAlign: 'center', paddingTop: '180px' } }, 'Who’s watching?'), wrap);
    const all = Accounts.list();
    for (const s of all) {
        const pic = Client.forSession(s).userImage(s.userId, s.imageTag);
        wrap.appendChild(h('div', { class: 'prof f' + (session && s.key === session.key ? ' on' : ''), onclick: () => Accounts.use(s) }, h('div', { class: 'av' }, (s.userName || '?').charAt(0).toUpperCase(), pic ? img(pic) : null), h('div', null, s.userName), h('div', { class: 'dim', style: { fontSize: '22px' } }, s.serverName)));
    }
    wrap.appendChild(h('div', { class: 'prof f', onclick: () => Nav.push(loginScreen(true)) }, h('div', { class: 'av', style: { color: 'rgba(246,244,255,.6)' } }, '+'), h('div', null, 'Add someone')));
    return {
        el,
        start: () => wrap.querySelector('.prof.on') || wrap.querySelector('.f'),
        onBack: () => { if (atLaunch) {
            Nav.exitApp();
            return true;
        } return false; },
    };
}
