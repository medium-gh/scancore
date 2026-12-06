const { createServer } = require("node:http");
const { createReadStream, existsSync, statSync } = require("node:fs");
const { resolve } = require("node:path");

const files = new Map();
const fixture = resolve("tests/fixtures/host/cs");
for (const name of ["home.json", "new.json", "search.json", "title-1.json"]) {
    files.set("/cs/" + name, resolve(fixture, name));
}
files.set("/cs/poster.png", resolve("tests/fixtures/host/image.png"));
files.set("/fixture.cs3", resolve("host/testext/build/cs3/testcs.cs3"));

createServer((request, response) => {
    const { pathname } = new URL(request.url, "http://127.0.0.1");
    if (pathname === "/repo.json") {
        response.setHeader("Content-Type", "application/json");
        return response.end(JSON.stringify({ name: "Trusted test catalogue", pluginLists: ["plugins.json"] }));
    }
    if (pathname === "/plugins.json") {
        response.setHeader("Content-Type", "application/json");
        response.setHeader("ETag", '"fixture-v1"');
        if (request.headers["if-none-match"] === '"fixture-v1"') {
            response.statusCode = 304;
            return response.end();
        }
        return response.end(JSON.stringify([{
            internalName: "TestCloudStream", name: "Test catalogue", version: 1,
            url: "fixture.cs3", status: 1, language: "en", tvTypes: ["Movie", "TvSeries"]
        }]));
    }
    const file = files.get(pathname);
    if (!file || !existsSync(file)) {
        response.statusCode = 404;
        return response.end();
    }
    response.setHeader("Content-Length", statSync(file).size);
    createReadStream(file).pipe(response);
}).listen(Number(process.argv[2]), "127.0.0.1");
