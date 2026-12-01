// Signing in: type the server address once (the TV's on-screen keyboard opens on each box), then a username and
// password, or approve this TV from your phone with Quick Connect.

/** Finds the server from what was typed, trying the usual addresses and ports. */
function findServer(input: string): Promise<{ url: string; name: string }> {
    const tries = normalizeServer(input);
    if (!tries.length) return Promise.reject(new Error('Type your server address first.'));
    let i = 0;
    const next = (): Promise<{ url: string; name: string }> => {
        if (i >= tries.length) return Promise.reject(new Error("Couldn't find a Jellyfin server at " + input.trim() + '. Check the address, and that the TV is on the same network.'));
        const url = tries[i++];
        return new Client(url).publicInfo().then(info => {
            if (!info || !info.Id) throw new Error('not jellyfin');
            return { url, name: info.ServerName || 'Jellyfin' };
        }).catch(() => next());
    };
    return next();
}

function loginScreen(adding: boolean): Page {
    const server = h('input', { type: 'text', class: 'f', value: Store.get('lastServer', ''), placeholder: 'e.g. 192.168.1.20:8096', autocomplete: 'off', autocapitalize: 'off', spellcheck: 'false' }) as HTMLInputElement;
    const user = h('input', { type: 'text', class: 'f', placeholder: 'Username', autocomplete: 'off', autocapitalize: 'off', spellcheck: 'false' }) as HTMLInputElement;
    const pass = h('input', { type: 'password', class: 'f', placeholder: 'Password' }) as HTMLInputElement;
    const err = h('div', { class: 'err' });
    const qcBox = h('div', { class: 'hidden' });
    let busy = false;
    let qcRun = 0;

    (server as any).onsubmit = () => Nav.focus(user);
    (user as any).onsubmit = () => Nav.focus(pass);
    (pass as any).onsubmit = () => signIn();

    function fail(e: any): void { busy = false; err.textContent = (e && e.message) || 'Something went wrong.'; }

    function finish(url: string, serverName: string, auth: any): void {
        const s: Session = {
            key: auth.ServerId + ':' + auth.User.Id, server: url, serverName, userId: auth.User.Id, userName: auth.User.Name,
            token: auth.AccessToken, imageTag: auth.User.PrimaryImageTag,
        };
        Store.set('lastServer', server.value.trim());
        Accounts.add(s);
        busy = false;
        startApp(s);
    }

    function signIn(): void {
        if (busy) return;
        if (!user.value.trim()) { err.textContent = 'Type your username.'; Nav.focus(user); return; }
        busy = true; err.textContent = 'Signing in…';
        findServer(server.value).then(found => new Client(found.url).login(user.value.trim(), pass.value).then(auth => finish(found.url, found.name, auth))).catch(fail);
    }

    function quickConnect(): void {
        if (busy) return;
        busy = true; err.textContent = 'Asking the server…';
        const run = ++qcRun;
        findServer(server.value).then(found => {
            const c = new Client(found.url);
            return c.quickConnectStart().then(start => {
                err.textContent = '';
                clear(qcBox);
                qcBox.classList.remove('hidden');
                qcBox.appendChild(h('div', { class: 'dim' }, 'On your phone: Huefin → Settings → Quick Connect, and enter'));
                qcBox.appendChild(h('div', { class: 'qc' }, start.Code));
                qcBox.appendChild(h('div', { class: 'dim' }, 'Waiting for approval…'));
                const poll = (): Promise<void> => delay(3000).then(() => {
                    if (run !== qcRun) return;
                    return c.quickConnectState(start.Secret).then(st => {
                        if (run !== qcRun) return;
                        if (st && st.Authenticated) return c.quickConnectFinish(start.Secret).then(auth => finish(found.url, found.name, auth));
                        return poll();
                    });
                });
                return poll();
            });
        }).catch(e => {
            qcBox.classList.add('hidden');
            fail(e && e.status === 401 ? new Error('Quick Connect is turned off on this server (Dashboard → General).') : e);
        });
    }

    const form = h('div', { class: 'form' },
        h('div', { class: 'field' }, h('label', null, 'Server'), server),
        h('div', { class: 'field' }, h('label', null, 'Username'), user),
        h('div', { class: 'field' }, h('label', null, 'Password'), pass),
        button('Sign In', signIn, { primary: true }),
        button('Sign in with Quick Connect', quickConnect),
        adding ? button('Cancel', () => Nav.pop()) : null,
        err);

    const el = h('div', { class: 'screen glow' },
        h('div', { class: 'brandside' },
            h('img', { src: 'img/mark.png' }),
            h('div', { class: 'wordmark' }, 'Huefin'),
            h('div', { class: 'dim', style: { fontSize: '32px' } }, adding ? 'Add someone to this TV' : 'Connect to your Jellyfin server'),
            qcBox),
        form);

    return {
        el,
        start: () => (server.value ? user : server),
        destroy: () => { qcRun++; },
        onBack: () => { if (busy && qcRun) { qcRun++; busy = false; qcBox.classList.add('hidden'); err.textContent = ''; return true; } return false; },
    };
}
