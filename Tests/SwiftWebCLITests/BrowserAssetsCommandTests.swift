import Foundation
import XCTest
@testable import SwiftWebCLI

final class BrowserAssetsCommandTests: XCTestCase {
    func testExportsSelectedSourcesAndFailsBeforeWritingMissingRuntime() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { do { try FileManager.default.removeItem(at: root) } catch { XCTFail("\(error)") } }
        let package = root.appendingPathComponent("application")
        let output = root.appendingPathComponent("public")
        let command = try BrowserAssetsCommand.parse(ArgumentParser(arguments: ["--package-path", package.path, "--output", output.path]))
        XCTAssertThrowsError(try command.run())
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
        let source = package.appendingPathComponent(".build/checkouts/JavaScriptKit/Plugins/PackageToJS/Templates")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try "export const selectedRuntime = true;".write(to: source.appendingPathComponent("runtime.mjs"), atomically: true, encoding: .utf8)
        try command.run()
        XCTAssertEqual(try String(contentsOf: output.appendingPathComponent("__swiftweb/wasm/javascript-kit-runtime.js"), encoding: .utf8), "export const selectedRuntime = true;")
        XCTAssertTrue(try String(contentsOf: output.appendingPathComponent("__swiftweb/wasm/runtime-host.js"), encoding: .utf8).contains("class SwiftWebWasmRuntime"))
        XCTAssertThrowsError(try BrowserAssetsCommand.parse(ArgumentParser(arguments: [])))
        XCTAssertThrowsError(try BrowserAssetsCommand.parse(ArgumentParser(arguments: ["--unexpected"])))
    }
}
