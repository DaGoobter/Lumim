// What webOS 3 (Chrome 38, 2016 TVs) lacks and the rest of the app uses. Everything newer has these already.

interface ObjectConstructor { assign(target: any, ...sources: any[]): any; }

if (!(Object as any).assign) {
    (Object as any).assign = function (target: any) {
        for (let i = 1; i < arguments.length; i++) {
            const s = arguments[i];
            if (s) for (const k in s) if (Object.prototype.hasOwnProperty.call(s, k)) target[k] = s[k];
        }
        return target;
    };
}
if (!(Array.prototype as any).find) {
    (Array.prototype as any).find = function (fn: (v: any, i: number, a: any[]) => boolean) {
        for (let i = 0; i < this.length; i++) if (fn(this[i], i, this)) return this[i];
        return undefined;
    };
}
if (!(Array.prototype as any).findIndex) {
    (Array.prototype as any).findIndex = function (fn: (v: any, i: number, a: any[]) => boolean) {
        for (let i = 0; i < this.length; i++) if (fn(this[i], i, this)) return i;
        return -1;
    };
}
if (!(Array.prototype as any).includes) {
    (Array.prototype as any).includes = function (v: any) { return this.indexOf(v) >= 0; };
}
if (!(String.prototype as any).includes) {
    (String.prototype as any).includes = function (v: string) { return this.indexOf(v) >= 0; };
}
if (!(String.prototype as any).startsWith) {
    (String.prototype as any).startsWith = function (v: string) { return this.lastIndexOf(v, 0) === 0; };
}
if (!(String.prototype as any).endsWith) {
    (String.prototype as any).endsWith = function (v: string) { return this.indexOf(v, this.length - v.length) >= 0; };
}
if (!(Array as any).from) {
    (Array as any).from = function (a: any) { return Array.prototype.slice.call(a); };
}
if (!(Element.prototype as any).closest) {
    (Element.prototype as any).closest = function (sel: string) {
        let el: any = this;
        while (el && el.nodeType === 1) { if ((el.matches || el.webkitMatchesSelector).call(el, sel)) return el; el = el.parentElement; }
        return null;
    };
}
