#if canImport(FoundationEssentials)
import FoundationEssentials
#elseif canImport(Foundation)
import Foundation
#endif
import Synchronization
@_spi(ActorSystemLifecycleOwnership) import ActorSystemCore
#if hasFeature(Embedded)
import ActorSystemEmbedded
#endif
import SwiftHTML
import SwiftWebActors

public struct ClientComponentRegistration: Sendable {
    public let typeName: String
    private let installActorResolvers: @Sendable (WebActorSystem) throws -> Void
    #if SWIFTWEB_LEGACY_ACTORS
    private let makeRuntime: @Sendable (
        ComponentID,
        StateStore,
        (any BrowserDOMHost)?,
        WebActorSystem,
        LegacyWebActorSystem
    ) -> any RegisteredClientRuntime
    #else
    private let makeRuntime: @Sendable (
        ComponentID,
        StateStore,
        (any BrowserDOMHost)?,
        WebActorSystem
    ) -> any RegisteredClientRuntime
    #endif

    #if !hasFeature(Embedded)
    public init<Root: Component>(
        _ type: Root.Type,
        environmentRegistry: ClientEnvironmentRegistry = .empty,
        actorResolverRegistry: SwiftWebActorResolverRegistry = .empty,
        rootFactory: @escaping ClientRuntimeBridge<Root>.RootFactory
    ) {
        self.init(
            type,
            typeName: String(reflecting: type),
            environmentRegistry: environmentRegistry,
            actorResolverRegistry: actorResolverRegistry,
            rootFactory: rootFactory
        )
    }
    #endif

    public init<Root: Component>(
        _ type: Root.Type,
        typeName registeredTypeName: String,
        environmentRegistry: ClientEnvironmentRegistry = .empty,
        actorResolverRegistry: SwiftWebActorResolverRegistry = .empty,
        rootFactory: @escaping ClientRuntimeBridge<Root>.RootFactory
    ) {
        self.typeName = registeredTypeName
        self.installActorResolvers = { actorSystem in
            try actorResolverRegistry.install(in: actorSystem)
        }
        #if SWIFTWEB_LEGACY_ACTORS
        self.makeRuntime = { componentID, stateStore, domHost, actorSystem, legacyActorSystem in
            ClientRegisteredRuntime(
                typeName: registeredTypeName,
                componentID: componentID,
                stateStore: stateStore,
                bridge: ClientRuntimeBridge(
                    environmentRegistry: environmentRegistry,
                    componentMount: ClientComponentMount(
                        typeName: registeredTypeName,
                        componentID: componentID
                    ),
                    domHost: domHost,
                    stateStore: stateStore,
                    actorResolverRegistry: actorResolverRegistry,
                    actorSystem: actorSystem,
                    legacyActorSystem: legacyActorSystem,
                    rootFactory: rootFactory
                )
            )
        }
        #else
        self.makeRuntime = { componentID, stateStore, domHost, actorSystem in
            ClientRegisteredRuntime(
                typeName: registeredTypeName,
                componentID: componentID,
                stateStore: stateStore,
                bridge: ClientRuntimeBridge(
                    environmentRegistry: environmentRegistry,
                    componentMount: ClientComponentMount(
                        typeName: registeredTypeName,
                        componentID: componentID
                    ),
                    domHost: domHost,
                    stateStore: stateStore,
                    actorResolverRegistry: actorResolverRegistry,
                    actorSystem: actorSystem,
                    rootFactory: rootFactory
                )
            )
        }
        #endif
    }

    fileprivate func installActorResolvers(in actorSystem: WebActorSystem) throws {
        try installActorResolvers(actorSystem)
    }

    #if SWIFTWEB_LEGACY_ACTORS
    fileprivate func runtime(
        componentID: ComponentID,
        stateStore: StateStore,
        domHost: (any BrowserDOMHost)?,
        actorSystem: WebActorSystem,
        legacyActorSystem: LegacyWebActorSystem
    ) -> any RegisteredClientRuntime {
        makeRuntime(
            componentID,
            stateStore,
            domHost,
            actorSystem,
            legacyActorSystem
        )
    }
    #else
    fileprivate func runtime(
        componentID: ComponentID,
        stateStore: StateStore,
        domHost: (any BrowserDOMHost)?,
        actorSystem: WebActorSystem
    ) -> any RegisteredClientRuntime {
        makeRuntime(componentID, stateStore, domHost, actorSystem)
    }
    #endif
}

protocol ClientRuntimeAtomicStyleHost: BrowserDOMHost {
    func applyAtomicStyleRules(_ rules: [ClientRuntimeAtomicStyleRule]) throws
}

extension ClientRuntimeAtomicStyleHost {
    func applyAtomicStyleRules(_ rules: [ClientRuntimeAtomicStyleRule]) throws {
        throw ClientRuntimeBridgeError.asynchronousUpdateFailed(
            "The DOM host cannot apply atomic style rules"
        )
    }
}

private final class ClientBundleRuntimeEntrypointState: Sendable {
    private enum StartPhase: Sendable, Equatable {
        case idle
        case pending
        case succeeded
        case failed
    }

    private enum ShutdownPhase: Sendable, Equatable {
        case idle
        case pending
        case succeeded
        case failed
    }

    private struct RuntimeEntry: Sendable {
        let componentID: ComponentID
        let componentPath: String
        let runtime: any RegisteredClientRuntime
    }

    private struct RuntimeState: Sendable {
        var runtimeEntries: [RuntimeEntry] = []
        var runtimeIndexByHandlerID = HandlerRuntimeMap()
        var hydrationIndex = BrowserHydrationIndex.empty
        var retiringTerminations: [ActorSystemTermination] = []
        var startPhase = StartPhase.idle
        var startTask: Task<Void, Never>?
        var shutdownPhase = ShutdownPhase.idle
        var shutdownCompletion: ActorSystemTermination?
        var asynchronousFailureDescription: String?
    }

    private let accessGate = ClientRuntimeAccessGate()
    private let responseStorage: ClientRuntimeResponseStorage
    private let registrations: [ClientComponentRegistration]
    private let domHost: (any ClientRuntimeAtomicStyleHost)?
    private let actorSystem: WebActorSystem
    private let actorRouteBindingRouter: SwiftWebActorBindingRouter?
    #if SWIFTWEB_LEGACY_ACTORS
    private let legacyActorSystem: LegacyWebActorSystem
    #endif
    private let ownsActorSystem: Bool
    #if SWIFTWEB_LEGACY_ACTORS
    private let ownsLegacyActorSystem: Bool
    #endif
    private let runtimeState = Mutex(RuntimeState())

    init(registrations: [ClientComponentRegistration]) {
        self.registrations = registrations
        self.domHost = Self.browserDOMHost()
        self.responseStorage = ClientRuntimeResponseStorage()
        let actorInstallation = ClientRuntimeActorSystemFactory.makeActorSystem()
        self.actorSystem = actorInstallation.actorSystem
        self.actorRouteBindingRouter = actorInstallation.routeBindingRouter
        #if SWIFTWEB_LEGACY_ACTORS
        self.legacyActorSystem = ClientRuntimeActorSystemFactory.makeLegacyActorSystem()
        #endif
        #if os(WASI) && (SWIFTWEB_ACTORS || hasFeature(Embedded))
        self.ownsActorSystem = true
        #else
        self.ownsActorSystem = false
        #endif
        #if SWIFTWEB_LEGACY_ACTORS && os(WASI) && !hasFeature(Embedded)
        self.ownsLegacyActorSystem = true
        #elseif SWIFTWEB_LEGACY_ACTORS
        self.ownsLegacyActorSystem = false
        #endif
    }

    init(
        registrations: [ClientComponentRegistration],
        domHost: (any ClientRuntimeAtomicStyleHost)?,
        responseStorage: ClientRuntimeResponseStorage = ClientRuntimeResponseStorage()
    ) {
        self.registrations = registrations
        self.domHost = domHost
        self.responseStorage = responseStorage
        let actorInstallation = ClientRuntimeActorSystemFactory.makeActorSystem()
        self.actorSystem = actorInstallation.actorSystem
        self.actorRouteBindingRouter = actorInstallation.routeBindingRouter
        #if SWIFTWEB_LEGACY_ACTORS
        self.legacyActorSystem = ClientRuntimeActorSystemFactory.makeLegacyActorSystem()
        #endif
        #if os(WASI) && (SWIFTWEB_ACTORS || hasFeature(Embedded))
        self.ownsActorSystem = true
        #else
        self.ownsActorSystem = false
        #endif
        #if SWIFTWEB_LEGACY_ACTORS && os(WASI) && !hasFeature(Embedded)
        self.ownsLegacyActorSystem = true
        #elseif SWIFTWEB_LEGACY_ACTORS
        self.ownsLegacyActorSystem = false
        #endif
    }

    func detach() {
        let entries = runtimeState.withLock { state -> [RuntimeEntry] in
            let entries = state.runtimeEntries
            state.runtimeEntries.removeAll(keepingCapacity: false)
            state.runtimeIndexByHandlerID = HandlerRuntimeMap()
            state.hydrationIndex = .empty
            state.retiringTerminations.removeAll(keepingCapacity: false)
            state.startTask?.cancel()
            state.startTask = nil
            state.shutdownCompletion = nil
            if state.shutdownPhase == .idle {
                state.shutdownPhase = .pending
            }
            return entries
        }
        for entry in entries {
            entry.runtime.detach()
        }
    }

    deinit {
        detach()
    }

    private static func browserDOMHost() -> (any ClientRuntimeAtomicStyleHost)? {
        #if os(WASI)
        JavaScriptKitBrowserDOMHost()
        #else
        nil
        #endif
    }

    func allocate(byteCount: UInt32) -> UInt32 {
        let pointer = UnsafeMutableRawPointer.allocate(
            byteCount: Int(byteCount),
            alignment: MemoryLayout<UInt8>.alignment
        )
        return UInt32(UInt(bitPattern: pointer))
    }

    func deallocate(pointer: UInt32, byteCount: UInt32) {
        guard let rawPointer = UnsafeMutableRawPointer(bitPattern: Int(pointer)) else {
            return
        }
        rawPointer.deallocate()
    }

    func bootstrap(pointer: UInt32, length: UInt32) -> UInt32 {
        performOperation {
            #if os(WASI)
            let request = try ClientRuntimeJSONCodec.decodeBootstrapRequest(
                from: inputData(pointer: pointer, length: length)
            )
            #else
            let request = try decode(
                ClientRuntimeBootstrapRequest.self,
                pointer: pointer,
                length: length
            )
            #endif
            let response = try bootstrapWithExclusiveAccess(request)
            try responseStorage.store(response)
        }
    }

    func dispatchEvent(pointer: UInt32, length: UInt32) -> UInt32 {
        performOperation {
            #if os(WASI)
            let request = try ClientRuntimeJSONCodec.decodeEventRequest(
                from: inputData(pointer: pointer, length: length)
            )
            #else
            let request = try decode(
                ClientRuntimeEventRequest.self,
                pointer: pointer,
                length: length
            )
            #endif
            let response = try dispatchWithExclusiveAccess(request)
            try responseStorage.store(response)
        }
    }

    func snapshotState() -> UInt32 {
        performOperation {
            try responseStorage.store(try snapshotStateValue())
        }
    }

    func snapshotStateValue() throws -> ClientRuntimeStateSnapshot {
        let entries = runtimeState.withLock { $0.runtimeEntries }
        var values: [String: StateSnapshotValue] = [:]
        for entry in entries {
            let snapshot = try entry.runtime.snapshotState()
            for (key, value) in snapshot.values {
                let namespacedKey = Self.namespacedStateKey(
                    namespace: entry.componentPath,
                    localKey: key
                )
                guard values.updateValue(value, forKey: namespacedKey) == nil else {
                    throw ClientRuntimeBridgeError.duplicateStateSlot(namespacedKey)
                }
            }
        }
        return ClientRuntimeStateSnapshot(
            schemaHash: currentStateSchemaHash(),
            values: values
        )
    }

    func restoreState(pointer: UInt32, length: UInt32) -> UInt32 {
        performOperation {
            #if os(WASI)
            let snapshot = try ClientRuntimeJSONCodec.decodeStateSnapshot(
                from: inputData(pointer: pointer, length: length)
            )
            #else
            let snapshot = try decode(
                ClientRuntimeStateSnapshot.self,
                pointer: pointer,
                length: length
            )
            #endif
            if snapshot.schemaHash == currentStateSchemaHash() {
                let entries = runtimeState.withLock { $0.runtimeEntries }
                for entry in entries {
                    try entry.runtime.restoreState(
                        Self.componentSnapshot(snapshot, namespace: entry.componentPath)
                    )
                }
            }
            try responseStorage.store(ClientRuntimeResponse())
        }
    }

    func responseLength() -> UInt32 {
        responseStorage.responseLength()
    }

    func copyResponse(pointer: UInt32, capacity: UInt32) -> UInt32 {
        responseStorage.copyResponse(pointer: pointer, capacity: capacity)
    }

    func freeResponse() {
        responseStorage.free()
    }

    func start() -> UInt32 {
        do {
            return try accessGate.withExclusiveAccess {
                switch runtimeState.withLock({ $0.startPhase }) {
                case .pending:
                    return 3
                case .succeeded:
                    return 0
                case .failed:
                    return 1
                case .idle:
                    break
                }
                guard runtimeState.withLock({ $0.shutdownPhase == .idle }) else {
                    return 1
                }
                #if SWIFTWEB_ACTORS || hasFeature(Embedded)
                guard ownsActorSystem else {
                    try startClientLifetimesWithExclusiveAccess()
                    runtimeState.withLock { $0.startPhase = .succeeded }
                    return 0
                }
                let actorSystem = actorSystem
                let gate = ClientRuntimeTaskStartGate()
                let task = Task {
                    await gate.wait()
                    do {
                        try await actorSystem.start()
                        try self.accessGate.withExclusiveAccess { try self.startClientLifetimesWithExclusiveAccess() }
                        self.completeStart(failureDescription: nil)
                    } catch {
                        #if hasFeature(Embedded)
                        self.completeStart(
                            failureDescription: "SwiftHTML Embedded WASM actor runtime startup failed"
                        )
                        #else
                        self.completeStart(failureDescription: String(describing: error))
                        #endif
                    }
                }
                runtimeState.withLock { state in
                    state.startPhase = .pending
                    state.startTask = task
                }
                gate.open()
                return 3
                #else
                try startClientLifetimesWithExclusiveAccess()
                runtimeState.withLock { $0.startPhase = .succeeded }
                return 0
                #endif
            }
        } catch {
            return 2
        }
    }

    func startStatus() -> UInt32 {
        switch runtimeState.withLock({ $0.startPhase }) {
        case .idle, .pending:
            return 3
        case .succeeded:
            return 0
        case .failed:
            return 1
        }
    }

    func shutdown() -> UInt32 {
        do {
            return try accessGate.withExclusiveAccess {
                let existingPhase = runtimeState.withLock { $0.shutdownPhase }
                switch existingPhase {
                case .pending:
                    return 3
                case .succeeded:
                    return 0
                case .failed:
                    return 1
                case .idle:
                    break
                }

                let retiring = runtimeState.withLock {
                    state -> ([RuntimeEntry], [ActorSystemTermination], Task<Void, Never>?) in
                    let entries = state.runtimeEntries
                    let terminations = state.retiringTerminations.filter { !$0.isTerminated }
                    let startTask = state.startTask
                    startTask?.cancel()
                    state.runtimeEntries.removeAll(keepingCapacity: false)
                    state.runtimeIndexByHandlerID = HandlerRuntimeMap()
                    state.hydrationIndex = .empty
                    state.retiringTerminations.removeAll(keepingCapacity: false)
                    state.shutdownPhase = .pending
                    return (entries, terminations, startTask)
                }
                var terminations = retiring.1
                if let startTask = retiring.2 {
                    terminations.append(
                        ActorSystemTermination(operation: {
                            await startTask.value
                        })
                    )
                }
                let shutdown = beginShutdown(retiring.0)
                terminations.append(contentsOf: shutdown.terminations)
                #if SWIFTWEB_ACTORS || hasFeature(Embedded)
                if ownsActorSystem {
                    let actorSystem = actorSystem
                    terminations.append(
                        ActorSystemTermination(
                            dependencies: {
                                [await actorSystem.requestShutdown()]
                            }
                        )
                    )
                }
                #endif
                #if SWIFTWEB_LEGACY_ACTORS
                if ownsLegacyActorSystem {
                    let legacyActorSystem = legacyActorSystem
                    terminations.append(
                        ActorSystemTermination(
                            dependencies: {
                                [legacyActorSystem.requestShutdown()]
                            }
                        )
                    )
                }
                #endif
                let ownedTerminations = terminations
                #if hasFeature(Embedded)
                let failureDescription = shutdown.error == nil
                    ? nil
                    : "SwiftHTML Embedded WASM runtime shutdown failed"
                #else
                let failureDescription = shutdown.error.map { String(describing: $0) }
                #endif

                let completion = ActorSystemTermination(
                    dependencies: { ownedTerminations },
                    operation: {
                        let dependencyFailure = ownedTerminations.lazy.compactMap {
                            $0.terminationError
                        }.first
                        #if hasFeature(Embedded)
                        let completedFailureDescription = failureDescription
                            ?? (dependencyFailure == nil
                                ? nil
                                : "SwiftHTML Embedded WASM actor runtime shutdown failed")
                        #else
                        let completedFailureDescription = failureDescription
                            ?? dependencyFailure.map { String(describing: $0) }
                        #endif
                        self.completeShutdown(
                            failureDescription: completedFailureDescription
                        )
                    }
                )
                runtimeState.withLock { state in
                    state.shutdownCompletion = completion
                }
                return 3
            }
        } catch {
            return 2
        }
    }

    /// Returns 3 while shutdown is pending, 0 after cleanup completed, 1 after
    /// cleanup failed, and 2 when the synchronous ABI access gate rejects reentry.
    func shutdownStatus() -> UInt32 {
        switch runtimeState.withLock({ $0.shutdownPhase }) {
        case .idle, .pending:
            return 3
        case .succeeded:
            return 0
        case .failed:
            return 1
        }
    }

    func bootstrapStatus(_ request: ClientRuntimeBootstrapRequest) -> UInt32 {
        performOperation {
            try responseStorage.store(try bootstrapWithExclusiveAccess(request))
        }
    }

    func dispatchStatus(_ request: ClientRuntimeEventRequest) -> UInt32 {
        performOperation {
            try responseStorage.store(try dispatchWithExclusiveAccess(request))
        }
    }

    func copyResponse(to destination: UnsafeMutableRawPointer, capacity: Int) -> Int {
        responseStorage.copyResponse(to: destination, capacity: capacity)
    }

    private func performOperation(_ operation: () throws -> Void) -> UInt32 {
        do {
            return try accessGate.withExclusiveAccess {
                do {
                    try operation()
                    return 0
                } catch {
                    responseStorage.storeError(error)
                    return 1
                }
            }
        } catch {
            return 2
        }
    }

    func bootstrap(_ request: ClientRuntimeBootstrapRequest) throws -> ClientRuntimeResponse {
        try accessGate.withExclusiveAccess {
            try bootstrapWithExclusiveAccess(request)
        }
    }

    private func bootstrapWithExclusiveAccess(_ request: ClientRuntimeBootstrapRequest) throws -> ClientRuntimeResponse {
        guard runtimeState.withLock({ $0.shutdownPhase == .idle }) else {
            throw ClientRuntimeBridgeError.shutDown
        }
        #if SWIFTWEB_ACTORS || hasFeature(Embedded)
        if ownsActorSystem {
            switch runtimeState.withLock({ $0.startPhase }) {
            case .idle, .succeeded:
                break
            case .pending:
                throw ClientRuntimeBridgeError.actorSystemStarting
            case .failed:
                throw ClientRuntimeBridgeError.actorSystemStartupFailed
            }
            for registration in registrations {
                try registration.installActorResolvers(in: actorSystem)
            }
        }
        #endif
        try actorRouteBindingRouter?.replaceRoutes(
            with: request.actorRouteBindings
        )
        var currentIndex = request.hydrationIndex
        var commands: [BrowserDOMCommand] = []
        var atomicStyleRules: [ClientRuntimeAtomicStyleRule] = []
        var runtimeEntries: [RuntimeEntry] = []

        do {
            for component in componentsForRegisteredTypes(in: currentIndex) {
                let runtime = try makeRuntime(for: component, domHost: nil)
                runtimeEntries.append(
                    RuntimeEntry(
                        componentID: component.id,
                        componentPath: component.path,
                        runtime: runtime
                    )
                )

                let componentRequest = ClientRuntimeBootstrapRequest(
                    hydrationIndex: currentIndex,
                    documentNodeIDUpperBound: request.documentNodeIDUpperBound,
                    location: request.location,
                    mode: request.mode,
                    stateSnapshot: request.stateSnapshot.map {
                        Self.componentSnapshot($0, namespace: component.path)
                    },
                    actorBindings: request.actorBindings,
                    actorRouteBindings: request.actorRouteBindings
                )
                let response = try runtime.bootstrap(componentRequest)
                if let commandBatch = response.commandBatch {
                    commands.append(contentsOf: commandBatch.commands)
                }
                atomicStyleRules.append(contentsOf: response.atomicStyleRules)
                if let nextIndex = response.hydrationIndex {
                    currentIndex = nextIndex
                }
            }
        } catch {
            try retire(runtimeEntries)
            throw error
        }

        let commandBatch = BrowserDOMCommandBatch(commands: commands)
        let appliesDOMCommandsInRuntime = domHost != nil && request.mode != .hotReload
        if appliesDOMCommandsInRuntime, let domHost, !commands.isEmpty {
            do {
                try domHost.apply(commandBatch, currentIndex: request.hydrationIndex)
            } catch {
                try retire(runtimeEntries)
                throw error
            }
        }
        let runtimeIndexByHandlerID = Self.handlerIndex(
            hydrationIndex: currentIndex,
            runtimeEntries: runtimeEntries
        )
        let previousEntries = runtimeState.withLock { state -> [RuntimeEntry] in
            let previousEntries = state.runtimeEntries
            state.runtimeEntries = runtimeEntries
            state.runtimeIndexByHandlerID = runtimeIndexByHandlerID
            state.hydrationIndex = currentIndex
            state.asynchronousFailureDescription = nil
            return previousEntries
        }
        try retire(previousEntries)
        if runtimeState.withLock({ $0.startPhase == .succeeded }) { try startClientLifetimesWithExclusiveAccess() }
        return ClientRuntimeResponse(
            commandBatch: commandBatch,
            hydrationIndex: currentIndex,
            atomicStyleRules: atomicStyleRules,
            appliesDOMCommandsInRuntime: appliesDOMCommandsInRuntime
        )
    }

    func dispatch(_ request: ClientRuntimeEventRequest) throws -> ClientRuntimeResponse {
        try accessGate.withExclusiveAccess {
            try dispatchWithExclusiveAccess(request)
        }
    }

    private func dispatchWithExclusiveAccess(_ request: ClientRuntimeEventRequest) throws -> ClientRuntimeResponse {
        let state = runtimeState.withLock { state in
            (
                runtimeEntries: state.runtimeEntries,
                runtimeIndexByHandlerID: state.runtimeIndexByHandlerID,
                hydrationIndex: state.hydrationIndex,
                asynchronousFailureDescription: state.asynchronousFailureDescription
            )
        }
        if let failureDescription = state.asynchronousFailureDescription {
            throw ClientRuntimeBridgeError.asynchronousUpdateFailed(failureDescription)
        }
        guard let runtimeIndex = Self.resolveRuntimeIndex(
            for: request,
            runtimeEntries: state.runtimeEntries,
            runtimeIndexByHandlerID: state.runtimeIndexByHandlerID,
            hydrationIndex: state.hydrationIndex
        ) else {
            throw ClientRuntimeBridgeError.notBootstrapped
        }
        let runtime = state.runtimeEntries[runtimeIndex].runtime
        try runtime.synchronizeDocument(state.hydrationIndex)

        let response = try applyUpdate(try runtime.dispatch(request), currentIndex: state.hydrationIndex)
        if let nextIndex = response.hydrationIndex {
            let runtimeIndexByHandlerID = Self.handlerIndex(
                hydrationIndex: nextIndex,
                runtimeEntries: state.runtimeEntries
            )
            runtimeState.withLock { state in
                state.hydrationIndex = nextIndex
                state.runtimeIndexByHandlerID = runtimeIndexByHandlerID
            }
        }
        return response
    }

    /// Resolves the registered runtime component that should handle an event.
    ///
    /// The browser host addresses the event by the handler's immediate component,
    /// which is often a nested, non-registered component (e.g. a `Button`). Only
    /// top-level client components have a registered runtime, so prefer the
    /// requested component only when it actually has one, and otherwise fall back
    /// to the handler-to-registered-component index built during bootstrap.
    private static func resolveRuntimeIndex(
        for request: ClientRuntimeEventRequest,
        runtimeEntries: [RuntimeEntry],
        runtimeIndexByHandlerID: HandlerRuntimeMap,
        hydrationIndex: BrowserHydrationIndex
    ) -> Int? {
        if let rawNode = request.event.metadata["swiftweb.targetNode"], let rawID = Int(rawNode),
           let eventName = request.event.metadata["swiftweb.eventName"],
           let binding = hydrationIndex.handlers.first(where: { $0.nodeID == HTMLNodeID(rawID) && $0.eventName == eventName }),
           let owner = runtimeIndexByHandlerID.runtimeIndex(for: binding.handlerID, componentID: binding.componentID),
           runtimeEntries.indices.contains(owner) {
            return owner
        }
        if let mapped = runtimeIndexByHandlerID.runtimeIndex(
            for: request.handlerID,
            componentID: request.componentID
        ),
           runtimeEntries.indices.contains(mapped) {
            return mapped
        }
        if let requested = request.componentID {
            return runtimeEntries.firstIndex { $0.componentID == requested }
        }
        return nil
    }

    private func makeRuntime(
        for component: BrowserHydrationComponentRecord,
        domHost: (any BrowserDOMHost)?
    ) throws -> any RegisteredClientRuntime {
        guard let registration = registration(for: component.typeName) else {
            throw ClientRuntimeBridgeError.componentMountNotFound(component.typeName)
        }
        let stateStore = StateStore()
        let runtime: any RegisteredClientRuntime
        #if SWIFTWEB_LEGACY_ACTORS
        runtime = registration.runtime(
            componentID: component.id,
            stateStore: stateStore,
            domHost: domHost,
            actorSystem: actorSystem,
            legacyActorSystem: legacyActorSystem
        )
        #else
        runtime = registration.runtime(
            componentID: component.id,
            stateStore: stateStore,
            domHost: domHost,
            actorSystem: actorSystem
        )
        #endif
        runtime.installAsynchronousUpdateHandler { componentID, update in
            try await self.applyAsynchronousUpdate(
                from: componentID,
                update: update
            )
        }
        return runtime
    }

    private func applyAsynchronousUpdate(
        from componentID: ComponentID,
        update: ClientComponentUpdate
    ) async throws {
        while !Task.isCancelled {
            do {
                try accessGate.withExclusiveAccess {
                    try applyAsynchronousUpdateWithExclusiveAccess(
                        from: componentID,
                        update: update
                    )
                }
                return
            } catch ClientRuntimeAccessError.concurrentOperation {
                await Task.yield()
            }
        }
    }

    private func applyAsynchronousUpdateWithExclusiveAccess(
        from componentID: ComponentID,
        update: ClientComponentUpdate
    ) throws {
        let state = runtimeState.withLock { state in
            (
                runtimeEntries: state.runtimeEntries,
                hydrationIndex: state.hydrationIndex,
                shutdownPhase: state.shutdownPhase
            )
        }
        guard state.shutdownPhase == .idle,
              let entry = state.runtimeEntries.first(where: { $0.componentID == componentID }) else {
            throw ClientRuntimeBridgeError.shutDown
        }
        let response: ClientRuntimeResponse
        switch update {
        case .invalidated:
            try entry.runtime.synchronizeDocument(state.hydrationIndex)
            response = try entry.runtime.flushStateChanges()
        case .failed(let description):
            response = ClientRuntimeResponse(error: description)
        }
        if let failureDescription = response.error {
            runtimeState.withLock { state in
                state.asynchronousFailureDescription = failureDescription
            }
            try responseStorage.store(response)
            #if os(WASI)
            JavaScriptKitBrowserRuntime.reportAsynchronousUpdateFailure(failureDescription)
            #endif
            return
        }
        _ = try applyUpdate(response, currentIndex: state.hydrationIndex)
        if let nextIndex = response.hydrationIndex {
            let runtimeIndexByHandlerID = Self.handlerIndex(
                hydrationIndex: nextIndex,
                runtimeEntries: state.runtimeEntries
            )
            runtimeState.withLock { state in
                state.hydrationIndex = nextIndex
                state.runtimeIndexByHandlerID = runtimeIndexByHandlerID
            }
        }
    }

    private func applyUpdate(_ response: ClientRuntimeResponse, currentIndex: BrowserHydrationIndex) throws -> ClientRuntimeResponse {
        guard let domHost, !response.appliesDOMCommandsInRuntime else { return response }
        do {
            if !response.atomicStyleRules.isEmpty {
                try domHost.applyAtomicStyleRules(response.atomicStyleRules)
            }
            if response.updateSteps.isEmpty {
                if let batch = response.commandBatch, !batch.isEmpty {
                    try domHost.apply(batch, currentIndex: currentIndex, animation: nil)
                }
            } else {
                for step in response.updateSteps where !step.commandBatch.isEmpty {
                    try domHost.apply(step.commandBatch, currentIndex: step.previousHydrationIndex, animation: step.animation)
                }
            }
        } catch {
            runtimeState.withLock { $0.asynchronousFailureDescription = "DOM application failed; component rebootstrap is required" }
            throw error
        }
        return ClientRuntimeResponse(
            commandBatch: response.commandBatch,
            hydrationIndex: response.hydrationIndex,
            atomicStyleRules: response.atomicStyleRules,
            error: response.error,
            appliesDOMCommandsInRuntime: true
        )
    }

    private func componentsForRegisteredTypes(
        in index: BrowserHydrationIndex
    ) -> [BrowserHydrationComponentRecord] {
        index.components.filter { component in
            registration(for: component.typeName) != nil
        }
    }

    private func registration(for typeName: String) -> ClientComponentRegistration? {
        registrations.first { registration in
            typeName == registration.typeName
                || typeName.hasSuffix(".\(registration.typeName)")
                || registration.typeName.hasSuffix(".\(typeName)")
        }
    }

    private static func handlerIndex(
        hydrationIndex: BrowserHydrationIndex,
        runtimeEntries: [RuntimeEntry]
    ) -> HandlerRuntimeMap {
        var handlerIndex = HandlerRuntimeMap()
        let componentsByPath = hydrationIndex.components.sorted { $0.path < $1.path }
        var runtimeComponents: [BrowserHydrationComponentRecord] = []
        var componentPriorityByRootNodeID = NodeMap()
        for (runtimeIndex, entry) in runtimeEntries.enumerated() {
            guard let component = component(path: entry.componentPath, in: componentsByPath) else {
                continue
            }
            runtimeComponents.append(component)
            componentPriorityByRootNodeID[component.nodeID] = HTMLNodeID(runtimeIndex)
        }
        var ownerPriorityByNodeID = NodeMap()
        var visited = NodeIDSet()
        func recordOwnership(from nodeID: HTMLNodeID, inheritedPriority: Int?) {
            guard visited.insert(nodeID) else {
                return
            }
            let priority = componentPriorityByRootNodeID[nodeID]?.rawValue ?? inheritedPriority
            if let priority {
                ownerPriorityByNodeID[nodeID] = HTMLNodeID(priority)
            }
            guard let node = hydrationIndex.node(nodeID) else {
                return
            }
            for childID in node.childIDs {
                recordOwnership(from: childID, inheritedPriority: priority)
            }
        }
        recordOwnership(from: hydrationIndex.rootID, inheritedPriority: nil)
        for component in runtimeComponents where !visited.contains(component.nodeID) {
            recordOwnership(from: component.nodeID, inheritedPriority: nil)
        }
        for binding in hydrationIndex.handlers {
            if let priority = ownerPriorityByNodeID[binding.nodeID]?.rawValue,
               runtimeEntries.indices.contains(priority) {
                handlerIndex.appendUnsorted(
                    priority,
                    for: binding.handlerID,
                    componentID: binding.componentID
                )
            }
        }
        handlerIndex.prepareForLookup()
        return handlerIndex
    }

    private static func component(
        path: String,
        in sortedComponents: [BrowserHydrationComponentRecord]
    ) -> BrowserHydrationComponentRecord? {
        var lowerBound = 0
        var upperBound = sortedComponents.count
        while lowerBound < upperBound {
            let midpoint = lowerBound + (upperBound - lowerBound) / 2
            if sortedComponents[midpoint].path < path {
                lowerBound = midpoint + 1
            } else {
                upperBound = midpoint
            }
        }
        guard lowerBound < sortedComponents.count,
              sortedComponents[lowerBound].path == path else {
            return nil
        }
        return sortedComponents[lowerBound]
    }

    private func currentStateSchemaHash() -> String {
        runtimeState.withLock { state in
            StateSchema.hash(
                state.hydrationIndex.components.flatMap { component in
                    component.stateSlots
                }
            )
        }
    }

    private static func componentSnapshot(
        _ snapshot: ClientRuntimeStateSnapshot,
        namespace: String
    ) -> ClientRuntimeStateSnapshot {
        let prefix = stateKeyPrefix(for: namespace)
        var values: [String: StateSnapshotValue] = [:]
        for (key, value) in snapshot.values where key.hasPrefix(prefix) {
            values[String(key.dropFirst(prefix.count))] = value
        }
        return ClientRuntimeStateSnapshot(schemaHash: snapshot.schemaHash, values: values)
    }

    private func beginShutdown(
        _ entries: [RuntimeEntry]
    ) -> (terminations: [ActorSystemTermination], error: (any Error)?) {
        var terminations: [ActorSystemTermination] = []
        var firstError: (any Error)?
        for entry in entries {
            do {
                if let termination = try entry.runtime.requestShutdown() {
                    terminations.append(termination)
                }
            } catch {
                if firstError == nil {
                    firstError = error
                }
            }
        }
        return (terminations, firstError)
    }

    private func retire(_ entries: [RuntimeEntry]) throws {
        let shutdown = beginShutdown(entries)
        if !shutdown.terminations.isEmpty {
            runtimeState.withLock { state in
                state.retiringTerminations.removeAll { $0.isTerminated }
                state.retiringTerminations.append(contentsOf: shutdown.terminations)
            }
        }
        if let error = shutdown.error {
            throw error
        }
    }

    private func completeShutdown(failureDescription: String?) {
        if let failureDescription {
            do {
                try responseStorage.store(ClientRuntimeResponse(error: failureDescription))
            } catch {
                responseStorage.storeError(error)
            }
        } else {
            do {
                try responseStorage.store(ClientRuntimeResponse())
            } catch {
                responseStorage.storeError(error)
            }
        }
        runtimeState.withLock { state in
            state.startTask = nil
            state.shutdownCompletion = nil
            state.shutdownPhase = failureDescription == nil ? .succeeded : .failed
        }
    }

    private func startClientLifetimesWithExclusiveAccess() throws {
        let entries = runtimeState.withLock { state -> [RuntimeEntry] in
            state.shutdownPhase == .idle ? state.runtimeEntries : []
        }
        for entry in entries { try entry.runtime.startLifetime() }
    }

    private func completeStart(failureDescription: String?) {
        guard let failureDescription else {
            runtimeState.withLock { state in
                state.startTask = nil
                if state.shutdownPhase == .idle {
                    state.startPhase = .succeeded
                }
            }
            return
        }
        guard runtimeState.withLock({ $0.shutdownPhase == .idle }) else {
            return
        }
        do {
            try responseStorage.store(ClientRuntimeResponse(error: failureDescription))
        } catch {
            responseStorage.storeError(error)
        }
        runtimeState.withLock { state in
            state.startTask = nil
            if state.shutdownPhase == .idle {
                state.startPhase = .failed
            }
        }
    }

    private static func namespacedStateKey(
        namespace: String,
        localKey: String
    ) -> String {
        stateKeyPrefix(for: namespace) + localKey
    }

    private static func stateKeyPrefix(for value: String) -> String {
        return "\(value.utf8.count):\(value):"
    }

    #if !hasFeature(Embedded)
    private func decode<Request: Decodable>(
        _ type: Request.Type,
        pointer: UInt32,
        length: UInt32
    ) throws -> Request {
        guard let rawPointer = UnsafeRawPointer(bitPattern: Int(pointer)) else {
            throw ClientRuntimeEntrypointError.invalidInputPointer
        }
        let data = Data(bytes: rawPointer, count: Int(length))
        return try JSONDecoder().decode(Request.self, from: data)
    }
    #endif

    private func inputData(pointer: UInt32, length: UInt32) throws -> ClientRuntimeWireData {
        try ClientRuntimeWireDataFactory.copy(pointer: pointer, length: length)
    }
}

public final class ClientBundleRuntimeEntrypoint: Sendable {
    private let state: ClientBundleRuntimeEntrypointState

    public init(registrations: [ClientComponentRegistration]) {
        self.state = ClientBundleRuntimeEntrypointState(registrations: registrations)
    }

    init(
        registrations: [ClientComponentRegistration],
        domHost: (any ClientRuntimeAtomicStyleHost)?,
        responseStorage: ClientRuntimeResponseStorage = ClientRuntimeResponseStorage()
    ) {
        self.state = ClientBundleRuntimeEntrypointState(
            registrations: registrations,
            domHost: domHost,
            responseStorage: responseStorage
        )
    }

    deinit {
        state.detach()
    }

    public func allocate(byteCount: UInt32) -> UInt32 {
        state.allocate(byteCount: byteCount)
    }

    public func deallocate(pointer: UInt32, byteCount: UInt32) {
        state.deallocate(pointer: pointer, byteCount: byteCount)
    }

    public func bootstrap(pointer: UInt32, length: UInt32) -> UInt32 {
        state.bootstrap(pointer: pointer, length: length)
    }

    public func dispatchEvent(pointer: UInt32, length: UInt32) -> UInt32 {
        state.dispatchEvent(pointer: pointer, length: length)
    }

    public func snapshotState() -> UInt32 {
        state.snapshotState()
    }

    func snapshotStateValue() throws -> ClientRuntimeStateSnapshot {
        try state.snapshotStateValue()
    }

    public func restoreState(pointer: UInt32, length: UInt32) -> UInt32 {
        state.restoreState(pointer: pointer, length: length)
    }

    public func responseLength() -> UInt32 {
        state.responseLength()
    }

    public func copyResponse(pointer: UInt32, capacity: UInt32) -> UInt32 {
        state.copyResponse(pointer: pointer, capacity: capacity)
    }

    public func freeResponse() {
        state.freeResponse()
    }

    public func start() -> UInt32 {
        state.start()
    }

    public func startStatus() -> UInt32 {
        state.startStatus()
    }

    public func shutdown() -> UInt32 {
        state.shutdown()
    }

    public func shutdownStatus() -> UInt32 {
        state.shutdownStatus()
    }

    func bootstrapStatus(_ request: ClientRuntimeBootstrapRequest) -> UInt32 {
        state.bootstrapStatus(request)
    }

    func dispatchStatus(_ request: ClientRuntimeEventRequest) -> UInt32 {
        state.dispatchStatus(request)
    }

    func copyResponse(to destination: UnsafeMutableRawPointer, capacity: Int) -> Int {
        state.copyResponse(to: destination, capacity: capacity)
    }

    func bootstrap(_ request: ClientRuntimeBootstrapRequest) throws -> ClientRuntimeResponse {
        try state.bootstrap(request)
    }

    func dispatch(_ request: ClientRuntimeEventRequest) throws -> ClientRuntimeResponse {
        try state.dispatch(request)
    }
}

fileprivate enum ClientComponentUpdate: Sendable {
    case invalidated
    case failed(String)
}

fileprivate protocol RegisteredClientRuntime: AnyObject, Sendable {
    var componentID: ComponentID { get }
    func installAsynchronousUpdateHandler(
        _ handler: @escaping @Sendable (ComponentID, ClientComponentUpdate) async throws -> Void
    )
    func bootstrap(_ request: ClientRuntimeBootstrapRequest) throws -> ClientRuntimeResponse
    func startLifetime() throws
    func synchronizeDocument(_ index: BrowserHydrationIndex) throws
    func flushStateChanges() throws -> ClientRuntimeResponse
    func dispatch(_ request: ClientRuntimeEventRequest) throws -> ClientRuntimeResponse
    func snapshotState() throws -> ClientRuntimeStateSnapshot
    func restoreState(_ snapshot: ClientRuntimeStateSnapshot) throws
    func detach()
    func requestShutdown() throws -> ActorSystemTermination?
}

private final class ClientRegisteredRuntimeState<Root: Component>: Sendable {
    typealias AsynchronousUpdateHandler = @Sendable (
        ComponentID,
        ClientComponentUpdate
    ) async throws -> Void

    private struct UpdateState: Sendable {
        var handler: AsynchronousUpdateHandler?
        var task: Task<Void, Never>?
        var failureDescription: String?
        var isShutdown = false
        var isDispatching = false
    }

    let componentID: ComponentID
    private let typeName: String
    private let stateStore: StateStore
    private let bridge: ClientRuntimeBridge<Root>
    private let updateState = Mutex(UpdateState())

    init(
        typeName: String,
        componentID: ComponentID,
        stateStore: StateStore,
        bridge: ClientRuntimeBridge<Root>
    ) {
        self.typeName = typeName
        self.componentID = componentID
        self.stateStore = stateStore
        self.bridge = bridge
    }

    func installAsynchronousUpdateHandler(
        _ handler: @escaping AsynchronousUpdateHandler
    ) {
        updateState.withLock { state in
            state.handler = handler
        }
    }

    func bootstrap(_ request: ClientRuntimeBootstrapRequest) throws -> ClientRuntimeResponse {
        try requireNoAsynchronousFailure()
        let response = try bridge.bootstrap(request)
        stateStore.setInvalidationHandler { _ in
            self.stateStoreDidInvalidate()
        }
        return response
    }

    func startLifetime() throws { try bridge.startLifetime() }
    func synchronizeDocument(_ index: BrowserHydrationIndex) throws { try bridge.synchronizeDocument(index) }
    func flushStateChanges() throws -> ClientRuntimeResponse {
        try requireNoAsynchronousFailure()
        return try bridge.flushStateChanges()
    }

    func dispatch(_ request: ClientRuntimeEventRequest) throws -> ClientRuntimeResponse {
        try requireNoAsynchronousFailure()
        updateState.withLock { $0.isDispatching = true }
        defer {
            updateState.withLock { $0.isDispatching = false }
            if !stateStore.dirtyComponents().isEmpty { stateStoreDidInvalidate() }
        }
        return try bridge.dispatch(request)
    }

    func snapshotState() throws -> ClientRuntimeStateSnapshot {
        try requireNoAsynchronousFailure()
        return try bridge.snapshotState()
    }

    func restoreState(_ snapshot: ClientRuntimeStateSnapshot) throws {
        try requireNoAsynchronousFailure()
        try bridge.restoreState(snapshot)
    }

    func requestShutdown() throws -> ActorSystemTermination? {
        let updateTask = detach()
        guard let updateTask else {
            return try bridge.requestShutdown()
        }
        let bridge = bridge
        return ActorSystemTermination(operation: {
            await updateTask.value
            try await bridge.shutdown()
        })
    }

    func detach() -> Task<Void, Never>? {
        stateStore.setInvalidationHandler(nil)
        let updateTask = updateState.withLock { state -> Task<Void, Never>? in
            guard !state.isShutdown else {
                state.handler = nil
                let task = state.task
                state.task = nil
                return task
            }
            state.isShutdown = true
            state.handler = nil
            let task = state.task
            state.task = nil
            return task
        }
        updateTask?.cancel()
        do { try bridge.endLifetime() }
        catch {
            let failure = "Client lifetime teardown was rejected by the runtime access gate"
            updateState.withLock { $0.failureDescription = failure }
            #if os(WASI)
            JavaScriptKitBrowserRuntime.reportAsynchronousUpdateFailure(failure)
            #else
            print(failure)
            #endif
        }
        return updateTask
    }

    deinit {
        _ = detach()
    }

    private func requireNoAsynchronousFailure() throws {
        if let failureDescription = updateState.withLock({ $0.failureDescription }) {
            throw ClientRuntimeBridgeError.asynchronousUpdateFailed(failureDescription)
        }
    }

    private func stateStoreDidInvalidate() {
        updateState.withLock { state in
            guard !state.isShutdown, !state.isDispatching, state.task == nil else {
                return
            }
            state.task = Task {
                await Task.yield()
                await self.performScheduledUpdate()
            }
        }
    }

    private func performScheduledUpdate() async {
        guard !Task.isCancelled else {
            finishScheduledUpdate(rescheduleIfDirty: false)
            return
        }
        guard !stateStore.dirtyComponents().isEmpty else {
            finishScheduledUpdate(rescheduleIfDirty: true)
            return
        }
        do {
            let handler = updateState.withLock { $0.handler }
            guard let handler else {
                throw ClientRuntimeBridgeError.asynchronousUpdateFailed(
                    "No asynchronous update owner is installed for \(typeName)"
                )
            }
            try await handler(componentID, .invalidated)
            finishScheduledUpdate(rescheduleIfDirty: true)
        } catch ClientRuntimeAccessError.concurrentOperation {
            finishScheduledUpdate(rescheduleIfDirty: true)
        } catch {
            #if hasFeature(Embedded)
            let failureDescription = "SwiftHTML Embedded WASM asynchronous update failed"
            #else
            let failureDescription = String(describing: error)
            #endif
            let handler = updateState.withLock { state -> AsynchronousUpdateHandler? in
                state.failureDescription = failureDescription
                return state.handler
            }
            if let handler {
                do {
                    try await handler(
                        componentID,
                        .failed(failureDescription)
                    )
                } catch {
                    // The original failure remains stored and is surfaced by the
                    // next runtime operation; shutdown may concurrently detach
                    // the host before this diagnostic response is delivered.
                }
            }
            finishScheduledUpdate(rescheduleIfDirty: false)
        }
    }

    private func finishScheduledUpdate(rescheduleIfDirty: Bool) {
        let shouldReschedule = updateState.withLock { state -> Bool in
            state.task = nil
            return rescheduleIfDirty && !state.isShutdown
        }
        if shouldReschedule, !stateStore.dirtyComponents().isEmpty {
            stateStoreDidInvalidate()
        }
    }
}

private final class ClientRegisteredRuntime<Root: Component>: RegisteredClientRuntime {
    private let state: ClientRegisteredRuntimeState<Root>

    init(
        typeName: String,
        componentID: ComponentID,
        stateStore: StateStore,
        bridge: ClientRuntimeBridge<Root>
    ) {
        self.state = ClientRegisteredRuntimeState(
            typeName: typeName,
            componentID: componentID,
            stateStore: stateStore,
            bridge: bridge
        )
    }

    deinit {
        _ = state.detach()
    }

    var componentID: ComponentID {
        state.componentID
    }

    func installAsynchronousUpdateHandler(
        _ handler: @escaping @Sendable (ComponentID, ClientComponentUpdate) async throws -> Void
    ) {
        state.installAsynchronousUpdateHandler(handler)
    }

    func bootstrap(_ request: ClientRuntimeBootstrapRequest) throws -> ClientRuntimeResponse {
        try state.bootstrap(request)
    }

    func startLifetime() throws { try state.startLifetime() }
    func synchronizeDocument(_ index: BrowserHydrationIndex) throws { try state.synchronizeDocument(index) }
    func flushStateChanges() throws -> ClientRuntimeResponse { try state.flushStateChanges() }

    func dispatch(_ request: ClientRuntimeEventRequest) throws -> ClientRuntimeResponse {
        try state.dispatch(request)
    }

    func snapshotState() throws -> ClientRuntimeStateSnapshot {
        try state.snapshotState()
    }

    func restoreState(_ snapshot: ClientRuntimeStateSnapshot) throws {
        try state.restoreState(snapshot)
    }

    func detach() {
        _ = state.detach()
    }

    func requestShutdown() throws -> ActorSystemTermination? {
        try state.requestShutdown()
    }
}
