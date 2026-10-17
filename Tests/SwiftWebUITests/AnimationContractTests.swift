import SwiftHTML
import SwiftWebUI
import Testing

private struct ScopedUpdates: ClientComponent {
    @State private var animated = 0
    @State private var plain = 0
    var content: some Component {
        button(.onClick {
            withAnimation(.linear(duration: 0.8)) { animated += 1 }
            plain += 1
        }) { "Update" }
        output { "\(animated):\(plain)" }
            .animation(.easeIn(duration: 0.6), value: animated)
    }
}

private struct BoundControls: ClientComponent {
    @State private var expanded = false
    @State private var presented = false
    var content: some Component {
        Button("Show") { presented.toggle() }
            .popover(isPresented: $presented, arrowEdge: .bottom) { Text("Panel") }
        DisclosureGroup("Expand", isExpanded: $expanded) { Text("Content") }
        output { "\(expanded):\(presented)" }
    }
}

private enum AnimationTestFailure: Error { case expected }

@Suite struct AnimationContractTests {
    @Test(.timeLimit(.minutes(1))) func inheritedTaskDoesNotRetainExpiredTiming() async {
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        let task = withAnimation(.linear(duration: 0.8)) {
            Task {
                for await _ in stream { return Transaction.current?.animation }
                return nil
            }
        }
        continuation.yield(())
        continuation.finish()
        #expect(await task.value == nil)
    }
    @Test func mutationGroupsAndMonitoredValueUseDifferentContracts() throws {
        var session = try HydrationRuntimeSession(root: ScopedUpdates())
        let handler = try #require(session.artifact.clientHandlers.handlers.first)
        #expect(session.artifact.html.contains("data-swui-animation-revision=\"0\""))
        let update = try session.invoke(handlerID: handler.id)
        #expect(update.steps.count == 2)
        #expect(update.steps[0].animation?.durationMilliseconds == 800)
        #expect(update.steps[1].animation == nil)
        #expect(update.html.contains("data-swui-animation-revision=\"1\""))
        #expect(update.html.contains("1:1"))
        #expect(!update.steps[1].commandBatch.commands.contains { command in
            if case .updateAttributes(_, let attributes) = command {
                return attributes.contains { $0.name == "data-swui-animation-revision" }
            }
            return false
        })
        #expect(!update.html.contains("--swui-animation:"))
    }

    @Test func nestedNilAndThrowRestoreOuterTransactionAndReturnValue() throws {
        let outer = Transaction()
        outer.animation = TransactionAnimation(css: "2s linear 0s", durationMilliseconds: 2000)
        try Transaction.withValue(outer) {
            let result = withAnimation(.linear(duration: 0.8)) {
                #expect(Transaction.current?.animation?.durationMilliseconds == 800)
                withAnimation(nil) { #expect(Transaction.current?.animation == nil) }
                #expect(Transaction.current?.animation?.durationMilliseconds == 800)
                return 42
            }
            #expect(result == 42)
            #expect(Transaction.current === outer)
            do {
                try withAnimation(.linear(duration: 0.4)) { throw AnimationTestFailure.expected }
                Issue.record("Throwing animation body unexpectedly returned")
            } catch AnimationTestFailure.expected {
                #expect(Transaction.current === outer)
            }
        }
        #expect(outer.animation?.durationMilliseconds == 2000)
        #expect(Transaction.current == nil)
    }

    @Test func durationDelayAndSpeedAreLoweredTogether() {
        let html = Text("Timing").animation(.linear(duration: 0.8).delay(0.4).speed(2), value: false).render()
        #expect(html.contains("data-swui-animation=\"0.4s linear 0.2s\""))
        #expect(withAnimation(.linear(duration: 0.8).delay(0.4).speed(2)) {
            Transaction.current?.animation?.durationMilliseconds
        } == 600)
    }

    @Test func nativeToggleWritesActualStateWithoutClickInversionOrFeedback() throws {
        var session = try HydrationRuntimeSession(root: BoundControls())
        let handlers = session.artifact.clientHandlers.handlers
        #expect(handlers.filter { $0.eventName == "click" }.count == 1)
        let toggles = handlers.filter { $0.eventName == "toggle" }
        #expect(toggles.count == 2)
        #expect(session.artifact.html.contains("data-placement=\"top\""))
        let presented = try session.invoke(handlerID: toggles[0].id, event: DOMEvent(metadata: ["newState": "open"]))
        #expect(presented.html.contains("false:true"))
        let expanded = try session.invoke(handlerID: toggles[1].id, event: DOMEvent(metadata: ["open": "true"]))
        #expect(expanded.html.contains("true:true"))
        let repeated = try session.invoke(handlerID: toggles[1].id, event: DOMEvent(metadata: ["open": "true"]))
        #expect(repeated.commandBatch.isEmpty)
        let dismissed = try session.invoke(handlerID: toggles[0].id, event: DOMEvent(metadata: ["newState": "closed"]))
        #expect(dismissed.html.contains("true:false"))
    }
}
