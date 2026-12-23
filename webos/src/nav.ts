// Moving around with the remote: screens stack up (Back returns to the last one), and the arrow keys move focus to
// the nearest item in that direction. The Magic Remote's pointer focuses whatever it hovers over.

interface Page {
    el: HTMLElement;
    /** Where focus goes when the screen is shown (or comes back into view). */
    start?(): HTMLElement | null;
    onShow?(): void;
    onHide?(): void;
    onBack?(): boolean;
    onKey?(code: number, e: KeyboardEvent): boolean;
    destroy?(): void;
    lastFocus?: HTMLElement | null;
    /** Tab screens stay alive when switching tabs. */
    keep?: boolean;
}

const Key = {
    LEFT: 37, UP: 38, RIGHT: 39, DOWN: 40, OK: 13, BACK: 461, ESC: 27, BACKSPACE: 8,
    PLAY: 415, PAUSE: 19, PLAYPAUSE: 10252, STOP: 413, REWIND: 412, FF: 417, RED: 403, GREEN: 404, YELLOW: 405, BLUE: 406,
    CH_UP: 33, CH_DOWN: 34, INFO: 457, SPACE: 32,
};

const Nav = (() => {
    const stack: Page[] = [];
    let modal: { el: HTMLElement; close: () => void; lastFocus: HTMLElement | null; onKey?: (code: number) => boolean } | null = null;
    let current: HTMLElement | null = null;
    let pointer = false;

    function app(): HTMLElement { return document.getElementById('app')!; }
    function top(): Page | undefined { return stack[stack.length - 1]; }
    function scope(): HTMLElement | null { return modal ? modal.el : (top() ? top()!.el : null); }

    function visible(el: HTMLElement): boolean {
        if (!el.offsetParent && el.style.position !== 'fixed') return false;
        const r = el.getBoundingClientRect();
        return r.width > 0 && r.height > 0;
    }
    function focusables(): HTMLElement[] {
        const s = scope(); if (!s) return [];
        return (Array.from(s.querySelectorAll('.f')) as HTMLElement[]).filter(e => !e.classList.contains('disabled') && visible(e));
    }

    function focus(el: HTMLElement | null, opts?: { noScroll?: boolean }): void {
        if (!el) return;
        if (current && current !== el) {
            current.classList.remove('focus');
            if (current.tagName === 'INPUT' && document.activeElement === current) current.blur();
        }
        current = el;
        el.classList.add('focus');
        if (!opts || !opts.noScroll) reveal(el);
        const t = top(); if (t && !modal) t.lastFocus = el;
        if (modal) modal.lastFocus = el;
        const cb = (el as any).onfocused; if (typeof cb === 'function') cb();
    }

    /** Slides rows and pages so the focused item is fully in view. */
    function reveal(el: HTMLElement): void {
        const row = el.closest('.row') as HTMLElement | null;
        if (row) {
            const r = el.getBoundingClientRect();
            let tx = +(row.getAttribute('data-tx') || 0);
            const pad = 90;
            if (r.right > 1920 - pad) tx -= r.right - (1920 - pad);
            if (r.left < pad) tx += pad - r.left;
            if (tx > 0) tx = 0;
            row.setAttribute('data-tx', String(tx));
            row.style.transform = row.style.webkitTransform = 'translateX(' + tx + 'px)';
        }
        const list = el.closest('.vlist') as HTMLElement | null;
        if (list) {
            const r = el.getBoundingClientRect(), box = list.parentElement!.getBoundingClientRect();
            let ty = +(list.getAttribute('data-ty') || 0);
            if (r.bottom > box.bottom - 10) ty -= r.bottom - (box.bottom - 10);
            if (r.top < box.top + 10) ty += box.top + 10 - r.top;
            if (ty > 0) ty = 0;
            list.setAttribute('data-ty', String(ty));
            list.style.transform = list.style.webkitTransform = 'translateY(' + ty + 'px)';
        }
        const inner = el.closest('.scroll-inner') as HTMLElement | null;
        if (inner) {
            let ty = +(inner.getAttribute('data-ty') || 0);
            if (el.closest('[data-top]')) ty = 0;
            else {
                const block = (el.closest('.shelf') as HTMLElement) || el;
                const r = block.getBoundingClientRect();
                const topMargin = +(inner.getAttribute('data-topmargin') || 130);
                if (r.bottom > 1080 - 40) ty -= r.bottom - (1080 - 40);
                if (r.top < topMargin) ty += topMargin - r.top;
                if (ty > 0) ty = 0;
            }
            inner.setAttribute('data-ty', String(ty));
            inner.style.transform = inner.style.webkitTransform = 'translateY(' + ty + 'px)';
        }
        // Like the Apple TV: the tab bar slides away once you scroll down, and comes back at the top.
        if (el.closest('.topbar')) document.body.classList.remove('scrolled');
        else if (inner) document.body.classList.toggle('scrolled', +(inner.getAttribute('data-ty') || 0) < -20);
        else document.body.classList.remove('scrolled');
    }

    /** The nearest focusable item in a direction, preferring ones lined up with the current item. */
    function move(dir: number): boolean {
        const all = focusables();
        if (!current || all.indexOf(current) < 0) { const s = start(); if (s) { focus(s); return true; } return false; }
        // Down from the tab bar: back to where you were in that tab (or its natural starting point), like the Apple TV.
        if (dir === Key.DOWN && current.closest('.topbar') && !modal) {
            const t = top(); const s = t && t.start ? t.start() : null;
            if (s && s !== current && !s.closest('.topbar') && all.indexOf(s) >= 0) { focus(s); return true; }
        }
        const a = current.getBoundingClientRect();
        const ax = a.left + a.width / 2, ay = a.top + a.height / 2;
        let best: HTMLElement | null = null, bestScore = Infinity;
        const inBar = !!current.closest('.topbar');
        const sideways = dir === Key.LEFT || dir === Key.RIGHT;
        const curRow = current.closest('.row');
        for (const el of all) {
            if (el === current) continue;
            // Left/right never jumps between the tab bar and the page (the end of a row stays put).
            if (sideways && !!el.closest('.topbar') !== inBar) continue;
            if (sideways && curRow && el.closest('.row') !== curRow) continue;
            const b = el.getBoundingClientRect();
            const bx = b.left + b.width / 2, by = b.top + b.height / 2;
            let main = 0, side = 0, overlap = 0;
            if (dir === Key.LEFT) { if (b.right > a.left + 4 || bx >= ax) continue; main = a.left - b.right; side = Math.abs(by - ay); overlap = Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top); }
            else if (dir === Key.RIGHT) { if (b.left < a.right - 4 || bx <= ax) continue; main = b.left - a.right; side = Math.abs(by - ay); overlap = Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top); }
            else if (dir === Key.UP) { if (b.bottom > a.top + 4 || by >= ay) continue; main = a.top - b.bottom; side = Math.abs(bx - ax); overlap = Math.min(a.right, b.right) - Math.max(a.left, b.left); }
            else { if (b.top < a.bottom - 4 || by <= ay) continue; main = b.top - a.bottom; side = Math.abs(bx - ax); overlap = Math.min(a.right, b.right) - Math.max(a.left, b.left); }
            // Moving up/down between rows: land on what's lined up, else the nearest to the left edge you'd expect.
            const score = Math.max(main, 0) + (overlap > 0 ? side * 0.3 : side * 2 + 400);
            if (score < bestScore) { bestScore = score; best = el; }
        }
        // Up and down between rows: remember the column each row was at, like the Apple TV.
        if (best && (dir === Key.UP || dir === Key.DOWN)) {
            const row = best.closest('.row') as HTMLElement | null;
            const mem = row && (row as any)._last as HTMLElement | undefined;
            if (row && mem && mem !== best && all.indexOf(mem) >= 0 && current.closest('.row') !== row) best = mem;
        }
        if (best) { const row = current.closest('.row') as any; if (row) row._last = current; focus(best); return true; }
        return false;
    }

    function blur(): void { if (current) current.classList.remove('focus'); current = null; }

    function start(): HTMLElement | null {
        const t = top();
        if (modal) { const f = modal.el.querySelector('.f.on') || modal.el.querySelector('.f'); return f as HTMLElement; }
        if (!t) return null;
        if (t.lastFocus && t.el.contains(t.lastFocus) && visible(t.lastFocus)) return t.lastFocus;
        const s = t.start ? t.start() : null;
        return s || (t.el.querySelector('.f') as HTMLElement);
    }

    function show(s: Page): void {
        if (!s.el.parentNode) app().appendChild(s.el);
        s.el.classList.remove('hidden');
        if (s.onShow) s.onShow();
        setTimeout(() => { if (top() === s && !modal) { const f = start(); if (f) focus(f); else blur(); } }, 0);
    }
    function hide(s: Page): void {
        s.el.classList.add('hidden');
        if (s.onHide) s.onHide();
    }

    function push(s: Page): void { const t = top(); if (t) hide(t); stack.push(s); show(s); }
    function pop(): void {
        if (stack.length <= 1) return;
        const s = stack.pop()!;
        hide(s);
        if (!s.keep) { if (s.destroy) s.destroy(); if (s.el.parentNode) s.el.parentNode.removeChild(s.el); }
        show(top()!);
    }
    /** Swaps the top screen for another (the next episode replacing this one), without showing what's underneath. */
    function replace(s: Page): void {
        closeModal();
        const old = stack.pop();
        if (old) { hide(old); if (!old.keep) { if (old.destroy) old.destroy(); if (old.el.parentNode) old.el.parentNode.removeChild(old.el); } }
        stack.push(s); show(s);
    }
    function reset(s: Page): void {
        while (stack.length) { const x = stack.pop()!; if (x.destroy) x.destroy(); if (x.el.parentNode) x.el.parentNode.removeChild(x.el); }
        closeModal();
        current = null;
        stack.push(s); show(s);
    }
    /** Swaps the root screen (switching tabs) without rebuilding it. */
    function setRoot(s: Page): void {
        const old = stack[0];
        if (old === s) { while (stack.length > 1) pop(); return; }
        while (stack.length > 1) pop();
        if (old) { hide(old); if (!old.keep) { if (old.destroy) old.destroy(); if (old.el.parentNode) old.el.parentNode.removeChild(old.el); } }
        stack[0] = s;
        show(s);
    }

    /** Shows a pop-up over the screen. onKey (optional) sees each key first; returning true means it was handled. */
    function openModal(el: HTMLElement, onClose?: () => void, onKey?: (code: number) => boolean): () => void {
        closeModal();
        const prev = current;
        const close = () => {
            if (!modal || modal.el !== el) return;
            modal = null;
            if (el.parentNode) el.parentNode.removeChild(el);
            if (onClose) onClose();
            if (prev && document.body.contains(prev)) focus(prev, { noScroll: true }); else focus(start());
        };
        modal = { el, close, lastFocus: null, onKey };
        app().appendChild(el);
        setTimeout(() => focus(start()), 0);
        return close;
    }
    function closeModal(): void { if (modal) modal.close(); }

    function exitApp(): void {
        const w: any = window;
        try { if (w.webOSSystem && w.webOSSystem.platformBack) { w.webOSSystem.platformBack(); return; } } catch (e) { /* */ }
        try { if (w.PalmSystem && w.PalmSystem.platformBack) { w.PalmSystem.platformBack(); return; } } catch (e) { /* */ }
        try { window.close(); } catch (e) { /* */ }
    }

    function back(): void {
        if (modal) { closeModal(); return; }
        const t = top();
        if (t && t.onBack && t.onBack()) return;
        if (stack.length > 1) { pop(); return; }
        exitApp();
    }

    function onKey(e: KeyboardEvent): void {
        const code = e.keyCode;
        const active = document.activeElement as HTMLElement | null;
        const typing = !!active && active.tagName === 'INPUT';
        if (pointer && code >= 37 && code <= 40) pointer = false;
        // While typing, left/right move the cursor in the text; up/down/back leave the box.
        if (typing) {
            if (code === Key.LEFT || code === Key.RIGHT || (code === Key.BACKSPACE)) return;
            if (code === Key.OK) { active!.blur(); e.preventDefault(); const cb = (active as any).onsubmit; if (typeof cb === 'function') cb(); return; }
            if (code === Key.UP || code === Key.DOWN || code === Key.BACK || code === Key.ESC) active!.blur();
            if (code === Key.BACK || code === Key.ESC) { e.preventDefault(); return; }
        }
        const t = top();
        if (!modal && t && t.onKey && t.onKey(code, e)) { e.preventDefault(); return; }
        if (modal && modal.onKey && modal.onKey(code)) { e.preventDefault(); return; }
        switch (code) {
            case Key.LEFT: case Key.RIGHT: case Key.UP: case Key.DOWN:
                e.preventDefault(); move(code); return;
            case Key.OK: case Key.SPACE:
                if (current && document.body.contains(current)) {
                    e.preventDefault();
                    if (current.tagName === 'INPUT') { current.focus(); return; }
                    current.click();
                }
                return;
            case Key.BACK: case Key.ESC:
                e.preventDefault(); back(); return;
            case Key.BACKSPACE:
                if (!typing) { e.preventDefault(); back(); }
                return;
        }
    }

    function init(): void {
        document.addEventListener('keydown', onKey, true);
        // Magic Remote pointer: hovering focuses (without scrolling the page under the pointer).
        document.addEventListener('mouseover', e => {
            pointer = true;
            const el = (e.target as HTMLElement).closest ? (e.target as HTMLElement).closest('.f') as HTMLElement : null;
            const s = scope();
            if (el && s && s.contains(el) && el !== current) focus(el, { noScroll: true });
        }, true);
        // Scroll wheel on the Magic Remote moves like up/down.
        let wheelAt = 0;
        document.addEventListener('mousewheel', (e: any) => {
            const now = Date.now(); if (now - wheelAt < 120) return; wheelAt = now;
            move(e.wheelDelta < 0 ? Key.DOWN : Key.UP);
        }, true);
        // webOS: pointer shown/hidden.
        document.addEventListener('cursorStateChange', (e: any) => { pointer = !!(e.detail && e.detail.visibility); }, false);
        // The TV puts apps to sleep in the background; screens can refresh when we're back.
        document.addEventListener('webkitvisibilitychange', () => { const t = top(); if (!document.hidden && t && t.onShow) t.onShow(); }, false);
    }

    return { init, push, pop, replace, reset, setRoot, focus, blur, start, move, back, openModal, closeModal, top, current: () => current, depth: () => stack.length, exitApp, hasModal: () => !!modal };
})();
