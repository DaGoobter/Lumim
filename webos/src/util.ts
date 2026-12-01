// Small helpers shared by the whole app: building the page, saved settings, formatting, network requests.

type Child = Node | string | number | null | undefined | false | Child[];
type Props = { [k: string]: any } | null;

/** Builds an element: h('div', { class: 'card', onclick: fn }, child, ...). */
function h(tag: string, props?: Props, ...children: Child[]): HTMLElement {
    const el = document.createElement(tag);
    if (props) {
        for (const k in props) {
            const v = props[k];
            if (v === undefined || v === null || v === false) continue;
            if (k === 'class') el.className = v;
            else if (k === 'style' && typeof v === 'object') Object.assign(el.style, v);
            else if (k.indexOf('on') === 0 && typeof v === 'function') (el as any)[k] = v;
            else if (k === 'html') el.innerHTML = v;
            else el.setAttribute(k, v === true ? '' : String(v));
        }
    }
    append(el, children);
    return el;
}

function append(el: Node, children: Child[]): void {
    for (const c of children) {
        if (c === null || c === undefined || c === false) continue;
        if (Array.isArray(c)) append(el, c);
        else if (typeof c === 'string' || typeof c === 'number') el.appendChild(document.createTextNode(String(c)));
        else el.appendChild(c);
    }
}

function clear(el: Node): void { while (el.firstChild) el.removeChild(el.firstChild); }

/** Saved settings and accounts (localStorage survives app restarts and updates). */
const Store = {
    get<T>(key: string, fallback: T): T {
        try { const v = localStorage.getItem('huefin.' + key); return v === null ? fallback : JSON.parse(v); } catch (e) { return fallback; }
    },
    set(key: string, value: any): void {
        try { if (value === undefined) localStorage.removeItem('huefin.' + key); else localStorage.setItem('huefin.' + key, JSON.stringify(value)); } catch (e) { /* full */ }
    },
};

function uuid(): string {
    return 'xxxxxxxxxxxx4xxxyxxxxxxxxxxxxxxx'.replace(/[xy]/g, c => {
        const r = Math.random() * 16 | 0;
        return (c === 'x' ? r : (r & 0x3 | 0x8)).toString(16);
    });
}

/** "1h 52m" from Jellyfin ticks (10,000,000 per second). */
function runtimeText(ticks?: number): string | null {
    if (!ticks) return null;
    const m = Math.round(ticks / 600000000);
    return m >= 60 ? Math.floor(m / 60) + 'h ' + (m % 60) + 'm' : m + 'm';
}

/** "1:02:03" / "4:05" from seconds. */
function clockText(sec: number): string {
    if (!isFinite(sec) || sec < 0) sec = 0;
    const s = Math.floor(sec % 60), m = Math.floor(sec / 60) % 60, hr = Math.floor(sec / 3600);
    const ss = (s < 10 ? '0' : '') + s;
    return hr > 0 ? hr + ':' + (m < 10 ? '0' : '') + m + ':' + ss : m + ':' + ss;
}

function timeOfDay(d?: Date): string {
    d = d || new Date();
    let hr = d.getHours(); const m = d.getMinutes(); const pm = hr >= 12;
    hr = hr % 12 || 12;
    return hr + ':' + (m < 10 ? '0' : '') + m + (pm ? ' PM' : ' AM');
}

let toastTimer = 0;
function toast(text: string, ms?: number): void {
    const t = document.getElementById('toast')!;
    clear(t);
    t.appendChild(h('div', null, text));
    clearTimeout(toastTimer);
    toastTimer = window.setTimeout(() => clear(t), ms || 4000);
}

class HttpError extends Error {
    status: number;
    constructor(status: number, message: string) { super(message); this.status = status; }
}

/** A request with XMLHttpRequest (fetch isn't on webOS 3). Resolves with the parsed JSON, or null for an empty reply. */
function http(method: string, url: string, headers: { [k: string]: string }, body?: any, timeoutMs?: number): Promise<any> {
    return new Promise((resolve, reject) => {
        const x = new XMLHttpRequest();
        x.open(method, url, true);
        x.timeout = timeoutMs || 20000;
        for (const k in headers) x.setRequestHeader(k, headers[k]);
        if (body !== undefined && body !== null && typeof body !== 'string') { x.setRequestHeader('Content-Type', 'application/json'); body = JSON.stringify(body); }
        x.onload = () => {
            if (x.status >= 200 && x.status < 300) {
                if (!x.responseText) { resolve(null); return; }
                try { resolve(JSON.parse(x.responseText)); } catch (e) { resolve(x.responseText); }
            } else {
                let msg = 'The server answered ' + x.status;
                if (x.status === 401) msg = 'Wrong username or password, or you were signed out.';
                reject(new HttpError(x.status, msg));
            }
        };
        x.onerror = () => reject(new HttpError(0, "Couldn't reach the server. Check the address and that the TV is on the same network."));
        x.ontimeout = () => reject(new HttpError(0, 'The server took too long to answer.'));
        x.send(body === undefined ? null : body);
    });
}

function delay(ms: number): Promise<void> { return new Promise(r => setTimeout(r, ms)); }

/** Runs a list of jobs a few at a time (old TVs struggle with many requests at once). */
function each<T>(items: T[], limit: number, fn: (v: T) => Promise<void>): Promise<void> {
    let i = 0;
    const next = (): Promise<void> => {
        if (i >= items.length) return Promise.resolve();
        const v = items[i++];
        return fn(v).catch(() => undefined).then(next);
    };
    const runners: Promise<void>[] = [];
    for (let k = 0; k < Math.min(limit, items.length); k++) runners.push(next());
    return Promise.all(runners).then(() => undefined);
}
