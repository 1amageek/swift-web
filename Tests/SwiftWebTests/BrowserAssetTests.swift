import Foundation
import HTTPTypes
import SwiftHTML
@testable import SwiftWebBrowserRuntime
import Testing

struct BrowserAssetTests {
    @Test func validatesRepresentationBytesAcrossReplacements() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let cache = SwiftWebWasmRuntimeRoutes.AssetValidators()
        let time = Date(timeIntervalSince1970: 12345)
        func write(_ byte: UInt8) throws {
            try Data([0, 97, 115, 109, byte]).write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.modificationDate: time], ofItemAtPath: file.path)
        }
        try write(1)
        let first = try cache.response(fileURL: file, encoding: nil, condition: nil)
        let tag = try #require(first.headers[.eTag])
        #expect(try cache.response(fileURL: file, encoding: nil, condition: tag).status == .notModified)
        try write(2)
        let updated = try cache.response(fileURL: file, encoding: nil, condition: tag)
        #expect(updated.status == .ok)
        #expect(updated.headers[.eTag] != tag)
        try write(1)
        #expect(try cache.response(fileURL: file, encoding: nil, condition: tag).status == .notModified)
        #expect(try cache.response(fileURL: file, encoding: "gzip", condition: tag).status == .ok)
        try FileManager.default.removeItem(at: file)
        #expect(throws: (any Error).self) {
            try cache.response(fileURL: file, encoding: nil, condition: tag)
        }
    }
}
