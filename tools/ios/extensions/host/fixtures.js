// The site the test extensions read: the files of the host's own tests
// (tests/fixtures/host), on this machine only.
//   node fixtures.js <port>
const http = require("http"), fs = require("fs"), path = require("path");
const root = path.join(__dirname, "..", "..", "..", "..", "tests", "fixtures", "host");
const files = {
  "/popular": "popular.json", "/search": "search.json", "/series/1": "series-1.json", "/series/1/chapters": "chapters.json",
  "/chapter/1/pages": "pages.json", "/chapter/2/pages": "pages.json", "/page/2": "page-2.json",
  "/anime/popular": "anime/popular.json", "/anime/1/episodes": "anime/episodes.json", "/episode/1/hosters": "anime/hosters.json",
  "/cs/poster.png": "image.png",
};
for (const name of fs.readdirSync(path.join(root, "cs"))) files[`/cs/${name}`] = `cs/${name}`;
// What the web view of check/calls.json opens.
const web = {
  "/web": `<!doctype html><title>Web</title><script>
    const sum = bridge.add(4, 3);
    document.cookie = "seen=1; path=/";
    window.early = typeof bridge === "object" ? "early" : "late";
    fetch("/web/data.txt").then((r) => r.text()).then((text) => bridge.say([sum, early, text, navigator.userAgent].join("|")));
  </script><iframe src="/web/frame"></iframe><video muted autoplay></video>
  <script>document.querySelector("video").src = "/web/film.m3u8";</script>`,
  "/web/frame": "<!doctype html><title>Frame</title>",
  "/web/data.txt": "from the site",
};
http.createServer((request, response) => {
  const page = web[request.url];
  if (page) {
    console.log(request.method, request.url, "web");
    response.writeHead(200, { "Content-Type": request.url.endsWith(".txt") ? "text/plain" : "text/html" });
    return response.end(page);
  }
  const file = files[new URL(request.url, "http://fixture.test").pathname];
  console.log(request.method, request.url, file || 404);
  const send = () => {
    response.writeHead(file ? 200 : 404, { "Content-Type": file?.endsWith(".png") ? "image/png" : "application/json" });
    response.end(file ? fs.readFileSync(path.join(root, file)) : "{}");
  };
  // For calls that are still running.
  if (request.url.includes("slow")) setTimeout(send, 5000); else send();
}).listen(+process.argv[2], "127.0.0.1", () => console.log("ready"));
