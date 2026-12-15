import Foundation

enum BrowserArtifactError: Error {
    case missingModule
    case invalidHeader
    case bundledUnicodeArchive
    case compressionFailed
    case transferBudgetExceeded(Int)
}

func checkBrowserArtifact() throws {
    guard CommandLine.arguments.count == 2 else { throw BrowserArtifactError.missingModule }
    let path = CommandLine.arguments[1]
    let module = try Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe)
    guard module.starts(with: [0, 97, 115, 109, 1, 0, 0, 0]) else { throw BrowserArtifactError.invalidHeader }
    guard module.range(of: Data("CmnD".utf8)) == nil else { throw BrowserArtifactError.bundledUnicodeArchive }

    let compressor = Process()
    let output = Pipe()
    compressor.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    compressor.arguments = ["gzip", "-9nc", "--", path]
    compressor.standardOutput = output
    try compressor.run()
    let size = try output.fileHandleForReading.readToEnd()?.count ?? 0
    compressor.waitUntilExit()
    guard compressor.terminationStatus == 0, size > 0 else { throw BrowserArtifactError.compressionFailed }
    guard size < 8 * 1024 * 1024 else { throw BrowserArtifactError.transferBudgetExceeded(size) }
    print("Browser module: \(module.count) decoded bytes, \(size) gzip bytes")
}

do {
    try checkBrowserArtifact()
} catch {
    FileHandle.standardError.write(Data("Browser artifact rejected: \(error)\n".utf8))
    exit(1)
}
