import ActorSystemCore
import Synchronization

/// Forwards only generated methods on explicitly scene-bound Service addresses.
package final class SwiftWebBoundActorGateway: Sendable {
    private struct Binding: Sendable {
        let descriptor: ActorTypeDescriptor
        let route: ActorRoute
    }
    private struct Pending: Sendable {
        let peer: String
        let call: ActorCallID
        let route: ActorRoute
    }
    private struct State: Sendable {
        var bindings: [ActorAddress: Binding] = [:]
        var pending: [Pending] = []
        var closed = false
    }
    private let state = Mutex(State())
    private let maximumPending: Int
    private let maximumBindings: Int
    private let maximumIdentityBytes: Int
    private let codec: ActorFrameCodec
    private let exchange: @Sendable (ActorByteBuffer, ActorRoute) async throws -> ActorByteBuffer?

    package init(configuration: ActorSystemConfiguration,
        exchange: @escaping @Sendable (ActorByteBuffer, ActorRoute) async throws -> ActorByteBuffer?) {
        self.maximumPending = configuration.maximumConcurrentInboundCalls
        self.maximumBindings = configuration.maximumTransportEndpoints
        self.maximumIdentityBytes = configuration.maximumIdentityBytes
        self.codec = ActorFrameCodec(maximumFrameBytes: configuration.maximumFrameBytes,
            maximumPayloadBytes: configuration.maximumPayloadBytes,
            maximumIdentityBytes: configuration.maximumIdentityBytes)
        self.exchange = exchange
    }

    package func bind(_ address: ActorAddress, descriptor: ActorTypeDescriptor, route: ActorRoute) throws {
        try state.withLock { state in
            guard !state.closed else { throw ActorSystemError.shuttingDown }
            guard address.type == descriptor.id, !address.identity.isEmpty else { throw ActorSystemError.invalidFrame(ActorProtocolViolation("Bound Actor gateway frame or binding is invalid")) }
            if let current = state.bindings[address] {
                guard current.descriptor == descriptor, current.route == route else { throw ActorSystemError.invalidFrame(ActorProtocolViolation("Bound Actor gateway frame or binding is invalid")) }
                return
            }
            guard state.bindings.count < maximumBindings else { throw ActorSystemError.overloaded }
            state.bindings[address] = Binding(descriptor: descriptor, route: route)
        }
    }

    package func forward(_ bytes: ActorByteBuffer, context: SwiftWebActorInvocationContext,
        authorization: SwiftWebActorAuthorization) async throws -> ActorByteBuffer? {
        guard let peer = context.peerID, !peer.isEmpty, peer.utf8.count <= maximumIdentityBytes else {
            throw ActorSystemError.unauthorized
        }
        let frame = try codec.decode(bytes)
        if case .cancellation(let call) = frame {
            let route = try state.withLock { state -> ActorRoute in
                guard !state.closed else { throw ActorSystemError.shuttingDown }
                guard let pending = state.pending.first(where: { $0.peer == peer && $0.call == call }) else {
                    throw ActorSystemError.unauthorized
                }
                return pending.route
            }
            return try await exchange(bytes, route)
        }
        guard case .invocation(let call) = frame else { throw ActorSystemError.invalidFrame(ActorProtocolViolation("Bound Actor gateway frame or binding is invalid")) }
        do {
            return try await forwardInvocation(call, bytes: bytes, peer: peer, context: context, authorization: authorization)
        } catch let error as ActorSystemError {
            return try codec.encode(.result(.init(callID: call.callID, outcome: .systemFailure(.init(error: error)))))
        }
    }

    private func forwardInvocation(_ call: ActorInvocationFrame, bytes: ActorByteBuffer, peer: String,
        context: SwiftWebActorInvocationContext, authorization: SwiftWebActorAuthorization) async throws -> ActorByteBuffer {
        let invocation = call.invocation
        let binding = try state.withLock { state -> Binding in
            guard !state.closed else { throw ActorSystemError.shuttingDown }
            guard let binding = state.bindings[invocation.recipient] else { throw ActorSystemError.unauthorized }
            return binding
        }
        guard invocation.schemaFingerprint == binding.descriptor.schemaFingerprint else {
            throw ActorSystemError.schemaMismatch(.init(expected: binding.descriptor.schemaFingerprint, received: invocation.schemaFingerprint))
        }
        guard binding.descriptor.methods.contains(where: { $0.id == invocation.method }) else {
            throw ActorSystemError.targetUnavailable(invocation.method)
        }
        try await authorization.authorize(.init(invocation: invocation, context: context,
            origin: .remote(transport: .swiftWebHTTP, endpoint: ActorEndpoint(peer)), isActive: true))
        try state.withLock { state in
            guard !state.closed else { throw ActorSystemError.shuttingDown }
            guard state.pending.count < maximumPending,
                  !state.pending.contains(where: { $0.peer == peer && $0.call == call.callID }) else {
                throw ActorSystemError.overloaded
            }
            state.pending.append(Pending(peer: peer, call: call.callID, route: binding.route))
        }
        defer { state.withLock { $0.pending.removeAll { $0.peer == peer && $0.call == call.callID } } }
        guard let reply = try await exchange(bytes, binding.route),
              case .result(let result) = try codec.decode(reply), result.callID == call.callID else {
            throw ActorSystemError.invalidFrame(ActorProtocolViolation("Bound Actor gateway frame or binding is invalid"))
        }
        return reply
    }

    /// Called before the owning transport's shutdown; outstanding waits belong to that transport.
    package func shutdown() {
        state.withLock { $0.closed = true; $0.bindings.removeAll() }
    }
}
