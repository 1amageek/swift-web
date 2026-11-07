#if hasFeature(Embedded)
import ActorSystemCore
import ActorSystemEmbedded
import HTTPTypes
import SwiftWebActors
@_spi(Hosting) import SwiftWebHost

/// Embedded hosts forward explicitly bound Service actors without hosting Distributed.
package enum EmbeddedActorFrameInvocationEndpoint {
    private struct GatewayKey: RuntimeStorageKey {
        typealias Value = SwiftWebBoundActorGateway
    }

    package static func bind(in runtime: AppRuntime, actorSystem: WebActorSystem,
        address: ActorAddress, descriptor: ActorTypeDescriptor, route: ActorRoute) throws {
        let gateway: SwiftWebBoundActorGateway
        if let installed = runtime.requestContext.storage[GatewayKey.self] {
            gateway = installed
        } else {
            gateway = SwiftWebBoundActorGateway(configuration: actorSystem.configuration) { frame, route in
                try await actorSystem.forwardBoundActorFrame(frame, route: route)
            }
            runtime.requestContext.storage[GatewayKey.self] = gateway
            runtime.routes.on(.post, ["_swiftweb", "actors", "frame"],
                body: .collect(maxSize: actorSystem.configuration.maximumFrameBytes)) { request async throws -> Response in
                try SecurityRequestValidator.validateStateChangingRequest(request)
                guard request.headers[.contentType]?.split(separator: ";").first?.lowercased()
                    == "application/vnd.swift-actor-frame" else {
                    throw Abort(.unsupportedMediaType, reason: "Actor frame media type is required")
                }
                guard let peer = request.headers[HTTPField.Name("X-SwiftWeb-Actor-Peer-ID")!], !peer.isEmpty else {
                    throw Abort(.unauthorized, reason: "Actor peer identity is required")
                }
                guard let body = try await request.collectedBody(), !body.isEmpty else {
                    throw Abort(.badRequest, reason: "Actor frame body is missing")
                }
                guard body.count <= actorSystem.configuration.maximumFrameBytes else {
                    throw Abort(.contentTooLarge, reason: "Actor frame body exceeds its byte limit")
                }
                let context = SwiftWebActorInvocationContext(principalID: request.session.isAuthenticated ? request.session.userID : nil,
                    sessionID: request.session.id, remoteAddress: request.remoteAddress, peerID: peer)
                let reply: ActorByteBuffer?
                do {
                    reply = try await gateway.forward(ActorByteBuffer(body), context: context,
                        authorization: request.securityConfiguration.actorGatewayAuthorization)
                } catch ActorSystemError.unauthorized {
                    throw Abort(.unauthorized, reason: "Actor peer identity is invalid")
                } catch ActorSystemError.invalidFrame {
                    throw Abort(.badRequest, reason: "Actor frame is invalid")
                } catch ActorSystemError.decodingFailed {
                    throw Abort(.badRequest, reason: "Actor frame is malformed")
                } catch ActorSystemError.overloaded {
                    throw Abort(.serviceUnavailable, reason: "Actor gateway is overloaded")
                } catch ActorSystemError.transportClosed {
                    throw Abort(.serviceUnavailable, reason: "Actor transport is unavailable")
                }
                guard let reply else { return Response(status: .noContent) }
                return Response(headers: [.contentType: "application/vnd.swift-actor-frame"], body: .init(bytes: reply.bytes))
            }
        }
        try gateway.bind(address, descriptor: descriptor, route: route)
    }

    package static func shutdown(in runtime: AppRuntime) {
        runtime.requestContext.storage[GatewayKey.self]?.shutdown()
    }
}
#endif
