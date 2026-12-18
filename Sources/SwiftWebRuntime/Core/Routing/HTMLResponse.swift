import SwiftWebBrowserRuntime
import SwiftWebActors
import SwiftHTML
import SwiftWebStyle

extension HTMLDocument {
    public func encodeResponse(for request: Request) async throws -> Response {
        try await encodeResponse(for: request, delivery: .automatic, key: nil)
    }

    public func encodeResponse(for request: Request, delivery: PageDelivery,
                               key: PageDeliveryKey?) async throws -> Response {
        let stateStore = StateStore()
        let baseOptions = SwiftWebRenderOptions.current
        let runtime = request.swiftWebClientRuntime
        let securityContext = request.securityContext
        let developmentHooks = await SwiftWebDevelopmentSupport.shared.currentHooks()

        let manifest = componentResources
        let edgeDeployment = request.headers[HTTPField.Name("X-SwiftWeb-Resources")!]
        let options = baseOptions
            .withResources(manifest, edgeDeployment: edgeDeployment)
            .withClientHandlerClosures(runtime.capturesClientHandlerClosures)
            .withBrowserHydrationMarkers(runtime.emitsBrowserHydrationMarkers)
        let styleRegistry = StyleRegistry()
        let documentStyle = DocumentStyle()
        let started = DocumentRenderTiming.now()
        let artifact = StyleRegistry.withCurrent(styleRegistry) {
            DocumentStyle.withCurrent(documentStyle) {
                renderArtifact(
                    environment: .swiftWebCurrent,
                    stateStore: stateStore,
                    options: options
                )
            }
        }
        let rendered = DocumentRenderTiming.now()
        SwiftWebDiagnostics.emit(artifact.diagnostics)
        if artifact.diagnostics.contains(where: { $0.code == .invalidPlacement || $0.code == .invalidBodyCount }) {
            throw Abort(.internalServerError, reason: "Invalid document layout or renderer placement")
        }
        var headers = developmentHooks.htmlHeaders()
        if let edgeDeployment {
            let name = HTTPField.Name("X-SwiftWeb-Delivery")!
            if artifact.sharing == .prohibited || artifact.hasErrors ||
                (artifact.sharing == .requiresVersion && delivery != .versioned) {
                headers[name] = "deny"
            } else if delivery != .automatic {
                headers[name] = edgeDeployment == manifest?.deployment ? (key?.receipt(for: delivery) ?? "deny") : "deny"
            }
        }
        let nonce = securityContext?.cspNonce
        let documentHTML = SwiftWebHeadAssets.applyDocumentStyle(
            to: artifact.html,
            registry: styleRegistry,
            document: documentStyle
        )
        let resources = documentStyle.publishedResources
        let bootstrap = documentStyle.bootstrapRequired && resources?.themeID == DocumentStyleBootstrap.installed?.themeID
        let renderedHTML = SwiftWebHeadAssets.expandingMarkers(in: documentHTML, registry: styleRegistry, nonce: nonce,
            resources: bootstrap ? resources : nil)
        let assembled = DocumentRenderTiming.now()

        switch runtime {
        case .disabled:
            let html = developmentHooks.injectHTML(renderedHTML, nonce)
            return Response(
                headers: headers,
                body: .init(string: html)
            )
        case .wasm(let wasmRuntime):
            // Keep an empty descriptor for navigation from a running client.
            // A direct visit to a server-only document needs no browser runtime.
            let hasClients = !artifact.hydration.components.isEmpty
            let projection = BrowserHydrationIndexExporter().clientSubtrees(in: artifact)
            let clientHydrationIndex = projection.index
            #if hasFeature(Embedded)
            guard !clientHydrationIndex.components.contains(where: { $0.typeName == "EmbeddedType" }) else {
                throw EmbeddedProfileError.clientComponentIdentityUnavailable
            }
            guard !artifact.hydration.components.flatMap({ $0.stateSlots }).contains(where: { $0.valueType == "EmbeddedType" }) else {
                throw EmbeddedProfileError.clientStateIdentityUnavailable
            }
            guard !artifact.diagnostics.contains(where: { $0.code == .clientEnvironmentSnapshotEncodingFailed }) else {
                throw EmbeddedProfileError.clientEnvironmentSnapshotUnavailable
            }
            #endif
            let manifest = SwiftWebWasmClientManifestBuilder.manifest(
                from: artifact,
                runtime: wasmRuntime
            )
            let descriptor = SwiftWebClientRuntimeDescriptor(
                mode: .wasm,
                hydrationIndex: clientHydrationIndex,
                documentNodeIDUpperBound: hasClients ? projection.documentNodeIDUpperBound : nil,
                manifest: manifest,
                wasm: hasClients ? wasmRuntime : nil,
                security: request.clientSecurityDescriptor,
                actorBindings: hasClients ? SwiftWebActorRenderContext.currentScope.records : [],
                actorRouteBindings: hasClients ? SwiftWebActorRenderContext.currentScope.routeRecords : []
            )
            let annotatedHTML = developmentHooks.annotateClientRuntimeHTML(
                renderedHTML,
                manifest,
                clientHydrationIndex
            )
            let projected = DocumentRenderTiming.now()
            let runtimeHTML = try SwiftWebClientRuntimeHTMLInjector().inject(
                into: annotatedHTML,
                descriptor: descriptor,
                nonce: nonce,
                compact: resources != nil && hasClients
            )
            let html = developmentHooks.injectHTML(runtimeHTML, nonce)
            if resources != nil, let phases = DocumentRenderTiming.header([started, rendered, assembled, projected, DocumentRenderTiming.now()]) {
                headers[HTTPField.Name("Server-Timing")!] = phases
            }
            return Response(
                headers: headers,
                body: .init(string: html)
            )
        }
    }
}

/// Full-toolchain features a page can request that the Embedded profile
/// cannot provide. Surfaced as an error so the failure is explicit instead
/// of a silently degraded page.
public enum EmbeddedProfileError: Error {
    @available(*, deprecated, message: "Named client components with explicit snapshots support Embedded SSR injection")
    case clientRuntimeInjectionUnavailable
    case clientComponentIdentityUnavailable
    case clientStateIdentityUnavailable
    case clientEnvironmentSnapshotUnavailable
}
