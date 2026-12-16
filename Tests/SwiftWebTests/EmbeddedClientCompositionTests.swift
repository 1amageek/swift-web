import ActorSystemCore
import Foundation
#if canImport(JavaScriptCore)
import JavaScriptCore
#endif
import SwiftHTML
@testable import SwiftWebBrowserRuntime
@testable import SwiftWebActors
import Synchronization
import Testing

private struct PortableDescriptorCounter: ClientComponent {
    @State private var count = 0
    var content: some Component {
        button(.onClick { count += 1 }) { "Count \(count) </script> & \"" }
    }
}

@Suite
struct EmbeddedClientCompositionTests {
    @Test
    func exportsBrowserAssetsForRuntimeQualification() throws {
        guard let path = ProcessInfo.processInfo.environment["SWIFTWEB_QUALIFICATION_ASSETS"] else { return }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try SwiftWebWasmRuntimeHostScript.source.write(to: directory.appendingPathComponent("runtime-host.js"), atomically: true, encoding: .utf8)
        let packagePath = try #require(ProcessInfo.processInfo.environment["SWIFTWEB_QUALIFICATION_PACKAGE"])
        try SwiftWebJavaScriptKitRuntimeScript.load(packageDirectory: URL(fileURLWithPath: packagePath)).write(to: directory.appendingPathComponent("javascript-kit-runtime.js"), atomically: true, encoding: .utf8)
    }

    @Test
    func portableDescriptorMatchesNativeEncodingIncludingHydrationAndActorIDs() throws {
        let artifact = PortableDescriptorCounter().renderArtifact()
        let runtime = SwiftWebWasmClientRuntime(manifestPath: "/assets/manifest.json", runtimeAssetPath: "/assets/client.wasm",
            assetDigests: ["/assets/client.wasm": String(repeating: "45", count: 32)],
            additionalBundles: [.init(id: ClientBundleID("extra"), componentTypeName: "Chart", assetPath: "/assets/chart.wasm")])
        let address = ActorAddress(type: ActorTypeID(high: UInt64.max, low: 1), identity: "primary</script>\n")
        let descriptor = SwiftWebClientRuntimeDescriptor(mode: .wasm,
            hydrationIndex: BrowserHydrationIndexExporter().export(artifact), documentNodeIDUpperBound: 256,
            manifest: SwiftWebWasmClientManifestBuilder.manifest(from: artifact, runtime: runtime), wasm: runtime,
            security: .init(csrfToken: "token<&", csrfHeaderName: "X-CSRF-Token", csrfFieldName: "csrf"),
            actorBindings: [.init(contractKey: "test", actorID: address)],
            actorRouteBindings: [.init(actorID: address, route: .init(transport: .swiftWebHTTP, endpoint: .init("/_swiftweb/actors/frame")))])
        let portable = ClientRuntimeDescriptorEncoding.encode(descriptor)
        let compact = ClientRuntimeDescriptorEncoding.encode(descriptor, compact: true)
        #expect(!compact.contains("</script>"))
        #expect(compact.utf8.count < portable.utf8.count)
        #if canImport(JavaScriptCore)
        let context = try #require(JSContext())
        let source = SwiftWebWasmRuntimeHostScript.source
        let begin = try #require(source.range(of: "function readDocumentDescriptor("))
        let end = try #require(source.range(of: "const swiftWebRuntimeMarkers"))
        context.evaluateScript(String(source[begin.lowerBound..<end.lowerBound]))
        let decode = try #require(context.objectForKeyedSubscript("readDocumentDescriptor"))
        let expanded = try #require(decode.call(withArguments: [compact])?.toDictionary() as? [String: Any])
        let original = try #require(decode.call(withArguments: [portable])?.toDictionary() as? [String: Any])
        let wireDifferences = descriptorDifferences(expanded, original, path: "$")
        #expect(wireDifferences.isEmpty, "\(wireDifferences)")
        #expect(context.exception == nil)
        let broken = compact.replacingOccurrences(of: #""strings":["#, with: #""strings":[],"unused":["#)
        decode.call(withArguments: [broken])
        #expect(context.exception != nil)
        #endif
        let nativeObject = try JSONSerialization.jsonObject(with: JSONEncoder().encode(descriptor)) as! NSDictionary
        let portableObject = try JSONSerialization.jsonObject(with: Data(portable.utf8)) as! NSDictionary
        let differences = descriptorDifferences(portableObject, nativeObject, path: "$")
        #expect(differences.isEmpty, "\(differences)")
        #expect(!portable.contains("</script>"))
        #expect(portable.contains("18446744073709551615"))
        #expect(!descriptor.hydrationIndex.components.isEmpty)
        #expect(!descriptor.hydrationIndex.handlers.isEmpty)
    }

    @Test
    func boundGatewayPreservesCoreSuccessAndFailureFrames() async throws {
        let configuration = ActorSystemConfiguration(sessionIdentitySource: FixedActorSessionIdentitySource(ActorSessionID(1)))
        let codec = ActorFrameCodec(configuration: configuration)
        let address = ActorAddress(type: .init(high: 1, low: 2), identity: "primary")
        let fingerprint = ActorSchemaFingerprint(high: 3, low: 4)
        let descriptor = ActorTypeDescriptor(id: address.type, schemaFingerprint: fingerprint,
            methods: [.init(id: .init(5), parameterTypeIDs: [], resultTypeID: nil, errorTypeID: nil)])
        let calls = Mutex(0)
        let gateway = SwiftWebBoundActorGateway(configuration: configuration) { bytes, route in
            #expect(route.endpoint.transportSpecificAddress == "private-service")
            calls.withLock { $0 += 1 }
            guard case .invocation(let request) = try codec.decode(bytes) else { throw ActorSystemError.invalidFrame(ActorProtocolViolation("Invalid fixture frame")) }
            let outcome: ActorInvocationOutcome = request.invocation.payload.isEmpty
                ? .systemFailure(.init(error: .unauthorized))
                : .success(.init(payload: request.invocation.payload))
            return try codec.encode(.result(.init(callID: request.callID, outcome: outcome)))
        }
        try gateway.bind(address, descriptor: descriptor, route: .init(transport: .swiftWebHTTP, endpoint: .init("private-service")))
        let context = SwiftWebActorInvocationContext(peerID: "browser")
        for payload in [ActorByteBuffer([7]), ActorByteBuffer()] {
            let frame = try codec.encode(.invocation(.init(callID: .init(session: .init(1), sequence: 1),
                invocation: .init(recipient: address, method: .init(5), schemaFingerprint: fingerprint, payload: payload), remainingTimeoutNanoseconds: nil)))
            let reply = try #require(try await gateway.forward(frame, context: context, authorization: .allowAll))
            guard case .result(let result) = try codec.decode(reply) else { Issue.record("Expected result"); return }
            #expect(result.callID.sequence == 1)
        }
        #expect(calls.withLock { $0 } == 2)
        gateway.shutdown()
        await #expect(throws: ActorSystemError.self) {
            try await gateway.forward(ActorByteBuffer(), context: context, authorization: .allowAll)
        }
    }

    @Test
    func boundGatewayRejectsForeignAddressMethodSchemaAndDefaultPolicyBeforeIO() async throws {
        let configuration = ActorSystemConfiguration(sessionIdentitySource: FixedActorSessionIdentitySource(ActorSessionID(1)))
        let codec = ActorFrameCodec(configuration: configuration)
        let address = ActorAddress(type: .init(high: 1, low: 2), identity: "primary")
        let fingerprint = ActorSchemaFingerprint(high: 3, low: 4)
        let descriptor = ActorTypeDescriptor(id: address.type, schemaFingerprint: fingerprint,
            methods: [.init(id: .init(5), parameterTypeIDs: [], resultTypeID: nil, errorTypeID: nil)])
        let calls = Mutex(0)
        let gateway = SwiftWebBoundActorGateway(configuration: configuration) { _, _ in calls.withLock { $0 += 1 }; throw ActorSystemError.invalidFrame(ActorProtocolViolation("Invalid fixture frame")) }
        try gateway.bind(address, descriptor: descriptor, route: .init(transport: .swiftWebHTTP, endpoint: .init("private-service")))
        for (recipient, method, schema, policy, expectedCode) in [
            (ActorAddress(type: address.type, identity: "foreign"), ActorMethodID(5), fingerprint, SwiftWebActorAuthorization.allowAll, ActorSystemErrorCode.unauthorized),
            (address, ActorMethodID(99), fingerprint, .allowAll, .targetUnavailable),
            (address, ActorMethodID(5), ActorSchemaFingerprint(high: 99, low: 99), .allowAll, .schemaMismatch),
            (address, ActorMethodID(5), fingerprint, .trustedOnly, .unauthorized),
        ] {
            let frame = try codec.encode(.invocation(.init(callID: .init(session: .init(1), sequence: 1),
                invocation: .init(recipient: recipient, method: method, schemaFingerprint: schema, payload: .init()), remainingTimeoutNanoseconds: nil)))
            let reply = try #require(try await gateway.forward(frame, context: .init(peerID: "browser"), authorization: policy))
            guard case .result(let result) = try codec.decode(reply), case .systemFailure(let failure) = result.outcome else {
                Issue.record("Admission must return a correlated Core failure"); continue
            }
            #expect(result.callID.sequence == 1)
            #expect(failure.code == expectedCode)
        }
        #expect(calls.withLock { $0 } == 0)
        gateway.shutdown()
    }
}

private func descriptorDifferences(_ left: Any, _ right: Any, path: String) -> [String] {
    if let a = left as? [String: Any], let b = right as? [String: Any] {
        if Set(a.keys) != Set(b.keys) { return [path + ": keys " + a.keys.sorted().description + " != " + b.keys.sorted().description] }
        return a.keys.sorted().flatMap { descriptorDifferences(a[$0]!, b[$0]!, path: path + "." + $0) }
    }
    if let a = left as? [Any], let b = right as? [Any] {
        guard a.count == b.count else { return [path + ": array length"] }
        return a.indices.flatMap { descriptorDifferences(a[$0], b[$0], path: path + "[\($0)]") }
    }
    return (left as? NSObject)?.isEqual(right) == true ? [] : [path + ": " + String(describing: left) + " != " + String(describing: right)]
}
