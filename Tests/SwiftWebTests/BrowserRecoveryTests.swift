#if os(macOS) || os(Linux)
import Foundation
import SwiftWebBrowserRuntime
import Testing

struct BrowserRecoveryTests {
    @Test(.timeLimit(.minutes(1)))
    func validatesBeforePublishingAndBoundsRecovery() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mjs")
        defer { do { try FileManager.default.removeItem(at: file) } catch { Issue.record(error) } }
        let script = Self.platform + "\n" + SwiftWebWasmRuntimeHostScript.source + "\n" + Self.observation
        try script.write(to: file, atomically: true, encoding: .utf8)
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["node", file.path]
        process.standardOutput = output
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0)
        let data = try #require(try output.fileHandleForReading.readToEnd())
        let values = try JSONDecoder().decode([String: [Int]].self, from: data)
        for mode in ["summary", "detailed"] {
            // Failed network compilation leaves no entry. Repair a corrupt
            // cache with one download, then serve the warm module offline.
            #expect(values[mode] == [0, 1, 1, 1])
            #expect(values[mode + "Rejected"] == [1, 0])
        }
        #expect(values["transcoded"] == [1, 1, 0, 0, 0])
        #expect(values["activation"] == [0, 1, 1, 1])
        #expect(values["deferred"] == [1, 0, 1])
        #expect(values["reloads"] == [1, 2, 2])
    }

    // Only the platform is simulated. Use the shipped host and real WebAssembly.
    private static let platform = #"""
    globalThis.window = globalThis;
    globalThis.document = { getElementById: () => null, documentElement: { setAttribute() {} } };
    globalThis.dispatchEvent = () => {};
    globalThis.CustomEvent = class {};
    const guards = new Map();
    let reloads = 0;
    globalThis.location = { href: 'https://test.invalid/', origin: 'https://test.invalid', reload(){ reloads++; } };
    globalThis.sessionStorage = { getItem:k=>guards.get(k) ?? null, setItem:(k,v)=>guards.set(k,v), removeItem:k=>guards.delete(k) };
    let stored, downloads = 0;
    globalThis.caches = { open:async()=>({
      match:async()=>stored?.clone(), put:async(_,res)=>{stored=res;}, delete:async()=>{stored=null; return true;}
    }) };
    const path = '/module.wasm';
    const response = (valid, tag='"tag"') => new Response(
      new Uint8Array(valid ? [0,97,115,109,1,0,0,0] : [1]),
      {headers:{'content-type':'application/wasm',etag:tag}});
    """#

    private static let observation = #"""
    const results = {};
    const bundle = {id:'delayed',asset:{path},loadPolicy:'interaction'};
    function runtimeFor(mode) {
      const runtime = new SwiftWebWasmRuntime({wasm:{metricsMode:mode,
        javaScriptKitRuntimePath:'data:text/javascript,export class SwiftRuntime {}'}});
      runtime.manifest = {bundles:[bundle],components:[]};
      runtime.validators.set(new URL(path,location.href).href,'"tag"');
      return runtime;
    }
    async function observe(operation) {
      try { await operation(); return 1; } catch { return 0; }
    }
    for (const mode of ['summary','detailed']) {
      const runtime = runtimeFor(mode);
      const load = () => mode === 'summary'
        ? runtime.instantiateBundleStreaming(bundle,{}, {})
        : runtime.instantiateBundleDetailed(bundle,{}, {});
      stored=null;
      globalThis.fetch=async()=>{ downloads++; return response(false); };
      await observe(load);
      const invalid=Number(!!stored);
      stored=response(false); downloads=0;
      globalThis.fetch=async()=>{ downloads++; return response(true); };
      const repaired=await observe(load);
      const warm=await observe(load);
      results[mode]=[invalid,repaired,warm,downloads];
      stored=response(false); downloads=0;
      globalThis.fetch=async()=>{ downloads++; return response(false); };
      await observe(load);
      results[mode+'Rejected']=[downloads,Number(!!stored)];
    }
    const digest = await crypto.subtle.digest("SHA-256", await response(true).arrayBuffer());
    const verifiedAsset = {path,contentHash: Buffer.from(digest).toString("hex")};
    results.transcoded = [];
    for (const [tag, asset] of [['W/"tag"',verifiedAsset],[null,verifiedAsset],['W/"other"',verifiedAsset],
                                ['W/"tag"', {path}],['W/"tag"', {path,contentHash:"0".repeat(64)}]]) {
      stored = null;
      globalThis.fetch = async () => {
        const r = response(true,tag);
        if (!tag) r.headers.delete("etag");
        return r;
      };
      results.transcoded.push(await observe(()=>runtimeFor("summary").instantiateValidatedAsset(
        asset, async r => WebAssembly.compileStreaming(r))));
    }
    const bus = new EventTarget();
    globalThis.addEventListener = bus.addEventListener.bind(bus);
    globalThis.removeEventListener = bus.removeEventListener.bind(bus);
    document.querySelectorAll = () => [];
    document.documentElement.hasAttribute = () => false;
    async function starts(policies, restored) {
      const instance = runtimeFor("summary");
      instance.descriptor.manifest = {components:policies.map(loadPolicy=>({loadPolicy})),bundles:[bundle]};
      document.documentElement.hasAttribute = name => restored && name === "data-swiftweb-activate";
      let loads = 0;
      instance.loadInitialBundles = async () => { loads++; throw Error("network unavailable"); };
      const attempt = observe(()=>instance.start());
      await new Promise(resolve => setImmediate(resolve));
      const initial = loads;
      bus.dispatchEvent(new Event("click"));
      bus.dispatchEvent(new Event("swiftweb:activate"));
      await attempt;
      return [initial, loads];
    }
    results.activation = [...await starts(["interaction"], false),
      (await starts(["interaction", "eager"], false))[0],
      (await starts(["interaction"], true))[0]];
    stored=null; downloads=0;
    globalThis.fetch=async()=>{downloads++;return response(true,'"stale"');};
    const delayed=runtimeFor('disabled');
    for (let i=0;i<3;i++) await observe(()=>delayed.loadBundles(['delayed']));
    results.deferred=[downloads,reloads,Number(window.__swiftWebWasmRuntimeStatus.phase==='failed')];
    guards.clear(); reloads=0; results.reloads=[];
    for (const page of ['a','b','a']) {
      location.href=location.origin+'/'+page;
      const active=runtimeFor('disabled'); active.bootstrappedBundleIDs.add('runtime'); active.failDocument(new Error('test'));
      results.reloads.push(reloads);
    }
    console.log(JSON.stringify(results));
    """#
}
#endif
