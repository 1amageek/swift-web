import SwiftHTML
import SwiftWebUI
@testable import SwiftWebUIRuntime
import Testing
import Synchronization
import Foundation

private struct FirstDocumentControls: ClientComponent {
    let gate: MountedMutationGate?
    init(gate: MountedMutationGate? = nil) { self.gate = gate }
    @State private var expanded = false
    @State private var count = 0
    var content: some Component {
        section {
            button(.id("first-expand"), .onClick {
                if let gate { Task { await gate.wait(); expanded = true } }
                else { expanded = true }
            }) { "First" }
            if expanded {
                button(.id("first-action"), .onClick { count += 1 }) { "First count:\(count)" }
            }
        }
    }
}
private struct SecondDocumentControls: ClientComponent {
    let gate: MountedMutationGate?
    init(gate: MountedMutationGate? = nil) { self.gate = gate }
    @State private var expanded = false
    @State private var count = 0
    var content: some Component {
        section {
            button(.id("second-expand"), .onClick {
                if let gate { Task { await gate.wait(); expanded = true } }
                else { expanded = true }
            }) { "Second" }
            if expanded {
                button(.id("second-action"), .onClick { count += 1 }) { "Second count:\(count)" }
            }
        }
    }
}
private struct IndependentDocumentControls: Component {
    let first: MountedMutationGate?
    let second: MountedMutationGate?
    init(first: MountedMutationGate? = nil, second: MountedMutationGate? = nil) { self.first = first; self.second = second }
    var content: some Component { div { FirstDocumentControls(gate: first); SecondDocumentControls(gate: second) } }
}
private actor MountedMutationGate {
    private var open = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    func wait() async {
        if open { return }
        await withCheckedContinuation { waiters.append($0) }
    }
    func release() {
        open = true
        let pending = waiters
        waiters.removeAll()
        for waiter in pending { waiter.resume() }
    }
}
private final class MountedDocumentHost: ClientRuntimeAtomicStyleHost {
    private let inserted = Mutex<[String]>([])
    func apply(_ batch: BrowserDOMCommandBatch, currentIndex: BrowserHydrationIndex) {
        let html = batch.commands.compactMap { command -> String? in
            if case .insertHTML(_, _, let value) = command { return value }
            return nil
        }
        inserted.withLock { $0.append(contentsOf: html) }
    }
    func contains(_ id: String) -> Bool { inserted.withLock { $0.contains { $0.contains("id=\"" + id + "\"") } } }
}

@Suite
struct MountedDocumentTests {
    @Test("Sibling insertions retain membership and dispatch repeated local handlers to their own control", .timeLimit(.minutes(1)))
    func siblingInsertions() async throws {
        let server = IndependentDocumentControls().renderArtifact().browserHydrationIndex()
        let runtime = ClientBundleRuntimeEntrypoint(registrations: [
            ClientComponentRegistration(FirstDocumentControls.self) { _ in FirstDocumentControls() },
            ClientComponentRegistration(SecondDocumentControls.self) { _ in SecondDocumentControls() }
        ])
        _ = try runtime.bootstrap(.init(hydrationIndex: server, location: .init(href: "/", search: "")))
        var index = server
        for id in ["first-expand", "second-expand", "first-action", "second-action"] {
            let node = try #require(index.nodes.first { $0.attributes.contains { $0.name == "id" && $0.value == id } })
            let handler = try #require(index.handlers.first { $0.nodeID == node.id && $0.eventName == "click" })
            let response = try runtime.dispatch(.init(handlerID: handler.handlerID,
                event: .init(metadata: ["swiftweb.targetNode": String(node.id.rawValue), "swiftweb.eventName": "click"])))
            index = try #require(response.hydrationIndex)
            #expect(Set(index.nodes.map(\.id)).count == index.nodes.count)
            if id == "second-expand" {
                #expect(index.nodes.contains { $0.attributes.contains { $0.name == "id" && $0.value == "first-action" } })
            }
        }
        #expect(index.nodes.contains { $0.text == "First count:1" })
        #expect(index.nodes.contains { $0.text == "Second count:1" })
        let deadline = ContinuousClock.now + .seconds(5)
        var status = runtime.shutdown()
        while status == 2 && ContinuousClock.now < deadline { await Task.yield(); status = runtime.shutdown() }
        while status == 3 && ContinuousClock.now < deadline { await Task.yield(); status = runtime.shutdownStatus() }
        #expect(status == 0)
    }
    @Test("Scheduled siblings allocate only after document admission", .timeLimit(.minutes(1)))
    func scheduledSiblingInsertions() async throws {
        let first = MountedMutationGate(), second = MountedMutationGate(), host = MountedDocumentHost()
        var index = IndependentDocumentControls(first: first, second: second).renderArtifact().browserHydrationIndex()
        let runtime = ClientBundleRuntimeEntrypoint(registrations: [
            ClientComponentRegistration(FirstDocumentControls.self) { _ in FirstDocumentControls(gate: first) },
            ClientComponentRegistration(SecondDocumentControls.self) { _ in SecondDocumentControls(gate: second) }
        ], domHost: host)
        _ = try runtime.bootstrap(.init(hydrationIndex: index, location: .init(href: "/", search: "")))
        for id in ["first-expand", "second-expand"] {
            let node = try #require(index.nodes.first { $0.attributes.contains { $0.name == "id" && $0.value == id } })
            let handler = try #require(index.handlers.first { $0.nodeID == node.id && $0.eventName == "click" })
            let update = try runtime.dispatch(.init(handlerID: handler.handlerID, event: .init(metadata: ["swiftweb.targetNode": String(node.id.rawValue), "swiftweb.eventName": "click"])))
            index = try #require(update.hydrationIndex)
        }
        let deadline = ContinuousClock.now + .seconds(5)
        await first.release()
        while !host.contains("first-action") && ContinuousClock.now < deadline { await Task.yield() }
        #expect(host.contains("first-action"))
        await second.release()
        while !host.contains("second-action") && ContinuousClock.now < deadline { await Task.yield() }
        #expect(host.contains("second-action"))
        let node = try #require(index.nodes.first { $0.attributes.contains { $0.name == "id" && $0.value == "first-expand" } })
        let handler = try #require(index.handlers.first { $0.nodeID == node.id })
        var updated: ClientRuntimeResponse?
        while updated == nil && ContinuousClock.now < deadline {
            do { updated = try runtime.dispatch(.init(handlerID: handler.handlerID, event: .init(metadata: ["swiftweb.targetNode": String(node.id.rawValue), "swiftweb.eventName": "click"]))) }
            catch ClientRuntimeAccessError.concurrentOperation { await Task.yield() }
        }
        index = try #require(updated?.hydrationIndex)
        for id in ["first-action", "second-action"] {
            #expect(index.nodes.contains { $0.attributes.contains { $0.name == "id" && $0.value == id } }, "Missing \(id) after dispatch")
        }
        #expect(Set(index.nodes.map(\.id)).count == index.nodes.count)
        var status = runtime.shutdown()
        while status == 2 && ContinuousClock.now < deadline { await Task.yield(); status = runtime.shutdown() }
        while status == 3 && ContinuousClock.now < deadline { await Task.yield(); status = runtime.shutdownStatus() }
        #expect(status == 0)
    }

}
