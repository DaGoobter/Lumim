// Huefin Rewind: a year of watching as a story of full-screen slides (left/right on the remote to move, Back to close).
// The server's Huefin DJ plugin works the numbers out, so the TV shows the same recap as every other Huefin app.

interface RewindRef { id: string; name: string; date?: string | null; }
interface RewindData {
    year: number; estimatedBefore?: string | null; minutes: number; titles: number; movies: number; episodes: number; shows: number;
    rewatches: number; liveMinutes: number; months: number[];
    topShows: { id: string; name: string; count: number; minutes: number }[];
    topMovies: { id: string; name: string; count: number; minutes: number }[];
    topGenres: { name: string; count: number }[];
    busiestDay?: { date: string; minutes: number; titles: number } | null;
    binge?: { id: string; name: string; episodes: number; date: string } | null;
    first?: RewindRef | null; lateNightPercent: number; favoriteDevice?: string | null;
    persona: { name: string; blurb: string }; percentile?: number | null; sharing: boolean; sharers: number;
    server: { people: number; hours: number; topShow?: RewindRef | null; topMovie?: RewindRef | null };
    twin?: { name: string; shared: number; titles: RewindRef[] } | null;
    awards: { title: string; name: string; detail: string; you: boolean }[];
}

const RewindSeason = {
    FIRST: 2026,
    /** December shows this year's Rewind; January shows the year that just ended. */
    featured(): number | null {
        const d = new Date(), m = d.getMonth() + 1, y = d.getFullYear();
        if (m === 12) return y;
        if (m === 1 && y - 1 >= RewindSeason.FIRST) return y - 1;
        return null;
    },
    years(): number[] {
        const y = new Date().getFullYear(), list: number[] = [];
        for (let k = y - 1; k >= RewindSeason.FIRST; k--) list.push(k);
        const f = RewindSeason.featured();
        if (f !== null && list.indexOf(f) < 0) list.unshift(f);
        return list;
    },
};

const MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
const DAYS = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];

function rwDay(s: string): Date | null {
    const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(s || '');
    return m ? new Date(+m[1], +m[2] - 1, +m[3]) : null;
}
function rwPretty(s: string): string {
    const d = rwDay(s);
    return d ? DAYS[d.getDay()] + ', ' + MONTHS[d.getMonth()] + ' ' + d.getDate() : s;
}
/** 1915 → "1,915". */
function num(n: number): string { return String(Math.round(n)).replace(/\B(?=(\d{3})+(?!\d))/g, ','); }
function rgba(hex: string, a: number): string {
    const n = parseInt(hex.slice(1), 16);
    return 'rgba(' + ((n >> 16) & 255) + ',' + ((n >> 8) & 255) + ',' + (n & 255) + ',' + a + ')';
}
function rwArt(id: string, type: string, w: number): string | null {
    return id ? api.url('Items/' + id + '/Images/' + type, { maxWidth: w, quality: 90 }) : null;
}

/** Loads a year's Rewind and opens it; says so when there's nothing (or no plugin on the server). */
function openRewind(year: number): void {
    api.get('HuefinDJ/Rewind/' + year).then((r: RewindData) => {
        if (!r || !r.titles) { toast('Nothing yet for ' + year + '. Finish a movie or an episode and it will show up here.'); return; }
        Nav.push(rewindStory(r));
    }).catch(() => toast("Rewind needs the Huefin DJ plugin on your server. Ask its admin to add it (Dashboard → Plugins)."));
}

function rewindStory(start: RewindData): Page {
    let d = start;
    let index = 0;
    const stage = h('div', { class: 'rw-stage' });
    const bars = h('div', { class: 'rw-bars' });
    const el = h('div', { class: 'screen rw' }, stage, bars);

    type Slide = { hue: string; hue2: string; build: () => HTMLElement };
    function slides(): Slide[] {
        const s: Slide[] = [];
        const busiest = d.months.reduce((best, v, i) => (v > d.months[best] ? i : best), 0);
        s.push({ hue: '#FF4D6D', hue2: '#9B5CFF', build: () => col(
            h('div', { class: 'rw-eyebrow', style: { color: '#FF4D6D' } }, 'Huefin Rewind'),
            h('div', { class: 'rw-huge' }, 'Your ' + d.year),
            h('div', { class: 'rw-body' }, "A year of pressing play. Let's look back."),
            estimate() ? h('div', { class: 'rw-small dim' }, estimate()) : null,
            h('div', { class: 'rw-small dim', style: { marginTop: '60px' } }, 'Press right on the remote to begin')) });
        s.push({ hue: '#FFA62B', hue2: '#FF4D6D', build: () => {
            const n = h('div', { class: 'rw-huge', style: { color: '#FFA62B' } }, '0');
            countUp(n, Math.round(d.minutes / 60));
            const p = d.percentile;
            return col(h('div', { class: 'rw-body' }, 'You watched'), n,
                h('div', { class: 'rw-big' }, Math.round(d.minutes / 60) === 1 ? 'hour' : 'hours'),
                h('div', { class: 'rw-body' }, num(d.titles) + ' titles · ' + num(d.movies) + ' movies · ' + num(d.episodes) + ' episodes'),
                p !== null && p !== undefined && p >= 10 ? h('div', { class: 'rw-body b' }, "That's more than " + p + '% of the people on this server.') : null,
                d.liveMinutes >= 60 ? h('div', { class: 'rw-small dim' }, 'Plus ' + Math.floor(d.liveMinutes / 60) + ' hours of Live TV.') : null);
        } });
        if (d.months[busiest] > 0) s.push({ hue: '#FFE45C', hue2: '#3EF0A0', build: () => {
            const top = Math.max(1, Math.max.apply(null, d.months));
            const chart = h('div', { class: 'rw-months' }, d.months.map((v, i) => h('div', { class: 'rw-mcol' },
                h('div', { class: 'rw-mbar' + (i === busiest ? ' on' : ''), style: { height: Math.max(6, Math.round(380 * v / top)) + 'px' } }),
                h('div', { class: 'rw-small dim' }, MONTHS[i].charAt(0)))));
            return col(h('div', { class: 'rw-body' }, 'Your year, month by month'),
                h('div', { class: 'rw-huge', style: { color: '#FFE45C' } }, MONTHS[busiest]),
                h('div', { class: 'rw-body' }, 'was your busiest month: ' + Math.round(d.months[busiest] / 60) + ' hours.'), chart);
        } });
        if (d.topShows.length) s.push({ hue: '#3DA9FF', hue2: '#9B5CFF', build: () => {
            const t = d.topShows[0], art = rwArt(t.id, 'Backdrop', 1280);
            return h('div', { class: 'rw-split' },
                h('div', { class: 'rw-left' },
                    h('div', { class: 'rw-body' }, 'Your #1 show'),
                    h('div', { class: 'rw-big' }, t.name),
                    h('div', { class: 'rw-body b', style: { color: '#3DA9FF' } }, t.count + ' episode' + (t.count === 1 ? '' : 's') + (t.minutes ? ' · ' + Math.round(t.minutes / 60) + ' hours' : '')),
                    ranked(d.topShows.slice(1).map(x => [x.name, x.count + ' ep']), 2, '#3DA9FF')),
                art ? h('div', { class: 'rw-art', style: { backgroundImage: 'url("' + art + '")' } }) : null);
        } });
        if (d.topMovies.length) s.push({ hue: '#9B5CFF', hue2: '#FF4D6D', build: () => col(
            h('div', { class: 'rw-body' }, 'Your top movies'),
            h('div', { class: 'rw-posters' }, d.topMovies.slice(0, 5).map((m, i) => {
                const art = rwArt(m.id, 'Primary', 400);
                return h('div', { class: 'rw-poster' },
                    h('div', { class: 'rw-pimg', style: art ? { backgroundImage: 'url("' + art + '")' } : {} }, h('span', { class: 'rw-rank' }, String(i + 1))),
                    h('div', { class: 'rw-small b' }, m.name),
                    m.count > 1 ? h('div', { class: 'rw-small', style: { color: '#9B5CFF' } }, 'Watched ' + m.count + '×') : null);
            }))) });
        if (d.topGenres.length) s.push({ hue: '#3EF0A0', hue2: '#3DA9FF', build: () => {
            const top = Math.max(1, d.topGenres[0].count);
            return col(h('div', { class: 'rw-body' }, 'You were mostly in the mood for'),
                h('div', { class: 'rw-huge', style: { color: '#3EF0A0' } }, d.topGenres[0].name),
                d.topGenres.slice(0, 5).map((g, i) => h('div', { class: 'rw-genre' }, h('div', { class: 'rw-small b' }, g.name),
                    h('div', { class: 'rw-gbar' + (i === 0 ? ' on' : ''), style: { width: Math.max(3, Math.round(100 * g.count / top)) + '%' } }))));
        } });
        if (d.binge || d.busiestDay) s.push({ hue: '#FF4D6D', hue2: '#FFA62B', build: () => col(
            d.binge ? h('div', { class: 'rw-fact' }, h('div', { class: 'rw-body b', style: { color: '#FF4D6D' } }, 'Biggest binge'),
                h('div', { class: 'rw-big' }, d.binge.episodes + ' episodes of ' + d.binge.name),
                h('div', { class: 'rw-body' }, 'in one day — ' + rwPretty(d.binge.date) + '.')) : null,
            d.busiestDay ? h('div', { class: 'rw-fact' }, h('div', { class: 'rw-body b', style: { color: '#FFA62B' } }, 'Your biggest day'),
                h('div', { class: 'rw-big' }, rwPretty(d.busiestDay.date)),
                h('div', { class: 'rw-body' }, Math.round(d.busiestDay.minutes / 60 * 10) / 10 + ' hours of watching, ' + d.busiestDay.titles + ' titles.')) : null,
            d.lateNightPercent >= 15 ? h('div', { class: 'rw-body b' }, d.lateNightPercent + '% of your plays started after 10 pm.') : null) });
        if (d.first || d.favoriteDevice || d.rewatches > 0) s.push({ hue: '#3DA9FF', hue2: '#3EF0A0', build: () => col(
            d.first ? fact('Where it started', d.first.name, d.first.date ? 'Your first watch of the year, ' + rwPretty(d.first.date) + '.' : 'Your first watch of the year.', '#3DA9FF') : null,
            d.favoriteDevice ? fact('Favourite screen', d.favoriteDevice, 'Where you spent most of your watching time.', '#3EF0A0') : null,
            d.rewatches > 0 ? fact('On repeat', d.rewatches + ' rewatch' + (d.rewatches === 1 ? '' : 'es'), 'Titles you came back to more than once.', '#3DA9FF') : null) });
        s.push({ hue: '#9B5CFF', hue2: '#FF4D6D', build: () => col(
            h('div', { class: 'rw-body' }, 'Your watcher type'),
            h('div', { class: 'rw-huge', style: { color: '#9B5CFF' } }, d.persona.name),
            h('div', { class: 'rw-body' }, d.persona.blurb)) });
        if (d.server.people >= 2) s.push({ hue: '#3EF0A0', hue2: '#FFE45C', build: together });
        s.push({ hue: '#FFA62B', hue2: '#9B5CFF', build: () => h('div', { class: 'rw-center' }, summaryCard(),
            h('div', { class: 'rw-small dim', style: { marginTop: '24px' } }, 'Open Huefin Rewind on your phone to share this card.')) });
        return s;
    }

    function estimate(): string {
        const e = d.estimatedBefore ? rwDay(d.estimatedBefore) : null;
        if (!e || e.getTime() <= new Date(d.year, 0, 1).getTime()) return '';
        return 'Before ' + MONTHS[e.getMonth()] + ' ' + e.getDate() + ', Huefin only knows the last time you played each title, so those months are estimates.';
    }

    function together(): HTMLElement {
        let line = 'watched by ' + d.server.people + ' people';
        if (d.server.topShow) line += '. The favourite show: ' + d.server.topShow.name;
        if (d.server.topMovie) line += '; the favourite movie: ' + d.server.topMovie.name;
        const parts: Child[] = [h('div', { class: 'rw-body' }, "This server's year"),
            h('div', { class: 'rw-big', style: { color: '#3EF0A0' } }, num(d.server.hours) + ' hours'), h('div', { class: 'rw-body' }, line + '.')];
        if (d.sharing) {
            if (d.twin) {
                let tl = 'You both watched ' + d.twin.titles.map(t => t.name).join(', ');
                if (d.twin.shared > d.twin.titles.length) tl += ' and ' + (d.twin.shared - d.twin.titles.length) + ' more';
                parts.push(h('div', { class: 'rw-fact' }, h('div', { class: 'rw-body b', style: { color: '#FFE45C' } }, 'Your watch twin'),
                    h('div', { class: 'rw-big' }, d.twin.name), h('div', { class: 'rw-body' }, tl + '.')));
            }
            if (d.awards.length) parts.push(h('div', { class: 'rw-fact' }, h('div', { class: 'rw-body b', style: { color: '#FFE45C' } }, 'Server awards'),
                d.awards.map(a => h('div', { class: 'rw-body' + (a.you ? ' b' : '') }, '★ ' + a.title + ': ' + (a.you ? 'You! (' + a.detail + ')' : a.name + ' (' + a.detail + ')')))));
            else parts.push(h('div', { class: 'rw-small dim' }, 'Awards show up once at least two people here share their Rewind.'));
        } else {
            parts.push(h('div', { class: 'rw-body' }, 'Share your Rewind with the people on this server to find your watch twin and see who wins the server awards. Only people who share are named.'));
            parts.push(h('div', { class: 'rw-body b' }, 'Press OK to share mine.'));
        }
        return col(parts);
    }

    function summaryCard(): HTMLElement {
        const list = (title: string, names: string[], color: string) => names.length ? h('div', { class: 'rw-clist' },
            h('div', { class: 'rw-ctitle', style: { color } }, title), names.map((n, i) => h('div', { class: 'rw-citem' }, (i + 1) + '. ' + n))) : null;
        return h('div', { class: 'rw-card' },
            h('div', { class: 'rw-chead' }, h('span', null, 'Huefin Rewind'), h('span', null, String(d.year))),
            h('div', null, h('div', { class: 'rw-cpersona' }, d.persona.name), d.persona.blurb ? h('div', { class: 'rw-cblurb' }, d.persona.blurb) : null),
            h('div', { class: 'rw-cstats' }, [[num(d.minutes / 60), 'hours'], [num(d.movies), 'movies'], [num(d.episodes), 'episodes']].map(x =>
                h('div', null, h('div', { class: 'rw-cnum' }, String(x[0])), h('div', { class: 'rw-clabel' }, String(x[1]))))),
            list('Top shows', d.topShows.slice(0, 5).map(x => x.name), '#3DA9FF'),
            list('Top movies', d.topMovies.slice(0, 3).map(x => x.name), '#FF4D6D'),
            h('div', { class: 'rw-cbottom' },
                h('span', { class: 'rw-ctitle', style: { color: '#3EF0A0' } }, d.topGenres.length ? 'Top genre: ' + d.topGenres[0].name : ''),
                h('span', { class: 'rw-cfoot' }, 'Made with Huefin')));
    }

    function col(...kids: Child[]): HTMLElement { return h('div', { class: 'rw-col' }, kids); }
    function fact(label: string, big: string, small: string, color: string): HTMLElement {
        return h('div', { class: 'rw-fact' }, h('div', { class: 'rw-body b', style: { color } }, label), h('div', { class: 'rw-big' }, big), h('div', { class: 'rw-body dim' }, small));
    }
    function ranked(rows: string[][], start: number, color: string): HTMLElement {
        return h('div', { class: 'rw-ranked' }, rows.map((r, i) => h('div', { class: 'rw-rrow' },
            h('span', { class: 'rw-rnum', style: { color } }, String(start + i)), h('span', { class: 'rw-rname' }, r[0]), h('span', { class: 'rw-small dim' }, r[1]))));
    }
    function countUp(node: HTMLElement, target: number): void {
        const t0 = Date.now();
        const tick = () => {
            const k = Math.min(1, (Date.now() - t0) / 1200);
            node.textContent = num(target * (1 - Math.pow(1 - k, 3)));
            if (k < 1 && document.body.contains(node)) setTimeout(tick, 33);
        };
        setTimeout(tick, 200);
    }

    function show(): void {
        const list = slides();
        index = Math.max(0, Math.min(index, list.length - 1));
        const s = list[index];
        el.style.background = 'radial-gradient(circle at 100% 0%, ' + rgba(s.hue, 0.8) + ', rgba(7,6,15,0) 55%), radial-gradient(circle at 0% 100%, ' + rgba(s.hue2, 0.55) + ', rgba(7,6,15,0) 55%), #07060F';
        clear(stage);
        const page = s.build();
        page.className += ' rw-in';
        stage.appendChild(page);
        clear(bars);
        list.forEach((_, i) => bars.appendChild(h('div', { class: 'rw-seg' + (i <= index ? ' on' : '') })));
    }

    function share(): void {
        api.send('HuefinDJ/Rewind/Sharing', undefined, 'POST', { share: 'true' })
            .then(() => api.get('HuefinDJ/Rewind/' + d.year))
            .then((r: RewindData) => { d = r; show(); toast('Shared. You can turn it off in Settings → Huefin Rewind.'); })
            .catch(() => toast("Couldn't change that right now."));
    }

    show();
    return {
        el,
        start: () => null,
        onKey(code: number): boolean {
            const n = slides().length;
            if (code === Key.LEFT) { if (index > 0) { index--; show(); } return true; }
            if (code === Key.RIGHT || code === Key.PLAY || code === Key.PLAYPAUSE) { if (index < n - 1) { index++; show(); } return true; }
            if (code === Key.OK) {
                if (slides()[index].build === together && !d.sharing) share();
                else if (index < n - 1) { index++; show(); }
                return true;
            }
            return code === Key.UP || code === Key.DOWN;
        },
    };
}

/** The Home banner while Rewind is out (December and January). */
function rewindBanner(): HTMLElement | null {
    const y = RewindSeason.featured();
    if (y === null) return null;
    return h('div', { class: 'rw-banner f', 'data-id': 'rewind', onclick: () => openRewind(y) },
        h('div', { class: 'rw-btitle' }, 'Your ' + y + ' Rewind is here'),
        h('div', { class: 'rw-bsub' }, 'Your year of watching: top shows, big binges, your watcher type and more.'));
}

/** Settings → Huefin Rewind: this year's Rewind (in season), past years, and whether to share with others on the server. */
function rewindHub(): Page {
    const page = scrollPage('settings');
    const body = h('div', { class: 'set' });
    page.inner.appendChild(h('div', { class: 'page-title' }, 'Huefin Rewind'));
    page.inner.appendChild(body);
    let sharing: boolean | null = null;
    function render(): void {
        clear(body);
        const years = RewindSeason.years();
        if (!years.length) body.appendChild(h('div', { class: 'note' }, 'Your first Rewind arrives in December. Huefin is keeping track of what you watch until then.'));
        years.forEach(y => body.appendChild(h('div', { class: 'srow f', onclick: () => openRewind(y) },
            y === RewindSeason.featured() ? 'Your ' + y + ' Rewind' : 'Rewind ' + y, h('span', { class: 'v' }, 'Open'))));
        if (sharing !== null) {
            body.appendChild(h('div', { class: 'srow f', onclick: () => {
                const on = !sharing;
                api.send('HuefinDJ/Rewind/Sharing', undefined, 'POST', { share: on ? 'true' : 'false' })
                    .then(() => { sharing = on; render(); }).catch(() => toast("Couldn't change that right now."));
            } }, 'Share my Rewind on this server', h('span', { class: 'v' }, sharing ? 'On' : 'Off')));
            body.appendChild(h('div', { class: 'note' }, "People who share see each other in Rewind: your watch twin (who watched the most of the same things) and the server awards. Nobody who doesn't share is ever named."));
        }
        if (years.length) body.appendChild(h('div', { class: 'note' }, 'Rewind comes out every December and stays here afterwards.'));
    }
    render();
    const probe = RewindSeason.years()[0] || new Date().getFullYear();
    api.get('HuefinDJ/Rewind/' + probe).then((r: RewindData) => { sharing = !!r.sharing; render(); })
        .catch(() => body.appendChild(h('div', { class: 'note' }, "Rewind needs the Huefin DJ plugin on your server. Ask its admin to add it (Dashboard → Plugins).")));
    return { el: page.el, start: () => body.querySelector('.f') as HTMLElement | null };
}
