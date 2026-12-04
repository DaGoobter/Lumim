"use strict";
const Device = (() => {
    let info = null;
    function chromeVersion() { const m = /Chrome\/(\d+)/.exec(navigator.userAgent); return m ? +m[1] : 0; }
    function sdkFromChrome(c) {
        if (!c)
            return 0;
        if (c < 53)
            return 3;
        if (c < 68)
            return 4;
        if (c < 79)
            return 5;
        if (c < 87)
            return 6;
        if (c < 94)
            return 7;
        if (c < 108)
            return 8;
        if (c < 120)
            return 9;
        return 10;
    }
    function yearFromSdk(sdk, minor) {
        if (sdk <= 3)
            return minor >= 5 ? 2017 : 2016;
        if (sdk === 4)
            return minor >= 5 ? 2019 : 2018;
        return 2015 + sdk;
    }
    function luna(uri, params) {
        return new Promise(resolve => {
            if (typeof PalmServiceBridge === 'undefined') {
                resolve(null);
                return;
            }
            try {
                const b = new PalmServiceBridge();
                const t = setTimeout(() => resolve(null), 2500);
                b.onservicecallback = (msg) => { clearTimeout(t); try {
                    resolve(JSON.parse(msg));
                }
                catch (e) {
                    resolve(null);
                } };
                b.call(uri, JSON.stringify(params));
            }
            catch (e) {
                resolve(null);
            }
        });
    }
    function load() {
        const w = window;
        let raw = {};
        try {
            raw = JSON.parse((w.webOSSystem && w.webOSSystem.deviceInfo) || (w.PalmSystem && w.PalmSystem.deviceInfo) || '{}');
        }
        catch (e) {
            raw = {};
        }
        const chrome = chromeVersion();
        let sdk = +raw.platformVersionMajor || 0, minor = +raw.platformVersionMinor || 0;
        if (!sdk)
            sdk = sdkFromChrome(chrome);
        const base = {
            model: raw.modelName || (sdk ? 'TV' : 'Browser'), sdk, sdkText: raw.platformVersion || (sdk ? String(sdk) : ''), chrome,
            year: sdk ? yearFromSdk(sdk, minor) : 2024, uhd: true, dolbyVision: true, hdr10: true, atmos: true,
        };
        info = base;
        return Promise.all([
            luna('luna://com.webos.service.tv.systemproperty/getSystemInfo', { keys: ['modelName', 'sdkVersion', 'UHD', 'firmwareVersion'] }),
            luna('luna://com.webos.service.config/getConfigs', { configNames: ['tv.model.*', 'tv.config.*', 'tv.hw.*'] }),
        ]).then(([sys, cfg]) => {
            if (sys && sys.returnValue !== false) {
                if (sys.modelName)
                    base.model = sys.modelName;
                if (sys.UHD !== undefined)
                    base.uhd = sys.UHD === 'true' || sys.UHD === true;
                if (sys.sdkVersion)
                    base.sdkText = sys.sdkVersion;
            }
            const c = cfg && cfg.configs;
            if (c) {
                for (const k in c) {
                    const v = c[k], lk = k.toLowerCase();
                    if (lk.indexOf('dolbyhdr') >= 0 || lk.indexOf('dolbyvision') >= 0)
                        base.dolbyVision = v === true || v === 'true' || v === 1;
                    if (lk.indexOf('atmos') >= 0)
                        base.atmos = v === true || v === 'true' || v === 1;
                }
            }
        });
    }
    function get() { return info || { model: 'LG TV', sdk: 0, sdkText: '', chrome: chromeVersion(), year: 2024, uhd: true, dolbyVision: true, hdr10: true, atmos: true }; }
    function name() { const i = get(); return isTV() ? 'LG ' + i.model : 'Huefin (browser)'; }
    function isTV() { return get().sdk > 0 && (typeof PalmServiceBridge !== 'undefined' || !!window.PalmSystem || !!window.webOSSystem); }
    function dtsDefault() { const y = get().year; return y <= 2019 || y >= 2022; }
    function trueHdDefault() { return get().year >= 2022; }
    function plays(setting, byYear) {
        const v = Store.get(setting, 'auto');
        return v === 'auto' ? byYear : v === 'on';
    }
    function profile(maxBitrate) {
        const i = get(), sdk = i.sdk || 7;
        const video = ['h264', 'hevc', 'mpeg2video'];
        if (sdk >= 4)
            video.push('vp9');
        if (sdk >= 5)
            video.push('av1');
        const audio = ['aac', 'mp3', 'ac3', 'eac3', 'mp2', 'pcm_s16le', 'pcm_s24le', 'lpcm', 'vorbis'];
        if (sdk >= 4)
            audio.push('flac');
        if (sdk >= 5)
            audio.push('opus');
        if (plays('audio.dts', dtsDefault()))
            audio.push('dts', 'dca');
        if (plays('audio.truehd', trueHdDefault()))
            audio.push('truehd', 'mlp');
        const vc = video.join(','), ac = audio.join(',');
        const ranges = ['SDR', 'HDR10', 'HLG', 'HDR10Plus', 'DOVIWithHDR10', 'DOVIWithHLG', 'DOVIWithSDR', 'DOVIWithHDR10Plus', 'DOVIWithEL', 'DOVIWithELHDR10Plus'];
        if (i.dolbyVision)
            ranges.push('DOVI');
        return {
            Name: 'Huefin for LG webOS ' + (i.sdkText || sdk),
            MaxStreamingBitrate: maxBitrate, MaxStaticBitrate: 400000000, MusicStreamingTranscodingBitrate: 384000,
            DirectPlayProfiles: [
                { Container: 'mkv,webm', Type: 'Video', VideoCodec: vc, AudioCodec: ac },
                { Container: 'mp4,m4v,mov', Type: 'Video', VideoCodec: vc, AudioCodec: ac },
                { Container: 'ts,mpegts,m2ts', Type: 'Video', VideoCodec: vc, AudioCodec: ac },
                { Container: 'mp3,aac,m4a,flac,ogg,opus,wav,webma,mka', Type: 'Audio' },
            ],
            TranscodingProfiles: [
                { Container: 'ts', Type: 'Video', VideoCodec: 'hevc,h264', AudioCodec: 'eac3,ac3,aac', Context: 'Streaming', Protocol: 'hls',
                    MaxAudioChannels: '6', MinSegments: '1', BreakOnNonKeyFrames: true },
                { Container: 'mp3', Type: 'Audio', AudioCodec: 'mp3', Context: 'Streaming', Protocol: 'http', MaxAudioChannels: '2' },
            ],
            ContainerProfiles: [],
            CodecProfiles: [
                { Type: 'Video', Codec: 'hevc', Conditions: [
                        { Condition: 'EqualsAny', Property: 'VideoProfile', Value: 'main|main 10', IsRequired: false },
                        { Condition: 'EqualsAny', Property: 'VideoRangeType', Value: ranges.join('|'), IsRequired: false },
                        { Condition: 'LessThanEqual', Property: 'VideoLevel', Value: i.uhd ? '183' : '153', IsRequired: false },
                    ] },
                { Type: 'Video', Codec: 'h264', Conditions: [
                        { Condition: 'EqualsAny', Property: 'VideoProfile', Value: 'high|main|baseline|constrained baseline', IsRequired: false },
                        { Condition: 'EqualsAny', Property: 'VideoRangeType', Value: 'SDR', IsRequired: false },
                        { Condition: 'LessThanEqual', Property: 'VideoLevel', Value: '52', IsRequired: false },
                        { Condition: 'LessThanEqual', Property: 'VideoBitDepth', Value: '8', IsRequired: false },
                    ] },
                { Type: 'Video', Codec: 'av1', Conditions: [
                        { Condition: 'EqualsAny', Property: 'VideoRangeType', Value: 'SDR|HDR10|HLG|HDR10Plus', IsRequired: false },
                    ] },
                { Type: 'VideoAudio', Conditions: [{ Condition: 'LessThanEqual', Property: 'AudioChannels', Value: '8', IsRequired: false }] },
            ],
            SubtitleProfiles: [
                { Format: 'vtt', Method: 'External' }, { Format: 'webvtt', Method: 'External' }, { Format: 'srt', Method: 'External' },
                { Format: 'subrip', Method: 'External' }, { Format: 'ass', Method: 'External' }, { Format: 'ssa', Method: 'External' },
                { Format: 'mov_text', Method: 'External' }, { Format: 'ttml', Method: 'External' },
                { Format: 'pgssub', Method: 'Encode' }, { Format: 'pgs', Method: 'Encode' }, { Format: 'dvdsub', Method: 'Encode' },
                { Format: 'dvbsub', Method: 'Encode' }, { Format: 'vobsub', Method: 'Encode' },
            ],
            ResponseProfiles: [{ Type: 'Video', Container: 'm4v', MimeType: 'video/mp4' }],
        };
    }
    return { load, get, name, isTV, profile, dtsDefault, trueHdDefault, plays };
})();
