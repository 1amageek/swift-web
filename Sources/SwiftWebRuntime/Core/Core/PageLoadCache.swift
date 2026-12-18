import Synchronization

/// One owner per public projection and authority. Input must describe every public
/// variation. Never use a model containing user data, tokens or request handles.
public final class PageLoadCache<Input: Equatable & Sendable, Model: Sendable>: Sendable {
    private final class Entry: Sendable {
        init(input: Input, revision: String, model: Model) {
            self.input = input
            self.revision = revision
            self.model = model
        }
        let input: Input
        let revision: String
        let model: Model
    }

    private enum Outcome: Sendable {
        case loaded(Entry)
        case retry
        case unshared
        case failed(any Error)
    }

    private final class Ticket: Sendable {}
    private struct Waiter: Sendable {
        let ticket: Ticket
        let continuation: CheckedContinuation<Outcome, Never>
    }

    private struct Flight: Sendable {
        let input: Input
        let ticket: Ticket
        var waiters: [Waiter] = []
    }

    private struct State: Sendable {
        var entries: [Entry] = []
        var flights: [Flight] = []
    }

    private enum Selection {
        case validate(Entry)
        case wait(Ticket)
        case load(Ticket)
    }

    private let state = Mutex(State())
    private let capacity: Int
    private let currentRevision: @Sendable () async throws -> String?
    private let revision: @Sendable (Model) -> String?

    public init(capacity: Int,
                currentRevision: @escaping @Sendable () async throws -> String?,
                revision: @escaping @Sendable (Model) -> String?) {
        precondition(capacity > 0)
        self.capacity = capacity
        self.currentRevision = currentRevision
        self.revision = revision
    }

    /// The loader reads one authoritative snapshot. Only a potential hit
    /// requires a separate freshness check. No lock spans a call to the loader or revision authority.
    public func resolve(_ input: Input, load: @Sendable (Input) async throws -> Model) async throws -> Model {
        var rejected: Entry?
        while !Task.isCancelled {
            let selection = state.withLock { state -> Selection in
                if let index = state.entries.firstIndex(where: { $0.input == input }) {
                    let candidate = state.entries[index]
                    guard candidate === rejected else { return .validate(candidate) }
                    state.entries.remove(at: index)
                }
                if let flight = state.flights.first(where: { $0.input == input }) {
                    return .wait(flight.ticket)
                }
                let ticket = Ticket()
                state.flights.append(Flight(input: input, ticket: ticket))
                return .load(ticket)
            }
            let candidate: Entry
            switch selection {
            case .validate(let entry):
                candidate = entry
            case .wait(let ticket):
                let result = await wait(for: ticket)
                guard !Task.isCancelled else { throw PageLoadError.cancelled }
                switch result {
                case .retry: continue
                case .failed(let error): throw error
                case .loaded(let entry): candidate = entry
                case .unshared:
                    let model = try await load(input)
                    guard !Task.isCancelled else { throw PageLoadError.cancelled }
                    return model
                }
            case .load(let ticket):
                do {
                    let model = try await load(input)
                    guard !Task.isCancelled else { throw PageLoadError.cancelled }
                    if let stamp = revision(model), !stamp.isEmpty {
                        finish(ticket, with: .loaded(Entry(input: input, revision: stamp, model: model)))
                    } else {
                        finish(ticket, with: .unshared)
                    }
                    return model
                } catch {
                    finish(ticket, with: Task.isCancelled ? .retry : .failed(error))
                    throw error
                }
            }

            // The publication may have changed while this request was waiting.
            let active = try await currentRevision()
            guard !Task.isCancelled else { throw PageLoadError.cancelled }
            guard active == candidate.revision else {
                rejected = candidate
                continue
            }
            state.withLock { state in
                if let index = state.entries.firstIndex(where: { $0 === candidate }),
                   index != state.entries.count - 1 {
                    state.entries.remove(at: index)
                    state.entries.append(candidate)
                }
            }
            return candidate.model
        }
        throw PageLoadError.cancelled
    }

    private func wait(for ticket: Ticket) async -> Outcome {
        let subscriber = Ticket()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let registered = state.withLock { state in
                    guard !Task.isCancelled,
                          let index = state.flights.firstIndex(where: { $0.ticket === ticket }) else { return false }
                    state.flights[index].waiters.append(Waiter(ticket: subscriber, continuation: continuation))
                    return true
                }
                if !registered { continuation.resume(returning: .retry) }
            }
        } onCancel: {
            let removed = self.state.withLock { state -> Waiter? in
                guard let index = state.flights.firstIndex(where: { $0.ticket === ticket }),
                      let offset = state.flights[index].waiters.firstIndex(where: { $0.ticket === subscriber }) else { return nil }
                return state.flights[index].waiters.remove(at: offset)
            }
            removed?.continuation.resume(returning: .retry)
        }
    }

    private func finish(_ ticket: Ticket, with result: Outcome) {
        let retired = state.withLock { state -> (Flight, Entry?) in
            guard let index = state.flights.firstIndex(where: { $0.ticket === ticket }) else {
                preconditionFailure("A page load must complete exactly once")
            }
            let flight = state.flights.remove(at: index)
            var evicted: Entry?
            if case .loaded(let entry) = result {
                if state.entries.count == capacity { evicted = state.entries.removeFirst() }
                state.entries.append(entry)
            }
            return (flight, evicted)
        }
        for waiter in retired.0.waiters { waiter.continuation.resume(returning: result) }
    }
}
