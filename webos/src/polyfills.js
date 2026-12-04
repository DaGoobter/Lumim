"use strict";
if (!Object.assign) {
    Object.assign = function (target) {
        for (let i = 1; i < arguments.length; i++) {
            const s = arguments[i];
            if (s)
                for (const k in s)
                    if (Object.prototype.hasOwnProperty.call(s, k))
                        target[k] = s[k];
        }
        return target;
    };
}
if (!Array.prototype.find) {
    Array.prototype.find = function (fn) {
        for (let i = 0; i < this.length; i++)
            if (fn(this[i], i, this))
                return this[i];
        return undefined;
    };
}
if (!Array.prototype.findIndex) {
    Array.prototype.findIndex = function (fn) {
        for (let i = 0; i < this.length; i++)
            if (fn(this[i], i, this))
                return i;
        return -1;
    };
}
if (!Array.prototype.includes) {
    Array.prototype.includes = function (v) { return this.indexOf(v) >= 0; };
}
if (!String.prototype.includes) {
    String.prototype.includes = function (v) { return this.indexOf(v) >= 0; };
}
if (!String.prototype.startsWith) {
    String.prototype.startsWith = function (v) { return this.lastIndexOf(v, 0) === 0; };
}
if (!String.prototype.endsWith) {
    String.prototype.endsWith = function (v) { return this.indexOf(v, this.length - v.length) >= 0; };
}
if (!Array.from) {
    Array.from = function (a) { return Array.prototype.slice.call(a); };
}
if (!Element.prototype.closest) {
    Element.prototype.closest = function (sel) {
        let el = this;
        while (el && el.nodeType === 1) {
            if ((el.matches || el.webkitMatchesSelector).call(el, sel))
                return el;
            el = el.parentElement;
        }
        return null;
    };
}
