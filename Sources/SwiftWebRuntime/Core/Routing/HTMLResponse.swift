import SwiftWebBrowserRuntime
import SwiftWebActors
import SwiftHTML
import SwiftWebStyle

extension HTMLDocument {
    public func encodeResponse(for request: Request) async throws -> Response {
        let stateStore = StateStore()
        let baseOptions = SwiftWebRenderOptions.current
        let runtime = request.swiftWebClientRuntime
        let securityContext = request.securityContext
        let developmentHooks = await SwiftWebDevelopmentSupport.shared.currentHooks()

        let options = baseOptions
            .withClientHandlerClosures(runtime.capturesClientHandlerClosures)
            .withBrowserHydrationMarkers(runtime.emitsBrowserHydrationMarkers)
        let styleRegistry = StyleRegistry()
        let documentStyle = DocumentStyle()
        let artifact = StyleRegistry.withCurrent(styleRegistry) {
            DocumentStyle.withCurrent(documentStyle) {
                renderArtifact(
                    environment: .swiftWebCurrent,
                    stateStore: stateStore,
                    options: options
                )
            }
        }
        SwiftWebDiagnostics.emit(artifact.diagnostics)
        let nonce = securityContext?.cspNonce
        let documentHTML = SwiftWebHeadAssets.applyDocumentStyle(
            to: artifact.html,
            registry: styleRegistry,
            document: documentStyle
        )
        let renderedHTML = documentHTML
            .replacingOccurrences(of: "<!--swui-head-links-->", with: SwiftWebHeadAssets.headLinks(from: styleRegistry))
            .replacingOccurrences(of: "<!--swui-base-->", with: SwiftWebHeadAssets.baseStyle(from: styleRegistry, nonce: nonce))
            .replacingOccurrences(of: "<!--swui-atomic-->", with: SwiftWebHeadAssets.atomicStyle(from: styleRegistry, nonce: nonce))
            .replacingOccurrences(of: "<!--swui-head-scripts-->", with: SwiftWebHeadAssets.scripts(from: styleRegistry, nonce: nonce))

        switch runtime {
        case .disabled:
            let html = developmentHooks.injectHTML(renderedHTML, nonce)
            return Response(
                headers: developmentHooks.htmlHeaders(),
                body: .init(string: html)
            )
        case .wasm(let wasmRuntime):
            // Keep an empty descriptor for navigation from a running client.
            // A direct visit to a server-only document needs no browser runtime.
            let hasClients = !artifact.hydration.components.isEmpty
            let fullHydrationIndex: BrowserHydrationIndex = hasClients
                ? BrowserHydrationIndexExporter().export(artifact)
                : .empty
            #if hasFeature(Embedded)
            guard !fullHydrationIndex.components.contains(where: { $0.typeName == "EmbeddedType" }) else {
                throw EmbeddedProfileError.clientComponentIdentityUnavailable
            }
            guard !artifact.hydration.components.flatMap({ $0.stateSlots }).contains(where: { $0.valueType == "EmbeddedType" }) else {
                throw EmbeddedProfileError.clientStateIdentityUnavailable
            }
            guard !artifact.diagnostics.contains(where: { $0.code == .clientEnvironmentSnapshotEncodingFailed }) else {
                throw EmbeddedProfileError.clientEnvironmentSnapshotUnavailable
            }
            #endif
            let clientHydrationIndex = SwiftWebClientHydrationIndexPruner.prune(fullHydrationIndex)
            let manifest = SwiftWebWasmClientManifestBuilder.manifest(
                from: artifact,
                runtime: wasmRuntime
            )
            let descriptor = SwiftWebClientRuntimeDescriptor(
                mode: .wasm,
                hydrationIndex: clientHydrationIndex,
                documentNodeIDUpperBound: fullHydrationIndex.nodes.lazy.map { $0.id.rawValue }.max(),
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
            let runtimeHTML = try SwiftWebClientRuntimeHTMLInjector().inject(
                into: annotatedHTML,
                descriptor: descriptor,
                nonce: nonce
            )
            let html = developmentHooks.injectHTML(runtimeHTML, nonce)
            return Response(
                headers: developmentHooks.htmlHeaders(),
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
