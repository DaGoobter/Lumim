"use strict";
function shellScreen() {
    const tabs = [
        { name: 'Home', make: homeScreen },
        { name: 'Library', make: librariesScreen },
        { name: 'Live TV', make: liveTvScreen },
        { name: 'Search', make: searchScreen },
        { name: 'Requests', make: requestsScreen },
        { name: 'Settings', make: settingsScreen },
    ];
    let current = -1;
    const host = h('div');
    const bar = h('div', { class: 'topbar' }, h('img', { class: 'brand', src: 'img/mark.png' }));
    const tabEls = tabs.map((t, k) => {
        const el = h('div', { class: 'tab f', onclick: () => select(k, true) }, t.name);
        el.onfocused = () => select(k, false);
        bar.appendChild(el);
        return el;
    });
    const el = h('div', { class: 'screen' }, host, bar);
    function select(k, enter) {
        if (k !== current) {
            const old = tabs[current];
            if (old && old.screen) {
                old.screen.el.classList.add('hidden');
                if (old.screen.onHide)
                    old.screen.onHide();
            }
            current = k;
            const t = tabs[k];
            if (!t.screen) {
                t.screen = t.make();
                t.screen.el.style.position = 'absolute';
                host.appendChild(t.screen.el);
            }
            t.screen.el.classList.remove('hidden');
            if (t.screen.onShow)
                t.screen.onShow();
            tabEls.forEach((e, i) => e.classList.toggle('on', i === k));
        }
        if (enter) {
            const t = tabs[k].screen;
            const f = (t.lastFocus && t.el.contains(t.lastFocus) ? t.lastFocus : null) || (t.start ? t.start() : null);
            if (f)
                Nav.focus(f);
        }
    }
    const shell = {
        el,
        start: () => {
            const t = tabs[current] && tabs[current].screen;
            const inside = t && ((t.lastFocus && t.el.contains(t.lastFocus) ? t.lastFocus : null) || (t.start ? t.start() : null));
            return inside || tabEls[current];
        },
        onShow: () => { const t = tabs[current] && tabs[current].screen; if (t && t.onShow)
            t.onShow(); },
        onKey: (code, e) => { const t = tabs[current] && tabs[current].screen; return !!(t && t.onKey && t.onKey(code, e)); },
        onBack: () => {
            const cur = Nav.current();
            if (cur && !bar.contains(cur)) {
                Nav.focus(tabEls[current]);
                return true;
            }
            if (current !== 0) {
                select(0, false);
                Nav.focus(tabEls[0]);
                return true;
            }
            return false;
        },
    };
    select(0, false);
    return shell;
}
function startApp(s) {
    session = s;
    api = Client.forSession(s);
    api.capabilities();
    api.me().then(u => {
        if (u && u.Name) {
            s.userName = u.Name;
            s.imageTag = u.PrimaryImageTag;
            Accounts.add(s);
        }
    }).catch(e => {
        if (e && e.status === 401) {
            toast('You were signed out of ' + s.serverName + '. Please sign in again.', 6000);
            Accounts.signOut();
        }
    });
    Nav.reset(shellScreen());
}
function boot() {
    Nav.init();
    Device.load().then(() => {
        const all = Accounts.list();
        if (!all.length) {
            Nav.reset(loginScreen(false));
            return;
        }
        if (all.length > 1 && Prefs.askWho()) {
            Nav.reset(profilesScreen(true));
            return;
        }
        startApp(Accounts.current() || all[0]);
    });
}
if (document.readyState === 'loading')
    document.addEventListener('DOMContentLoaded', boot);
else
    boot();
