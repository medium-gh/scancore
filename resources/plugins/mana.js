// SCANCORE's side of Mana's source API, evaluated in every source's engine
// (src/mana/Script.cpp) after Mana's own host half (mana-http.js) and before
// the source's bundle, which leaves its class in `Target`.
//
// `__native` is the C++ host (network, storage, timers, text). The answers
// of `__scancore.call` have the shapes the other comic extensions' host
// gives (src/extensions/ExtensionSource.h), so one class reads both.

(function (root) {
    "use strict";
    var native = root.__native;
    delete root.__native;

    // ------------------------------------------------------------ console, timers
    function shown(value) {
        if (value instanceof Error) return value.name + ": " + value.message;
        if (typeof value !== "object" || value === null) return String(value);
        try { return JSON.stringify(value); } catch (e) { return String(value); }
    }
    function logger(level) {
        return function () { native.log(level, Array.prototype.map.call(arguments, shown).join(" ")); };
    }
    root.console = { log: logger(0), info: logger(0), debug: logger(0), trace: logger(0), warn: logger(1), error: logger(1) };

    var timers = new Map(), lastTimer = 0;
    function timer(fn, ms, args, every) {
        var id = ++lastTimer;
        ms = Math.max(0, Number(ms) || 0);
        timers.set(id, { fn: fn, args: args, every: every ? Math.max(1, ms) : 0 });
        native.timer(id, ms);
        return id;
    }
    root.setTimeout = function (fn, ms) { return timer(fn, ms, Array.prototype.slice.call(arguments, 2), false); };
    root.setInterval = function (fn, ms) { return timer(fn, ms, Array.prototype.slice.call(arguments, 2), true); };
    if (!root.queueMicrotask) root.queueMicrotask = function (fn) { Promise.resolve().then(fn); };
    root.clearTimeout = root.clearInterval = function (id) { if (timers.delete(id)) native.untimer(id); };

    // ------------------------------------------------------------ text
    root.TextEncoder = function () { this.encoding = "utf-8"; };
    root.TextEncoder.prototype.encode = function (text) { return native.utf8(text === undefined ? "" : String(text)); };
    root.TextDecoder = function (label) { this.encoding = String(label || "utf-8").toLowerCase(); };
    root.TextDecoder.prototype.decode = function (bytes) {
        if (!bytes) return "";
        return native.text(ArrayBuffer.isView(bytes) ? new Uint8Array(bytes.buffer, bytes.byteOffset, bytes.byteLength) : new Uint8Array(bytes),
                           this.encoding);
    };
    root.atob = function (text) { return native.atob(String(text)); };
    root.btoa = function (text) { return native.btoa(String(text)); };
    root.crypto = {
        getRandomValues: function (array) {
            for (var i = 0; i < array.length; ++i) array[i] = Math.floor(Math.random() * 4294967296);
            return array;
        }
    };

    // ------------------------------------------------------------ storage
    // A value is kept as JSON. Reading one as a type it is not of is refused,
    // as Mana does.
    function store(prefix) {
        function read(key) {
            var text = native.stored(prefix + key);
            if (typeof text !== "string" || !text) return null;
            try { return JSON.parse(text); } catch (e) { return null; }
        }
        function typed(name, fits) {
            return function (key) {
                return new Promise(function (resolve) {
                    var value = read(key);
                    if (value !== null && !fits(value)) throw new TypeError(key + " is not a " + name);
                    resolve(value);
                });
            };
        }
        return {
            get: function (key) { return new Promise(function (resolve) { resolve(read(key)); }); },
            set: function (key, value) {
                return new Promise(function (resolve) {
                    native.store(prefix + key, value === undefined || value === null ? "" : JSON.stringify(value));
                    resolve();
                });
            },
            remove: function (key) { return new Promise(function (resolve) { native.store(prefix + key, ""); resolve(); }); },
            string: typed("string", function (v) { return typeof v === "string"; }),
            boolean: typed("boolean", function (v) { return typeof v === "boolean"; }),
            number: typed("number", function (v) { return typeof v === "number"; }),
            stringArray: typed("list", function (v) { return Array.isArray(v) && v.every(function (s) { return typeof s === "string"; }); })
        };
    }
    root.ObjectStore = store("");
    root.SecureStore = store("secure.");

    // ------------------------------------------------------------ network
    var waiting = new Map(), lastMessage = 0;
    var bridge = {
        binary: true,
        // AES in CTR, CBC and GCM, XOR, EVP_BytesToKey, PBKDF2.
        crypto: [0, 1, 2, 3, 4, 5],
        now: function () { return Date.now(); },
        send: function (message) {
            return new Promise(function (resolve, reject) {
                var id = ++lastMessage;
                waiting.set(id, { resolve: resolve, reject: reject });
                var answer;
                try {
                    answer = native.send(id, message);
                } catch (e) {
                    waiting.delete(id);
                    throw e;
                }
                if (answer !== undefined) {
                    waiting.delete(id);
                    resolve(answer);
                }
            });
        }
    };
    root.__manaHTTPBridge = bridge;

    // ------------------------------------------------------------ pages nobody sees
    // What esbuild leaves in a function it lowered, for the page it runs in.
    var HELPERS = "var __name=function(f){return f},__async=function(t,a,g){return new Promise(function(y,n){"
        + "var f=function(v){try{s(g.next(v))}catch(e){n(e)}},r=function(v){try{s(g.throw(v))}catch(e){n(e)}},"
        + "s=function(x){x.done?y(x.value):Promise.resolve(x.value).then(f,r)};s((g=g.apply(t,a)).next())})},"
        + "__spreadValues=function(a,b){return Object.assign(a,b)},__spreadProps=__spreadValues,"
        + "__objRest=function(o,x){var t={};for(var k in o)if(Object.prototype.hasOwnProperty.call(o,k)&&x.indexOf(k)<0)t[k]=o[k];return t};";
    if (native.page) (function () {
        var lastPage = 0, turn = Promise.resolve();
        function named(name, text) { var e = new Error(text); e.name = name; return e; }
        function ask(what) {
            return new Promise(function (resolve, reject) {
                var id = ++lastMessage;
                waiting.set(id, { resolve: function (json) { resolve(JSON.parse(json)[0]); }, reject: reject });
                try { native.page(id, JSON.stringify(what)); } catch (e) { waiting.delete(id); throw e; }
            });
        }
        function ms(seconds, otherwise) { return seconds > 0 ? Math.min(seconds, 120) * 1000 : otherwise; }
        function Page(timeout, closed) {
            var id = ++lastPage, open = true, busy = false;
            function act(what) {
                if (!open) return Promise.reject(named("WebViewPageClosed", "The page is closed."));
                if (busy) return Promise.reject(named("WebViewPageActionInProgress", "The page is still busy."));
                busy = true;
                what.page = id;
                what.timeoutMs = what.timeoutMs || timeout;
                return ask(what).then(function (v) { busy = false; return v; }, function (e) { busy = false; throw e; });
            }
            this.goto = function (url, options) {
                return act({ do: "goto", url: String(url), wait: options && options.waitUntil || "load", timeoutMs: ms(options && options.timeout, 0) })
                    .then(function () {});
            };
            this.evaluate = function (fn) {
                return act({ do: "evaluate", script: HELPERS + "return (" + String(fn) + ").apply(null, args);", args: Array.prototype.slice.call(arguments, 1) });
            };
            this.evaluateScript = function (script, args) {
                script = String(script);
                return act({ do: "evaluate", script: /\breturn\b/.test(script) ? script : "return (" + script.replace(/;\s*$/, "") + ");", args: list(args) });
            };
            this.close = function () {
                if (!open) return Promise.resolve();
                open = false;
                closed();
                return ask({ do: "close", page: id }).then(function () {});
            };
        }
        // One at a time: another waits until this one is closed (a source
        // that forgets to is not waited for longer than a minute).
        root.WebViewPage = {
            create: function (options) {
                var before = turn, next;
                turn = new Promise(function (resolve) { next = resolve; });
                return before.then(function () {
                    var late = setTimeout(next, 60000);
                    return new Page(ms(options && options.timeout, 30000), function () { clearTimeout(late); next(); });
                });
            }
        };
    })();

    // ------------------------------------------------------------ the source
    var FETCH = 0, ORIGIN_COVER = 1, ORIGIN_PAGE = 2, NOVEL = 4;
    var LIST = { TOGGLE: 0, SELECT: 1, MULTI: 2, EXCLUDABLE: 3, TEXT: 4, STEPPER: 5 };
    var FORM = { SELECT: 0, MULTI: 1, STEPPER: 2, TOGGLE: 3, TEXT: 4, BUTTON: 5, DATE: 6, EXCLUDABLE: 7 };
    var source = null;
    // What the source gave of late: the pages and image keys of a chapter are
    // often only good together with what it remembers of it.
    var kept = { contents: new Map(), chapters: new Map(), data: new Map(), home: null, homeAt: 0 };

    function remember(map, key, value, most) {
        map.delete(key);
        map.set(key, value);
        while (map.size > most) map.delete(map.keys().next().value);
        return value;
    }
    function open() {
        if (source) return source;
        if (typeof root.Target !== "function") throw new Error("This file holds no Mana source.");
        source = new root.Target();
        if (typeof source.onEnvironmentLoaded === "function")
            Promise.resolve().then(function () { return source.onEnvironmentLoaded(); }).catch(function (e) { console.warn(e); });
        return source;
    }
    function has(name) { return typeof source[name] === "function"; }
    function list(value) { return Array.isArray(value) ? value : []; }
    // An async function whose every step goes through .then(), which is how
    // Mana's host half knows the call a request belongs to.
    function task(steps) {
        return function () {
            var at = steps.apply(this, arguments);
            return new Promise(function (resolve, reject) {
                function step(how, value) {
                    var now;
                    try { now = at[how](value); } catch (e) { reject(e); return; }
                    if (now.done) resolve(now.value);
                    else Promise.resolve(now.value).then(function (v) { step("next", v); }, function (e) { step("throw", e); });
                }
                step("next");
            });
        };
    }
    function join(content, chapter) { return encodeURIComponent(content) + "/" + encodeURIComponent(chapter); }
    function split(link) {
        var cut = link.indexOf("/");
        if (cut < 0) throw new Error("That is not a chapter of this source.");
        return [decodeURIComponent(link.slice(0, cut)), decodeURIComponent(link.slice(cut + 1))];
    }
    function rating(value) { return value === 3 ? "Adult" : value === 2 ? "Teen" : "Everyone"; }

    // A row that opens a title. (Rows may also lead to a page or a search.)
    function row(item) {
        if (!item || item.noninteractive || item.link || item.id === undefined || item.id === null) return null;
        if (item.webUrl) remember(kept.contents, "web:" + item.id, item.webUrl, 400);
        return { url: encodeURIComponent(item.id), title: String(item.title || ""), cover: String(item.cover || ""), rating: rating(item.contentRating) };
    }
    function listing(result) {
        var results = list(result && result.results);
        return { items: results.map(row).filter(Boolean), hasNextPage: results.length > 0 && !(result && result.isLastPage) };
    }
    var sortOptions = task(function* () { return has("getSortOptions") ? list(yield source.getSortOptions()) : []; });
    function sortBy(option, ascending) {
        return option ? { id: option.id, ascending: ascending === undefined ? !!option.defaultAscending : !!ascending } : undefined;
    }
    var WANTED = {
        popular: [/popular|most (viewed|read|follow)/i, /trend|view|follow|top|rank|hot/i],
        latest: [/(latest|recent|new).{0,12}(updat|chapter|release)|last.?updat/i, /updat|latest|recent/i]
    };
    function pick(options, listing, text) {
        for (var i = 0; i < WANTED[listing].length; ++i)
            for (var j = 0; j < options.length; ++j)
                if (WANTED[listing][i].test(text(options[j]))) return options[j];
        return null;
    }
    var homeSections = task(function* () {
        if (!has("getSectionsForPage")) return [];
        if (!kept.home || Date.now() - kept.homeAt > 600000) {
            kept.home = list(yield source.getSectionsForPage({ id: "home" }));
            kept.homeAt = Date.now();
        }
        return kept.home;
    });
    // The source's popular titles, or its latest updates: a sort order of its
    // search, or else what its start page shows under such a name.
    var browse = task(function* (kind, page) {
        var option = pick(yield sortOptions(), kind, function (o) { return o.id + " " + o.title; });
        if (option) return listing(yield source.search({ query: "", page: page, sort: sortBy(option), filters: {} }));
        var section = pick(yield homeSections(), kind, function (s) { return s.id + " " + s.title; });
        if (section) {
            var request = section.viewMoreLink && section.viewMoreLink.request;
            if (request) return listing(yield source.search(Object.assign({ filters: {} }, request, { page: page })));
            if (page > 1) return { items: [], hasNextPage: false };
            var items = list(section.items);
            if (!items.length && has("resolvePageSection")) {
                if (has("willResolveSectionsForPage")) yield source.willResolveSectionsForPage({ id: "home" });
                items = list((yield source.resolvePageSection({ id: "home" }, section.id)).items);
            }
            return { items: items.map(row).filter(Boolean), hasNextPage: false };
        }
        return listing(yield source.search({ query: "", page: page, filters: {} }));
    });

    // -------------------------------------------------------- the filter sheet
    function names(options) { return list(options).map(function (o) { return String(o.title); }); }
    var searchFields = task(function* () {
        var out = [];
        if (!has("getSearchForm")) return out;
        var form = yield source.getSearchForm();
        list(form && form.sections).forEach(function (section) {
            var fields = section.field ? [section.field] : list(section.children);
            fields.forEach(function (field) {
                if (field && field.kind === "group") out.push.apply(out, list(field.children));
                else if (field) out.push(field);
            });
        });
        return out;
    });
    var filters = task(function* () {
        var out = [];
        var orders = yield sortOptions();
        if (orders.length) {
            var first = Math.max(0, orders.findIndex(function (o) { return o.isDefault; }));
            out.push({ key: "sort", type: "sort", name: "Sort", values: names(orders), state: { index: first, ascending: !!orders[first].defaultAscending } });
        }
        (yield searchFields()).forEach(function (f) {
            var base = { key: "f:" + f.id, name: String(f.title || f.id) };
            var boxes = function (type) {
                return list(f.options).map(function (o) { return { type: type, name: String(o.title), state: type === "checkbox" ? false : 0 }; });
            };
            if (f.type === LIST.TOGGLE) out.push(Object.assign(base, { type: "checkbox", state: false }));
            else if (f.type === LIST.SELECT) out.push(Object.assign(base, { type: "select", values: ["-"].concat(names(f.options)), state: 0 }));
            else if (f.type === LIST.MULTI) out.push(Object.assign(base, { type: "group", filters: boxes("checkbox") }));
            else if (f.type === LIST.EXCLUDABLE) out.push(Object.assign(base, { type: "group", filters: boxes("tristate") }));
            else if (f.type === LIST.TEXT || f.type === LIST.STEPPER) out.push(Object.assign(base, { type: "text", state: "" }));
        });
        return out;
    });
    // The sheet's states as Mana's search takes them: only what was set.
    var chosen = task(function* (states) {
        var out = { filters: {}, sort: undefined };
        states = list(states);
        if (!states.length) return out;
        var fields = yield searchFields();
        for (var i = 0; i < states.length; ++i) {
            var s = states[i];
            if (s.key === "sort") {
                var orders = yield sortOptions();
                if (s.state && orders[s.state.index]) out.sort = sortBy(orders[s.state.index], s.state.ascending);
                continue;
            }
            var field = fields.find(function (f) { return s.key === "f:" + f.id; });
            if (!field) continue;
            var options = list(field.options);
            var boxes = list(s.filters);
            var on = function (wanted) {
                return options.filter(function (o, at) { return boxes[at] && (boxes[at].state === wanted || (wanted === 1 && boxes[at].state === true)); });
            };
            if (field.type === LIST.TOGGLE) { if (s.state) out.filters[field.id] = true; }
            else if (field.type === LIST.SELECT) { if (s.state > 0 && options[s.state - 1]) out.filters[field.id] = options[s.state - 1]; }
            else if (field.type === LIST.MULTI) { if (on(1).length) out.filters[field.id] = on(1); }
            else if (field.type === LIST.EXCLUDABLE) {
                if (on(1).length || on(2).length) out.filters[field.id] = { included: on(1), excluded: on(2) };
            } else if (String(s.state || "").trim()) {
                var text = String(s.state).trim();
                if (field.type !== LIST.STEPPER) out.filters[field.id] = text;
                else if (isFinite(Number(text))) out.filters[field.id] = Number(text);
            }
        }
        return out;
    });

    // -------------------------------------------------------- a source's settings
    var settings = task(function* () {
        var out = [];
        var forms = [];
        if (has("getPreferenceMenu")) forms.push(yield source.getPreferenceMenu());
        forms.forEach(function (form) {
            list(form && form.sections).forEach(function (section) {
                (section.field ? [section.field] : list(section.children)).forEach(function (field) {
                    if (field && field.kind === "group") out.push.apply(out, list(field.children));
                    else if (field) out.push(field);
                });
            });
        });
        return out;
    });
    function setting(f) {
        var out = { key: String(f.id), title: String(f.title || f.id), value: f.value === undefined ? null : f.value };
        if (f.type === FORM.TOGGLE) out.type = "switch";
        else if (f.type === FORM.SELECT || f.type === FORM.MULTI) {
            out.type = f.type === FORM.SELECT ? "list" : "multiselect";
            out.values = list(f.options).map(function (o) { return o.id; });
            out.entries = names(f.options);
            if (f.type === FORM.MULTI) out.value = list(f.value);
        } else if (f.type === FORM.EXCLUDABLE) {
            // What is left out, as ticks.
            out.type = "multiselect";
            out.values = list(f.options).map(function (o) { return o.id; });
            out.entries = names(f.options);
            out.value = list(f.value && f.value.excluded);
        } else if (f.type === FORM.TEXT || f.type === FORM.STEPPER) {
            out.type = "text";
            out.value = f.value === undefined || f.value === null ? "" : String(f.value);
        } else return null;
        return out;
    }

    // -------------------------------------------------------- titles and chapters
    var content = task(function* (id) {
        var c = yield source.getContent(id);
        remember(kept.contents, id, c, 30);
        return c;
    });
    var STATUS = { 1: 1, 2: 2, 3: 5, 4: 6 };
    function people(c, role) {
        var out = [];
        list(c.additionalInfo).forEach(function (section) {
            if (section.type !== 1) return;
            list(section.items).forEach(function (item) {
                var what = String(item.subtitle || section.title || "");
                var artist = /\bart/i.test(what), author = !artist || /author|story|writ/i.test(what);
                if ((role === "artist" ? artist : author) && item.title && out.indexOf(item.title) < 0) out.push(String(item.title));
            });
        });
        return out.slice(0, 4).join(", ");
    }
    var chaptersOf = task(function* (id) {
        var all = has("getChapters") ? list(yield source.getChapters(id)) : [];
        if (!all.length) {
            var c = kept.contents.get(id) || (yield content(id));
            all = list(c.chapters);
        }
        // `index` is the reading order; all 0, the numbers are.
        var ordered = all.some(function (c) { return c.index > 0; });
        all = all.slice().sort(function (a, b) { return ordered ? a.index - b.index : a.number - b.number; });
        return remember(kept.chapters, id, all, 8);
    });
    function time(date) {
        var at = date instanceof Date ? date.getTime() : new Date(date).getTime();
        return isFinite(at) ? at : 0;
    }
    var chapterData = task(function* (link) {
        var known = kept.data.get(link);
        if (known) return known;
        var ids = split(link);
        var all = kept.chapters.get(ids[0]);
        var one = all && all.find(function (c) { return String(c.chapterId) === ids[1]; });
        if (!one && source.getChapterData.length !== 2) {
            all = yield chaptersOf(ids[0]);
            one = all.find(function (c) { return String(c.chapterId) === ids[1]; });
        }
        var data = one && one.data ? one.data : yield source.getChapterData(ids[0], ids[1], one);
        var out = { pages: list(data && data.pages), text: null };
        if (data && data.document) {
            var type = String(data.document.headers && data.document.headers.get("content-type") || "").toLowerCase();
            if (/zip|epub|pdf|octet/.test(type)) throw new Error("SCANCORE cannot open this kind of chapter yet.");
            out.text = yield data.document.text();
            out.html = type.indexOf("plain") < 0;
        }
        return remember(kept.data, link, out, 4);
    });

    // -------------------------------------------------------- what SCANCORE asks
    var methods = {
        info: function () { return source.info; },
        search: task(function* (p) {
            var set = yield chosen(p.filters);
            return listing(yield source.search({ query: String(p.query || ""), page: p.page || 1, filters: set.filters, sort: set.sort }));
        }),
        popular: function (p) { return browse("popular", p.page || 1); },
        latest: function (p) { return browse("latest", p.page || 1); },
        filters: filters,
        details: task(function* (p) {
            var id = decodeURIComponent(p.url);
            var c = yield content(id);
            var trackers = {};
            Object.keys(c.trackerInfo || {}).forEach(function (k) { trackers[k.toLowerCase()] = String(c.trackerInfo[k]); });
            return {
                title: String(c.title || ""), cover: String(c.cover || ""), description: String(c.summary || ""),
                author: people(c, "author"), artist: people(c, "artist"), status: STATUS[c.status] || 0,
                genres: list(c.tags).map(function (t) { return String(t.title); }), rating: rating(c.contentRating),
                novel: c.contentType === NOVEL, trackers: trackers
            };
        }),
        chapters: task(function* (p) {
            var id = decodeURIComponent(p.url);
            var all = yield chaptersOf(id);
            var languages = {};
            all.forEach(function (c) { languages[c.language] = true; });
            var several = Object.keys(languages).length > 1;
            // The newest first, as the other hosts list them.
            return all.map(function (c) {
                return {
                    url: join(id, c.chapterId), number: typeof c.number === "number" ? c.number : -1, name: String(c.title || ""), volume: c.volume || 0,
                    uploaded: time(c.date), scanlator: String(c.provider && c.provider.name || ""), language: several ? String(c.language || "") : "",
                    thumbnail: String(c.thumbnail || "")
                };
            }).reverse();
        }),
        pages: task(function* (p) {
            var data = yield chapterData(p.url);
            if (data.text !== null && !data.pages.length) throw new Error("This title is a novel, which this source has no pictures for.");
            return data.pages.map(function (page, i) { return { index: i, url: p.url, imageUrl: page.url ? String(page.url) : "" }; });
        }),
        text: task(function* (p) {
            var data = yield chapterData(p.url);
            if (data.text === null) throw new Error("This title is a comic, not a novel.");
            return { text: data.text, html: data.html };
        }),
        // -> {body: the picture's bytes, held by the host}
        fetchImage: task(function* (p) {
            var page = p.page || {}, origin = p.cover ? ORIGIN_COVER : ORIGIN_PAGE;
            var url = String(page.imageUrl || "");
            if (!p.cover && page.url && (!url || (has("shouldRedrawImage") && !kept.data.has(page.url)))) {
                var one = (yield chapterData(page.url)).pages[page.index];
                if (!url && one && one.raw) return { base64: String(one.raw).replace(/^data:[^,]*,/, "") };
                if (!url) url = String(one && one.url || "");
            }
            if (!url) throw new Error("This page has no picture.");
            var hook = p.cover ? "getCoverTransport" : "getPageTransport";
            // A source that asks for its pictures in no way of its own: as the
            // site's pages do.
            var home = /^https?:\/\/[^\/?#]+/.exec(String(source.info && source.info.website || ""));
            home = home ? home[0] + "/" : "";
            var answer = has(hook) ? (yield root.ManaHTTP.loadImage(source, { url: url, origin: origin }))
                                   : yield bridge.send({ operation: FETCH, requestID: "image-" + (++lastMessage), url: url.split("#")[0], method: 0,
                                                         headers: home ? { referer: home } : {},
                                                         timeoutMs: 30000, origin: origin });
            if (answer.status && (answer.status < 200 || answer.status >= 300)) {
                var refused = new Error("HTTP " + answer.status);
                refused.status = answer.status;
                throw refused;
            }
            return { body: answer.bodyID, redraw: !p.cover && has("shouldRedrawImage") ? url : "" };
        }),
        // A picture cut into tiles: where each goes, once its size is known.
        redraw: task(function* (p) {
            var is = yield source.shouldRedrawImage(p.url);
            if (!is || !is.state) return { commands: [] };
            return source.redrawImageWithSize({ width: p.width, height: p.height });
        }),
        preferences: task(function* () { return (yield settings()).map(setting).filter(Boolean); }),
        setPreference: task(function* (p) {
            var f = (yield settings()).find(function (one) { return String(one.id) === p.key; });
            if (!f || typeof f.didChange !== "function") return null;
            var value = p.value;
            if (f.type === FORM.STEPPER) value = Number(value);
            else if (f.type === FORM.EXCLUDABLE) value = { included: list(f.value && f.value.included), excluded: list(value) };
            yield f.didChange(value);
            kept.home = null;
            kept.data.clear();
            return null;
        }),
        webUrl: task(function* (p) {
            var ids = p.url.indexOf("/") >= 0 ? split(p.url) : [decodeURIComponent(p.url)];
            if (ids.length > 1) {
                var one = (kept.chapters.get(ids[0]) || (yield chaptersOf(ids[0]))).find(function (c) { return String(c.chapterId) === ids[1]; });
                if (one && one.webUrl) return String(one.webUrl);
            }
            var known = kept.contents.get("web:" + ids[0]);
            if (known) return String(known);
            var c = kept.contents.get(ids[0]) || (yield content(ids[0]));
            return String(c.webUrl || source.info.website || "");
        })
    };

    root.__scancore = {
        call: function (id, method, params) {
            var operation = "call-" + id;
            root.ManaHTTP.runHttpOperation(function () {
                open();
                if (!methods[method]) throw new Error("Unknown call.");
                return methods[method](JSON.parse(params));
            }, operation).then(function (value) {
                native.settle(id, true, JSON.stringify(value === undefined ? null : value), "", 0);
            }, function (error) {
                error = error || {};
                native.settle(id, false, String(error.message || error), String(error.resolutionURL || ""),
                              error.status || (error.response && error.response.status) || 0);
            });
        },
        cancel: function (id) { root.ManaHTTP.cancelHttpOperation("call-" + id); },
        fire: function (id) {
            var t = timers.get(id);
            if (!t) return;
            if (t.every) native.timer(id, t.every);
            else timers.delete(id);
            if (typeof t.fn === "function") t.fn.apply(undefined, t.args);
        },
        answer: function (id, ok, value) {
            var w = waiting.get(id);
            waiting.delete(id);
            if (!w) return;
            if (ok) w.resolve(value);
            else {
                var error = new Error(value);
                if (/timed? ?out/i.test(value)) error.name = "TimeoutError";
                w.reject(error);
            }
        }
    };
})(globalThis);
