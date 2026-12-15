import SwiftHTML
import SwiftWebHost

public enum SwiftWebClientRuntime: Sendable, Equatable {
    case disabled
    case wasm(SwiftWebWasmClientRuntime)

    package var capturesClientHandlerClosures: Bool {
        false
    }

    package var emitsBrowserHydrationMarkers: Bool {
        switch self {
        case .disabled:
            false
        case .wasm:
            true
        }
    }
}

public enum SwiftWebWasmMetricsMode: String, Sendable, Equatable {
    case disabled
    case summary
    case detailed
}

public struct SwiftWebWasmClientRuntime: Sendable, Equatable {
    public let runtimeBundleID: ClientBundleID
    public let manifestPath: String
    public let runtimeAssetPath: String
    /// SHA-256 of decoded module bytes, keyed by physical asset path.
    public let assetDigests: [String: String]?
    public let additionalBundles: [SwiftWebWasmClientBundle]
    public let hostScriptPath: String
    public let javaScriptKitRuntimePath: String
    public let importNamespace: String
    public let metricsMode: SwiftWebWasmMetricsMode

    public init(
        runtimeBundleID: ClientBundleID = ClientBundleID("runtime"),
        manifestPath: String,
        runtimeAssetPath: String,
        assetDigests: [String: String]? = nil,
        additionalBundles: [SwiftWebWasmClientBundle] = [],
        hostScriptPath: String = SwiftWebWasmRuntimeRoutes.versionedHostScriptPath,
        javaScriptKitRuntimePath: String = SwiftWebWasmRuntimeRoutes.versionedJavaScriptKitRuntimePath,
        importNamespace: String = "swiftweb",
        metricsMode: SwiftWebWasmMetricsMode = .summary
    ) {
        self.runtimeBundleID = runtimeBundleID
        self.manifestPath = manifestPath
        self.runtimeAssetPath = runtimeAssetPath
        self.assetDigests = assetDigests
        self.additionalBundles = additionalBundles
        self.hostScriptPath = hostScriptPath
        self.javaScriptKitRuntimePath = javaScriptKitRuntimePath
        self.importNamespace = importNamespace
        self.metricsMode = metricsMode
    }
}

public struct SwiftWebWasmClientBundle: Sendable, Equatable {
    public let id: ClientBundleID
    public let componentTypeNames: [String]
    public let assetPath: String

    public var componentTypeName: String {
        componentTypeNames.first ?? ""
    }

    public init(
        id: ClientBundleID,
        componentTypeName: String,
        assetPath: String
    ) {
        self.init(
            id: id,
            componentTypeNames: [componentTypeName],
            assetPath: assetPath
        )
    }

    public init(
        id: ClientBundleID,
        componentTypeNames: [String],
        assetPath: String
    ) {
        self.id = id
        self.componentTypeNames = componentTypeNames.sorted()
        self.assetPath = assetPath
    }
}

#if !hasFeature(Embedded)
extension SwiftWebWasmClientRuntime: Codable {}
#endif

#if !hasFeature(Embedded)
extension SwiftWebWasmClientBundle: Codable {}
#endif

#if !hasFeature(Embedded)
extension SwiftWebWasmMetricsMode: Codable {}
#endif
