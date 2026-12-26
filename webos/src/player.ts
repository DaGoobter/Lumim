// The player. Files the TV plays natively go straight from the server to the TV's own video pipeline (Direct Play):
// that's what gives true Dolby Vision, HDR10, HLG and Atmos, with the TV switching modes by itself. Anything else
// the server converts (only what has to be), and the TV plays its HLS stream.
//
// Remote: any key shows the controls (they hide again after 5 s without one, paused too; paused, the show's story and cast then appear). OK pauses/plays, ◀ ▶ skip 10 s (hold to go faster), ▼ opens Audio / Subtitles / Quality / Speed / Previous & Next Episode / Episodes (the whole show: ◀ ▶ switch season) / Chapters / Info / Send a playback report, Back closes.
// Chapters show as ticks on the time bar, with the chapter's name next to the time.

interface Cue { start: number; end: number; text: string; }

/** When someone last pressed a remote key, and how many episodes have played by themselves since then. */
const Activity = (() => {
    let at = Date.now();
    let autoplays = 0;
    function poke(): void { at = Date.now(); autoplays = 0; }
    document.addEventListener('keydown', poke, true);
    document.addEventListener('click', poke, true);        // Magic Remote pointer
    document.addEventListener('mousewheel', poke, true);
    return { poke, idleMs: () => Date.now() - at, autoplays: () => autoplays, autoplayed: () => { autoplays++; } };
})();

/** "Are you still watching?" after 3 episodes in a row AND 2 hours with no remote input, or 3 hours of Live TV with no input. */
const StillWatching = {
    EPISODES: 3,
    IDLE_MS: 2 * 3600000,
    LIVE_MS: 3 * 3600000,
    ANSWER_SEC: 60,
    /** Shows the question; no answer in 60 s counts as Stop. Returns a function that takes it away without answering. */
    ask(onContinue: () => void, onStop: () => void): () => void {
        let done = false, left = StillWatching.ANSWER_SEC;
        const count = h('div', { class: 'dim', style: { fontSize: '24px', marginTop: '30px' } });
        const tickText = () => { count.textContent = 'Stopping in ' + left + ' s'; };
        let close: () => void = () => undefined;
        const timer = window.setInterval(() => { left--; tickText(); if (left <= 0) finish(false); }, 1000);
        function finish(go: boolean): void {
            if (done) return;
            done = true; clearInterval(timer); close();
            if (go) onContinue(); else onStop();
        }
        tickText();
        const el = h('div', { class: 'overlay' }, h('div', { class: 'stillbox' },
            h('div', { class: 'q' }, 'Are you still watching?'),
            h('div', { class: 'buttons' },
                button('Continue', () => finish(true), { primary: true, icon: '▶' }),
                button('Stop', () => finish(false), { icon: '■' })),
            count));
        close = Nav.openModal(el, () => finish(true));   // Back = someone's there, carry on
        return () => { if (done) return; done = true; clearInterval(timer); close(); };
    },
};

/** The sleep timer: stops playback after a while, or at the end of what's playing. It carries over to the next episode. */
const Sleep = {
    at: 0,             // when to stop (ms), 0 = off
    atEnd: false,      // stop when this episode / video ends
    clear(): void { Sleep.at = 0; Sleep.atEnd = false; },
    label(): string {
        if (Sleep.atEnd) return 'Sleep · end';
        if (Sleep.at) return 'Sleep · ' + Math.max(1, Math.ceil((Sleep.at - Date.now()) / 60000)) + ' min';
        return 'Sleep timer';
    },
};

/** The player's Quality menu: the same choices in every Huefin app. Maximum is the Settings maximum (the original file). */
const PLAYER_QUALITIES = [
    { label: 'Maximum (original file)', bps: QUALITIES[0].bps }, { label: '40 Mbps', bps: 40000000 }, { label: '20 Mbps', bps: 20000000 },
    { label: '10 Mbps', bps: 10000000 }, { label: '8 Mbps', bps: 8000000 }, { label: '4 Mbps', bps: 4000000 }, { label: '2 Mbps', bps: 2000000 },
];
const SPEEDS = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2];
function speedText(s: number): string { return s === 1 ? 'Normal' : s + '×'; }

/** A short diary of one playback (what was asked for, what the server answered, what went wrong), sent to your own
 *  server only when you choose "Send a playback report". Keys and tokens are taken out first. */
function playbackDiary(title: string) {
    const opened = Date.now();
    const lines: string[] = [];
    function clean(s: string): string {
        return s.replace(/(api_key|apikey|x-emby-token|access_token|token)="[^"]*"/gi, '$1="…"')
            .replace(/(api_key|apikey|x-emby-token|access_token|token|authorization)=[^&\s",)]+/gi, '$1=…');
    }
    function note(s: string): void {
        if (lines.length >= 300) lines.splice(0, 1);
        const t = (Date.now() - opened) / 1000;
        lines.push(('       ' + t.toFixed(2)).slice(-7) + 's  ' + clean(s));
    }
    function send(extra: string): Promise<any> {
        if (extra) note(extra);
        const d = Device.get();
        let text = 'Huefin problem report · LG webOS (' + Device.name() + (d.sdkText ? ', webOS ' + d.sdkText : '') + ') · build ' + VERSION + '\n'
            + 'Title: ' + title + '\nWhat went wrong: sent by you from the player\n\n' + lines.join('\n') + '\n';
        text = clean(text);
        if (session && session.token) text = text.split(session.token).join('…');
        return api.clientLog(text);
    }
    return { note, send };
}

const SKIP_LABELS:{ [type: string]: string } = { Intro: 'Skip Intro', Recap: 'Skip Recap', Preview: 'Skip Preview', Commercial: 'Skip Ad', Outro: 'Skip Credits' };

/** A list to play through in order (a playlist, an album): ⏮ ⏭ and CH+ CH− move along it. */
interface Queue { items: Item[]; index: number; name?: string; }

const Player = (() => {
    let active: ReturnType<typeof build> | null = null;

    let replacing = false;
    /** The last player's goodbye to the server (stop report, end of conversion, Live TV stream closed). */
    let lastClose: Promise<any> = Promise.resolve();
    let lastClosedAt = 0;
    /** Quality picked in the player (0 = the Settings one). It carries over to the next episode, not into Settings. */
    let sessionBitrate = 0;

    function open(item: Item, startTicks: number, mediaSourceId?: string, queue?: Queue): void {
        const prev = active;
        // The old player stops completely first (its video, its stream on the server, its tuner), so the next
        // channel or episode never overlaps it and a single-tuner setup can tune the new channel.
        if (prev) { replacing = true; prev.close(false); replacing = false; }
        active = build(item, startTicks, mediaSourceId, queue && queue.items.length > 1 ? queue : null);
        // The next episode (or channel) takes the old player's place, so Back goes where you came from.
        if (prev && Nav.top() === prev.screen) { Nav.replace(active.screen); return; }
        Nav.push(active.screen);
    }

    function build(item: Item, startTicks: number, mediaSourceId: string | undefined, q: Queue | null) {
        const video = h('video', { preload: 'auto' }) as HTMLVideoElement;
        const subsEl = h('div', { class: 'subs' });
        const spinner = h('div', { class: 'spinner' });
        const title = h('div', { class: 'ptitle' }, itemTitle(item));
        const sub = h('div', { class: 'psub' }, episodeLabel(item) || (item.CurrentProgram && item.CurrentProgram.Name) || [item.ProductionYear, runtimeText(item.RunTimeTicks)].filter(Boolean).join(' · '));
        const clock = h('div', { class: 'clock' }, timeOfDay());
        const posBar = h('div', { class: 'pos' }), bufBar = h('div', { class: 'buf' }), knob = h('div', { class: 'knob' });
        const segLayer = h('div'), chapLayer = h('div');
        const timeline = h('div', { class: 'timeline' }, bufBar, segLayer, posBar, chapLayer, knob);
        const tLeft = h('span'), tRight = h('span', { class: 'r' });
        const times = h('div', { class: 'times' }, tLeft, tRight);
        const controls = h('div', { class: 'controls' });
        const chrome = h('div', { class: 'chrome' }, title, sub, clock, timeline, times, controls);
        const seekHint = h('div', { class: 'seekhint hidden' });
        const thumbPic = h('div', { class: 'pic' }), thumbTime = h('div', { class: 'tt' }), thumbChap = h('div', { class: 'tc' });
        const thumb = h('div', { class: 'trick hidden' }, thumbPic, thumbTime, thumbChap);
        const skipBox = h('div', { class: 'skip' });
        const infoBox = h('div', { class: 'info hidden' });
        const upNextBox = h('div', { class: 'upnext hidden' });
        const pausedBox = h('div', { class: 'paused hidden' });
        const el = h('div', { class: 'player' }, video, subsEl, pausedBox, chrome, seekHint, thumb, skipBox, upNextBox, infoBox, spinner);

        let src: MediaSource | null = null;
        let playSession = '';
        let method = 'DirectPlay';
        let audioIndex: number | undefined;
        let subIndex = -1;
        let cues: Cue[] = [];
        let startSec = startTicks / 10000000;
        let duration = (item.RunTimeTicks || 0) / 10000000;
        let started = false, closed = false, retried = false;
        let hideTimer = 0, tick = 0, reportTimer = 0, seekTimer = 0;
        let pendingSeek: number | null = null;
        let controlsOpen = false;
        let segments: { Type: string; StartTicks: number; EndTicks: number }[] = [];
        let skipped: { [k: string]: boolean } = {};
        let nextEp: Item | null | undefined;
        let nextEpLoaded = false;
        let upNextShown = false, upNextCancelled = false;
        let loadRun = 0;
        let tracksChosen = false;
        let pictureSubsSkipped = false;
        let stillCancel: (() => void) | null = null;
        const isLive = item.Type === 'TvChannel';
        const isAudio = item.Type === 'Audio' || item.MediaType === 'Audio';
        let speed = 1;
        let reportSent = false, stalls = 0;
        const diary = playbackDiary(itemTitle(item) + (episodeLabel(item) ? ' · ' + episodeLabel(item) : ''));
        diary.note('opened ' + (item.Type || '?') + ' ' + item.Id + ' at ' + Math.round(startTicks / 1e7) + ' s');

        // ---- Music: a now-playing screen (artwork, song, artist, album, progress, ⏮ ▶ ⏭) and lyrics ----
        const npPos = h('i'), npT1 = h('span'), npT2 = h('span', { class: 'r' });
        const npButtons = h('div', { class: 'np-buttons' });
        const lyrLines = h('div', { class: 'lyr-lines' });
        const lyrBox = h('div', { class: 'np-lyrics hidden' }, lyrLines);
        const np = h('div', { class: 'np' });
        let lyrics: { t: number; text: string }[] = [];
        let lyricsSynced = false, lyricAt = -2, lyricY = 0;
        let lyricsOpen = Store.get<boolean>('lyrics.open', true);
        if (isAudio) {
            const art = item.ImageTags && item.ImageTags.Primary ? api.image(item.Id, 'Primary', item.ImageTags.Primary, 800)
                : (item.AlbumId && item.AlbumPrimaryImageTag ? api.image(item.AlbumId, 'Primary', item.AlbumPrimaryImageTag, 800) : null);
            const artist = (item.Artists && item.Artists.length ? item.Artists.join(', ') : item.AlbumArtist) || '';
            np.appendChild(h('div', { class: 'np-bg', style: art ? { backgroundImage: 'url("' + art + '")' } : null }));
            np.appendChild(h('div', { class: 'np-shade' }));
            np.appendChild(h('div', { class: 'np-art' }, img(art, '♪')));
            np.appendChild(lyrBox);
            np.appendChild(h('div', { class: 'np-info' },
                q && q.name ? h('div', { class: 'np-from' }, 'Playing from ' + q.name + '  ·  ' + (q.index + 1) + ' of ' + q.items.length) : null,
                h('div', { class: 'np-title' }, item.Name || ''),
                artist ? h('div', { class: 'np-artist' }, artist) : null,
                item.Album ? h('div', { class: 'np-album' }, item.Album + (item.ProductionYear ? ' · ' + item.ProductionYear : '')) : null,
                h('div', { class: 'np-bar' }, npPos), h('div', { class: 'np-times' }, npT1, npT2), npButtons));
            el.classList.add('audio');
            el.insertBefore(np, chrome);
        }

        function audioButtons(): void {
            if (!isAudio) return;
            const cur = Nav.current();
            const keep = cur && npButtons.contains(cur) ? cur.getAttribute('data-k') : null;
            clear(npButtons);
            const add = (k: string, b: HTMLElement) => { b.setAttribute('data-k', k); npButtons.appendChild(b); };
            if (q && q.index > 0) add('prev', button('', () => playQueueAt(q.index - 1), { icon: '⏮', iconOnly: true }));
            else add('prev', button('', () => seekTo(0), { icon: '⏮', iconOnly: true }));
            add('play', button('', togglePause, { icon: video.paused ? '▶' : '❚❚', iconOnly: true, primary: true }));
            if (q && q.index < q.items.length - 1) add('next', button('', () => playQueueAt(q.index + 1), { icon: '⏭', iconOnly: true }));
            if (lyrics.length) add('lyrics', button(lyricsOpen ? 'Hide Lyrics' : 'Lyrics', toggleLyrics, { icon: '❝' }));
            add('sleep', button(Sleep.label(), pickSleep, { icon: '☾' }));
            if (keep && !Nav.hasModal() && Nav.top() === screen) {
                const again = npButtons.querySelector('[data-k="' + keep + '"]') as HTMLElement;
                Nav.focus(again || npButtons.querySelector('[data-k="play"]') as HTMLElement);
            }
        }

        /** GET Audio/{id}/Lyrics: timed lines follow the song, plain ones you read with ▲ ▼. None (404): no Lyrics button. */
        // A line that's only a web address is an uploader's ad stored in the music file, not lyrics: left out.
        function loadLyrics(): void {
            api.get('Audio/' + item.Id + '/Lyrics').then((r: any) => {
                if (closed) return;
                const lines = ((r && r.Lyrics) || []) as { Text?: string; Start?: number }[];
                lyrics = lines.filter(l => typeof l.Text === 'string' && !/^\s*(https?:\/\/|www\.|t\.me\/)\S+\s*$/i.test(l.Text)).map(l => ({ t: typeof l.Start === 'number' ? l.Start / 1e7 : -1, text: l.Text || '' }));
                if (!lyrics.some(l => !!l.text.trim())) lyrics = [];
                lyricsSynced = lyrics.length > 0 && lyrics.filter(l => l.t >= 0).length >= lyrics.length / 2;
                clear(lyrLines);
                lyrics.forEach(l => lyrLines.appendChild(h('div', { class: 'lyr' + (lyricsSynced ? '' : ' plain') }, l.text || ' ')));
                showLyrics();
                audioButtons();
            }).catch(() => undefined);
        }
        function showLyrics(): void {
            const on = lyricsOpen && lyrics.length > 0;
            lyrBox.classList.toggle('hidden', !on);
            np.classList.toggle('with-lyrics', on);
            lyricAt = -2;
            if (on && !lyricsSynced) setLyricY(0);
        }
        function toggleLyrics(): void { lyricsOpen = !lyricsOpen; Store.set('lyrics.open', lyricsOpen); showLyrics(); audioButtons(); }
        function setLyricY(y: number): void {
            const max = Math.max(0, lyrLines.offsetHeight - lyrBox.offsetHeight + 40);
            lyricY = Math.max(-max, Math.min(0, y));
            lyrLines.style.transform = lyrLines.style.webkitTransform = 'translateY(' + lyricY + 'px)';
        }
        function scrollLyrics(dir: number): void { if (lyrics.length && lyricsOpen && !lyricsSynced) setLyricY(lyricY - dir * 180); }
        function renderAudio(t: number, d: number): void {
            npPos.style.width = (d ? Math.min(100, t / d * 100) : 0) + '%';
            npT1.textContent = clockText(t);
            npT2.textContent = d ? '-' + clockText(Math.max(0, d - t)) : '';
            if (!lyricsSynced || !lyricsOpen || !lyrics.length) return;
            // The line being sung, kept in the middle of the box.
            let k = -1;
            for (let i = 0; i < lyrics.length; i++) if (lyrics[i].t >= 0 && lyrics[i].t <= t + 0.2) k = i;
            if (k === lyricAt) return;
            lyricAt = k;
            const els = lyrLines.children;
            for (let i = 0; i < els.length; i++) (els[i] as HTMLElement).className = 'lyr' + (i === k ? ' on' : i < k ? ' past' : '');
            const line = els[Math.max(0, k)] as HTMLElement | undefined;
            if (line) {
                lyricY = Math.min(0, lyrBox.offsetHeight / 2 - line.offsetTop - line.offsetHeight / 2);
                lyrLines.style.transform = lyrLines.style.webkitTransform = 'translateY(' + lyricY + 'px)';
            }
        }

        // ---- What comes next: the next in the playlist/album, else a show's next episode ----
        function findNext(): Promise<Item | null> {
            if (q) return Promise.resolve(q.items[q.index + 1] || null);
            return item.Type === 'Episode' ? api.episodeAfter(item) : Promise.resolve(null);
        }
        function hasUpNext(): boolean { return !isAudio && (item.Type === 'Episode' || !!q) && !SyncPlay.controls(sync); }
        function playNext(n: Item): void {
            if (q) Player.open(n, 0, undefined, { items: q.items, index: q.index + 1, name: q.name });
            else Player.open(n, resumeTicks(n));
        }
        // ---- A show's episodes: previous episode, and the whole season to pick from ----
        let showEpisodes: Item[] | null = null;
        function allEpisodes(): Promise<Item[]> {
            if (showEpisodes) return Promise.resolve(showEpisodes);
            if (!item.SeriesId) return Promise.resolve([]);
            return api.episodes(item.SeriesId).then(list => (showEpisodes = list)).catch(() => []);
        }
        function playPreviousEpisode(): void {
            allEpisodes().then(list => {
                let k = -1;
                for (let i = 0; i < list.length; i++) if (list[i].Id === item.Id) k = i;
                if (k > 0) Player.open(list[k - 1], 0);
                else { seekTo(0); toast('This is the first episode.'); }
            });
        }
        // The whole show, right in the player: ◀ ▶ switch season (each season's episodes are fetched once), ▲ ▼ pick an
        // episode, OK plays it. It opens on the season that's playing, on the episode that's playing.
        let seasonList: Item[] | null = null;
        const seasonEps: { [seasonId: string]: Item[] } = {};
        function loadSeasons(): Promise<Item[]> {
            if (seasonList) return Promise.resolve(seasonList);
            if (!item.SeriesId) return Promise.resolve([]);
            return api.seasons(item.SeriesId).then(l => (seasonList = l)).catch(() => [] as Item[]);
        }
        function loadSeasonEpisodes(s: Item): Promise<Item[]> {
            if (seasonEps[s.Id]) return Promise.resolve(seasonEps[s.Id]);
            return api.episodes(item.SeriesId!, s.Id).then(l => (seasonEps[s.Id] = l));
        }
        function episodeOption(e: Item, onPick: () => void): HTMLElement {
            const subText = e.Id === item.Id ? 'Playing now' : [runtimeText(e.RunTimeTicks), e.UserData && e.UserData.Played ? 'Watched' : null].filter(Boolean).join(' · ');
            return h('div', { class: 'mi f' + (e.Id === item.Id ? ' on' : ''), onclick: onPick },
                (e.IndexNumber != null ? e.IndexNumber + '. ' : '') + (e.Name || ''), subText ? h('div', { class: 'sub' }, subText) : null);
        }
        function pickEpisode(): void {
            loadSeasons().then(seasons => {
                if (closed) return;
                if (!seasons.length) { pickEpisodeFlat(); return; }
                let k = seasons.findIndex(s => s.Id === item.SeasonId);
                if (k < 0) k = seasons.findIndex(s => s.IndexNumber === item.ParentIndexNumber);
                if (k < 0) k = 0;
                let run = 0;
                let closeIt: () => void = () => undefined;
                const strip = h('div', { class: 'in' });
                const stripBox = h('div', { class: 'seasons' }, strip);
                const chips = seasons.map((s, j) => h('span', { onclick: () => showSeason(j) }, s.Name || ('Season ' + (s.IndexNumber != null ? s.IndexNumber : j + 1))));
                chips.forEach(c => strip.appendChild(c));
                const list = h('div', { class: 'vlist' });
                const el = h('div', { class: 'overlay' }, h('div', { class: 'menu eps' },
                    h('h3', null, item.SeriesName || 'Episodes', seasons.length > 1 ? h('span', { class: 'hint' }, '◀ ▶  Season') : null),
                    stripBox, h('div', { class: 'items' }, list)));
                el.onclick = (ev: MouseEvent) => { if (ev.target === el) closeIt(); };
                function showSeason(i: number): void {
                    if (i < 0 || i >= seasons.length) return;
                    k = i;
                    const my = ++run;
                    chips.forEach((c, j) => { c.className = j === i ? 'on' : ''; });
                    // Keep the chosen season's name in view.
                    const c = chips[i], boxW = stripBox.offsetWidth;
                    const tx = boxW && c.offsetLeft + c.offsetWidth > boxW ? boxW - c.offsetLeft - c.offsetWidth : 0;
                    strip.style.transform = strip.style.webkitTransform = 'translateX(' + tx + 'px)';
                    clear(list);
                    list.setAttribute('data-ty', '0');
                    list.style.transform = list.style.webkitTransform = '';
                    list.appendChild(h('div', { class: 'mi dim' }, 'Loading…'));
                    const season = seasons[i];
                    loadSeasonEpisodes(season).then(eps => {
                        if (my !== run || closed) return;
                        clear(list);
                        if (!eps.length) { list.appendChild(h('div', { class: 'mi dim' }, 'No episodes in this season.')); Nav.blur(); return; }
                        let mine: HTMLElement | null = null;
                        eps.forEach(e => {
                            const row = episodeOption(e, () => { closeIt(); if (e.Id !== item.Id) Player.open(e, resumeTicks(e)); });
                            list.appendChild(row);
                            if (e.Id === item.Id) mine = row;
                        });
                        Nav.focus(mine || list.firstChild as HTMLElement);
                    }).catch(() => {
                        if (my !== run || closed) return;
                        clear(list);
                        list.appendChild(h('div', { class: 'mi dim' }, 'Couldn’t load this season.'));
                        Nav.blur();
                    });
                }
                closeIt = Nav.openModal(el, () => { run++; }, (code: number) => {
                    if (code === Key.LEFT) { showSeason(k - 1); return true; }
                    if (code === Key.RIGHT) { showSeason(k + 1); return true; }
                    return false;
                });
                showSeason(k);
            });
        }
        /** No seasons from the server (a show without season folders): the playing season's episodes, in a plain list. */
        function pickEpisodeFlat(): void {
            allEpisodes().then(list => {
                const season = list.filter(e => item.SeasonId ? e.SeasonId === item.SeasonId : e.ParentIndexNumber === item.ParentIndexNumber);
                if (!season.length) { toast('No other episodes found.'); return; }
                menu((item.SeriesName || 'Episodes') + (item.ParentIndexNumber != null ? ' · Season ' + item.ParentIndexNumber : ''), season.map(e => ({
                    label: (e.IndexNumber != null ? e.IndexNumber + '. ' : '') + (e.Name || ''),
                    sub: e.Id === item.Id ? 'Playing now' : [runtimeText(e.RunTimeTicks), e.UserData && e.UserData.Played ? 'Watched' : null].filter(Boolean).join(' · ') || undefined,
                    on: e.Id === item.Id,
                    action: () => { if (e.Id !== item.Id) Player.open(e, resumeTicks(e)); },
                })));
            });
        }

        // ---- Paused: the show or film, its story and cast, once the controls fade ----
        let details: Item | null = null;
        if (!isLive && !isAudio) api.item(item.Id).then(d => { details = d; setChapters(d); }).catch(() => undefined);
        function showPaused(): void {
            if (isLive || isAudio || !details || !video.paused || closed) return;
            const d = details;
            clear(pausedBox);
            const box = h('div', { class: 'pbox' });
            box.appendChild(h('div', { class: 'plabel' }, 'Paused'));
            if (d.Type === 'Episode') {
                box.appendChild(h('div', { class: 'ptitle2' }, d.SeriesName || ''));
                box.appendChild(h('div', { class: 'pep' }, [episodeLabel(d), d.Name].filter(Boolean).join(' · ')));
            } else box.appendChild(h('div', { class: 'ptitle2' }, d.Name || ''));
            const meta = [d.ProductionYear ? String(d.ProductionYear) : null, d.OfficialRating || null, runtimeText(d.RunTimeTicks)].filter(Boolean).join('   ·   ');
            if (meta) box.appendChild(h('div', { class: 'pmeta' }, meta));
            if (d.Overview) box.appendChild(h('div', { class: 'pover' }, d.Overview));
            const cast = (d.People || []).filter(p => p.Type === 'Actor' || p.Type === 'GuestStar').slice(0, 6);
            if (cast.length) {
                const row = h('div', { class: 'pcast' });
                cast.forEach(p => row.appendChild(h('div', { class: 'pperson' },
                    h('div', { class: 'pface' }, p.PrimaryImageTag ? img(api.image(p.Id, 'Primary', p.PrimaryImageTag, 200)) : null),
                    h('div', { class: 'pname' }, p.Name),
                    p.Role ? h('div', { class: 'prole' }, p.Role) : null)));
                box.appendChild(row);
            }
            pausedBox.appendChild(box);
            pausedBox.classList.remove('hidden');
        }
        function hidePaused(): void { pausedBox.classList.add('hidden'); }

        // ---- Chapters (from the file or the server's chapter images): ticks on the time bar, the name by the time, ▼ → Chapters ----
        let chapters: { start: number; name: string }[] = [];
        function setChapters(d: Item): void {
            const list = (d.Chapters || []).map((c, i) => ({ start: Math.max(0, (c.StartPositionTicks || 0) / 1e7), name: (c.Name || '').trim() || 'Chapter ' + (i + 1) }));
            list.sort((a, b) => a.start - b.start);
            chapters = list.length > 1 ? list : [];
            renderChapters();
            if (controlsOpen && !Nav.hasModal()) openControls();   // the Chapters button appears
        }
        function renderChapters(): void {
            clear(chapLayer);
            const d = duration;
            if (!d) return;
            for (const c of chapters) {
                if (c.start < 1 || c.start >= d) continue;   // the first one starts at 0: no tick there
                chapLayer.appendChild(h('div', { class: 'chap', style: { left: c.start / d * 100 + '%' } }));
            }
        }
        function chapterAt(sec: number): number {
            let k = -1;
            for (let i = 0; i < chapters.length; i++) if (chapters[i].start <= sec + 0.05) k = i;
            return k;
        }
        function chapterName(sec: number): string { const k = chapterAt(sec); return k >= 0 ? chapters[k].name : ''; }
        /** "12:34   ·   The Heist" — the time, and the chapter it falls in. */
        function timeText(sec: number): string { const n = chapterName(sec); return clockText(sec) + (n ? '   ·   ' + n : ''); }
        function pickChapter(): void {
            const cur = chapterAt(seekAcc ? seekTarget : now());
            menu('Chapters', chapters.map((c, i) => ({ label: c.name, sub: clockText(c.start), on: i === cur, action: () => seekTo(c.start) })));
        }

        function playQueueAt(k: number): void {
            if (!q || k < 0 || k >= q.items.length) return;
            Player.open(q.items[k], 0, undefined, { items: q.items, index: k, name: q.name });
        }

        subsEl.style.fontSize = Prefs.subSize() + 'px';
        if (isLive) { timeline.classList.add('hidden'); }

        // ---- Live TV: ▲ ▼ (or CH+ CH−) change channel, like any TV ----
        let chTimer = 0;
        let chTarget: Item | null = null;
        function changeChannel(step: number): void {
            LiveChannels.list().then(list => {
                if (closed || !list.length) return;
                const from = chTarget || item;
                const i = list.findIndex(c => c.Id === from.Id);
                chTarget = list[((i < 0 ? 0 : i + step) % list.length + list.length) % list.length];
                const t = chTarget;
                toast((t.ChannelNumber ? t.ChannelNumber + '  ' : '') + (t.Name || '') + (t.CurrentProgram && t.CurrentProgram.Name ? '  ·  ' + t.CurrentProgram.Name : ''), 1500);
                clearTimeout(chTimer);
                // Wait for the presses to stop, then tune (pressing ▲ three times goes three channels up).
                chTimer = window.setTimeout(() => {
                    if (closed || !chTarget || chTarget.Id === item.Id) { chTarget = null; return; }
                    const next = chTarget;
                    Player.open(next, 0);   // the new channel's player takes this one's place (this one closes)
                }, 700);
            }).catch(() => undefined);
        }

        // ---- Choosing and loading the stream ----

        function streams(type: string): MediaStream[] { return ((src && src.MediaStreams) || []).filter(s => s.Type === type); }

        /** The quality in effect: picked in the player, else Settings. */
        function cap(): number { return sessionBitrate || Prefs.bitrate(); }
        function qualityLabel(bps: number): string {
            const k = PLAYER_QUALITIES.find(x => x.bps === bps) || QUALITIES.find(x => x.bps === bps);
            return k ? k.label : Math.round(bps / 1e6) + ' Mbps';
        }
        /** The file's own bitrate (0 when not known yet). */
        function fileBitrate(): number {
            if (src && src.Bitrate) return src.Bitrate;
            const ms = item.MediaSources || [];
            const m = ms.find(x => x.Id === mediaSourceId) || ms[0];
            return (m && m.Bitrate) || 0;
        }
        /** A quality below the file's own bitrate: the server has to convert it down (no Direct Play or Direct Stream). */
        function mustShrink(): boolean { const f = fileBitrate(); return cap() < QUALITIES[0].bps && f > cap(); }

        /** Asks the server how to play this (with the TV's abilities), then starts the video. */
        function load(atSec: number, forceTranscode?: boolean): void {
            const run = ++loadRun;
            spinner.classList.remove('hidden');
            // Reloading (new sound or subtitles, or converting after all): the stream we had is done with.
            if (src && src.LiveStreamId) api.closeLiveStream(src.LiveStreamId);
            const shrink = mustShrink();
            const body: any = {
                UserId: session!.userId, DeviceProfile: Device.profile(cap()), MaxStreamingBitrate: cap(),
                // A Live TV source id belongs to the stream that was just closed, so a channel always asks afresh.
                StartTimeTicks: Math.round(atSec * 10000000), MediaSourceId: mediaSourceId || (!isLive && src && src.Id) || undefined,
                AutoOpenLiveStream: true, EnableDirectPlay: !forceTranscode && !shrink, EnableDirectStream: !shrink, EnableTranscoding: true,
                AllowVideoStreamCopy: !shrink, AllowAudioStreamCopy: true,
            };
            if (audioIndex !== undefined) body.AudioStreamIndex = audioIndex;
            if (subIndex >= 0 || started) body.SubtitleStreamIndex = subIndex;
            diary.note('asking the server at ' + Math.round(atSec) + ' s · quality ' + qualityLabel(cap()) + (shrink ? ' (converting down from ' + Math.round(fileBitrate() / 1e6) + ' Mbps)' : '')
                + (forceTranscode ? ' · converting after the TV failed' : '') + ' · audio ' + (audioIndex === undefined ? 'default' : audioIndex) + ' · subtitles ' + subIndex);
            const ask = () => api.playbackInfo(item.Id, body);
            // The previous player's goodbye goes first (at most a second and a half's wait).
            const after = run === 1 ? Promise.race([lastClose.catch(() => null), delay(1500)]) : Promise.resolve(null);
            after.then(ask).then(info => {
                if (run !== loadRun || closed) {
                    // Changed channel (or left) before this answered: the server opened a stream for nothing; close it.
                    const extra = (info.MediaSources || []).filter(m => !!m.LiveStreamId);
                    extra.forEach(m => api.closeLiveStream(m.LiveStreamId!));
                    return;
                }
                const sources = info.MediaSources || [];
                src = sources.find(s => s.Id === (mediaSourceId || (src && src.Id))) || sources[0];
                if (!src) throw new Error('nothing to play');
                playSession = info.PlaySessionId;
                if (src.RunTimeTicks) duration = src.RunTimeTicks / 10000000;
                // The file turned out bigger than the chosen quality (its size wasn't known when asking): ask again, converting.
                if (!shrink && !isLive && mustShrink()) { diary.note('file is ' + Math.round(fileBitrate() / 1e6) + ' Mbps, above the chosen quality: asking again'); load(atSec, forceTranscode); return; }
                if (!tracksChosen) { tracksChosen = true; chooseTracks(); }
                let url: string;
                if (src.SupportsDirectPlay && !forceTranscode && !shrink && !needsBurnIn()) {
                    method = 'DirectPlay';
                    url = api.url((isAudio ? 'Audio/' : 'Videos/') + item.Id + '/stream' + (src.Container ? '.' + src.Container.split(',')[0] : ''), {
                        static: true, mediaSourceId: src.Id, deviceId: deviceId(), api_key: session!.token, Tag: src.ETag,
                        PlaySessionId: playSession, LiveStreamId: src.LiveStreamId,
                    });
                } else if (src.TranscodingUrl) {
                    method = src.SupportsDirectStream ? 'DirectStream' : 'Transcode';
                    // The TV seeks in the server's stream itself, so the stream always starts at the beginning.
                    url = session!.server + src.TranscodingUrl.replace(/([?&])StartTimeTicks=\d+&?/i, '$1');
                } else throw new Error("The server can't stream this file to the TV.");
                diary.note('server answered: ' + method + ' · ' + (src.Container || '?') + (src.Bitrate ? ' · ' + Math.round(src.Bitrate / 1e6) + ' Mbps' : '')
                    + (src.TranscodeReasons && src.TranscodeReasons.length ? ' · why: ' + src.TranscodeReasons.join(', ') : '') + (method !== 'DirectPlay' ? ' · ' + (src.TranscodingUrl || '').split('?')[0] : ''));
                startVideo(url, atSec);
                loadSubtitles();
                updateInfo();
            }).catch(e => {
                if (run !== loadRun || closed) return;
                diary.note('problem: ' + ((e && e.message) || 'no answer'));
                fail((e && e.message) || "Couldn't start this title.");
            });
        }

        /** Audio and subtitles to start with: the server's choice (your Jellyfin language settings), or this TV's subtitle setting. */
        // Audio and subtitle picks made in the player are remembered for this show (every episode) or this movie, so
        // it starts the same way next time; the general defaults in Settings don't change.
        type TrackPick = { off?: boolean; lang?: string; title?: string; forced?: boolean };
        const trackKey = 'tracks.' + ((item as any).SeriesId || item.Id);
        function rememberPick(kind: 'audio' | 'sub', st: any | null): void {
            const t = Store.get<Record<string, TrackPick>>(trackKey, {});
            t[kind] = st ? { lang: st.Language || '', title: st.DisplayTitle || st.Title || '', forced: !!st.IsForced } : { off: true };
            Store.set(trackKey, t);
        }
        function rememberedIndex(kind: 'audio' | 'sub', list: any[]): number | undefined {
            const p = (Store.get<Record<string, TrackPick> | null>(trackKey, null) || {})[kind];
            if (!p) return undefined;
            if (p.off) return -1;
            const m = list.find(x => (x.DisplayTitle || x.Title || '') === p.title)
                || list.find(x => (x.Language || '') === p.lang && !!x.IsForced === !!p.forced)
                || list.find(x => (x.Language || '') === p.lang);
            return m ? m.Index : undefined;
        }

        function chooseTracks(): void {
            if (!src) return;
            if (audioIndex === undefined && src.DefaultAudioStreamIndex !== undefined) audioIndex = src.DefaultAudioStreamIndex;
            const mode = Prefs.subs();
            const subs = streams('Subtitle');
            if (mode === 'off') subIndex = -1;
            else if (mode === 'always') {
                const pick = subs.find(s => !!s.IsDefault) || subs.find(s => !!s.IsTextSubtitleStream) || subs[0];
                subIndex = pick ? pick.Index : -1;
            } else subIndex = src.DefaultSubtitleStreamIndex !== undefined && src.DefaultSubtitleStreamIndex !== null ? src.DefaultSubtitleStreamIndex : -1;
            // Picture-based subtitles would make the server re-draw the whole picture (no more untouched Dolby Vision),
            // so they never switch on by themselves; choosing them in Subtitles still works.
            if (needsBurnIn()) { subIndex = -1; pictureSubsSkipped = true; }
            // What was picked in the player for this show or movie wins (even picture subtitles: that was a choice).
            const ra = rememberedIndex('audio', streams('Audio'));
            if (ra !== undefined && ra >= 0) audioIndex = ra;
            const rs = rememberedIndex('sub', subs);
            if (rs !== undefined) subIndex = rs;
        }

        /** Picture-based subtitles (Blu-ray PGS, DVD) can't be drawn by the app; the server has to draw them into the picture. */
        function needsBurnIn(): boolean {
            if (subIndex < 0) return false;
            const s = streams('Subtitle').find(x => x.Index === subIndex);
            return !!s && !s.IsTextSubtitleStream;
        }

        function startVideo(url: string, atSec: number): void {
            pendingSeek = atSec > 1 ? atSec : null;
            video.src = url;
            video.load();
            const p: any = video.play();
            if (p && p.catch) p.catch(() => undefined);
        }

        function fail(msg: string): void {
            spinner.classList.add('hidden');
            toast(msg, 6000);
            close(true);
        }

        // ---- Subtitles (text ones drawn by the app, so they look the same on every TV) ----

        function loadSubtitles(): void {
            cues = []; clear(subsEl);
            if (!src || subIndex < 0 || needsBurnIn()) return;
            const s = streams('Subtitle').find(x => x.Index === subIndex);
            if (!s) return;
            const url = api.url('Videos/' + item.Id + '/' + src.Id + '/Subtitles/' + s.Index + '/0/Stream.vtt', { api_key: session!.token });
            http('GET', url, {}).then(text => { cues = parseVtt(String(text || '')); }).catch(() => toast("Couldn't load those subtitles."));
        }

        function parseVtt(text: string): Cue[] {
            const out: Cue[] = [];
            const blocks = text.replace(/\r/g, '').split(/\n\n+/);
            const t = (s: string) => { const p = s.trim().split(':'); let sec = 0; for (const x of p) sec = sec * 60 + parseFloat(x.replace(',', '.')); return sec; };
            for (const b of blocks) {
                const lines = b.split('\n');
                const i = lines.findIndex(l => l.indexOf('-->') >= 0);
                if (i < 0) continue;
                const [a, z] = lines[i].split('-->');
                const body = lines.slice(i + 1).join('\n')
                    .replace(/<[^>]+>/g, '').replace(/\{\\[^}]*\}/g, '').replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&nbsp;/g, ' ').trim();
                if (body) out.push({ start: t(a), end: t(z.split(' ').filter(Boolean)[0]), text: body });
            }
            return out;
        }

        let lastCue = '';
        function drawSubs(now: number): void {
            if (!cues.length) { if (lastCue) { clear(subsEl); lastCue = ''; } return; }
            const on = cues.filter(c => now >= c.start && now <= c.end).map(c => c.text).join('\n');
            if (on === lastCue) return;
            lastCue = on; clear(subsEl);
            on.split('\n').forEach((line, k) => { if (k) subsEl.appendChild(h('br')); subsEl.appendChild(document.createTextNode(line)); });
        }

        // ---- Time and the on-screen controls ----

        function now(): number { return video.currentTime || 0; }

        // What Watch Together drives (straight to the video, not back through the group).
        const sync: SyncTarget = {
            itemId: item.Id,
            play: () => { const p: any = video.play(); if (p && p.catch) p.catch(() => undefined); showChrome(); },
            pause: () => { video.pause(); },
            seekTicks: (ticks: number) => {
                const sec = Math.max(0, ticks / 1e7);
                if (video.readyState >= 1) { try { video.currentTime = sec; } catch (e) { /* */ } } else pendingSeek = sec;
                render();
            },
            positionTicks: () => (pendingSeek !== null && !started ? pendingSeek : now()) * 1e7,
            whenReady: () => new Promise<void>(resolve => {
                let n = 0;
                const t = window.setInterval(() => {
                    if (closed || ++n > 225 || (started && video.readyState >= 3 && !video.seeking)) { clearInterval(t); resolve(); }
                }, 200);
            }),
        };

        // The controls (title, time bar, buttons, Info) show on any key or pointer movement and hide by themselves
        // after 5 s without one, paused too. They stay while ◀ ▶ are held, a menu (Audio, Subtitles, Sleep, Watch
        // Together…) or "Are you still watching?" is open; the 5 s start again once that's over.
        const HIDE_MS = 5000;
        let shownAt = 0, busyAt = 0;
        function armHide(ms: number): void { clearTimeout(hideTimer); hideTimer = window.setTimeout(() => hideChrome(), ms); }
        function showChrome(): void {
            hidePaused();
            chrome.classList.remove('off');
            subsEl.classList.add('up');
            shownAt = Date.now();
            armHide(HIDE_MS);
        }
        function chromeBusy(): boolean { return seekAcc > 0 || Nav.hasModal() || !!stillCancel; }
        function hideChrome(now?: boolean): void {
            const t = Date.now();
            if (!now) {
                if (chromeBusy()) { busyAt = t; armHide(250); return; }
                const quiet = Math.min(t - shownAt, t - busyAt, Activity.idleMs());
                if (quiet < HIDE_MS) { armHide(HIDE_MS - quiet); return; }
            }
            clearTimeout(hideTimer);
            chrome.classList.add('off'); subsEl.classList.remove('up');
            infoBox.classList.add('hidden');
            if (controlsOpen) closeControls();
            showPaused();
        }

        function render(): void {
            const t = pendingSeek !== null && !started ? pendingSeek : now();
            const d = duration || video.duration || 0;
            const shown = seekAcc ? seekTarget : t;   // while ◀ ▶ are held, the bar shows where you'll land
            const frac = d ? Math.min(1, shown / d) : 0;
            posBar.style.width = frac * 100 + '%';
            knob.style.left = frac * 100 + '%';
            try { if (video.buffered.length && d) bufBar.style.width = Math.min(100, video.buffered.end(video.buffered.length - 1) / d * 100) + '%'; } catch (e) { /* */ }
            tLeft.textContent = isLive ? '' : timeText(shown);
            tRight.textContent = isLive ? 'Live' : '-' + clockText(Math.max(0, d - t)) + '   ·   ends ' + timeOfDay(new Date(Date.now() + Math.max(0, d - t) * 1000));
            clock.textContent = timeOfDay();
            drawSubs(t);
            if (isAudio) renderAudio(t, d);
            checkSegments(t);
            checkUpNext(t, d);
            if (Sleep.at && Date.now() >= Sleep.at) { Sleep.clear(); toast('Sleep timer: playback stopped.', 6000); close(true); return; }
            // Live TV left on for hours with nobody pressing anything: ask before keeping the tuner busy.
            if (isLive && started && !stillCancel && Activity.idleMs() > StillWatching.LIVE_MS) askStill(() => undefined);
        }

        function askStill(onContinue: () => void): void {
            stillCancel = StillWatching.ask(() => { stillCancel = null; Activity.poke(); onContinue(); }, () => { stillCancel = null; close(true); });
        }

        function renderSegments(): void {
            clear(segLayer);
            const d = duration; if (!d) return;
            for (const s of segments) {
                if (!SKIP_LABELS[s.Type]) continue;
                const a = s.StartTicks / 1e7 / d * 100, w = (s.EndTicks - s.StartTicks) / 1e7 / d * 100;
                segLayer.appendChild(h('div', { class: 'seg', style: { left: a + '%', width: w + '%' } }));
            }
        }

        // Skipping intros, recaps, previews and credits (Jellyfin's media segments: the server needs to know where
        // they are, e.g. from the Intro Skipper plugin). At the credits of an episode with one after it, Up Next
        // shows instead; Skip Credits is for films, the last episode, or after Up Next was hidden.
        let skipFor = '';
        function creditsSkippable(): boolean { return !hasUpNext() || upNextCancelled || Sleep.atEnd || (nextEpLoaded && !nextEp); }
        function checkSegments(t: number): void {
            const mode = Prefs.skipIntro();
            const seg = mode === 'off' || isLive ? null : segments.find(s => !!SKIP_LABELS[s.Type] && t >= s.StartTicks / 1e7 && t < s.EndTicks / 1e7 - 1
                && (s.Type !== 'Outro' || creditsSkippable()));
            const key = seg ? seg.Type + seg.StartTicks : '';
            if (key === skipFor) return;
            skipFor = key; clear(skipBox);
            if (!seg) return;
            const auto = mode === 'auto' && !SyncPlay.controls(sync) && (seg.Type === 'Intro' || seg.Type === 'Recap' || seg.Type === 'Preview');
            if (auto && !skipped[key]) { skipped[key] = true; seekTo(seg.EndTicks / 1e7); toast('Skipped the ' + seg.Type.toLowerCase()); return; }
            const b = button(SKIP_LABELS[seg.Type], () => { skipped[key] = true; seekTo(seg.EndTicks / 1e7); clear(skipBox); skipFor = ''; }, { primary: true });
            skipBox.appendChild(b);
            if (!controlsOpen && !Nav.hasModal()) Nav.focus(b);
        }

        // Up Next: near the end of an episode (or when the credits start), offer the next one.
        function checkUpNext(t: number, d: number): void {
            if (!hasUpNext() || upNextShown || upNextCancelled || Sleep.atEnd || !d) return;
            const outro = segments.find(s => s.Type === 'Outro');
            // The server's credits marker, else the last 15 s. Without a marker the next episode only starts once
            // this one has really ended (same rule as the Apple apps).
            const at = outro ? outro.StartTicks / 1e7 : d - 15;
            if (t < at || t > d - 2) return;
            if (nextEp === undefined) { nextEp = null; findNext().then(n => { nextEp = n; nextEpLoaded = true; }); return; }
            if (!nextEp) return;
            upNextShown = true;
            const n = nextEp;
            clear(upNextBox);
            const go = button(q ? 'Play Next' : 'Play Next Episode', () => playNext(n), { primary: true, icon: '▶' });
            upNextBox.appendChild(h('div', { class: 'dim', style: { fontSize: '22px', marginBottom: '8px' } }, 'Up next'));
            upNextBox.appendChild(h('div', { style: { fontSize: '28px', fontWeight: '700', marginBottom: '20px' } }, q && n.Type === 'Episode' ? itemTitle(n) + ' · ' + episodeLabel(n) : (episodeLabel(n) || itemTitle(n))));
            upNextBox.appendChild(go);
            upNextBox.appendChild(button('Hide', () => { upNextCancelled = true; upNextBox.classList.add('hidden'); Nav.blur(); }));
            upNextBox.classList.remove('hidden');
            Nav.focus(go);
        }

        function seekTo(sec: number): void {
            const d = duration || video.duration || 0;
            sec = Math.max(0, d ? Math.min(d - 1, sec) : sec);
            // Watching together: the group seeks, everyone at once.
            if (SyncPlay.controls(sync)) { SyncPlay.request('Seek', sec * 1e7); showChrome(); return; }
            try { video.currentTime = sec; } catch (e) { /* */ }
            render(); report('progress');
        }

        // Scrubbing pictures (Jellyfin's trickplay): sheets of small frames, one every few seconds, cut out with CSS.
        interface TrickInfo { Width: number; Height: number; TileWidth: number; TileHeight: number; ThumbnailCount: number; Interval: number; }
        let trick: TrickInfo | null = null;
        const THUMB_W = 384;
        function loadTrickplay(): void {
            api.get('Users/' + session!.userId + '/Items/' + item.Id, { fields: 'Trickplay' }).then((full: Item) => {
                const all = full && full.Trickplay;
                if (!all || closed) return;
                const keys = Object.keys(all);
                const bySource = all[(src && src.Id) || mediaSourceId || ''] || (keys.length ? all[keys[0]] : null);
                if (!bySource) return;
                // The smallest set that's still sharp at the size it's shown.
                const sizes = Object.keys(bySource).map(Number).filter(w => w > 0).sort((a, b) => a - b);
                const w = sizes.filter(x => x >= 300)[0] || sizes[sizes.length - 1];
                const info = w ? bySource[String(w)] as TrickInfo : null;
                if (info && info.Interval > 0 && info.TileWidth > 0 && info.TileHeight > 0 && info.Width > 0 && info.Height > 0) trick = info;
            }).catch(() => undefined);
        }
        function showThumb(sec: number, d: number): boolean {
            const t = trick;
            if (!t || !d || !src) return false;
            const per = t.TileWidth * t.TileHeight;
            const frame = Math.max(0, Math.min(Math.floor(sec * 1000 / t.Interval), (t.ThumbnailCount || 1e9) - 1));
            const sheet = Math.floor(frame / per), cell = frame % per;
            const scale = THUMB_W / t.Width, hgt = Math.round(t.Height * scale);
            const url = api.url('Videos/' + item.Id + '/Trickplay/' + t.Width + '/' + sheet + '.jpg', { mediaSourceId: src.Id, api_key: session!.token });
            thumbPic.style.width = THUMB_W + 'px'; thumbPic.style.height = hgt + 'px';
            thumbPic.style.backgroundImage = 'url("' + url + '")';
            thumbPic.style.backgroundSize = Math.round(t.TileWidth * t.Width * scale) + 'px ' + Math.round(t.TileHeight * t.Height * scale) + 'px';
            thumbPic.style.backgroundPosition = -Math.round((cell % t.TileWidth) * t.Width * scale) + 'px ' + -Math.round(Math.floor(cell / t.TileWidth) * t.Height * scale) + 'px';
            thumbTime.textContent = clockText(sec);
            thumbChap.textContent = chapterName(sec);
            thumbChap.style.display = chapters.length ? '' : 'none';
            // Above the timeline, over where you'll land (kept on screen at the ends).
            const x = 80 + Math.min(1, sec / d) * 1760;
            thumb.style.left = Math.max(80, Math.min(1840 - THUMB_W, x - THUMB_W / 2)) + 'px';
            thumb.classList.remove('hidden');
            return true;
        }

        // Holding ◀ ▶ skips further each time: 10 s, then 30 s, then a minute.
        let seekAcc = 0, seekTarget = 0, seekSince = 0;
        function nudge(dir: number): void {
            if (isLive) return;
            const nowMs = Date.now();
            if (!seekAcc || nowMs - seekSince > 900) { seekTarget = now(); seekAcc = 0; }
            seekSince = nowMs;
            seekAcc++;
            const step = seekAcc > 12 ? 60 : seekAcc > 5 ? 30 : 10;
            const d = duration || video.duration || 0;
            seekTarget = Math.max(0, Math.min(d ? d - 1 : 1e9, seekTarget + dir * step));
            seekHint.textContent = (seekTarget >= now() ? '▶▶  ' : '◀◀  ') + clockText(seekTarget);
            const chapName = chapterName(seekTarget);
            if (chapName) seekHint.appendChild(h('div', { class: 'sc' }, chapName));
            // With scrubbing pictures from the server, the picture shows where you'll land instead of the big time.
            if (showThumb(seekTarget, d)) seekHint.classList.add('hidden'); else seekHint.classList.remove('hidden');
            const frac = d ? seekTarget / d : 0;
            posBar.style.width = frac * 100 + '%'; knob.style.left = frac * 100 + '%'; tLeft.textContent = timeText(seekTarget);
            showChrome();
            clearTimeout(seekTimer);
            seekTimer = window.setTimeout(() => { seekHint.classList.add('hidden'); thumb.classList.add('hidden'); seekAcc = 0; seekTo(seekTarget); }, 650);
        }

        function togglePause(): void {
            if (SyncPlay.controls(sync)) { SyncPlay.request(video.paused ? 'Unpause' : 'Pause'); showChrome(); return; }
            if (video.paused) { const p: any = video.play(); if (p && p.catch) p.catch(() => undefined); }
            else video.pause();
            showChrome();
            report('progress');
        }

        function openControls(): void {
            controlsOpen = true;
            clear(controls);
            const audios = streams('Audio'), subs = streams('Subtitle');
            const items: HTMLElement[] = [
                button(video.paused ? 'Play' : 'Pause', () => { togglePause(); openControls(); }, { icon: video.paused ? '▶' : '❚❚' }),
            ];
            if (audios.length) items.push(button('Audio', pickAudio, { icon: '♪' }));
            items.push(button('Subtitles', pickSubs, { icon: '▤' }));
            items.push(button(sessionBitrate ? 'Quality · ' + qualityLabel(sessionBitrate).replace(' (original file)', '') : 'Quality', pickQuality, { icon: '◧' }));
            if (!isLive && !SyncPlay.inGroup()) items.push(button(speed === 1 ? 'Speed' : 'Speed · ' + speedText(speed), pickSpeed, { icon: '»' }));
            if (q) {
                if (q.index > 0) items.push(button('Previous', () => playQueueAt(q.index - 1), { icon: '⏮' }));
                if (q.index < q.items.length - 1) items.push(button('Next', () => playQueueAt(q.index + 1), { icon: '⏭' }));
            } else if (item.Type === 'Episode') {
                items.push(button('Previous Episode', playPreviousEpisode, { icon: '⏮' }));
                items.push(button('Next Episode', () => api.episodeAfter(item).then(n => { if (n) Player.open(n, resumeTicks(n)); else toast('This is the last episode.'); }), { icon: '⏭' }));
                items.push(button('Episodes', pickEpisode, { icon: '☰' }));
            }
            if (chapters.length && !isLive) items.push(button('Chapters', pickChapter, { icon: '≡' }));
            if (!isLive && !isAudio) items.push(button(SyncPlay.inGroup() ? 'Together · On' : 'Watch Together', () => { closeControls(); SyncPlay.openMenu(sync, itemTitle(item)); }, { icon: '⇄' }));
            items.push(button(Sleep.label(), pickSleep, { icon: '☾' }));
            items.push(button('Info', toggleInfo, { icon: 'ⓘ' }));
            items.push(button(reportSent ? 'Report sent' : 'Send a playback report', sendReport, { icon: reportSent ? '✓' : '✉' }));
            items.push(button('From Start', () => { seekTo(0); closeControls(); }, { icon: '↺' }));
            items.forEach(b => { (b as any).onfocused = () => keepButtonInView(b); controls.appendChild(b); });
            controlsX = 0;
            controls.style.transform = controls.style.webkitTransform = '';
            showChrome();
            Nav.focus(items[0]);
        }
        // There are more buttons than fit across the screen (an episode has fourteen): the row slides to keep the focused one in view.
        let controlsX = 0;
        function keepButtonInView(b: HTMLElement): void {
            const r = b.getBoundingClientRect(), pad = 60;
            let tx = controlsX;
            if (r.right > 1920 - pad) tx -= r.right - (1920 - pad);
            if (r.left < pad) tx += pad - r.left;
            controlsX = Math.min(0, tx);
            controls.style.transform = controls.style.webkitTransform = 'translateX(' + controlsX + 'px)';
        }
        function closeControls(): void { const c = Nav.current(); controlsOpen = false; if (c && controls.contains(c)) Nav.blur(); clear(controls); }

        function pickSleep(): void {
            const after = () => { if (isAudio) audioButtons(); else openControls(); };
            const what = isAudio ? 'song' : item.Type === 'Episode' ? 'episode' : 'video';
            const set = (min: number) => { Sleep.clear(); if (min) { Sleep.at = Date.now() + min * 60000; toast('Playback stops in ' + min + ' minutes.'); } after(); };
            const opts: MenuOption[] = [{ label: 'Off', on: !Sleep.at && !Sleep.atEnd, action: () => set(0) }];
            for (const m of [15, 30, 45, 60, 90]) opts.push({ label: m + ' minutes', action: () => set(m) });
            if (!isLive) opts.push({
                label: 'End of this ' + what, on: Sleep.atEnd,
                action: () => { Sleep.clear(); Sleep.atEnd = true; toast('Playback stops when this ' + what + ' ends.'); after(); },
            });
            menu('Sleep timer' + (Sleep.at ? ' · ' + Sleep.label().replace('Sleep · ', '') + ' left' : ''), opts);
        }

        // ---- Quality, speed and the playback report ----

        function pickQuality(): void {
            const cur = cap();
            menu('Quality', PLAYER_QUALITIES.map(x => ({ label: x.label, on: x.bps === cur, action: () => setQuality(x.bps) })));
        }
        function setQuality(bps: number): void {
            const was = cap();
            sessionBitrate = bps;
            if (bps === was) { openControls(); return; }
            diary.note('quality picked: ' + qualityLabel(bps));
            toast('Quality: ' + qualityLabel(bps));
            restartAt(started ? now() : startSec);
            openControls();
        }

        function applySpeed(): void {
            try { video.defaultPlaybackRate = speed; video.playbackRate = speed; } catch (e) { /* */ }
        }
        function pickSpeed(): void {
            menu('Playback speed', SPEEDS.map(s => ({ label: speedText(s), on: s === speed, action: () => setSpeed(s) })));
        }
        function setSpeed(s: number): void {
            speed = s;
            applySpeed();
            diary.note('speed: ' + speedText(s));
            openControls();
        }

        function sendReport(): void {
            const a = streams('Audio').find(s => s.Index === audioIndex);
            diary.send('report requested at ' + Math.round(now()) + ' s · ' + method + ' · quality ' + qualityLabel(cap()) + ' · speed ' + speedText(speed)
                + ' · ' + (video.paused ? 'paused' : 'playing') + ' · ready ' + video.readyState + ' · ' + (video.videoWidth ? video.videoWidth + '×' + video.videoHeight : 'no picture yet')
                + (a ? ' · sound ' + label(a) : '') + ' · subtitles ' + subIndex + ' · stalls ' + stalls)
                .then(() => { reportSent = true; toast('Report sent'); if (controlsOpen) openControls(); })
                .catch(() => toast('Couldn’t send the report. The server may have report uploads turned off.'));
        }

        function label(s: MediaStream): string {
            return s.DisplayTitle || [s.Language, s.Codec && s.Codec.toUpperCase(), s.Channels ? s.Channels + 'ch' : null].filter(Boolean).join(' ');
        }

        function pickAudio(): void {
            const audios = streams('Audio');
            menu('Audio', audios.map(s => ({ label: label(s), sub: s.Title && s.Title !== s.DisplayTitle ? s.Title : undefined, on: s.Index === audioIndex, action: () => { rememberPick('audio', s); setAudio(s.Index); } })));
        }

        function setAudio(index: number): void {
            if (index === audioIndex) return;
            audioIndex = index;
            diary.note('audio picked: ' + index);
            // Playing the original file: the TV can switch tracks by itself, instantly.
            const tracks: any = (video as any).audioTracks;
            const order = streams('Audio').findIndex(s => s.Index === index);
            if (method === 'DirectPlay' && tracks && tracks.length > 1 && order >= 0 && order < tracks.length) {
                for (let k = 0; k < tracks.length; k++) tracks[k].enabled = k === order;
                report('progress'); updateInfo();
                return;
            }
            restartAt(now());
        }

        function pickSubs(): void {
            const subs = streams('Subtitle');
            const opts: MenuOption[] = [{ label: 'Off', on: subIndex < 0, action: () => { rememberPick('sub', null); setSubs(-1); } }];
            for (const s of subs) opts.push({
                label: label(s), sub: (s.IsForced ? 'Forced · ' : '') + (s.IsTextSubtitleStream ? (s.IsExternal ? 'External file' : 'Text') : 'Picture-based: the server draws them into the video'),
                on: s.Index === subIndex, action: () => { rememberPick('sub', s); setSubs(s.Index); },
            });
            menu('Subtitles', opts);
        }

        function setSubs(index: number): void {
            const wasBurn = needsBurnIn();
            subIndex = index;
            diary.note('subtitles picked: ' + index);
            if (needsBurnIn() || wasBurn) { restartAt(now()); return; }
            loadSubtitles(); report('progress'); updateInfo();
        }

        function restartAt(sec: number): void {
            reportStop(sec);
            if (playSession && method !== 'DirectPlay') api.stopEncoding(playSession);
            started = false;
            load(sec);
        }

        function toggleInfo(): void { infoBox.classList.toggle('hidden'); updateInfo(); }
        function updateInfo(): void {
            if (infoBox.classList.contains('hidden') || !src) return;
            clear(infoBox);
            const v = streams('Video')[0], a = streams('Audio').find(s => s.Index === audioIndex) || streams('Audio')[0];
            const how = method === 'DirectPlay' ? 'Direct Play: the original file, untouched' : method === 'DirectStream' ? 'Direct Stream: the server repackages it, picture untouched' : 'Converted by the server';
            const line = (k: string, t: string) => h('div', null, h('b', null, k + '  '), t);
            infoBox.appendChild(line('Playing', how));
            infoBox.appendChild(line('File', (src.Container || '').toUpperCase() + (src.Bitrate ? ' · ' + Math.round(src.Bitrate / 1e6) + ' Mbps' : '')));
            infoBox.appendChild(line('Quality', qualityLabel(cap()) + (sessionBitrate ? ' (picked in the player)' : '')));
            if (v) infoBox.appendChild(line('Picture', [v.Width && v.Height ? v.Width + '×' + v.Height : null, (v.Codec || '').toUpperCase(), v.VideoRangeType || v.VideoRange, v.DvProfile ? 'Dolby Vision Profile ' + v.DvProfile : null].filter(Boolean).join(' · ')));
            if (a) infoBox.appendChild(line('Sound', label(a)));
            if (src.TranscodeReasons && src.TranscodeReasons.length && method !== 'DirectPlay') infoBox.appendChild(line('Why', src.TranscodeReasons.join(', ')));
            infoBox.appendChild(line('This TV', Device.name() + (Device.get().sdkText ? ' · webOS ' + Device.get().sdkText : '')));
        }

        // ---- Telling the server (resume points, Continue Watching, the dashboard) ----

        function reportBody(sec?: number): any {
            return {
                ItemId: item.Id, MediaSourceId: src && src.Id, PlaySessionId: playSession, LiveStreamId: src && src.LiveStreamId,
                PositionTicks: Math.round((sec === undefined ? now() : sec) * 10000000), IsPaused: video.paused, PlayMethod: method,
                AudioStreamIndex: audioIndex, SubtitleStreamIndex: subIndex, CanSeek: !isLive, IsMuted: false, VolumeLevel: 100,
            };
        }
        function report(what: 'start' | 'progress'): void { if (started && src) api.report(what, reportBody()); }
        function reportStop(sec: number): void { if (started && src) api.report('stop', reportBody(sec)); }

        // ---- Video events ----

        video.addEventListener('loadedmetadata', () => {
            if (video.duration && isFinite(video.duration) && (!duration || method === 'DirectPlay')) duration = video.duration;
            if (pendingSeek !== null) { try { video.currentTime = pendingSeek; } catch (e) { /* */ } }
            pendingSeek = null;
            applySpeed();
            renderSegments();
            renderChapters();
        });
        video.addEventListener('playing', () => {
            if (closed) return;
            spinner.classList.add('hidden');
            applySpeed();
            if (!started) {
                diary.note('playing (' + method + ')');
                started = true; api.report('start', reportBody()); showChrome();
                if (pictureSubsSkipped) { pictureSubsSkipped = false; toast('This title’s subtitles are picture-based. Turn them on in ▼ → Subtitles (the server then draws them into the video).', 7000); }
            }
        });
        video.addEventListener('waiting', () => { spinner.classList.remove('hidden'); if (started) { stalls++; if (stalls <= 20) diary.note('stall #' + stalls + ' at ' + Math.round(now()) + ' s'); } });
        video.addEventListener('canplay', () => spinner.classList.add('hidden'));
        video.addEventListener('pause', () => { showChrome(); report('progress'); audioButtons(); });
        video.addEventListener('play', () => audioButtons());
        video.addEventListener('ended', () => {
            reportStop(duration || now());
            started = false;   // reported; closing doesn't report it again
            if (Sleep.atEnd) { Sleep.clear(); toast('Sleep timer: playback stopped.', 6000); close(true); return; }
            // Songs always carry on to the next one; videos and episodes follow the "Play the next episode" setting.
            if ((item.Type === 'Episode' || q) && (isAudio || Prefs.autoNext()) && !upNextCancelled && !SyncPlay.controls(sync)) {
                (nextEp !== undefined && nextEp !== null ? Promise.resolve(nextEp) : findNext()).then(n => {
                    if (closed) return;
                    if (!n) { close(true); return; }
                    // Episodes keep playing by themselves; after a few with no remote input, check someone's still there.
                    if (isAudio) playNext(n);
                    else if (Activity.autoplays() >= StillWatching.EPISODES && Activity.idleMs() >= StillWatching.IDLE_MS) askStill(() => playNext(n));
                    else { playNext(n); Activity.autoplayed(); }
                });
            } else close(true);
        });
        video.addEventListener('error', () => {
            if (closed) return;
            const code = video.error ? video.error.code : 0;
            diary.note('video error ' + code + (video.error && (video.error as any).message ? ': ' + (video.error as any).message : '') + ' (' + method + ')');
            // The TV couldn't play the original file after all: ask the server to convert it instead.
            if (method === 'DirectPlay' && !retried) { retried = true; toast('The TV couldn’t play the original file; the server is converting it.'); load(now() || startSec, true); return; }
            fail('This title stopped playing (error ' + code + ').');
        });

        // ---- The remote ----

        function onKey(code: number): boolean {
            const cur = Nav.current();
            // Any key (but Back) brings the controls back and starts their 5 s again.
            const wasOff = chrome.classList.contains('off');
            if (code !== Key.BACK && code !== Key.ESC) showChrome();
            const onButton = !!cur && (controls.contains(cur) || skipBox.contains(cur) || upNextBox.contains(cur));
            switch (code) {
                case Key.PLAY: if (video.paused) togglePause(); return true;
                case Key.PAUSE: if (!video.paused) togglePause(); return true;
                case Key.PLAYPAUSE: togglePause(); return true;
                case Key.STOP: close(true); return true;
                case Key.REWIND: nudge(-1); return true;
                case Key.FF: nudge(1); return true;
                case Key.INFO: toggleInfo(); return true;
                case Key.RED: if (!isAudio) pickAudio(); return true;
                case Key.GREEN: if (!isAudio) pickSubs(); return true;
            }
            if (isLive && (code === Key.CH_UP || code === Key.CH_DOWN)) { changeChannel(code === Key.CH_UP ? 1 : -1); return true; }
            if (q && (code === Key.CH_UP || code === Key.CH_DOWN)) { playQueueAt(q.index + (code === Key.CH_UP ? 1 : -1)); return true; }
            // Music: ◀ ▶ and OK use the buttons; ▲ ▼ scroll plain lyrics.
            if (isAudio) {
                if (code === Key.UP || code === Key.DOWN) { scrollLyrics(code === Key.UP ? -1 : 1); return true; }
                return false;
            }
            if (isLive && !onButton) {
                if (code === Key.UP) { changeChannel(1); return true; }
                if (code === Key.DOWN) { changeChannel(-1); return true; }
                // OK brings up the buttons (sound, subtitles, info); a second OK pauses.
                if ((code === Key.OK || code === Key.SPACE) && wasOff) { openControls(); return true; }
            }
            if (onButton) {
                if (code === Key.UP && controls.contains(cur!)) { closeControls(); return true; }
                if ((code === Key.LEFT || code === Key.RIGHT) && !controls.contains(cur!)) { nudge(code === Key.LEFT ? -1 : 1); return true; }
                return false;   // ◀ ▶ OK move between and press the buttons
            }
            switch (code) {
                case Key.LEFT: nudge(-1); return true;
                case Key.RIGHT: nudge(1); return true;
                case Key.OK: case Key.SPACE:
                    if (wasOff) { if (video.paused) togglePause(); } else togglePause();
                    return true;
                case Key.DOWN: openControls(); return true;
                case Key.UP: return true;
            }
            return false;
        }

        function close(fromPlayer: boolean): void {
            if (closed) return;
            closed = true;
            loadRun++;   // an answer still on its way is ignored (and its Live TV stream closed)
            const bye: Promise<any>[] = [];
            if (started && src) bye.push(api.report('stop', reportBody(now())));
            clearInterval(tick); clearInterval(reportTimer); clearTimeout(hideTimer); clearTimeout(seekTimer); clearTimeout(chTimer);
            if (stillCancel) { stillCancel(); stillCancel = null; }
            // Stop the video outright: no more segment or playlist requests (live.m3u8) for this stream.
            try { video.pause(); video.removeAttribute('src'); video.load(); } catch (e) { /* */ }
            // Let the server stop converting and release the Live TV tuner straight away.
            if (playSession && method !== 'DirectPlay') bye.push(api.stopEncoding(playSession));
            if (src && src.LiveStreamId) bye.push(api.closeLiveStream(src.LiveStreamId));
            lastClose = Promise.all(bye);
            lastClosedAt = Date.now();
            if (active && active.screen === screen) active = null;
            // Leaving the player (not moving on to the next episode) ends the timer and the player's Quality pick.
            if (!active && !replacing) { Sleep.clear(); sessionBitrate = 0; }
            SyncPlay.playerClosed(sync);
            if (fromPlayer && Nav.top() === screen) Nav.pop();
        }

        const screen: Page = {
            el,
            start: () => isAudio ? npButtons.querySelector('[data-k="play"]') as HTMLElement : null,
            onKey: (code) => onKey(code),
            onBack: () => {
                if (!infoBox.classList.contains('hidden')) { infoBox.classList.add('hidden'); return true; }
                if (controlsOpen) { closeControls(); hideChrome(true); return true; }
                close(false);
                return false;   // Nav pops the player
            },
            destroy: () => close(false),
        };

        // Go.
        tick = window.setInterval(render, 250);
        reportTimer = window.setInterval(() => { if (!video.paused) report('progress'); }, 10000);
        el.addEventListener('mousemove', () => showChrome());
        timeline.addEventListener('click', (e: MouseEvent) => {
            const r = timeline.getBoundingClientRect(); const d = duration || video.duration || 0;
            if (d) seekTo((e.clientX - r.left) / r.width * d);
        });
        api.segments(item.Id).then(s => { segments = s; renderSegments(); });
        if (!isLive && !isAudio) loadTrickplay();
        if (isAudio) { audioButtons(); loadLyrics(); }
        load(startSec);
        if (!isLive) SyncPlay.playerOpened(sync);

        return { screen, close };
    }

    /** Resolves once the server has the last player's stop (where you left off), at most 3 s, so pages that
     *  refresh after the player closes show the right resume point. */
    function settled(): Promise<any> { return Promise.race([lastClose.catch(() => null), delay(3000)]); }
    return { open, current: () => active, settled, closedAt: () => lastClosedAt };
})();
