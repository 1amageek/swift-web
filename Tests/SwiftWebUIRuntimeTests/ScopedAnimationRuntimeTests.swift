import SwiftHTML
import SwiftWebUI
import Synchronization
@testable import SwiftWebUIRuntime
import Testing

private struct PresentationCounter: ClientComponent {
    @State private var animated = 0
    @State private var plain = 0
    let updatesAsynchronously: Bool

    var content: some Component {
        let animated = $animated
        let plain = $plain
        let update: @Sendable () -> Void = {
            withAnimation(.linear(duration: 0.8)) { animated.wrappedValue += 1 }
            plain.wrappedValue += 1
        }
        button(.onClick {
            if updatesAsynchronously { Task { update() } }
            else { update() }
        }) { "Update" }
        output { "\(animated.wrappedValue):\(plain.wrappedValue)" }
    }
}

private final class PresentationRecordingHost: ClientRuntimeAtomicStyleHost {
    struct Update: Sendable {
        let batch: BrowserDOMCommandBatch
        let animation: TransactionAnimation?
    }
    private let updates = Mutex<[Update]>([])
    func apply(_ batch: BrowserDOMCommandBatch, currentIndex: BrowserHydrationIndex) {
        apply(batch, currentIndex: currentIndex, animation: nil)
    }
    func apply(_ batch: BrowserDOMCommandBatch, currentIndex: BrowserHydrationIndex, animation: TransactionAnimation?) {
        updates.withLock { $0.append(Update(batch: batch, animation: animation)) }
    }
    func applyAtomicStyleRules(_ rules: [ClientRuntimeAtomicStyleRule]) {}
    func reset() { updates.withLock { $0.removeAll() } }
    var recorded: [Update] { updates.withLock { $0 } }
}

@Suite struct ScopedAnimationRuntimeTests {
    @Test(.timeLimit(.minutes(1)), arguments: [false, true])
    func bundleRetainsTimingAndFinalState(updatesAsynchronously: Bool) async throws {
        let index = PresentationCounter(updatesAsynchronously: updatesAsynchronously)
            .renderArtifact().browserHydrationIndex()
        let component = try #require(index.components.first)
        let handler = try #require(index.handlers.first)
        let host = PresentationRecordingHost()
        let entrypoint = ClientBundleRuntimeEntrypoint(registrations: [
            ClientComponentRegistration(PresentationCounter.self) { _ in
                PresentationCounter(updatesAsynchronously: updatesAsynchronously)
            }
        ], domHost: host)
        _ = try entrypoint.bootstrap(ClientRuntimeBootstrapRequest(
            hydrationIndex: index,
            location: ClientRuntimeBootstrapLocation(href: "/", search: "")
        ))
        host.reset()
        let response = try entrypoint.dispatch(ClientRuntimeEventRequest(
            handlerID: handler.handlerID, event: DOMEvent(), componentID: component.id
        ))
        #expect(response.appliesDOMCommandsInRuntime)
        let deadline = ContinuousClock.now + .seconds(5)
        while !host.recorded.contains(where: { update in
            update.batch.commands.contains { if case .updateText(_, "1:1") = $0 { return true }; return false }
        }), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(1)) }
        let updates = host.recorded.filter { !$0.batch.isEmpty }
        #expect(updates.contains { $0.animation?.durationMilliseconds == 800 })
        #expect(updates.contains { update in
            update.animation == nil && update.batch.commands.contains {
                if case .updateText(_, "1:1") = $0 { return true }; return false
            }
        })
        var status = entrypoint.shutdown()
        let shutdownDeadline = ContinuousClock.now + .seconds(5)
        while status == 2, ContinuousClock.now < shutdownDeadline {
            await Task.yield()
            status = entrypoint.shutdown()
        }
        #expect(status == 3 || status == 0)
        while entrypoint.shutdownStatus() == 3, ContinuousClock.now < shutdownDeadline {
            try await Task.sleep(for: .milliseconds(1))
        }
        #expect(entrypoint.shutdownStatus() == 0)
    }
}
