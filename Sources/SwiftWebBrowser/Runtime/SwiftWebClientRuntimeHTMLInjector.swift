#if canImport(FoundationEssentials)
import FoundationEssentials
#elseif canImport(Foundation)
import Foundation
#endif
import SwiftHTML

package struct SwiftWebClientRuntimeHTMLInjector {
    package static let descriptorElementID = "client-runtime"

    #if !hasFeature(Embedded)
    private let encoder: JSONEncoder

    package init(encoder: JSONEncoder = JSONEncoder()) {
        self.encoder = encoder
    }
    #else
    package init() {}
    #endif

    package func inject(
        into html: String,
        descriptor: SwiftWebClientRuntimeDescriptor,
        nonce: String? = nil,
        compact: Bool = false
    ) throws -> String {
        var output = html
        let waitsForInteraction = descriptor.manifest.map { manifest in
            manifest.bundles.count == 1 && !manifest.components.isEmpty &&
                manifest.components.allSatisfy { $0.loadPolicy == .interaction }
        } ?? false
        if let wasm = descriptor.wasm, !waitsForInteraction {
            output = injectHeadMarkup(
                wasmPreloadMarkup(for: wasm, hasInlineManifest: descriptor.manifest != nil),
                into: output
            )
        }
        output = try injectBodyMarkup(bodyMarkup(for: descriptor, nonce: nonce, compact: compact), into: output)
        return output
    }

    private func bodyMarkup(for descriptor: SwiftWebClientRuntimeDescriptor, nonce: String?, compact: Bool) throws -> String {
        let descriptorJSON = try compact ? ClientRuntimeDescriptorEncoding.encode(descriptor, compact: true) : descriptorJSON(for: descriptor)
        let nonceAttribute = nonce.map { " nonce=\"\(HTMLWriter.escapeAttribute($0))\"" } ?? ""
        var markup = """
        <script type="application/json" id="\(Self.descriptorElementID)"\(nonceAttribute)>\(descriptorJSON)</script>
        """
        if let wasm = descriptor.wasm {
            markup += """
            <script type="module" src="\(HTMLWriter.escapeAttribute(wasm.hostScriptPath))"\(nonceAttribute)></script>
            """
        }
        return markup
    }

    private func wasmPreloadMarkup(
        for runtime: SwiftWebWasmClientRuntime,
        hasInlineManifest: Bool
    ) -> String {
        var markup = """
        <link rel="preload" href="\(HTMLWriter.escapeAttribute(runtime.runtimeAssetPath))" as="fetch" type="application/wasm" crossorigin="anonymous">
        """
        if !hasInlineManifest {
            markup += """
            <link rel="preload" href="\(HTMLWriter.escapeAttribute(runtime.manifestPath))" as="fetch" type="application/json" crossorigin="anonymous">
            """
        }
        return markup
    }

    private func injectHeadMarkup(_ markup: String, into html: String) -> String {
        if let index = closingTagIndex("</head>", in: html) {
            var output = html
            output.insert(contentsOf: markup, at: index)
            return output
        }
        return markup + html
    }

    private func injectBodyMarkup(_ markup: String, into html: String) -> String {
        if let index = closingTagIndex("</body>", in: html) {
            var output = html
            output.insert(contentsOf: markup, at: index)
            return output
        }
        return html + markup
    }

    /// HTML tag names are ASCII. Inspect the original view so Unicode case
    /// expansion in page text cannot shift the insertion index.
    private func closingTagIndex(_ tag: String, in html: String) -> String.Index? {
        let pattern = Array(tag.utf8)
        let bytes = html.utf8
        var candidate = bytes.endIndex
        while candidate != bytes.startIndex {
            candidate = bytes.index(before: candidate)
            guard bytes[candidate] == 60 else { continue }
            var cursor = candidate
            var matches = true
            for expected in pattern {
                guard cursor != bytes.endIndex else { matches = false; break }
                let byte = bytes[cursor]
                let folded = (65...90).contains(byte) ? byte + 32 : byte
                guard folded == expected else { matches = false; break }
                cursor = bytes.index(after: cursor)
            }
            if matches { return String.Index(candidate, within: html) }
        }
        return nil
    }

    private func descriptorJSON(for descriptor: SwiftWebClientRuntimeDescriptor) throws -> String {
        #if hasFeature(Embedded)
        return ClientRuntimeDescriptorEncoding.encode(descriptor)
        #else
        let data = try encoder.encode(descriptor)
        return String(decoding: data, as: UTF8.self)
            .replacingOccurrences(of: "<", with: "\\u003C")
            .replacingOccurrences(of: ">", with: "\\u003E")
            .replacingOccurrences(of: "&", with: "\\u0026")
        #endif
    }
}
