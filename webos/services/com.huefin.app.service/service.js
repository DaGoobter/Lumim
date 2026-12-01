// The webOS service the Huefin app calls as luna://com.huefin.app.service/fetch (see fetch.js).
var Service = require('webos-service');
var huefinFetch = require('./fetch.js');
var service = new Service('com.huefin.app.service');

service.register('fetch', function (message) {
    // Only the Huefin app itself may use this (it carries a sign-in cookie).
    var who = String(message.sender || '');
    if (who && who.indexOf('com.huefin.app') !== 0) { message.respond({ returnValue: false, errorText: 'not allowed' }); return; }
    huefinFetch(message.payload || {}, function (result) {
        result.returnValue = true;
        message.respond(result);
    });
});
