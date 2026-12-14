// Settings: playback quality, sound formats your setup handles, subtitles, profiles, and what this TV can play.

const QUALITIES = [
    { label: 'Maximum (original file)', bps: 200000000 }, { label: '80 Mbps', bps: 80000000 }, { label: '40 Mbps', bps: 40000000 },
    { label: '20 Mbps', bps: 20000000 }, { label: '10 Mbps', bps: 10000000 }, { label: '4 Mbps', bps: 4000000 },
];
const Prefs = {
    bitrate(): number { return Store.get('quality', QUALITIES[0].bps); },
    subs(): string { return Store.get('subs.mode', 'default'); },        // default | off | always
    subSize(): number { return Store.get('subs.size', 46); },
    skipIntro(): string { return Store.get('skip.intro', 'ask'); },       // ask | auto | off
    autoNext(): boolean { return Store.get('autoNext', true); },
    askWho(): boolean { return Store.get('askWho', true); },
};

function settingsScreen(): Page {
    const page = scrollPage('settings');
    const body = h('div', { class: 'set' });
    page.inner.appendChild(h('div', { class: 'page-title' }, 'Settings'));
    page.inner.appendChild(body);

    function row(label: string, value: string, onClick: () => void): HTMLElement {
        return h('div', { class: 'srow f', onclick: onClick }, label, h('span', { class: 'v' }, value));
    }
    function choose<T>(title: string, opts: { label: string; value: T; sub?: string }[], current: T, save: (v: T) => void): void {
        menu(title, opts.map(o => ({ label: o.label, sub: o.sub, on: o.value === current, action: () => { save(o.value); render(); } })));
    }
    const autoLabel = (key: string, byYear: boolean) => {
        const v = Store.get(key, 'auto');
        return v === 'auto' ? 'Automatic (' + (byYear ? 'on' : 'off') + ' for this TV)' : v === 'on' ? 'On' : 'Off';
    };

    function render(): void {
        const keep = Nav.current() && body.contains(Nav.current()!) ? Array.prototype.indexOf.call(body.querySelectorAll('.f'), Nav.current()) : -1;
        clear(body);
        const d = Device.get();
        const q = QUALITIES.find(x => x.bps === Prefs.bitrate()) || QUALITIES[0];
        body.appendChild(h('h2', null, 'Playback'));
        body.appendChild(row('Streaming quality', q.label, () => choose('Streaming quality', QUALITIES.map(x => ({ label: x.label, value: x.bps })), Prefs.bitrate(), v => Store.set('quality', v))));
        body.appendChild(h('div', { class: 'note' }, 'At Maximum the TV plays the original file whenever it can: full Dolby Vision, HDR and Atmos, nothing converted. Lower it only for a slow connection away from home.'));
        const onOff = [{ label: 'Automatic', value: 'auto' }, { label: 'On', value: 'on' }, { label: 'Off', value: 'off' }];
        body.appendChild(row('DTS sound', autoLabel('audio.dts', Device.dtsDefault()), () => choose('DTS sound', onOff, Store.get('audio.dts', 'auto'), v => Store.set('audio.dts', v))));
        body.appendChild(row('Dolby TrueHD (Blu-ray Atmos)', autoLabel('audio.truehd', Device.trueHdDefault()), () => choose('Dolby TrueHD', onOff, Store.get('audio.truehd', 'auto'), v => Store.set('audio.truehd', v))));
        body.appendChild(h('div', { class: 'note' }, 'When a sound format is off, the server converts just the sound (to Dolby Digital Plus); the picture stays untouched. TrueHD needs a soundbar or receiver connected by eARC.'));
        // Languages: saved on your Jellyfin account, so they're the same on every device.
        const langNote = h('div', { class: 'note' }, 'Used for everything you play, on every device you sign in to. Change tracks in the player any time.');
        const langRows = h('div', null, row('Audio language', '…', () => undefined));
        body.appendChild(langRows);
        TrackLangs.load().then(() => {
            clear(langRows);
            const saveLang = (change: { [k: string]: any }) => {
                Store.set('subs.mode', 'default');   // the account's choice decides (an older setting on this TV did before)
                TrackLangs.save(change).then(() => render()).catch(() => toast("Couldn't save that to your account."));
            };
            const langs = LANGUAGES.map(l => ({ label: l[1], value: l[0] }));
            langRows.appendChild(row('Audio language', TrackLangs.audio() ? TrackLangs.name(TrackLangs.audio()) : 'File default', () => choose('Audio language',
                [{ label: 'File default', value: '' }].concat(langs), TrackLangs.audio(), v => saveLang({ AudioLanguagePreference: v, PlayDefaultAudioTrack: !v }))));
            const modeName = (SUB_MODES.filter(m => m[0] === TrackLangs.mode())[0] || ['', 'Jellyfin default'])[1];
            langRows.appendChild(row('Subtitles', modeName, () => choose('Subtitles', SUB_MODES.map(m => ({ label: m[1], value: m[0] })), TrackLangs.mode(),
                v => saveLang({ SubtitleMode: v }))));
            langRows.appendChild(row('Subtitle language', TrackLangs.subtitle() ? TrackLangs.name(TrackLangs.subtitle()) : 'Any', () => choose('Subtitle language',
                langs, TrackLangs.subtitle(), v => saveLang({ SubtitleLanguagePreference: v }))));
            if (keep >= 0) { const items = body.querySelectorAll('.f'); if (items[keep]) Nav.focus(items[keep] as HTMLElement, { noScroll: true }); }
        }).catch(() => { clear(langRows); langRows.appendChild(h('div', { class: 'note' }, "Couldn't load your language choices.")); });
        body.appendChild(langNote);
        body.appendChild(row('Subtitle size', { 38: 'Small', 46: 'Medium', 56: 'Large', 66: 'Extra large' }[Prefs.subSize()] || 'Medium', () => choose('Subtitle size', [
            { label: 'Small', value: 38 }, { label: 'Medium', value: 46 }, { label: 'Large', value: 56 }, { label: 'Extra large', value: 66 }], Prefs.subSize(), v => Store.set('subs.size', v))));
        body.appendChild(row('Skip intros and credits', { ask: 'Show a Skip button', auto: 'Skip intros automatically', off: 'Off' }[Prefs.skipIntro()] || '', () => choose('Skip intros and credits', [
            { label: 'Show a Skip button', value: 'ask', sub: 'Skip Intro, Skip Recap and Skip Credits, when the server knows where they are' },
            { label: 'Skip intros automatically', value: 'auto', sub: 'Intros, recaps and previews; credits still show a button (or Up Next)' },
            { label: 'Off', value: 'off' }], Prefs.skipIntro(), v => Store.set('skip.intro', v))));
        body.appendChild(row('Watch Together', SyncPlay.inGroup() ? 'In a group' : 'Join a group', () => SyncPlay.openMenu(null)));
        body.appendChild(row('Huefin Rewind', 'Your year of watching', () => Nav.push(rewindHub())));
        body.appendChild(row('Send feedback', 'A bug, an idea, anything', () => Nav.push(feedbackScreen())));
        body.appendChild(h('div', { class: 'note' }, 'Watch in sync with friends on other Huefin or Jellyfin apps (SyncPlay). To start a group, play something and choose ▼ → Watch Together.'));
        body.appendChild(row('Play the next episode', Prefs.autoNext() ? 'Automatically' : 'Ask', () => { Store.set('autoNext', !Prefs.autoNext()); render(); }));

        body.appendChild(h('h2', null, 'Profiles'));
        if (session) body.appendChild(row('Signed in as', session.userName + ' · ' + session.serverName, () => Nav.push(profilesScreen(false))));
        body.appendChild(row('Switch profile', Accounts.list().length + ' on this TV', () => Nav.push(profilesScreen(false))));
        body.appendChild(row('Ask who’s watching when Huefin opens', Prefs.askWho() ? 'On' : 'Off', () => { Store.set('askWho', !Prefs.askWho()); render(); }));
        body.appendChild(row('Add someone', '', () => Nav.push(loginScreen(true))));
        body.appendChild(row('Sign out', '', () => confirmBox('Sign out?', 'You can sign back in any time.', 'Sign out', () => Accounts.signOut())));

        body.appendChild(h('h2', null, 'This TV'));
        body.appendChild(row('Model', d.model + (d.sdkText ? ' · webOS ' + d.sdkText : ''), () => undefined));
        body.appendChild(row('Dolby Vision', d.dolbyVision ? 'Yes' : 'No', () => undefined));
        const prof = Device.profile(Prefs.bitrate());
        const dp = prof.DirectPlayProfiles[0];
        body.appendChild(h('div', { class: 'note' }, 'Plays untouched: ' + String(dp.VideoCodec).toUpperCase().split(',').join(', ') + ' video; '
            + String(dp.AudioCodec).toUpperCase().split(',').filter((c: string) => !/PCM|LPCM|MP2|MLP|DCA/.test(c)).join(', ') + ' sound; MKV, MP4 and TS files.'));
        body.appendChild(row('Huefin', 'Version ' + VERSION, () => undefined));
        body.appendChild(row('Open-source licences', '', () => Nav.push(licencesScreen())));
        const items = body.querySelectorAll('.f');
        if (keep >= 0 && items[keep]) Nav.focus(items[keep] as HTMLElement, { noScroll: true });
    }
    render();
    return { el: page.el, keep: true, onShow: render, start: () => body.querySelector('.f') as HTMLElement };
}

/** "Send feedback": type anything (the TV's keyboard opens) and it goes to whoever runs this server, on the Huefin DJ
 *  plugin's page in the server's dashboard, with the app version and TV so a problem is easy to trace. */
function feedbackScreen(): Page {
    const box = h('input', { type: 'text', class: 'f', placeholder: 'Found a bug? Have an idea? Anything goes.', autocomplete: 'off', spellcheck: 'false' }) as HTMLInputElement;
    const note = h('div', { class: 'note' }, 'This goes to whoever runs this Jellyfin server. Huefin adds the app version and TV, so a problem is easier to track down.');
    let busy = false;
    function sendIt(): void {
        const text = box.value.trim();
        if (!text || busy) return;
        busy = true; note.textContent = 'Sending…';
        api.send('HuefinDJ/Feedback', { Text: text, App: 'Huefin for LG TV', Version: VERSION, Device: Device.name(), Screen: '' })
            .then(() => { box.value = ''; note.textContent = 'Thanks! Your feedback was sent.'; })
            .catch(() => { note.textContent = "Couldn't send it. The server needs the Huefin DJ plugin (the admin can add it under Dashboard → Plugins)."; })
            .then(() => { busy = false; });
    }
    (box as any).onsubmit = sendIt;
    const form = h('div', { class: 'form' },
        h('div', { class: 'field' }, h('label', null, 'Your feedback'), box),
        button('Send', sendIt, { primary: true }),
        button('Back', () => Nav.pop()),
        note);
    const el = h('div', { class: 'screen glow' },
        h('div', { class: 'brandside' },
            h('img', { src: 'img/mark.png' }),
            h('div', { class: 'wordmark' }, 'Feedback'),
            h('div', { class: 'dim', style: { fontSize: '32px' } }, 'A bug, an idea, anything')),
        form);
    return { el, start: () => box };
}
