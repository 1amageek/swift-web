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
  runtime.installNavigationStackReconciler();
  runtime.installServerActionListeners();
  runtime.publishStatus(true);
`;

const origins = [];
let heldRead;
let redirectDetail = false;
function pauseDocumentRead(path, { header = "x-swiftweb-navigation", flushHeaders = false } = {}) {
  assert.equal(heldRead, undefined);
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      heldRead = undefined;
      reject(new Error(`No document read for ${path}`));
    }, 4000);
    timer.unref();
    heldRead = { path, header, flushHeaders, received: send => { clearTimeout(timer); resolve(send); } };
  });
}

const server = createServer((request, response) => {
  const path = new URL(request.url, "http://127.0.0.1").pathname;
  if (path === "/host.js") {
    response.writeHead(200, { "Content-Type": "text/javascript" });
    response.end(script);
    return;
  }
  const enhanced = request.headers["x-swiftweb-navigation"];
  if (enhanced) origins.push(path);
  if (path === "/detail" && redirectDetail) {
    response.writeHead(302, { Location: "/third#three" });
    response.end();
    return;
  }
  if (path === "/refresh") {
    response.writeHead(200, { "Content-Type": "application/json" });
    response.end(JSON.stringify({ kind: "invalidate" }));
    return;
  }
  if (path === "/third" && redirectDetail) response.setHeader("X-SwiftWeb-Redirect-Fragment", "three");
  const title = path === "/list" ? "List" : path === "/detail" ? "Detail" : "Third";
  const html = `<!doctype html><link rel="icon" href="data:,">
    <title>${title}</title>
    <style>
      html { scroll-behavior: smooth; overflow-anchor: none; }
      nav { position: fixed; top: 0; background: white; }
      main { padding-top: 28px; }
      h2 { margin: 0; }
      #three { position: absolute; top: 1150px; }
      #会場 { position: absolute; top: 1600px; }
    </style>
    <nav><a href="/list">List</a> <a href="/detail">Detail</a> <a href="/third">Third</a>
      <a href="/detail#%E4%BC%9A%E5%A0%B4">Venue</a>
      <a href="#three">On this page</a></nav>
    <main data-navigation-stack data-navigation-path="" style="height: ${title === "List" ? 1450 : 4000}px"><h1 data-node="1">${title}</h1>
      <form action="/refresh" method="post" data-server-action="true">
        <button data-server-action-button="true">Refresh page</button>
      </form>
      <h2 id="three">Schedule</h2><h2 id="会場">Venue details</h2></main>
    <script type="module" src="/host.js"></script>`;
  response.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
  if (heldRead?.path === path && request.headers[heldRead.header]) {
    const { received, flushHeaders } = heldRead;
    heldRead = undefined;
    const prefix = flushHeaders ? html.slice(0, 256) : "";
    if (prefix) response.write(prefix);
    received(() => response.end(html.slice(prefix.length)));
    return;
  }
  response.end(html);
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
      assert.equal(await page.evaluate(() => document.activeElement.id), "会場");
      await page.evaluate(() => document.querySelector("nav a").focus({ preventScroll: true }));
      assert.equal(await page.locator("#会場").getAttribute("tabindex"), null);
      await scroll(1780);
      await traverse(-1, "/list", "List");
      await traverse(1, fragmentURL, "Detail");
      await assertScroll(1780, "saved scroll position takes precedence over the entry fragment");

      const countBeforeForward = origins.length;
      const held = pauseDocumentRead("/list", { flushHeaders: true });
      const listHeaders = page.waitForResponse(response => response.url() === origin + "/list"
        && response.request().headers()["x-swiftweb-navigation"] === "client", { timeout: 4000 });
      await page.evaluate(() => history.back());
      const release = await held;
      try {
        await listHeaders;
        await page.evaluate(() => history.forward());
        await page.waitForURL(origin + fragmentURL, { timeout: 4000 });
        await page.waitForFunction(() => runtime.pendingTraversal === null, null, { timeout: 4000 });
        assert.deepEqual(origins.slice(countBeforeForward), ["/list", "/detail"], "the selected route reads before the earlier response body arrives");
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
      assert.equal(await page.evaluate(() => runtime.invalidateServerDocument(location.href)), true);
      await assertScroll(1150, "invalidation retains the current position");

      const nativeFragmentURL = "/detail#three";
      await scroll(2600);
      await traverse(-2, "/list", "List");
      await traverse(2, nativeFragmentURL, "Detail");
      await assertScroll(2600, "a native fragment's position survives leaving its route");
      await page.evaluate(() => history.back());
      await ready(fragmentURL, "Detail");
      await traverse(-1, "/list", "List");
      await traverse(2, nativeFragmentURL, "Detail");
      await assertScroll(2600, "the position survives a native back before leaving the route");

      await follow("Third", "/third", "Third");
      const pendingDetail = pauseDocumentRead("/detail");
      await page.getByRole("link", { name: "Detail", exact: true }).click({ timeout: 4000 });
      const releaseDetail = await pendingDetail;
      const beforeBack = origins.length;
      try {
        await page.getByRole("link", { name: "List", exact: true }).click({ timeout: 4000 });
        await page.evaluate(() => document.querySelector("[data-navigation-stack]").setAttribute("data-navigation-path", "stale"));
        await page.evaluate(() => history.back());
        await ready(nativeFragmentURL, "Detail");
      } finally {
        releaseDetail();
      }
      await page.evaluate(() => runtime.eventQueue);
      await ready(nativeFragmentURL, "Detail");
      assert.deepEqual(origins.slice(beforeBack), ["/detail"], "back skips both older queued requests");
      await assertScroll(2600, "back restores the selected entry after skipping queued requests");

      const pendingList = pauseDocumentRead("/list");
      await page.getByRole("link", { name: "List", exact: true }).click({ timeout: 4000 });
      const releaseList = await pendingList;
      try {
        await page.getByRole("link", { name: "Venue", exact: true }).click({ timeout: 4000 });
        await page.waitForURL(origin + fragmentURL, { timeout: 4000 });
      } finally {
        releaseList();
      }
      await page.evaluate(() => runtime.eventQueue);
      await ready(fragmentURL, "Detail");
      await page.waitForFunction(() => scrollY === 1600, null, { timeout: 4000 });

      await page.goto(origin + "/list", { timeout: 5000 });
      await ready("/list", "List");
      await page.evaluate(() => {
        const rebootstrap = runtime.rebootstrapServerDocument.bind(runtime);
        const paused = new Promise(resolve => { window.resumeHydration = resolve; });
        runtime.rebootstrapServerDocument = async mode => {
          await paused;
          return rebootstrap(mode);
        };
      });
      await page.getByRole("link", { name: "Detail", exact: true }).click({ timeout: 4000 });
      await page.waitForURL(origin + "/detail", { timeout: 4000 });
      try {
        assert.equal(await page.locator("html").getAttribute("data-wasm-ready"), "false");
        await page.getByRole("link", { name: "On this page", exact: true }).click({ timeout: 4000 });
        await page.waitForURL(origin + nativeFragmentURL, { timeout: 4000 });
      } finally {
        await page.evaluate(() => window.resumeHydration());
      }
      await ready(nativeFragmentURL, "Detail");
      await page.waitForFunction(() => scrollY === 1150, null, { timeout: 4000 });

      for (const fromServerAction of [false, true]) {
        await page.goto(origin + "/list", { timeout: 5000 });
        await ready("/list", "List");
        await follow("Detail", "/detail", "Detail");
        const pausedRefresh = pauseDocumentRead("/detail", { header: "x-swiftweb-invalidation" });
        if (fromServerAction) {
          await page.getByRole("button", { name: "Refresh page" }).click({ timeout: 4000 });
        } else {
          await page.evaluate(() => { window.pendingRefresh = runtime.invalidateServerDocument(location.href); });
        }
        const releaseRefresh = await pausedRefresh;
        try {
          await traverse(-1, "/list", "List");
          if (!fromServerAction) {
            assert.equal(await page.evaluate(() => window.pendingRefresh), false);
          }
        } finally {
          releaseRefresh();
        }
        assert.equal(await page.locator("h1").textContent(), "List");
      }

      await page.goto(origin + "/list", { timeout: 5000 });
      await ready("/list", "List");
      await follow("Venue", fragmentURL, "Detail");
      await traverse(-1, "/list", "List");
      const historyLength = await page.evaluate(() => history.length);
      const beforeRedirect = origins.length;
      redirectDetail = true;
      try {
        await page.evaluate(() => history.forward());
        await ready("/third#three", "Third");
        assert.deepEqual(origins.slice(beforeRedirect), ["/detail", "/third"]);
        assert.equal(await page.evaluate(() => history.length), historyLength);
        await page.waitForFunction(() => scrollY === 1150, null, { timeout: 4000 });
      } finally {
        redirectDetail = false;
      }
      assert.deepEqual(failures, []);
      // Count all HTTP requests, including an accidental browser fallback.
      await page.goto(origin + "/list");
      await ready("/list", "List");
      const alert = page.locator("#swiftweb-navigation-failure");
      const retry = alert.getByRole("button");
      for (const status of [429, 503, 0, 200]) {
        let attempts = 0;
        await page.route(origin + "/detail", route => {
          attempts++;
          if (!status) return route.abort();
          return route.fulfill({ status, headers: { "Retry-After": status === 429 ? "1" : "0" },
            contentType: "text/html", body: " " });
        });
        const length = await page.evaluate(() => history.length);
        await page.getByRole("link", { name: "Detail", exact: true }).click();
        await alert.waitFor({ timeout: 4000 });
        if (status >= 400) assert.match(await alert.innerText(), new RegExp(String(status)));
        if (status === 429) assert.equal(await retry.isDisabled(), true);
        await page.evaluate(() => runtime.eventQueue);
        assert.equal(page.url(), origin + "/list");
        assert.equal(await page.evaluate(() => history.length), length);
        assert.equal(attempts, 1);
        await page.unroute(origin + "/detail");
        await retry.click({ timeout: 4000 });
        await ready("/detail", "Detail");
        await traverse(-1, "/list", "List");
      }
      await scroll(330);
      await follow("Detail", "/detail", "Detail");
      await page.route(origin + "/list", route => route.fulfill({ status: 503 }));
      await page.evaluate(() => history.back());
      await alert.waitFor({ timeout: 4000 });
      assert.equal(page.url(), origin + "/list");
      assert.equal(await page.locator("h1").count(), 0);
      await page.unroute(origin + "/list");
      await retry.click();
      await ready("/list", "List");
      await assertScroll(330, "retry restores the destination history entry");
      console.log(`${engine}: navigation, history, fragments, queued requests, redirects and invalidation passed`);
    } finally {
      await browser.close();
    }
  }
} finally {
  await new Promise(resolve => server.close(resolve));
}
