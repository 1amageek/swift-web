import Foundation
import SwiftWebBrowserRuntime

struct BrowserAssetsCommand {
    let packageDirectory: URL
    let outputDirectory: URL

    static func parse(_ parser: ArgumentParser) throws -> BrowserAssetsCommand {
        var parser = parser
        var package = FileManager.default.currentDirectoryPath
        var output: String?
        while let option = parser.next() {
            switch option {
            case "--package-path": package = try parser.requireValue(after: option)
            case "--output": output = try parser.requireValue(after: option)
            default: throw CLIError(message: "unknown browser-assets option: \(option)", exitCode: 64)
            }
        }
        guard let output else { throw CLIError(message: "browser-assets requires --output", exitCode: 64) }
        return BrowserAssetsCommand(packageDirectory: URL(fileURLWithPath: package, isDirectory: true),
            outputDirectory: URL(fileURLWithPath: output, isDirectory: true))
    }

    func run() throws {
        let host = SwiftWebWasmRuntimeHostScript.source
        let runtime = try SwiftWebJavaScriptKitRuntimeScript.load(
            packageDirectory: packageDirectory,
            allowFrameworkCheckout: false
        )
        let directory = outputDirectory.appendingPathComponent("__swiftweb/wasm", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try host.write(to: directory.appendingPathComponent("runtime-host.js"), atomically: true, encoding: .utf8)
        try runtime.write(to: directory.appendingPathComponent("javascript-kit-runtime.js"), atomically: true, encoding: .utf8)
        print("Exported browser runtime assets to \(directory.path)")
    }
}
