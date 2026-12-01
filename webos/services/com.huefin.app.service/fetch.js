// One HTTP request for the app, with any headers it needs. A web page can't send a Cookie header itself, and
// Seerr (the requests server) signs people in with a cookie, so the app asks this small service to do it.
// Plain ES5 for the oldest TVs' Node.js (webOS 3 ships Node 0.12).
var http = require('http');
var https = require('https');
var urlLib = require('url');

function huefinFetch(params, done) {
    var u;
    try { u = urlLib.parse(String(params.url || '')); } catch (e) { done({ status: 0, error: 'bad address' }); return; }
    if (u.protocol !== 'http:' && u.protocol !== 'https:') { done({ status: 0, error: 'bad address' }); return; }
    var body = params.body === undefined || params.body === null ? null : (typeof params.body === 'string' ? params.body : JSON.stringify(params.body));
    var headers = {};
    var given = params.headers || {};
    for (var k in given) if (Object.prototype.hasOwnProperty.call(given, k)) headers[k] = String(given[k]);
    if (body !== null) {
        if (!headers['Content-Type']) headers['Content-Type'] = 'application/json';
        headers['Content-Length'] = Buffer.byteLength(body);
    }
    var lib = u.protocol === 'https:' ? https : http;
    var finished = false;
    function finish(r) { if (!finished) { finished = true; done(r); } }
    var req = lib.request({
        method: params.method || 'GET', hostname: u.hostname, port: u.port || (u.protocol === 'https:' ? 443 : 80),
        path: u.path, headers: headers
    }, function (res) {
        var chunks = [];
        res.on('data', function (c) { chunks.push(c); });
        res.on('end', function () {
            var cookies = res.headers['set-cookie'] || [];
            if (typeof cookies === 'string') cookies = [cookies];
            var sid = null;
            for (var i = 0; i < cookies.length; i++) {
                var m = /^\s*(connect\.sid=[^;]*)/.exec(cookies[i]);
                if (m) sid = m[1];
            }
            finish({ status: res.statusCode, body: Buffer.concat(chunks).toString('utf8'), cookie: sid });
        });
    });
    req.on('error', function (e) { finish({ status: 0, error: (e && (e.code || e.message)) || 'network error' }); });
    req.setTimeout(params.timeout || 15000, function () { req.abort(); finish({ status: 0, error: 'timeout' }); });
    if (body !== null) req.write(body);
    req.end();
}

module.exports = huefinFetch;
