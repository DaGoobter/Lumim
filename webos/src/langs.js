"use strict";
const LANGUAGES = [['eng', 'English'], ['spa', 'Spanish'], ['fre', 'French'], ['ger', 'German'], ['ita', 'Italian'],
    ['por', 'Portuguese'], ['jpn', 'Japanese'], ['kor', 'Korean'], ['chi', 'Chinese'], ['rus', 'Russian'], ['ara', 'Arabic'], ['hin', 'Hindi'],
    ['dut', 'Dutch'], ['swe', 'Swedish'], ['nor', 'Norwegian'], ['dan', 'Danish'], ['fin', 'Finnish'], ['pol', 'Polish'], ['tur', 'Turkish'],
    ['gre', 'Greek'], ['heb', 'Hebrew'], ['tha', 'Thai'], ['vie', 'Vietnamese'], ['ind', 'Indonesian'], ['tgl', 'Tagalog']];
const LANG_ALIASES = { en: 'eng', es: 'spa', fra: 'fre', fr: 'fre', deu: 'ger', de: 'ger', it: 'ita', pt: 'por', ja: 'jpn',
    ko: 'kor', zho: 'chi', zh: 'chi', ru: 'rus', ar: 'ara', hi: 'hin', nld: 'dut', nl: 'dut', sv: 'swe', nob: 'nor', nno: 'nor', no: 'nor', nb: 'nor',
    da: 'dan', fi: 'fin', pl: 'pol', tr: 'tur', ell: 'gre', el: 'gre', he: 'heb', th: 'tha', vi: 'vie', id: 'ind', fil: 'tgl', tl: 'tgl' };
const SUB_MODES = [['None', 'Off'], ['OnlyForced', 'Forced only'], ['Always', 'Always on'], ['Smart', 'When audio isn’t my language']];
const TrackLangs = (() => {
    let cfg = null;
    let forUser = '';
    function code(raw) { const r = String(raw || '').toLowerCase(); return LANG_ALIASES[r] || r; }
    function load() {
        const who = api.server + '|' + api.userId;
        if (cfg && forUser === who)
            return Promise.resolve(cfg);
        return api.get('Users/' + api.userId).then(u => { forUser = who; cfg = (u && u.Configuration) || {}; return cfg; });
    }
    function save(change) {
        return api.get('Users/' + api.userId).then(u => {
            const c = (u && u.Configuration) || {};
            for (const k in change)
                c[k] = change[k];
            cfg = c;
            return api.send('Users/Configuration', c, 'POST', { userId: api.userId })
                .catch(() => api.send('Users/' + api.userId + '/Configuration', c, 'POST')).then(() => undefined);
        });
    }
    function name(c) { const hit = LANGUAGES.filter(l => l[0] === c)[0]; return hit ? hit[1] : (c ? c.toUpperCase() : ''); }
    return {
        load, save, name,
        audio: () => (cfg ? code(cfg.AudioLanguagePreference) : ''),
        subtitle: () => (cfg ? code(cfg.SubtitleLanguagePreference) : ''),
        mode: () => (cfg && cfg.SubtitleMode) || 'Default',
    };
})();
