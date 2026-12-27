// Run in every frame of an extension's page on iPhone (AppPage.kt) before the
// page's own scripts: gives it the extension's JavaScript interfaces and
// tells the extension what the page asks for, which Android's web view does
// by itself. GIVEN: {calls: {interface: [method]}, watch, log}.
(() => {
  const given = GIVEN;
  const app = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.scancorePage;
  if (!app || window.__scancorePage) return;
  Object.defineProperty(window, "__scancorePage", { value: true });
  const prompt = window.prompt;
  // A frame of another site may not open a prompt, the one way to wait for
  // an answer: there the page goes on without it.
  let waits = true;
  try { waits = window.top.location.origin === location.origin; } catch (e) { waits = false; }
  const tell = (what) => { try { return app.postMessage(JSON.stringify(what)); } catch (e) { return Promise.resolve(""); } };
  const parsed = (text) => { try { return text ? JSON.parse(text) : null; } catch (e) { return null; } };

  for (const name of Object.keys(given.calls)) {
    const face = {};
    for (const method of given.calls[name])
      face[method] = (...args) => {
        const what = { call: name, method, args: args.map((a) => (a === undefined ? null : a)) };
        if (!waits) { tell(what); return undefined; }
        const answer = parsed(prompt.call(window, "\u0001scancore" + JSON.stringify(what)));
        return answer ? answer.value : undefined;
      };
    window[name] = face;
  }

  // Nobody sees this page, so nobody hears it either.
  const hush = (e) => { if (e.target instanceof HTMLMediaElement && !e.target.muted) e.target.muted = true; };
  for (const kind of ["loadstart", "play", "volumechange"]) document.addEventListener(kind, hush, true);

  if (given.log)
    for (const level of ["log", "info", "warn", "error", "debug"]) {
      const own = console[level];
      console[level] = (...args) => {
        tell({ log: args.map((a) => { try { return typeof a === "string" ? a : JSON.stringify(a); } catch (e) { return String(a); } }).join(" "), level });
        return own.apply(console, args);
      };
    }

  if (!given.watch) return;
  const whole = (url) => { try { return new URL(String(url), document.baseURI).href; } catch (e) { return ""; } };
  const web = (url) => /^https?:/i.test(url);
  const seen = new Set();
  const note = (url) => {
    const address = whole(url);
    if (!web(address) || seen.has(address)) return;
    seen.add(address);
    tell({ request: address, verb: "GET", headers: {}, from: location.href });
  };
  // What the extension answers in the site's place, or null.
  const ask = async (address, verb, headers) => {
    seen.add(address);
    return parsed(await tell({ request: address, verb, headers, from: location.href, waits: true }));
  };
  const bytes = (text) => Uint8Array.from(atob(text), (c) => c.charCodeAt(0));

  const fetched = window.fetch;
  window.fetch = async function (input, init) {
    let address = "", verb = "GET", headers = {};
    try {
      const request = input instanceof Request ? input : null;
      address = request ? request.url : whole(input);
      verb = ((init && init.method) || (request && request.method) || "GET").toUpperCase();
      headers = Object.fromEntries(new Headers((init && init.headers) || (request && request.headers) || {}));
    } catch (e) {}
    const other = web(address) ? await ask(address, verb, headers).catch(() => null) : null;
    if (other) return new Response(bytes(other.body), { status: other.status, headers: { "Content-Type": other.type, ...other.headers } });
    return fetched.apply(this, arguments);
  };

  const xhr = XMLHttpRequest.prototype, open = xhr.open, send = xhr.send, setHeader = xhr.setRequestHeader, abort = xhr.abort;
  const about = new WeakMap();
  xhr.open = function (verb, url, async) {
    about.set(this, { verb: String(verb).toUpperCase(), address: whole(url), headers: {}, waits: arguments.length < 3 || !!async });
    return open.apply(this, arguments);
  };
  xhr.setRequestHeader = function (name, value) {
    const it = about.get(this);
    if (it) it.headers[name] = String(value);
    return setHeader.apply(this, arguments);
  };
  xhr.abort = function () { about.delete(this); return abort.apply(this, arguments); };
  xhr.send = function (body) {
    const it = about.get(this);
    if (!it || !web(it.address)) return send.apply(this, arguments);
    if (!it.waits) { note(it.address); return send.apply(this, arguments); }
    const go = (other) => {
      if (about.get(this) !== it) return; // opened anew or given up
      if (!other) return send.call(this, body);
      open.call(this, "GET", URL.createObjectURL(new Blob([bytes(other.body)], { type: other.type })), true);
      send.call(this);
    };
    ask(it.address, it.verb, it.headers).then(go, () => go(null));
  };

  // Videos ask by themselves, scripts and pictures are told once they came.
  for (const type of [HTMLMediaElement, HTMLSourceElement]) {
    const src = Object.getOwnPropertyDescriptor(type.prototype, "src");
    if (src && src.set) Object.defineProperty(type.prototype, "src", { ...src, set(url) { note(url); src.set.call(this, url); } });
  }
  const look = (node) => { if (node.src && (node instanceof HTMLMediaElement || node instanceof HTMLSourceElement)) note(node.src); };
  new MutationObserver((all) => {
    for (const one of all) {
      if (one.type === "attributes") look(one.target);
      for (const node of one.addedNodes) if (node.nodeType === 1) { look(node); node.querySelectorAll("video,audio,source").forEach(look); }
    }
  }).observe(document, { childList: true, subtree: true, attributes: true, attributeFilter: ["src"] });
  try { new PerformanceObserver((list) => list.getEntries().forEach((e) => note(e.name))).observe({ type: "resource", buffered: true }); } catch (e) {}
})();
