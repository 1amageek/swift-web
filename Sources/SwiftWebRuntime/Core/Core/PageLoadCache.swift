import Synchronization

/// One owner per public projection and authority. Input must describe every public
/// variation. Never use a model containing user data, tokens or request handles.
public final class PageLoadCache<Input: Equatable & Sendable, Model: Sendable>: Sendable {
    private struct Entry: Sendable {
        let input: Input
        let revision: String
        let model: Model
    }

    private let entries = Mutex<[Entry]>([])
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
        let snapshot = entries.withLock { $0 }
        if let candidate = snapshot.last(where: { $0.input == input }) {
            let active = try await currentRevision()
            if Task.isCancelled { throw PageLoadError.cancelled }
            if active == candidate.revision { return candidate.model }
        }
        let model = try await load(input)
        if Task.isCancelled { throw PageLoadError.cancelled }
        if let stamp = revision(model), !stamp.isEmpty {
            let entry = Entry(input: input, revision: stamp, model: model)
            entries.withLock { values in
                if values.count == capacity { values.removeFirst() }
                values.append(entry)
            }
        }
        return model
    }
}
