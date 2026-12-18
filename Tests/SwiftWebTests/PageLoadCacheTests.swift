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

extension PageLoadCacheTests {
    @Test func promotionAndRevisionReplacementRetainDistinctKeys() async throws {
        let stamp = Mutex("a")
        let cache = PageLoadCache<Int, String>(capacity: 2, currentRevision: { stamp.withLock { $0 } }, revision: { $0 })
        for key in [1, 2, 1, 3] { _ = try await cache.resolve(key) { _ in "a" } }
        let hot = try await cache.resolve(1) { _ in "evicted" }
        #expect(hot == "a")
        stamp.withLock { $0 = "b" }
        for key in [1, 3, 1] { _ = try await cache.resolve(key) { _ in "b" } }
        stamp.withLock { $0 = "c" }
        _ = try await cache.resolve(1) { _ in "c" }
        stamp.withLock { $0 = "b" }
        let distinct = try await cache.resolve(3) { _ in "evicted" }
        #expect(distinct == "b")
    }

    @Test func overlappingReadsUseOneSlotAndOneLoader() async throws {
        let reads = Mutex(0)
        let cache = PageLoadCache<Int, String>(capacity: 2, currentRevision: { "a" }, revision: { $0 })
        _ = try await cache.resolve(2) { _ in "a" }
        let gate = ReadGate()
        let group = (0..<8).map { _ in
            Task.immediate {
                try await cache.resolve(1) { _ in
                    let first = reads.withLock { calls in calls += 1; return calls == 1 }
                    if first { await gate.block() }
                    return "a"
                }
            }
        }
        await gate.awaitRead()
        await gate.release()
        for request in group {
            let value = try await request.value
            #expect(value == "a")
        }
        #expect(reads.withLock { $0 } == 1)
        let other = try await cache.resolve(2) { _ in "evicted" }
        #expect(other == "a")
    }
}

extension PageLoadCacheTests {
    private actor ReadGate {
        private var blocked: CheckedContinuation<Void, Never>?
        private var listeners: [CheckedContinuation<Void, Never>] = []

        func block() async {
            await withCheckedContinuation { continuation in
                blocked = continuation
                for listener in listeners { listener.resume() }
                listeners.removeAll()
            }
        }

        func awaitRead() async {
            guard blocked == nil else { return }
            await withCheckedContinuation { listeners.append($0) }
        }

        func release() {
            blocked?.resume()
            blocked = nil
        }
    }

    @Test func cancellationDoesNotWaitForOrCancelTheLeader() async throws {
        let gate = ReadGate()
        let cache = PageLoadCache<Int, String>(capacity: 1, currentRevision: { "a" }, revision: { $0 })
        let leader = Task.immediate { try await cache.resolve(1) { _ in await gate.block(); return "a" } }
        await gate.awaitRead()
        let follower = Task.immediate { try await cache.resolve(1) { _ in "unexpected" } }
        follower.cancel()
        await #expect(throws: PageLoadError.cancelled) { try await follower.value }
        let independent = try await cache.resolve(2) { _ in "other" }
        #expect(independent == "other")
        await gate.release()
        let loaded = try await leader.value
        let cached = try await cache.resolve(1) { _ in "unexpected" }
        #expect(cached == loaded)
    }

    @Test func waitersCheckThePublicationAfterAConcurrentRead() async throws {
        let gate = ReadGate()
        let cache = PageLoadCache<Int, String>(capacity: 1, currentRevision: { "new" }, revision: { $0 })
        let first = Task.immediate { try await cache.resolve(1) { _ in await gate.block(); return "old" } }
        await gate.awaitRead()
        let next = Task.immediate { try await cache.resolve(1) { _ in "new" } }
        await gate.release()
        let old = try await first.value
        let changed = try await next.value
        let latest = try await cache.resolve(1) { _ in "unexpected" }
        #expect(old == "old" && changed == "new" && latest == "new")
    }

    @Test func cancellationOfTheLeaderAllowsRetryAndUnstampedResultsStayPrivate() async throws {
        for cancel in [false, true] {
            let gate = ReadGate()
            let cache = PageLoadCache<Int, String>(capacity: 1, currentRevision: { "a" },
                revision: { $0 == "private" ? nil : $0 })
            let leader = Task.immediate { try await cache.resolve(1) { _ in await gate.block(); return "private" } }
            await gate.awaitRead()
            let follower = Task.immediate { try await cache.resolve(1) { _ in "a" } }
            if cancel { leader.cancel() }
            await gate.release()
            if cancel {
                await #expect(throws: PageLoadError.cancelled) { try await leader.value }
            } else {
                let original = try await leader.value
                #expect(original == "private")
            }
            let result = try await follower.value
            #expect(result == "a")
        }
    }

    @Test func failureReleasesTheFlightAndReachesWaiters() async throws {
        let gate = ReadGate()
        let cache = PageLoadCache<Int, String>(capacity: 1, currentRevision: { "a" }, revision: { $0 })
        let leader = Task.immediate { try await cache.resolve(1) { _ in await gate.block(); throw Failure.offline } }
        await gate.awaitRead()
        let waiter = Task.immediate { try await cache.resolve(1) { _ in "unexpected" } }
        await gate.release()
        await #expect(throws: Failure.offline) { try await leader.value }
        await #expect(throws: Failure.offline) { try await waiter.value }
        let fresh = try await cache.resolve(1) { _ in "a" }
        #expect(fresh == "a")
    }
}

extension PageLoadCacheTests {
    @Test func delayedValidationCannotDiscardANewerEntry() async throws {
        let gate = ReadGate()
        let checks = Mutex(0)
        let cache = PageLoadCache<Int, String>(capacity: 1, currentRevision: {
            let first = checks.withLock { calls in calls += 1; return calls == 1 }
            if first { await gate.block() }
            return "new"
        }, revision: { $0 })
        _ = try await cache.resolve(1) { _ in "old" }
        let delayed = Task { try await cache.resolve(1) { _ in "unexpected" } }
        await gate.awaitRead()
        let refreshed = try await cache.resolve(1) { _ in "new" }
        await gate.release()
        let result = try await delayed.value
        #expect(refreshed == "new" && result == "new")
    }
}
