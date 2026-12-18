import Foundation

public enum SwiftWebWasmRuntimeProfile: String, Sendable, Equatable {
    case standard
    case embedded

    public static func defaultValue(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> SwiftWebWasmRuntimeProfile {
        _ = environment
        return .standard
    }

    public var defaultSwiftSDKName: String {
        switch self {
        case .standard:
            SwiftWebWasmToolchain.defaultSwiftSDKName
        case .embedded:
            SwiftWebWasmToolchain.defaultEmbeddedSwiftSDKName
        }
    }

    public func supports(swiftSDKName: String) -> Bool {
        if swiftSDKName == defaultSwiftSDKName { return true }
        guard let match = swiftSDKName.wholeMatch(
            of: /swift-6\.4\.(?:0|[1-9][0-9]*)-RELEASE_wasm(-embedded)?/
        ) else { return false }
        return (match.1 != nil) == (self == .embedded)
    }
}
