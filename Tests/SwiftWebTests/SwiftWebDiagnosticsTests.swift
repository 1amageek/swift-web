import Foundation
import SwiftHTML
import Testing

@testable import SwiftWeb
@testable import SwiftWebBrowserRuntime
@testable import SwiftWebCore
@testable import SwiftWebDevelopmentHooks

@Suite
struct SwiftWebDiagnosticsTests {
  @Test
  func buildFingerprintMiddlewareStampsDevResponses() async throws {
    let middleware = SwiftWebDevBuildFingerprintMiddleware(
      environment: ["SWIFT_WEB_DEV_BUILD_FINGERPRINT": String(repeating: "a", count: 64)]
    )
    let request = Request(runtime: TestWebRuntime())
    let next = ClosureResponder { _ in Response() }

    let response = try await #require(middleware).respond(to: request, chainingTo: next)

    #expect(
      response.headers[SwiftWebDevBuildFingerprintMiddleware.headerName]
        == String(repeating: "a", count: 12)
    )
  }

  @Test
  func formatsHydrationDiagnosticsForDeveloperOutput() {
    let diagnostic = RenderDiagnostic(
      code: .runtimeOnlyEnvironmentInClientComponent,
      severity: .warning,
      message: "SampleClient reads runtime-only environment value Library",
      componentID: ComponentID("c1"),
      componentType: "SampleClient",
      path: "root",
      hint: "Provide the runtime environment from the client runtime."
    )

    let lines = SwiftWebDiagnostics.formattedLines(for: [diagnostic])

    #if DEBUG
      #expect(SwiftWebDiagnostics.isEnabled)
    #else
      #expect(!SwiftWebDiagnostics.isEnabled)
    #endif

    #expect(lines.count == 1)
    #expect(lines[0].contains("SwiftWeb [warning]"))
    #expect(lines[0].contains("swift-html.hydration.runtime-only-environment-in-client-component"))
    #expect(lines[0].contains("component=SampleClient"))
    #expect(lines[0].contains("path=root"))
    #expect(lines[0].contains("id=c1"))
    #expect(lines[0].contains("hint: Provide the runtime environment"))
  }

  @Test
  func clientRuntimeInjectorAddsWasmDescriptorAndPreloadLinks() throws {
    let runtime = SwiftWebWasmClientRuntime(
      manifestPath: "/assets/swift-web-client.json",
      runtimeAssetPath: "/assets/runtime.wasm"
    )
    let descriptor = SwiftWebClientRuntimeDescriptor(
      mode: .wasm,
      hydrationIndex: .empty,
      documentNodeIDUpperBound: 42,
      wasm: runtime
    )

    let html = try SwiftWebClientRuntimeHTMLInjector().inject(
      into: "<html><head></head><body><main>Counter</main></body></html>",
      descriptor: descriptor
    )

    #expect(
      html.contains(
        "<link rel=\"preload\" href=\"/assets/runtime.wasm\" as=\"fetch\" type=\"application/wasm\" crossorigin=\"anonymous\">"
      ))
    #expect(
      html.contains(
        "<link rel=\"preload\" href=\"/assets/swift-web-client.json\" as=\"fetch\" type=\"application/json\" crossorigin=\"anonymous\">"
      ))
    #expect(html.contains("\"mode\":\"wasm\""))
    #expect(html.contains("\"documentNodeIDUpperBound\":42"))
    // Build expectations from the route constants, not literal versions: the
    // host script's cache-bust token is a content hash that changes on every
    // script edit, so a pinned literal would force a rewrite each time.
    #expect(
      html.contains(
        "\"hostScriptPath\":\"\\/__swiftweb\\/wasm\\/runtime-host.js?v=\(SwiftWebWasmRuntimeRoutes.hostScriptVersion)\""
      ))
    #expect(
      html.contains(
        "\"javaScriptKitRuntimePath\":\"\\/__swiftweb\\/wasm\\/javascript-kit-runtime.js?v=\(SwiftWebWasmRuntimeRoutes.javaScriptKitRuntimeVersion)\""
      ))
    #expect(html.contains("\"metricsMode\":\"summary\""))
    #expect(
      html.contains(
        "<script type=\"module\" src=\"\(SwiftWebWasmRuntimeRoutes.versionedHostScriptPath)\"></script></body>"
      ))
  }

  @Test
  func clientRuntimeInjectorUsesInlineManifestWithoutManifestPreload() throws {
    let runtime = SwiftWebWasmClientRuntime(
      manifestPath: "/assets/swift-web-client.json",
      runtimeAssetPath: "/assets/runtime.wasm"
    )
    let descriptor = SwiftWebClientRuntimeDescriptor(
      mode: .wasm,
      hydrationIndex: .empty,
      manifest: ClientBundleManifest(
        runtimeBundleID: ClientBundleID("runtime"),
        bundles: [
          ClientBundleRecord(
            id: ClientBundleID("runtime"),
            kind: .runtime,
            asset: WasmAsset(path: "/assets/runtime.wasm"),
            symbols: [ClientSymbolID("runtime")]
          )
        ]
      ),
      wasm: runtime
    )

    let html = try SwiftWebClientRuntimeHTMLInjector().inject(
      into: "<html><head></head><body><main>Counter</main></body></html>",
      descriptor: descriptor
    )

    #expect(
      html.contains(
        "<link rel=\"preload\" href=\"/assets/runtime.wasm\" as=\"fetch\" type=\"application/wasm\" crossorigin=\"anonymous\">"
      ))
    #expect(!html.contains("<link rel=\"preload\" href=\"/assets/swift-web-client.json\""))
    #expect(html.contains("\"manifest\""))
    #expect(html.contains("\"runtimeBundleID\""))
  }

  @Test
  func wasmRuntimeHostScriptUsesWasmExportsAndManifestLoading() {
    let source = SwiftWebWasmRuntimeHostScript.source

    #expect(source.contains("swiftweb_bootstrap"))
    #expect(source.contains("swiftweb_shutdown"))
    #expect(source.contains("swiftweb_shutdown_status"))
    #expect(source.contains("while (status === 2)"))
    #expect(source.contains("while (status === 3)"))
    #expect(source.contains("documentNodeIDUpperBound: this.descriptor.documentNodeIDUpperBound ?? null"))
    #expect(source.contains("swiftweb_dispatch_event"))
    #expect(source.contains("swiftweb_snapshot_state"))
    #expect(source.contains("applyHotUpdate"))
    #expect(source.contains("window.__swiftWebWasmRuntime"))
    #expect(source.contains("WebAssembly.instantiateStreaming"))
    #expect(source.contains("WebAssembly.compile"))
    #expect(source.contains("swiftWebLoadJavaScriptKitRuntime"))
    #expect(source.contains("javascript_kit: swiftRuntime.wasmImports"))
    #expect(source.contains("bjs: swiftWebBridgeJSStubs()"))
    #expect(source.contains("swiftRuntime.setInstance(instance)"))
    #expect(source.contains("swiftRuntime.main()"))
    #expect(source.contains("manifest.runtimeBundleID"))
    #expect(source.contains("data-event-"))
    #expect(source.contains("\"pointerdown\""))
    #expect(source.contains("\"dragover\""))
    #expect(source.contains("coalescedInputEvents"))
    #expect(source.contains("isCoalescableInputEvent(eventName, event.target)"))
    #expect(source.contains("await this.dispatchPendingCoalescedInputEvents();"))
    #expect(source.contains("async dispatchPendingCoalescedInputEvents()"))
    #expect(source.contains("target instanceof HTMLInputElement"))
    #expect(source.contains("target instanceof HTMLTextAreaElement"))
    #expect(source.contains("requestAnimationFrame"))
    #expect(source.contains("__swiftWebWasmRuntimeStatus"))
    #expect(source.contains("wasmStatus"))
    #expect(source.contains("__swiftWebWasmRuntimeMetrics"))
    #expect(source.contains("wasm-runtime-metrics"))
    #expect(source.contains("data-wasm-phase"))
    #expect(source.contains("setMetricAttribute(\"ready-ms\""))
    #expect(source.contains("setMetricAttribute(\"javascript-kit-import-ms\""))
    #expect(source.contains("metricsMode()"))
    #expect(source.contains("instantiateBundleDetailed"))
    #expect(source.contains("instantiateBundleStreaming"))
    #expect(source.contains("selectPrimaryBundleID"))
    #expect(source.contains("bootstrappedBundleIDs"))
    #expect(source.contains("await this.bootstrapBundle(this.primaryBundleID"))
    #expect(source.contains("await this.ensureRuntimeStarted(instance)"))
    #expect(source.contains("isStarted: false"))
    #expect(source.contains("startPromise: null"))
    #expect(source.contains("installServerActionListeners()"))
    #expect(source.contains("installNavigationListeners()"))
    #expect(source.contains("navigationAnchorForEvent(event)"))
    #expect(source.contains("navigateServerDocument(target.href, { history: \"push\" })"))
    #expect(source.contains("window.addEventListener(\"popstate\""))
    #expect(source.contains("currentDocumentURL"))
    #expect(source.contains("isSameDocumentURL(target)"))
    #expect(source.contains("\"X-SwiftWeb-Navigation\": \"client\""))
    #expect(source.contains("window.history.pushState"))
    #expect(source.contains("rebootstrapServerDocument(\"navigation\")"))
    #expect(source.contains("mode: options.mode || undefined"))
    #expect(source.contains("replaceServerDocumentBody(nextDocument)"))
    #expect(source.contains("strategy: \"body\""))
    #expect(source.contains("navigation.fetch.complete"))
    #expect(source.contains("navigation.history.updated"))
    #expect(source.contains("navigation.rebootstrap.complete"))
    #expect(source.contains("serverDocument.body.replace"))
    #expect(source.contains("publishRuntimeLogPanels()"))
    #expect(source.contains("data-swiftweb-runtime-log"))
    #expect(source.contains("form[data-server-action=\\\"true\\\"]"))
    #expect(source.contains("data-server-action-button"))
    #expect(source.contains("findServerActionSubmitter(event)"))
    #expect(source.contains("appendFormDataToURL(formData, url)"))
    #expect(source.contains("url.searchParams.append(name, value)"))
    #expect(source.contains("event.composedPath"))
    #expect(source.contains("\"X-SwiftWeb-Action-Mode\": \"client\""))
    #expect(source.contains("invalidateServerDocument"))
    #expect(source.contains("mergeServerDocument"))
    #expect(source.contains("protectedClientNodeIDs"))
    #expect(source.contains("documentHydrationIndex"))
    #expect(source.contains("this.manifest?.components"))
    #expect(
      source.contains(
        "addSwiftNodeSubtree(rawValue(component.nodeID), protectedNodeIDs, this, hydrationIndex)"))
    #expect(source.contains("String(rawValue(node.id)) === id"))
    #expect(source.contains("replacedNodeIDs"))
    #expect(source.contains("isDocumentShellElement(current)"))
    #expect(source.contains("this.bootstrapBundle(bundleID, instance)"))
    #expect(source.contains("recordFailure(error)"))
    #expect(source.contains("\"fetchingManifest\""))
    #expect(source.contains("\"instantiatingBundle\""))
    #expect(source.contains("const runtimeWasReady = this.metrics.ready === true"))
    #expect(source.contains("this.publishStatus(runtimeWasReady, \"bundleLoaded\")"))
    #expect(source.contains("IntersectionObserver"))
    #expect(source.contains("const seen = new Set()"))
    #expect(source.contains("this.loadedBundleIDs.has(bundleID)"))
    #expect(source.contains("\"pointerover\""))
    // interactiveDismissDisabled (closedby="none") blocks Esc cross-browser
    // by preventing the modal dialog's cancel default.
    #expect(source.contains("__swuiDismissPolicyBound"))
    #expect(source.contains("addEventListener(\"cancel\""))
    #expect(source.contains("targetInstance = await this.instanceForComponent(componentID)"))
    #expect(
      source.contains(
        "const componentID = payload.swiftWebComponentID || this.componentIDForHandler(payload.handlerID.rawValue)"
      ))
    #expect(source.contains("let boundary = target.closest(\"[data-component]\")"))
    #expect(source.contains("(record) => rawValue(record.componentID) === componentID"))
    #expect(source.contains("if (resolved.bundleID !== this.primaryBundleID)"))
    #expect(source.contains("boundary.parentElement.closest(\"[data-component]\")"))
    #expect(source.contains("response.appliesDOMCommandsInRuntime !== true"))
    #expect(source.contains("const body = method === \"GET\" ? null : urlEncodedFormBody(formData)"))
    #expect(source.contains("const body = new URLSearchParams()"))
    #expect(source.contains("SwiftWeb server actions do not support file field"))
    #expect(source.contains("callRuntime(exportName, payload, instance = this.primaryInstance)"))
    #expect(source.contains("const previousState = this.captureHotUpdateState()"))
    #expect(source.contains("const previousDOMState = this.captureHotUpdateDOMState()"))
    #expect(source.contains("this.restoreHotUpdateDOMState(previousDOMState)"))
    #expect(source.contains("document.documentElement.cloneNode(false)"))
    #expect(source.contains("document.head.cloneNode(true)"))
    #expect(source.contains("copyElementAttributes(document.documentElement, state.documentElement)"))
    #expect(source.contains("this.restoreHotUpdateState(previousState)"))
    #expect(!source.contains("hotUpdateQueue"))
    #expect(source.contains("this.hotUpdateContentHashes = new Map()"))
    #expect(source.contains("const operation = this.eventQueue"))
    #expect(source.contains("return this.applyHotUpdateBatchNow(updates);"))
    #expect(source.contains("this.eventQueue = operation.catch(() => {});"))
    #expect(source.contains("hmr.clientComponent.cacheHit"))
    #expect(source.contains("hmr.clientRuntimeBatch.failed"))
    #expect(source.contains("applyCommandBatch(result.response.commandBatch, this, { strict: true })"))
    #expect(source.contains("SwiftWeb DOM command could not be applied"))
    #expect(source.contains("Unknown SwiftWeb DOM command"))
    #expect(source.contains("error.swiftWebRequiresFullReload = response.status === 409 || response.status === 410"))
    #expect(source.contains("window.location.reload()"))
    #expect(source.contains("this.runtimeRecords = new Map()"))
    #expect(source.contains("const previousRuntimeRecordToShutdown = this.releaseRuntimeAlias(bundleID)"))
    #expect(source.contains("await this.shutdownRuntimeRecords("))
    #expect(source.contains("uniqueRecords.set(record.instance, record)"))
    #expect(
      source.contains(
        "this.publishStatus(runtimeWasReady, \"bundleLoaded\");\n      this.publishMetrics();"))
    #expect(
      source.contains(
        "this.publishStatus(this.metrics.ready === true, \"bundleLoaded\");\n    this.publishMetrics();"
      ))
    #expect(source.contains("this.recordMetric(\"hmr.clientComponent.complete\""))
    #expect(source.contains("this.publishMetrics();"))
    let runtimeDeclaration = source.range(of: "class SwiftWebWasmRuntime")
    let runtimeStart = source.range(of: "new SwiftWebWasmRuntime")
    #expect(runtimeDeclaration != nil)
    #expect(runtimeStart != nil)
    if let runtimeDeclaration, let runtimeStart {
      #expect(runtimeDeclaration.lowerBound < runtimeStart.lowerBound)
    }
  }

  @Test
  func javaScriptKitRuntimeCandidatesIncludeXcodeSourcePackagesPath() {
    let productsDirectory = URL(
      fileURLWithPath: "/tmp/DerivedData/CounterApp-abc/Build/Products/Debug"
    )

    let candidates = SwiftWebJavaScriptKitRuntimeScript.scriptCandidates(
      currentDirectory: productsDirectory,
      sourceFile: URL(fileURLWithPath: #filePath),
      fileManager: .default
    )

    #expect(
      candidates.map(\.path).contains(
        "/tmp/DerivedData/CounterApp-abc/SourcePackages/checkouts/JavaScriptKit/Plugins/PackageToJS/Templates/runtime.mjs"
      ))
  }

  @Test
  func javaScriptKitRuntimeScriptLoadsFromAvailablePackageCheckout() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("RuntimeCheckout-" + UUID().uuidString)
    let script = root.appendingPathComponent(".build/checkouts/JavaScriptKit/Plugins/PackageToJS/Templates/runtime.mjs")
    try FileManager.default.createDirectory(at: script.deletingLastPathComponent(), withIntermediateDirectories: true)
    defer {
      do { try FileManager.default.removeItem(at: root) }
      catch { Issue.record("Runtime checkout cleanup failed: \(error)") }
    }
    try "export class SwiftRuntime {}".write(to: script, atomically: true, encoding: .utf8)
    let source = try SwiftWebJavaScriptKitRuntimeScript.load(packageDirectory: root)

    #expect(source.contains("SwiftRuntime"))
    #expect(!source.contains("JavaScriptKit supports only WASI reactor ABI"))
  }

  @Test
  func devHotReloadInjectsReloadWaitScriptAndTokenHeaderWhenEnabled() {
    let html = SwiftWebDevHotReload.inject(
      into: "<html><body><main>Counter</main></body></html>",
      isEnabled: true,
      token: "reload-token"
    )
    let headers = SwiftWebDevHotReload.headers(
      isEnabled: true,
      token: "reload-token"
    )
    let clientScript = SwiftWebDevHotReload.clientScript()

    #expect(html.contains("<main>Counter</main><script>"))
    #expect(html.contains("token: \"reload-token\""))
    #expect(html.contains("reloadPath: \"/__swiftweb/dev/reload\""))
    #expect(html.contains("eventsPath: \"/__swiftweb/dev/events\""))
    #expect(html.contains("src=\"/__swiftweb/dev/client.js?v="))
    #expect(!html.contains("fetch(swiftWebDevReloadURL.href"))
    #expect(!html.contains("devStatus"))
    #expect(clientScript.contains("fetch(swiftWebDevReloadURL.href"))
    #expect(clientScript.contains("__swiftWebDevReload"))
    #expect(clientScript.contains("closed: false"))
    #expect(clientScript.contains(#"window.addEventListener("pagehide", swiftWebHandlePageHide)"#))
    #expect(clientScript.contains(#"window.removeEventListener("pagehide", swiftWebHandlePageHide)"#))
    #expect(clientScript.contains("if (!event.persisted)"))
    #expect(clientScript.contains("devStatus"))
    #expect(clientScript.contains("clientBuildStarted"))
    #expect(clientScript.contains("lastErrorEvent"))
    #expect(clientScript.contains("lastServerRebuildErrorEvent"))
    #expect(clientScript.contains(#""swiftWebError""#))
    #expect(clientScript.contains("wasmStatus"))
    #expect(clientScript.contains("SwiftWeb dev session changed"))
    #expect(clientScript.contains("if (!swiftWebStartEventStream() && !swiftWebStartFetchEventStream())"))
    #expect(clientScript.contains("source.readyState === EventSource.CONNECTING"))
    #expect(clientScript.contains("didProbeClosedSource = true"))
    #expect(!clientScript.contains("}, 1200)"))
    #expect(clientScript.contains("SwiftWeb HMR stream failed"))
    #expect(clientScript.contains("SwiftWeb HMR event failed"))
    #expect(clientScript.contains("Client WASM failed"))
    #expect(clientScript.contains("phase === \"error\" || phase === \"failed\""))
    #expect(!clientScript.contains("reload-token"))
    #expect(!clientScript.contains("setInterval"))
    #expect(headers[SwiftWebDevHotReload.reloadTokenHeaderName] == "reload-token")
    #expect(headers[.cacheControl] == "no-cache")
    #expect(SwiftWebDevHotReload.clientScriptHeaders()[.cacheControl] == "public, max-age=31536000, immutable")
  }
}
