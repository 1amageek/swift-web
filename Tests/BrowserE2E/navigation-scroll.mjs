import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { createServer } from "node:http";

const { chromium, webkit } = await import(process.env.SWIFTWEB_PLAYWRIGHT_MODULE ?? "playwright");
const asset = process.argv[2];
assert(asset, "Pass the generated SwiftWeb runtime-host.js");
const script = await readFile(asset, "utf8") + `
  window.runtime = new SwiftWebWasmRuntime({ wasm: {} });
  runtime.manifest = {};
  runtime.instances.set("navigation-fixture", {});
  runtime.installNavigationListeners();
`;

const origins = [];
let holdNextList;
const server = createServer((request, response) => {
  const path = new URL(request.url, "http://127.0.0.1").pathname;
  if (path === "/host.js") {
    response.writeHead(200, { "Content-Type": "text/javascript" });
    response.end(script);
    return;
  }
  const enhanced = request.headers["x-swiftweb-navigation"];
  if (enhanced) origins.push(path);
  const detail = path === "/detail";
  const send = () => {
    response.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
    response.end(`<!doctype html><link rel="icon" href="data:,">
    <title>${detail ? "Detail" : "List"}</title>
    <style>
      html { scroll-behavior: smooth; }
      nav { position: fixed; top: 0; background: white; }
      main { padding-top: 28px; }
      h2 { margin: 0; }
      #three { position: absolute; top: 1150px; }
      #会場 { position: absolute; top: 1600px; }
    </style>
    <nav><a href="/list">List</a> <a href="/detail">Detail</a>
      <a href="/detail#%E4%BC%9A%E5%A0%B4">Venue</a>
      <a href="#three">On this page</a></nav>
    <main style="height: ${detail ? 4000 : 1450}px"><h1>${detail ? "Detail" : "List"}</h1>
      <h2 id="three">Schedule</h2><h2 id="会場">Venue details</h2></main>
    <script type="module" src="/host.js"></script>`);
  };
  if (enhanced && path === "/list" && holdNextList) {
    const hold = holdNextList;
    holdNextList = null;
    hold(send);
    return;
  }
  send();
});
await new Promise(resolve => server.listen(0, "127.0.0.1", resolve));
const origin = `http://127.0.0.1:${server.address().port}`;
const engines = process.argv.includes("--webkit") ? [["WebKit", webkit, {}]]
  : [["Chromium", chromium, { channel: "chrome" }]];
try {
  for (const [engine, browserType, options] of engines) {
    const browser = await browserType.launch(options);
    try {
      const page = await browser.newPage({ viewport: { width: 800, height: 650 }, reducedMotion: "reduce" });
      const failures = [];
      page.on("pageerror", error => failures.push(error.message));
      page.on("console", message => {
        if (message.type() === "error") failures.push(message.text());
      });
      await page.goto(origin + "/list", { timeout: 5000 });
      await page.waitForFunction(() => !!window.runtime, null, { timeout: 3000 });
      const scroll = top => page.evaluate(value => window.scrollTo({ top: value, behavior: "instant" }), top);
      const assertScroll = async (top, description) => {
        await page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))));
        assert.equal(await page.evaluate(() => window.scrollY), top, `${engine}: ${description}`);
      };
      async function ready(path, heading) {
        await page.waitForURL(origin + path, { timeout: 4000 });
        await page.waitForFunction(title => document.querySelector("h1")?.textContent === title
          && document.documentElement.dataset.wasmReady === "true", heading, { timeout: 4000 });
      }
      async function follow(link, path, heading) {
        await page.getByRole("link", { name: link, exact: true }).click({ timeout: 4000 });
        await ready(path, heading);
      }
      async function traverse(delta, path, heading) {
        const count = await page.evaluate(() => runtime.metrics.events.filter(event => event.name === "navigation.complete").length);
        await page.evaluate(value => history.go(value), delta);
        await ready(path, heading);
        await page.waitForFunction(previous => runtime.metrics.events.filter(event => event.name === "navigation.complete").length > previous, count, { timeout: 4000 });
      }

      await scroll(340);
      await follow("Detail", "/detail", "Detail");
      await assertScroll(0, "new route starts at the top with smooth scrolling enabled");
      await scroll(2050);
      await traverse(-1, "/list", "List");
      await assertScroll(340, "back restores the list");
      await traverse(1, "/detail", "Detail");
      await assertScroll(2050, "forward restores a scroll position beyond the list height");

      await follow("List", "/list", "List");
      await assertScroll(0, "another entry at the same URL starts at the top");
      await scroll(570);
      await traverse(-2, "/list", "List");
      await assertScroll(340, "a direct traversal between equal URLs restores the older entry");
      await traverse(2, "/list", "List");
      await assertScroll(570, "a direct forward traversal restores the newer entry");

      const fragmentURL = "/detail#%E4%BC%9A%E5%A0%B4";
      await follow("Venue", fragmentURL, "Detail");
      await assertScroll(1600, "cross-route fragment scrolls to its target");
      await scroll(1780);
      await traverse(-1, "/list", "List");
      await traverse(1, fragmentURL, "Detail");
      await assertScroll(1780, "saved scroll position takes precedence over the entry fragment");

      const held = new Promise(resolve => { holdNextList = resolve; });
      await page.evaluate(() => history.back());
      const release = await Promise.race([held, new Promise((_, reject) => {
        const timer = setTimeout(() => reject(new Error("Back navigation did not request the list")), 4000);
        timer.unref();
      })]);
      try {
        await page.evaluate(() => history.forward());
        await page.waitForURL(origin + fragmentURL, { timeout: 4000 });
      } finally {
        release();
      }
      await page.evaluate(() => runtime.eventQueue);
      await assertScroll(1780, "a newer traversal wins while an earlier response is pending");
      assert.equal(await page.locator("h1").textContent(), "Detail");

      const beforeHash = origins.length;
      await page.getByRole("link", { name: "On this page", exact: true }).click({ timeout: 4000 });
      await page.waitForFunction(() => window.scrollY === 1150, null, { timeout: 3000 });
      assert.equal(origins.length, beforeHash, "same-document fragment uses browser navigation");
      await page.evaluate(() => runtime.invalidateServerDocument(location.href));
      await assertScroll(1150, "invalidation retains the current position");
      assert.deepEqual(failures, []);
      console.log(`${engine}: navigation, back/forward, repeated URLs, fragments, rapid traversal and invalidation passed`);
    } finally {
      await browser.close();
    }
  }
} finally {
  await new Promise(resolve => server.close(resolve));
}
