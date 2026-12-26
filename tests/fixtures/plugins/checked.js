// A site behind a check (tst_plugins, passesAreForOneBrowser): its search asks
// for the address it is given, under a name of its own.
"use strict";
var fetch_1 = require("@libs/fetch");
exports.default = {
    id: "checked",
    parseNovel: function () {},
    popularNovels: function () {
        return fetch_1.fetchApi("https://novels.test/checked?page=1").then(function () { return []; });
    },
    searchNovels: function (query) {
        return fetch_1.fetchApi(query, { headers: { "User-Agent": "Plugin" } })
            .then(function () { throw new Error("Cloudflare is blocking requests."); });
    }
};
