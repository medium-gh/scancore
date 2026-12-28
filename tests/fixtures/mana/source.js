// A Mana source as its tools bundle one (the class is left in `Target`):
// tests/tst_mana.cpp runs it against mana.test.
(function () {
    "use strict";
    var bridge = globalThis.__manaHTTPBridge, sent = 0;
    function page(path) {
        return bridge.send({ operation: 0, requestID: "r" + (++sent), url: "https://mana.test" + path, method: 0, headers: { "X-From": "source" }, timeoutMs: 5000 })
            .then(function (r) {
                if (r.status !== 200) throw new Error("HTTP " + r.status);
                return bridge.send({ operation: 1, bodyID: r.bodyID, reader: 0 });
            }).then(function (r) { return JSON.parse(r.value); });
    }
    globalThis.Target = class {
        #opened = 0;
        info = { id: "fixture", name: "Fixture", version: "1.2.3" };
        async getSortOptions() { return [{ id: "az", title: "A to Z" }, { id: "views", title: "Most viewed", isDefault: true }]; }
        async getSearchForm() {
            return { sections: [{ children: [
                { id: "done", type: 0, title: "Finished" },
                { id: "genre", type: 3, title: "Genre", options: [{ id: "a", title: "Action" }, { id: "b", title: "Horror" }] }
            ] }] };
        }
        async search(request) {
            var rows = await page("/list?sort=" + (request.sort ? request.sort.id : "") + "&q=" + encodeURIComponent(request.query)
                                  + "&f=" + encodeURIComponent(JSON.stringify(request.filters || {})) + "&page=" + request.page);
            return { results: rows, isLastPage: request.page > 1 };
        }
        async getContent(id) {
            ++this.#opened;
            var title = await page("/title/" + encodeURIComponent(id));
            return { title: title.name, cover: "https://mana.test/c.png", summary: "Read **me**", status: 2, contentType: 1, contentRating: 1,
                     tags: [{ id: "x", title: "Action" }], trackerInfo: { ANILIST: "30002" }, opened: this.#opened,
                     additionalInfo: [{ type: 1, title: "Staff", items: [{ title: "Ann", subtitle: "Story" }, { title: "Bo", subtitle: "Art" }] }] };
        }
        async getChapters(id) {
            return [
                { chapterId: "2/b", number: 2, index: 0, title: "The end", date: new Date(1700000000000), language: "en_US", provider: { name: "Team" } },
                { chapterId: "1", number: 1, index: 0, title: "Chapter 1", date: new Date(1600000000000), language: "en_US" },
                { chapterId: "1fr", number: 1, index: 0, title: "", date: new Date(1600000000000), language: "fr_FR" }
            ];
        }
        async getChapterData(content, chapter) {
            if (content === "novel") return {
                document: { headers: new Map([["content-type", "text/html"]]), text: async function () { return "<p>First.</p><p>Second &amp; last.</p>"; } } };
            return { pages: [{ url: "https://mana.test/p1.png" }, { raw: btoa("raw picture") }] };
        }
        async shouldRedrawImage(url) { return { state: url.indexOf("p1") > 0 }; }
        async redrawImageWithSize(size) {
            return { size: size, commands: [{ source: { size: size, origin: { x: 1, y: 2 } }, destination: { size: size, origin: { x: 0, y: 0 } } }] };
        }
        async getPreferenceMenu() {
            var on = await ObjectStore.boolean("adult");
            return { sections: [{ children: [{ id: "adult", type: 3, title: "Adult titles", value: !!on, didChange: function (v) { return ObjectStore.set("adult", v); } }] }] };
        }
    };
})();
