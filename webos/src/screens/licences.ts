// Settings → Open-source licences: Huefin's copyright, the open-source parts in Huefin for LG TVs, and their
// licences. Keep in step with THIRD-PARTY-NOTICES.md at the top of the repository.

const LICENCE_PARTS = [
    {
        name: 'Sora (typeface)', version: '2.0', licence: 'SIL Open Font License 1.1',
        copyright: 'Copyright 2019 The Sora Project Authors', url: 'https://github.com/sora-xor/sora-font',
        note: 'Huefin\'s typeface.',
    },
    {
        name: 'TypeScript helper functions', version: '(TypeScript 6.0)', licence: '0BSD (as published in tslib)',
        copyright: 'Copyright (c) Microsoft Corporation', url: 'https://github.com/microsoft/tslib',
        note: 'The TypeScript compiler adds a few small helper functions (__extends, __read, __values) to Huefin\'s app.js.',
    },
];

const TSLIB_0BSD = 'Copyright (c) Microsoft Corporation.\n\nPermission to use, copy, modify, and/or distribute this software for any purpose with or without fee is hereby granted.\n\nTHE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.';

const SORA_OFL = "Copyright 2019 The Sora Project Authors (https://github.com/sora-xor/sora-font)\n\nThis Font Software is licensed under the SIL Open Font License, Version 1.1.\n\nThis license is copied below, and is also available with a FAQ at: https://scripts.sil.org/OFL\n\n\n-----------------------------------------------------------\nSIL OPEN FONT LICENSE Version 1.1 - 26 February 2007\n-----------------------------------------------------------\n\nPREAMBLE\nThe goals of the Open Font License (OFL) are to stimulate worldwide\ndevelopment of collaborative font projects, to support the font creation\nefforts of academic and linguistic communities, and to provide a free and\nopen framework in which fonts may be shared and improved in partnership\nwith others.\n\nThe OFL allows the licensed fonts to be used, studied, modified and\nredistributed freely as long as they are not sold by themselves. The\nfonts, including any derivative works, can be bundled, embedded, \nredistributed and/or sold with any software provided that any reserved\nnames are not used by derivative works. The fonts and derivatives,\nhowever, cannot be released under any other type of license. The\nrequirement for fonts to remain under this license does not apply\nto any document created using the fonts or their derivatives.\n\nDEFINITIONS\n\"Font Software\" refers to the set of files released by the Copyright\nHolder(s) under this license and clearly marked as such. This may\ninclude source files, build scripts and documentation.\n\n\"Reserved Font Name\" refers to any names specified as such after the\ncopyright statement(s).\n\n\"Original Version\" refers to the collection of Font Software components as\ndistributed by the Copyright Holder(s).\n\n\"Modified Version\" refers to any derivative made by adding to, deleting,\nor substituting -- in part or in whole -- any of the components of the\nOriginal Version, by changing formats or by porting the Font Software to a\nnew environment.\n\n\"Author\" refers to any designer, engineer, programmer, technical\nwriter or other person who contributed to the Font Software.\n\nPERMISSION & CONDITIONS\nPermission is hereby granted, free of charge, to any person obtaining\na copy of the Font Software, to use, study, copy, merge, embed, modify,\nredistribute, and sell modified and unmodified copies of the Font\nSoftware, subject to the following conditions:\n\n1) Neither the Font Software nor any of its individual components,\nin Original or Modified Versions, may be sold by itself.\n\n2) Original or Modified Versions of the Font Software may be bundled,\nredistributed and/or sold with any software, provided that each copy\ncontains the above copyright notice and this license. These can be\nincluded either as stand-alone text files, human-readable headers or\nin the appropriate machine-readable metadata fields within text or\nbinary files as long as those fields can be easily viewed by the user.\n\n3) No Modified Version of the Font Software may use the Reserved Font\nName(s) unless explicit written permission is granted by the corresponding\nCopyright Holder. This restriction only applies to the primary font name as\npresented to the users.\n\n4) The name(s) of the Copyright Holder(s) or the Author(s) of the Font\nSoftware shall not be used to promote, endorse or advertise any\nModified Version, except to acknowledge the contribution(s) of the\nCopyright Holder(s) and the Author(s) or with their explicit written\npermission.\n\n5) The Font Software, modified or unmodified, in part or in whole,\nmust be distributed entirely under this license, and must not be\ndistributed under any other license. The requirement for fonts to\nremain under this license does not apply to any document created\nusing the Font Software.\n\nTERMINATION\nThis license becomes null and void if any of the above conditions are\nnot met.\n\nDISCLAIMER\nTHE FONT SOFTWARE IS PROVIDED \"AS IS\", WITHOUT WARRANTY OF ANY KIND,\nEXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO ANY WARRANTIES OF\nMERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT\nOF COPYRIGHT, PATENT, TRADEMARK, OR OTHER RIGHT. IN NO EVENT SHALL THE\nCOPYRIGHT HOLDER BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,\nINCLUDING ANY GENERAL, SPECIAL, INDIRECT, INCIDENTAL, OR CONSEQUENTIAL\nDAMAGES, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING\nFROM, OUT OF THE USE OR INABILITY TO USE THE FONT SOFTWARE OR FROM\nOTHER DEALINGS IN THE FONT SOFTWARE.";

function licencesScreen(): Page {
    const page = scrollPage('licences');
    const body = h('div', { class: 'set' });
    page.inner.appendChild(h('div', { class: 'page-title' }, 'Open-source licences'));
    page.inner.appendChild(body);

    // Every paragraph can take focus, so ▲ ▼ move through a long licence (the page scrolls with the focus).
    const para = (text: string, cls?: string) => body.appendChild(h('div', { class: 'lic f' + (cls ? ' ' + cls : '') }, text));
    para('Huefin © 2026 DaGoobter · PolyForm Noncommercial 1.0.0', 'lic-head');
    para('Huefin\'s own code may be read, built and used for any noncommercial purpose (PolyForm Noncommercial 1.0.0); it may not be sold, and the Huefin name and logo are reserved. Huefin for LG TVs includes the open-source parts below, each under its own licence. The video player, the web engine and the rest of what Huefin uses on the TV are part of webOS itself.');
    para('Dolby, Dolby Vision, Dolby Atmos and the double-D symbol are trademarks of Dolby Laboratories Licensing Corporation; DTS is a trademark of DTS, Inc. Huefin is not made, endorsed or certified by Dolby or DTS. It names these formats only to tell you what a file contains and how your device will play it.');
    for (const p of LICENCE_PARTS) {
        para(p.name + ' ' + p.version + '\nLicence: ' + p.licence + '\n' + p.copyright + '\n' + p.url + '\n' + p.note, 'lic-part');
    }
    body.appendChild(h('h2', null, 'SIL Open Font License 1.1 (Sora)'));
    SORA_OFL.split('\n\n').forEach(t => { if (t.trim()) para(t.trim()); });
    body.appendChild(h('h2', null, '0BSD (TypeScript helper functions)'));
    TSLIB_0BSD.split('\n\n').forEach(t => para(t));
    return { el: page.el, start: () => body.querySelector('.f') as HTMLElement };
}
