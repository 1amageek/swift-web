#if canImport(Foundation)
import ActorSystemCore
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import SwiftHTML
import SwiftWebActors

// SwiftWeb owns the wire format. Its byte codec requires owned input arrays
// and returns arrays that must outlive the call at the Data export boundary.
enum ClientRuntimeJSONCodec {
    static func decodeBootstrapRequest(from data: Data) throws -> ClientRuntimeBootstrapRequest {
        try ClientRuntimeEmbeddedJSONCodec.decodeBootstrapRequest(from: Array(data))
    }

    static func decodeEventRequest(from data: Data) throws -> ClientRuntimeEventRequest {
        try ClientRuntimeEmbeddedJSONCodec.decodeEventRequest(from: Array(data))
    }

    static func decodeStateSnapshot(from data: Data) throws -> StateStoreSnapshot {
        try ClientRuntimeEmbeddedJSONCodec.decodeStateSnapshot(from: Array(data))
    }

    static func encode(_ response: ClientRuntimeResponse) throws -> Data {
        let bytes = try ClientRuntimeEmbeddedJSONCodec.encode(response)
        return Data(bytes)
    }

    static func encode(_ snapshot: StateStoreSnapshot) throws -> Data {
        let bytes = try ClientRuntimeEmbeddedJSONCodec.encode(snapshot)
        return Data(bytes)
    }
}
#endif
