import Foundation

public enum SwiftWebPinnedToolchain {
    public static let snapshotTag =
        "swift-6.4.x-DEVELOPMENT-SNAPSHOT-2026-08-14-a"
    public static let compilerCommit = "424cae54c1a10da"

    public static func validate(swiftExecutableURL: URL) throws {
        let version = try versionOutput(from: swiftExecutableURL)
        try validate(version: version, executable: swiftExecutableURL)
    }

    public static func validate(
        swiftExecutableURL: URL,
        matchingSDKName sdkName: String
    ) throws {
        let version = try versionOutput(from: swiftExecutableURL)
        try validate(version: version, executable: swiftExecutableURL)

        let expectedSDK = standardSDKName(for: version)
        guard sdkName == expectedSDK || sdkName == expectedSDK + "-embedded" else {
            throw SwiftWebWasmBuildError.swiftToolchainSDKMismatch(
                executable: swiftExecutableURL,
                sdkName: sdkName,
                actualVersion: version
            )
        }
    }

    private static func versionOutput(from swiftExecutableURL: URL) throws -> String {
        let process = Process()
        let output = Pipe()
        process.executableURL = swiftExecutableURL
        process.arguments = ["--version"]
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let version = String(decoding: data, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard process.terminationStatus == 0 else {
            throw SwiftWebWasmBuildError.swiftToolchainVersionProbeFailed(
                executable: swiftExecutableURL,
                status: process.terminationStatus,
                output: version
            )
        }
        return version
    }

    private static func validate(version: String, executable: URL) throws {
        let usesPinnedSnapshot = version.contains(compilerCommit)
        let usesSwift64Release = Self.releaseVersion(version) != nil
        guard usesPinnedSnapshot || usesSwift64Release else {
            throw SwiftWebWasmBuildError.swiftToolchainMismatch(
                executable: executable,
                expectedSnapshot: "Swift 6.4.x release or \(snapshotTag)",
                expectedCompilerCommit: "Official Swift 6.4.x or \(compilerCommit)",
                actualVersion: version
            )
        }
    }

    private static func standardSDKName(for version: String) -> String {
        releaseVersion(version).map { "swift-\($0)-RELEASE_wasm" } ?? "\(snapshotTag)_wasm"
    }

    package static func sdkName(
        for profile: SwiftWebWasmRuntimeProfile,
        host: URL,
        override: String?
    ) throws -> String {
        let version = try versionOutput(from: host)
        try validate(version: version, executable: host)
        let expected = standardSDKName(for: version) + (profile == .embedded ? "-embedded" : "")
        if let override, override != expected {
            throw SwiftWebWasmBuildError.swiftToolchainSDKMismatch(
                executable: host, sdkName: override, actualVersion: version
            )
        }
        return expected
    }

    private static func releaseVersion(_ version: String) -> String? {
        guard let match = version.firstMatch(of: /Swift version (6\.4(?:\.(?:0|[1-9][0-9]*))?) \(([^)]+)\)/) else {
            return nil
        }
        let reported = String(match.1)
        let release = reported == "6.4" ? "6.4.0" : reported
        let build = match.2
        if build == "swift-\(reported)-RELEASE" || build == "swift-\(release)-RELEASE" {
            return release
        }
        guard build.hasPrefix("swiftlang-\(release)."),
              build.wholeMatch(of: /swiftlang-[0-9]+(?:\.[0-9]+)+ clang-[0-9]+(?:\.[0-9]+)+/) != nil
        else { return nil }
        return release
    }
}
