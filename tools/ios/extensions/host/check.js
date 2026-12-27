// The iPhone's extension host in this computer's Java, to tell a fault of the
// host from one of the phone. Makes the calls of check/calls.json.
//   node check.js <java> <host/ios/build/host> <folder of check/extensions.sh> <port> [java options…]
// Without -Dcom.dokar.quickjs.library.path=… the JavaScript engine is left
// out: the calls that need it must then fail alone. A web view is only tried
// in the simulator.
const { spawn } = require("child_process"), fs = require("fs"), os = require("os"), path = require("path"), readline = require("readline");
const [, , java, jars, extensions, port, ...options] = process.argv;
const engine = options.some(option => option.includes("quickjs")), base = `http://fixture.test:${port}`;
const site = spawn(process.execPath, [path.join(__dirname, "fixtures.js"), port], { stdio: ["ignore", "ignore", "inherit"] });
const root = fs.mkdtempSync(path.join(os.tmpdir(), "host-"));
const host = spawn(java, [...options, `-Dscancore.testext.base=${base}`,
  "-cp", fs.readdirSync(path.join(jars, "jars")).sort().map(name => path.join(jars, "jars", name)).join(path.delimiter), "com.mediumdev.scancore.host.desktop.MainKt",
  "--root", root, "--app-version", "check"], { env: { ...process.env, SCANCORE_HOST_TEST_LOOPBACK: "1" }, stdio: ["pipe", "pipe", "inherit"] });
const waiting = new Map();
let next = 1, failed = 0;
readline.createInterface({ input: host.stdout }).on("line", text => {
  const answer = JSON.parse(text);
  waiting.get(answer.id)?.(answer);
});
const call = (method, params = {}, expected = "") => new Promise(resolve => {
  const id = next++, begun = Date.now();
  const show = answer => {
    clearTimeout(timer);
    const text = JSON.stringify(answer.error ?? answer.result ?? null), left = expected.startsWith("js-") && !engine;
    const good = left ? !!answer.error : !answer.error && text.includes(expected);
    if (!good) failed++;
    console.log(good ? "ok   " : "WRONG", method.padEnd(12), String(Date.now() - begun).padStart(6), "ms", text.slice(0, good ? 160 : 3000));
    resolve(answer);
  };
  const timer = setTimeout(() => show({ error: { message: "no answer" } }), 90000);
  waiting.set(id, show);
  host.stdin.write(JSON.stringify({ id, method, params }) + "\n");
});
host.on("exit", code => {
  site.kill();
  fs.rmSync(root, { recursive: true, force: true });
  console.log(failed ? `${failed} went wrong` : "all right");
  process.exit(failed || code ? 1 : 0);
});
(async () => {
  await call("hello");
  for (const { file, pkg, signer, calls } of JSON.parse(fs.readFileSync(path.join(extensions, "calls.json"), "utf8"))) {
    console.log(file);
    const params = { pkg, apk: path.resolve(extensions, file), ...(signer && { signer: fs.readFileSync(path.join(extensions, signer), "utf8").trim() }) };
    params.source = (await call("load", params)).result?.[0]?.id;
    let last = null;
    for (const [method, given, expected] of calls) {
      // The phone's own browser, which is not here.
      if (expected.startsWith("/web-")) continue;
      const more = JSON.parse(JSON.stringify(given), (_, value) => (value === "{first}" ? last?.[0] : typeof value === "string" ? value.replace("{base}", base).replace("{target}", path.join(root, "picture")) : value));
      last = (await call(method, { ...params, ...more }, expected)).result;
    }
  }
  await call("shutdown");
  setTimeout(() => host.kill(), 8000).unref();
})();
