import SwiftWebCore
import Synchronization
import Testing

struct PageLoadCacheTests {
    private enum Failure: Error { case offline }

    @Test func modelsRequireTheSamePublicInputAndPublication() async throws {
        let state = Mutex((stamp: Optional("a"), reads: 0, checks: 0))
        let cache = PageLoadCache<[String], String>(capacity: 2, currentRevision: {
            state.withLock { $0.checks += 1; return $0.stamp }
        }, revision: { $0.isEmpty ? nil : $0 })
        @Sendable func read(_ key: [String]) async throws -> String {
            state.withLock { $0.reads += 1; return $0.stamp ?? "" }
        }
        let key = ["id", "ja", "today"]
        _ = try await cache.resolve(key, load: read)
        #expect(state.withLock { $0.checks } == 0)
        let first = try await cache.resolve(key, load: read)
        #expect(first == "a")
        #expect(state.withLock { $0.reads } == 1)
        state.withLock { $0.stamp = "b" }
        let changed = try await cache.resolve(key, load: read)
        #expect(changed == "b")
        _ = try await cache.resolve(["id", "en", "today"], load: read)
        _ = try await cache.resolve(["id", "ja", "tomorrow"], load: read)
        _ = try await cache.resolve(key, load: read)
        #expect(state.withLock { $0.reads } == 5)
        state.withLock { $0.stamp = nil }
        _ = try await cache.resolve(key, load: read)
        _ = try await cache.resolve(key, load: read)
        #expect(state.withLock { $0.reads } == 7)
    }

    @Test func unavailableAuthorityCannotServeStaleContent() async throws {
        let cache = PageLoadCache<Int, String>(capacity: 1, currentRevision: { throw Failure.offline }, revision: { $0 })
        _ = try await cache.resolve(1) { _ in "a" }
        await #expect(throws: Failure.offline) {
            try await cache.resolve(1) { _ in "b" }
        }
        await #expect(throws: Failure.offline) {
            try await cache.resolve(2) { _ in throw Failure.offline }
        }
        let value = try await cache.resolve(2) { _ in "c" }
        #expect(value == "c")
    }
}

extension PageLoadCacheTests {
    @Test func cancellationDuringReadDoesNotPublishTheResult() async throws {
        let cache = PageLoadCache<Int, String>(capacity: 1, currentRevision: { "a" }, revision: { $0 })
        let request = Task {
            try await cache.resolve(1) { _ in
                withUnsafeCurrentTask { $0?.cancel() }
                return "a"
            }
        }
        await #expect(throws: PageLoadError.cancelled) { try await request.value }
        let fresh = try await cache.resolve(1) { _ in "b" }
        #expect(fresh == "b")
    }

    @Test func concurrentReadersNeverCrossInputBoundaries() async throws {
        let cache = PageLoadCache<Int, Int>(capacity: 4, currentRevision: { "active" }, revision: { _ in "active" })
        let mismatches = try await withThrowingTaskGroup(of: Bool.self) { group in
            for index in 0..<48 {
                group.addTask {
                    let key = index % 6
                    let value = try await cache.resolve(key) { id in
                        await Task.yield()
                        return id
                    }
                    return value != key
                }
            }
            var failures = 0
            for try await mismatch in group where mismatch { failures += 1 }
            return failures
        }
        #expect(mismatches == 0)
    }
}
