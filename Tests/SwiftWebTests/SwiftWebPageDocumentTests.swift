import Foundation
import ActorSystemCore
import SwiftHTML
import SwiftWebStyle
import SwiftWebUI
import Testing
import SwiftWeb
@testable import SwiftWebCore

private struct PageDocumentRuntimeClientComponent: ClientComponent {
    @State private var value = 0

    var content: some Component {
        button(.type(ButtonType.button), .onClick {
            value += 1
        }) {
            "Client \(value)"
        }
    }
}

private struct PageDocumentRuntimeStaticPage: Component {
    var content: some Component {
        main {
            h1 { "Static heading" }
            div {
                PageDocumentRuntimeClientComponent()
            }
            footer { "Static footer" }
        }
    }
}

private struct PublishedPageContent: Component {
    var content: some Component {
        let _ = DocumentStyle.current?.usePublishedResources(DocumentResources(
            themeID: "liquid-glass", stylesheetPath: "/root.css", stylesheetIntegrity: "sha256-test",
            scriptPath: "/root.js", scriptIntegrity: "sha256-code"))
        VStack { Text("Styled") }
        PageDocumentRuntimeClientComponent()
    }
}

@Suite
struct SwiftWebPageDocumentTests {
    @Test
    func publishedResourcesAreScopedToOneDocument() async throws {
        try await withRuntime { runtime in
            runtime.swiftWebClientRuntime = .wasm(SwiftWebWasmClientRuntime(
                manifestPath: "/assets/client.json", runtimeAssetPath: "/assets/client.wasm"))
            let response = try await PageDocument(title: "Published") {
                PublishedPageContent()
            }.encodeResponse(for: Request(runtime: runtime))
            let html = try #require(response.body.string)
            #expect(html.contains("href=\"/root.css\" integrity=\"sha256-test\""))
            #expect(html.contains("src=\"/root.js\" integrity=\"sha256-code\""))
            #expect(!html.contains("window.__swuiGlass"))
            #expect(html.contains("\"rows\":[["))
            let timing = try #require(response.headers[HTTPField.Name("Server-Timing")!])
            for phase in ["graph", "head", "projection", "serialization"] {
                #expect(timing.contains(phase + ";dur="))
            }
            let next = try await PageDocument(title: "Inline") {
                VStack { Text("Styled") }
            }.encodeResponse(for: Request(runtime: runtime))
            let second = try #require(next.body.string)
            #expect(!second.contains("/root.css"))
            #expect(second.contains("window.__swuiGlass"))
        }
    }

    @Test
    func headAssetsLeaveLiteralBodyMarkersUntouched() async throws {
        try await withRuntime { runtime in
            let text = "<!--swui-atomic--><b>🇯🇵🌿</b><!--swui-base-->"
            let response = try await PageDocument(title: "🧭") {
                VStack { Text("Styled") }
                rawHTML(text)
            }.encodeResponse(for: Request(runtime: runtime))
            let html = try #require(response.body.string)
            #expect(html.contains(text))
            #expect(html.components(separatedBy: "id=\"swui-base\"").count == 2)
            #expect(html.contains("<title>🧭</title>"))
        }
    }

    @Test
    func pageResponseAppliesDocumentStyleRootToBody() async throws {
        try await withRuntime { runtime in
            let request = Request(runtime: runtime)
            let response = try await PageDocument(title: "Styled") {
                VStack { Text("Styled") }
                    .preferredColorScheme(.dark)
            }
            .encodeResponse(for: request)
            let rendered = try #require(response.body.string)

            #expect(rendered.contains("<body class=\"swui-root\""))
            #expect(rendered.contains("data-color-scheme=\"dark\""))
            #expect(rendered.contains("data-theme=\""))
            #expect(rendered.contains("<style id=\"swui-base\">"))
            #expect(rendered.contains(".swui-root"))
            #expect(rendered.contains("<script id=\"swui-glass-refraction\""))
        }
    }

    @Test
    func pageResponseWithoutSchemeFollowsUserAgent() async throws {
        try await withRuntime { runtime in
            let request = Request(runtime: runtime)
            let response = try await PageDocument(title: "Styled") {
                Text("Styled")
            }
            .encodeResponse(for: request)
            let rendered = try #require(response.body.string)

            #expect(rendered.contains("<body class=\"swui-root\" data-theme=\""))
            #expect(!rendered.contains("<body class=\"swui-root\" data-color-scheme"))
        }
    }

    @Test
    func rawHTMLPageResponseSkipsDocumentStyleRoot() async throws {
        try await withRuntime { runtime in
            let request = Request(runtime: runtime)
            let response = try await PageDocument(title: "Plain") {
                main { h1 { "Plain" } }
            }
            .encodeResponse(for: request)
            let rendered = try #require(response.body.string)

            #expect(!rendered.contains("swui-root"))
            #expect(!rendered.contains("<script id=\"swui-glass-refraction\""))
        }
    }

    @Test
    func staticAndLoadedPagesResolveDocuments() async throws {
        let staticHTML = try await StaticDocumentPage().resolveDocument().render()
        let loadedHTML = try await LoadedDocumentPage().resolveDocument().render()
        let macroLoadedHTML = try await MacroLoadedDocumentPage().resolveDocument().render()

        #expect(staticHTML.contains("<title>Static</title>"))
        #expect(loadedHTML.contains("<title>Loaded</title>"))
        #expect(loadedHTML.contains("<main>Database value</main>"))
        #expect(macroLoadedHTML.contains("<main>Macro database value</main>"))
    }

    @Test
    func rendersDocumentShellFromPageMetadata() {
        let rendered = PageDocument(
            metadata: PageMetadata(
                title: "Counter",
                description: "Client and server counters.",
                language: "en"
            )
        ) {
            main {
                h1 { "Counter" }
            }
        }
        .render()

        #expect(rendered.contains("<!doctype html><html lang=\"en\">"))
        #expect(rendered.contains("<title>Counter</title>"))
        #expect(rendered.contains("<meta name=\"description\" content=\"Client and server counters.\">"))
        #expect(rendered.contains("<!--swui-atomic-->"))
        #expect(rendered.contains("<body><main><h1>Counter</h1></main></body>"))
    }

    @Test
    func omitsFaviconLinkWhenNoFaviconIsProvided() {
        let rendered = PageDocument(title: "Without favicon") {
            main { "Calendar" }
        }
        .render()

        #expect(!rendered.contains("<link rel=\"icon\""))
    }

    @Test
    func rendersEscapedFaviconAndPreservesMetadataFromMetadataInitializer() {
        let favicon = "/icons/calendar?label=\"<mark>\"&kind='brand'"
        let rendered = PageDocument(
            metadata: PageMetadata(
                title: "Summer & Fireworks",
                description: "Events across <Japan>.",
                language: "ja",
                bodyClass: "calendar-shell",
                favicon: favicon,
                openGraph: OpenGraphMetadata(
                    type: "website",
                    url: "https://example.com/ja",
                    siteName: "Japan Calendar",
                    locale: "ja_JP",
                    image: OpenGraphImage(
                        url: "https://example.com/assets/calendar.jpg",
                        alt: "Seasonal events in Japan"
                    )
                )
            )
        ) {
            main { "Calendar" }
        }
        .render()

        #expect(rendered.components(separatedBy: "<link rel=\"icon\"").count - 1 == 1)
        #expect(rendered.contains(
            "<link rel=\"icon\" href=\"/icons/calendar?label=&quot;&lt;mark&gt;&quot;&amp;kind=&#39;brand&#39;\">"
        ))
        #expect(rendered.contains("<html lang=\"ja\" prefix=\"og: https://ogp.me/ns#\">"))
        #expect(rendered.contains("<title>Summer &amp; Fireworks</title>"))
        #expect(rendered.contains("<meta name=\"description\" content=\"Events across &lt;Japan&gt;.\">"))
        #expect(rendered.contains("<meta property=\"og:title\" content=\"Summer &amp; Fireworks\">"))
        #expect(rendered.contains("<body class=\"calendar-shell\"><main>Calendar</main></body>"))
        #expect(rendered.contains("<!--swui-head-links-->"))
        #expect(rendered.contains("<!--swui-base-->"))
        #expect(rendered.contains("<!--swui-atomic-->"))
        #expect(rendered.contains("<!--swui-head-scripts-->"))
    }

    @Test
    func convenienceInitializerEmitsOneFaviconLink() {
        let rendered = PageDocument(
            title: "Calendar",
            description: "Plan around events.",
            language: "en",
            bodyClass: "calendar-shell",
            favicon: "/favicon.ico"
        ) {
            main { "Calendar" }
        }
        .render()

        #expect(rendered.components(separatedBy: "<link rel=\"icon\"").count - 1 == 1)
        #expect(rendered.contains("<link rel=\"icon\" href=\"/favicon.ico\">"))
        #expect(rendered.contains("<title>Calendar</title>"))
        #expect(rendered.contains("<meta name=\"description\" content=\"Plan around events.\">"))
        #expect(rendered.contains("<html lang=\"en\">"))
        #expect(rendered.contains("<body class=\"calendar-shell\"><main>Calendar</main></body>"))
    }

    @Test
    func rendersOpenGraphMetadataFromCanonicalPageValues() {
        let rendered = PageDocument(
            metadata: PageMetadata(
                title: "Summer & Fireworks",
                description: "Events across <Japan>.",
                language: "en",
                openGraph: OpenGraphMetadata(
                    type: "website",
                    url: "https://example.com/en?month=2026-08",
                    siteName: "Japan Calendar",
                    locale: "en_US",
                    alternateLocales: ["ja_JP", "fr_FR"],
                    image: OpenGraphImage(
                        url: "https://example.com/assets/calendar.jpg",
                        secureURL: "https://example.com/assets/calendar.jpg",
                        mediaType: "image/jpeg",
                        width: 1_200,
                        height: 630,
                        alt: "Seasonal events in Japan"
                    )
                )
            )
        ) {
            main { "Calendar" }
        }
        .render()

        #expect(rendered.contains("<html lang=\"en\" prefix=\"og: https://ogp.me/ns#\">"))
        #expect(rendered.contains("<meta property=\"og:title\" content=\"Summer &amp; Fireworks\">"))
        #expect(rendered.contains("<meta property=\"og:type\" content=\"website\">"))
        #expect(rendered.contains("<meta property=\"og:url\" content=\"https://example.com/en?month=2026-08\">"))
        #expect(rendered.contains("<meta property=\"og:description\" content=\"Events across &lt;Japan&gt;.\">"))
        #expect(rendered.contains("<meta property=\"og:site_name\" content=\"Japan Calendar\">"))
        #expect(rendered.contains("<meta property=\"og:locale\" content=\"en_US\">"))
        #expect(rendered.contains("<meta property=\"og:locale:alternate\" content=\"ja_JP\">"))
        #expect(rendered.contains("<meta property=\"og:locale:alternate\" content=\"fr_FR\">"))
        #expect(rendered.contains("<meta property=\"og:image\" content=\"https://example.com/assets/calendar.jpg\">"))
        #expect(rendered.contains("<meta property=\"og:image:secure_url\" content=\"https://example.com/assets/calendar.jpg\">"))
        #expect(rendered.contains("<meta property=\"og:image:type\" content=\"image/jpeg\">"))
        #expect(rendered.contains("<meta property=\"og:image:width\" content=\"1200\">"))
        #expect(rendered.contains("<meta property=\"og:image:height\" content=\"630\">"))
        #expect(rendered.contains("<meta property=\"og:image:alt\" content=\"Seasonal events in Japan\">"))
    }

    @Test
    func pageResponseEmitsAtomicCSSInHeadWithoutInlineStyle() async throws {
        try await withRuntime { runtime in
            let request = Request(runtime: runtime)
            let response = try await PageDocument(title: "Atomic") {
                Spacer(minLength: 12)
            }
            .encodeResponse(for: request)
            let rendered = try #require(response.body.string)

            #expect(rendered.contains("<style id=\"swui-atomic\">.swui-"))
            #expect(rendered.contains("<div class=\"swui-spacer swui-"))
            #expect(rendered.contains("--swui-spacer-min-length: 12px"))
            #expect(!rendered.contains("style=\""))
            #expect(!rendered.contains("<!--swui-atomic-->"))
        }
    }

    @Test
    func pageResponseAtomizesTypedSwiftHTMLStyleAttributes() async throws {
        try await withRuntime { runtime in
            let request = Request(runtime: runtime)
            let response = try await PageDocument(title: "Raw Atomic") {
                div(.class("raw-element"), .style(.minWidth("14px"))) {
                    "Raw"
                }
            }
            .encodeResponse(for: request)
            let rendered = try #require(response.body.string)

            #expect(rendered.contains("<style id=\"swui-atomic\">.swui-minw-14px-"))
            #expect(rendered.contains("<div class=\"raw-element swui-minw-14px-"))
            #expect(!rendered.contains("style=\""))
        }
    }

    @Test
    func serverMarkupDoesNotStartTheBrowserBundle() async throws {
        try await withRuntime { runtime in
            runtime.swiftWebClientRuntime = .wasm(.init(
                manifestPath: "/assets/client.json", runtimeAssetPath: "/assets/client.wasm"
            ))
            let response = try await PageDocument(title: "Static") {
                main { h1 { "Static content" } }
            }.encodeResponse(for: Request(runtime: runtime))
            let html = try #require(response.body.string)
            let descriptor = try clientRuntimeDescriptor(in: html)
            #expect(html.contains("Static content"))
            #expect(!html.contains("runtime-host.js"))
            #expect(!html.contains("application/wasm"))
            #expect(descriptor.hydrationIndex == .empty)
            #expect(descriptor.wasm == nil)
            #expect(descriptor.actorBindings.isEmpty)
        }
    }

    @Test
    func wasmPageResponsePrunesServerOnlyDOMFromClientRuntimeDescriptor() async throws {
        try await withRuntime { runtime in
            runtime.swiftWebClientRuntime = .wasm(
                SwiftWebWasmClientRuntime(
                    manifestPath: "/assets/client.json",
                    runtimeAssetPath: "/assets/client.wasm"
                )
            )
            let request = Request(runtime: runtime)
            let response = try await PageDocument(title: "Runtime") {
                PageDocumentRuntimeStaticPage()
            }
            .encodeResponse(for: request)
            let rendered = try #require(response.body.string)
            let descriptor = try clientRuntimeDescriptor(in: rendered)
            let descriptorTexts = Set(descriptor.hydrationIndex.nodes.compactMap(\.text))

            #expect(rendered.contains("Static heading"))
            #expect(rendered.contains("Static footer"))
            #expect(descriptor.mode == .wasm)
            #expect(rendered.contains("runtime-host.js"))
            #expect(rendered.contains("application/wasm"))
            #expect(descriptor.hydrationIndex.components.count == 1)
            #expect(descriptor.hydrationIndex.handlers.count == 1)
            #expect(descriptor.hydrationIndex.nodes.contains { $0.text == "Client 0" })
            #expect(!descriptorTexts.contains("Static heading"))
            #expect(!descriptorTexts.contains("Static footer"))
        }
    }

    @Test
    func wasmPageResponseIncludesActorBindingsFromSceneScope() async throws {
        try await withRuntime { runtime in
            runtime.swiftWebClientRuntime = .wasm(
                SwiftWebWasmClientRuntime(
                    manifestPath: "/assets/client.json",
                    runtimeAssetPath: "/assets/client.wasm"
                )
            )
            let binding = SwiftWebActorBindingRecord(
                contractKey: "Tests.CounterServiceProtocol",
                actorID: ActorAddress(
                    type: ActorTypeID(high: 1, low: 2),
                    identity: "counter-1"
                )
            )
            let routeBinding = SwiftWebActorRouteBindingRecord(
                actorID: binding.actorID,
                route: ActorRoute(
                    transport: ActorTransportID("swiftweb.http"),
                    endpoint: ActorEndpoint("https://counter.example.test/actors")
                )
            )
            let scope = SwiftWebActorBindingScope(
                records: [binding],
                routeRecords: [routeBinding]
            )
            let request = Request(runtime: runtime)
            let response = try await SwiftWebActorRenderContext.withValue(scope) {
                try await PageDocument(title: "Runtime") {
                    PageDocumentRuntimeStaticPage()
                }
                .encodeResponse(for: request)
            }
            let rendered = try #require(response.body.string)
            let descriptor = try clientRuntimeDescriptor(in: rendered)

            #expect(descriptor.actorBindings == [binding])
            #expect(descriptor.actorRouteBindings == [routeBinding])
        }
    }

    @Test
    func headAssetsEmitBaseBeforeAtomicCSS() {
        let registry = StyleRegistry()
        registry.registerStylesheet(".swui-base-layer { color: var(--swui-text); }")
        _ = registry.register(.minWidth("12px"))

        let rendered = SwiftWebHeadAssets.assets(from: registry, nonce: nil)

        #expect(containsInOrder(
            rendered,
            [
                "<style id=\"swui-base\">",
                ".swui-base-layer",
                "<style id=\"swui-atomic\">",
                ".swui-minw-12px-",
            ]
        ))
    }

    private func withRuntime(
        _ body: (TestWebRuntime) async throws -> Void
    ) async throws {
        try await body(TestWebRuntime())
    }

    private func containsInOrder(_ haystack: String, _ needles: [String]) -> Bool {
        var searchStart = haystack.startIndex
        for needle in needles {
            guard let range = haystack[searchStart...].range(of: needle) else {
                return false
            }
            searchStart = range.upperBound
        }
        return true
    }

    private func clientRuntimeDescriptor(in html: String) throws -> SwiftWebClientRuntimeDescriptor {
        let marker = "<script type=\"application/json\" id=\"client-runtime\">"
        let start = try #require(html.range(of: marker))
        let remainder = html[start.upperBound...]
        let end = try #require(remainder.range(of: "</script>"))
        let json = String(remainder[..<end.lowerBound])
        let data = Data(json.utf8)
        return try JSONDecoder().decode(SwiftWebClientRuntimeDescriptor.self, from: data)
    }
}

private struct StaticDocumentPage: StaticPage {
    var document: some HTMLDocument {
        PageDocument(title: "Static") {
            main { "Static value" }
        }
    }
}

private struct LoadedDocumentPage: LoadedPage {
    func load() async throws -> String {
        "Database value"
    }

    func document(_ model: String) -> some HTMLDocument {
        PageDocument(title: "Loaded") {
            main { model }
        }
    }
}

@Page("/macro-loaded-document")
private struct MacroLoadedDocumentPage {
    func load() async throws -> String {
        "Macro database value"
    }

    func document(_ model: String) -> some HTMLDocument {
        PageDocument(title: "Macro Loaded") {
            main { model }
        }
    }
}
