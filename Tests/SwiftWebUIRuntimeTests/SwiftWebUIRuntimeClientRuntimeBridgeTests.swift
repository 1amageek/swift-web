import Foundation
import ActorSystemCore
import SwiftHTML
import SwiftWebActors
import SwiftWebUIRuntime
import Synchronization
import Testing
import SwiftWebUI

private struct WasmBridgeCounter: ClientComponent {
    @State private var value = 0

    var content: some Component {
        button(.type(ButtonType.button), .onClick {
            value += 1
        }) {
            "\(value)"
        }
    }
}

private struct WasmBridgeAnimatedCounter: ClientComponent {
    @State private var value = 0

    var content: some Component {
        button(.type(ButtonType.button), .onClick {
            withAnimation(.easeInOut(duration: 0.3)) {
                value += 1
            }
        }) {
            "\(value)"
        }
    }
}

/// Records the animation the bridge hands to the DOM host, so the end-to-end seam
/// (handler → Transaction → host.apply(animation:)) can be asserted on the host
/// (the production JS host is WASI-only and unobservable from macOS tests).
private final class AnimationRecordingHost: BrowserDOMHost {
    struct Record: Sendable {
        var applyCount = 0
        var lastAnimation: TransactionAnimation?
    }

    let state = Mutex(Record())

    func apply(_ batch: BrowserDOMCommandBatch, currentIndex: BrowserHydrationIndex) {
        state.withLock {
            $0.applyCount += 1
            $0.lastAnimation = nil
        }
    }

    func apply(
        _ batch: BrowserDOMCommandBatch,
        currentIndex: BrowserHydrationIndex,
        animation: TransactionAnimation?
    ) {
        state.withLock {
            $0.applyCount += 1
            $0.lastAnimation = animation
        }
    }
}

private struct WasmBridgeAppendList: ClientComponent {
    @State private var values = [1, 2]

    var content: some Component {
        button(.type(ButtonType.button), .onClick {
            values.append((values.last ?? 0) + 1)
        }) {
            "Append"
        }
        ul {
            ForEach(values, id: { value in value }) { value in
                li {
                    "Item \(value)"
                }
            }
        }
    }
}

private struct WasmBridgeAppendPairList: ClientComponent {
    @State private var entries = ["a0", "u1", "a2"]

    var content: some Component {
        button(.type(ButtonType.button), .onClick {
            let nextIndex = entries.count
            entries = entries + [
                "u\(nextIndex)",
                "a\(nextIndex + 1)",
            ]
        }) {
            "Append pair"
        }
        div {
            ForEach(entries, id: { entry in entry }) { entry in
                HStack(alignment: .bottom, spacing: .small) {
                    VStack(
                        alignment: entry.first == "a" ? .leading : .trailing,
                        spacing: 0
                    ) {
                        Text(entry)
                    }
                }
            }
        }
    }
}

private struct WasmBridgeProperty: Identifiable, Sendable {
    let id: String
    let name: String
    let values: String
}

private struct WasmBridgePropertyRow: Component {
    let property: WasmBridgeProperty

    var content: some Component {
        article {
            h3 {
                property.name
            }
            code {
                property.values
            }
        }
    }
}

private struct WasmBridgePropertySelectionOwner: ClientComponent {
    @State private var selection = "typography"

    private var properties: [WasmBridgeProperty] {
        if selection == "button" {
            return [
                WasmBridgeProperty(id: "title", name: "title", values: "String"),
                WasmBridgeProperty(id: "prominence", name: "prominence", values: ".primary / .secondary"),
                WasmBridgeProperty(id: "action", name: "action", values: "closure / Action"),
            ]
        }
        return [
            WasmBridgeProperty(id: "level", name: "level", values: ".page / .section"),
            WasmBridgeProperty(id: "as", name: "as", values: ".p / .small"),
            WasmBridgeProperty(id: "tone", name: "tone", values: ".normal / .muted"),
        ]
    }

    var content: some Component {
        button(.type(ButtonType.button), .onClick {
            selection = "button"
        }) {
            "Button"
        }
        section {
            ForEach(properties) { property in
                WasmBridgePropertyRow(property: property)
            }
        }
    }
}

private struct WasmBridgeEnvironmentKey: ClientEnvironmentKey {
    static let defaultValue = "default"
}

private extension EnvironmentValues {
    var wasmBridgeValue: String {
        get { self[WasmBridgeEnvironmentKey.self] }
        set { self[WasmBridgeEnvironmentKey.self] = newValue }
    }
}

private struct WasmBridgeEnvironmentReader: ClientComponent {
    @Environment(\.wasmBridgeValue) private var value: String

    var content: some Component {
        span {
            value
        }
    }
}

private struct WasmBridgeScopedEnvironmentRoot: Component {
    let left: String
    let right: String

    var content: some Component {
        div {
            WasmBridgeEnvironmentReader()
                .environment(\.wasmBridgeValue, left)
            WasmBridgeEnvironmentReader()
                .environment(\.wasmBridgeValue, right)
        }
    }
}

private struct WasmBridgeRevealingBadge: ClientComponent {
    @Environment(\.wasmBridgeValue) private var value: String
    @State private var revealed = false

    var content: some Component {
        // Read during server rendering too, so the value enters the snapshot.
        let value = self.value
        return div {
            span {
                revealed ? value : "waiting"
            }
            button(.type(ButtonType.button), .onClick {
                revealed = true
            }) {
                "Reveal"
            }
        }
    }
}

private struct WasmBridgeEnvironmentPage: Component {
    var content: some Component {
        div {
            span {
                "server prefix"
            }
            WasmBridgeRevealingBadge()
        }
    }
}

private enum WasmBridgeHotReloadFixture {
    private static let storage = Mutex("Before")

    static var text: String {
        get { storage.withLock { $0 } }
        set { storage.withLock { $0 = newValue } }
    }
}

private struct WasmBridgeHotReloadComponent: ClientComponent {
    var content: some Component {
        span {
            WasmBridgeHotReloadFixture.text
        }
    }
}

private enum WasmBridgeHotReloadStateFixture {
    private static let storage = Mutex("Before")

    static var text: String {
        get { storage.withLock { $0 } }
        set { storage.withLock { $0 = newValue } }
    }
}

private struct WasmBridgeHotReloadStatefulComponent: ClientComponent {
    @State private var value = 0

    var content: some Component {
        button(.type(ButtonType.button), .onClick {
            value += 1
        }) {
            "\(WasmBridgeHotReloadStateFixture.text) \(value)"
        }
    }
}

private enum WasmBridgeHotReloadStructureFixture {
    private static let storage = Mutex(false)

    static var showsDetail: Bool {
        get { storage.withLock { $0 } }
        set { storage.withLock { $0 = newValue } }
    }
}

private struct WasmBridgeHotReloadStructuralComponent: ClientComponent {
    var content: some Component {
        div {
            span {
                "Stable"
            }
            if WasmBridgeHotReloadStructureFixture.showsDetail {
                p {
                    "Inserted"
                }
            }
        }
    }
}

private struct WasmBridgeReplacementBefore: Component {
    var content: some Component {
        section {
            p {
                "Before replacement"
            }
        }
    }
}

private struct WasmBridgeReplacementAfter: Component {
    var content: some Component {
        section {
            p {
                "After replacement"
            }
        }
    }
}

private struct OriginalPanel: ClientComponent {
    var content: some Component { WasmBridgeReplacementBefore() }
}

private struct ReplacementPanel: ClientComponent {
    var content: some Component { WasmBridgeReplacementAfter() }
}

private struct WasmBridgeComponentReplacement: ClientComponent {
    let replacesPanel: Bool
    @State private var showsAfter = false

    var content: some Component {
        button(.type(ButtonType.button), .onClick {
            showsAfter = true
        }) {
            "Switch"
        }
        if replacesPanel {
            if showsAfter {
                ReplacementPanel()
            } else {
                OriginalPanel()
            }
        } else {
            if showsAfter {
                WasmBridgeReplacementAfter()
            } else {
                WasmBridgeReplacementBefore()
            }
        }
    }
}

private struct WasmBridgeSelectionOwner: ClientComponent {
    @State private var selection = "typography"

    @ComponentBuilder
    var content: some Component {
        button(.type(ButtonType.button), .onClick {
            selection = "color"
        }) {
            "Color & tint"
        }
        h1 {
            selection
        }
        WasmBridgeSelectionChild(selection: selection)
    }
}

private struct WasmBridgeTextareaComposer: ClientComponent {
    @State private var draft = ""
    @State private var submitted = ""

    @ComponentBuilder
    var content: some Component {
        if !submitted.isEmpty {
            p {
                submitted
            }
        }
        TextEditor(text: $draft)
        button(.type(ButtonType.button), .onClick {
            submitted = draft
            draft = ""
        }) {
            "Send"
        }
    }
}

private struct WasmBridgeSelectionChild: Component {
    let selection: String

    @ComponentBuilder
    var content: some Component {
        switch selection {
        case "color":
            div {
                button {
                    "Accent"
                }
                button {
                    "Danger"
                }
            }
        default:
            div {
                h2 {
                    "Page heading"
                }
                p {
                    "Body copy"
                }
            }
        }
    }
}

private struct WasmBridgeMountedRoot: Component {
    var content: some Component {
        div {
            span {
                "server prefix"
            }
            WasmBridgeCounter()
        }
    }
}

private struct WasmBridgeMountedReplacementRoot: Component {
    let replacesPanel: Bool
    var content: some Component {
        div {
            span {
                "server prefix"
            }
            WasmBridgeComponentReplacement(replacesPanel: replacesPanel)
        }
    }
}

private struct WasmBridgeMountedSelectionRoot: Component {
    var content: some Component {
        div {
            span {
                "server prefix"
            }
            WasmBridgeSelectionOwner()
        }
    }
}

private struct WasmBridgeMountedTextareaRoot: Component {
    var content: some Component {
        div {
            span {
                "server prefix"
            }
            WasmBridgeTextareaComposer()
        }
    }
}

private struct WasmBridgeMountedTextareaRootWithTrailingDocumentNodes: Component {
    var content: some Component {
        div {
            WasmBridgeTextareaComposer()
            div {
                ForEach(Array(0..<64), id: { value in value }) { value in
                    span {
                        "outside \(value)"
                    }
                }
            }
        }
    }
}

private struct WasmBridgeMountedRootWithEarlierHandler: Component {
    var content: some Component {
        div {
            button(.type(ButtonType.button), .onClick {}) {
                "server action"
            }
            WasmBridgeCounter()
        }
    }
}

private struct WasmBridgeMountedListRoot: Component {
    var content: some Component {
        div {
            span {
                "server prefix"
            }
            WasmBridgeAppendList()
        }
    }
}

private struct WasmBridgeMountedAppendPairListRoot: Component {
    var content: some Component {
        div {
            span {
                "server prefix"
            }
            WasmBridgeAppendPairList()
        }
    }
}

private struct WasmBridgeMountedPropertySelectionRoot: Component {
    var content: some Component {
        div {
            span {
                "server prefix"
            }
            WasmBridgePropertySelectionOwner()
        }
    }
}

private struct WasmBridgeLargeKeyedList: ClientComponent {
    @State private var values = Array(0..<2_000)

    var content: some Component {
        button(.type(ButtonType.button), .onClick {
            values.reverse()
        }) {
            "Reverse"
        }
        ul {
            ForEach(values, id: { value in value }) { value in
                li { "Large item \(value)" }
            }
        }
    }
}

private struct WasmBridgeMountedLargeKeyedListRoot: Component {
    var content: some Component {
        div {
            WasmBridgeLargeKeyedList()
        }
    }
}

@Suite(.serialized)
struct SwiftWebUIRuntimeClientRuntimeBridgeTests {
    @Test
    func bootstrapRequestCodableSupportsNavigationMode() throws {
        let request = ClientRuntimeBootstrapRequest(
            hydrationIndex: .empty,
            documentNodeIDUpperBound: 128,
            location: ClientRuntimeBootstrapLocation(
                href: "http://127.0.0.1:8080/storyboard/style",
                search: ""
            ),
            mode: .navigation,
            actorBindings: [
                SwiftWebActorBindingRecord(
                    contractKey: "CounterService",
                    actorID: ActorAddress(
                        type: ActorTypeID(high: 1, low: 2),
                        identity: "counter-1"
                    )
                ),
            ]
        )

        let data = try JSONEncoder().encode(request)
        let decoded = try JSONDecoder().decode(ClientRuntimeBootstrapRequest.self, from: data)

        #expect(decoded.mode == .navigation)
        #expect(decoded.documentNodeIDUpperBound == 128)
        #expect(decoded.actorBindings == [
            SwiftWebActorBindingRecord(
                contractKey: "CounterService",
                actorID: ActorAddress(
                    type: ActorTypeID(high: 1, low: 2),
                    identity: "counter-1"
                )
            ),
        ])
        #expect(String(decoding: data, as: UTF8.self).contains("\"mode\":\"navigation\""))
        #expect(String(decoding: data, as: UTF8.self).contains("\"documentNodeIDUpperBound\":128"))
        #expect(String(decoding: data, as: UTF8.self).contains("\"actorBindings\""))
    }

    @Test
    func bridgeBootstrapsAndDispatchesClientStateWithoutServerSession() throws {
        let bridge = ClientRuntimeBridge<WasmBridgeCounter> { _ in
            WasmBridgeCounter()
        }

        let bootstrap = try bridge.bootstrap(
            ClientRuntimeBootstrapRequest(
                hydrationIndex: .empty,
                location: ClientRuntimeBootstrapLocation(
                    href: "http://127.0.0.1:8080/counter?server=8",
                    search: "?server=8"
                )
            )
        )
        let handler = try #require(bootstrap.hydrationIndex?.handlers.first)
        let update = try bridge.dispatch(
            ClientRuntimeEventRequest(
                handlerID: handler.handlerID,
                event: DOMEvent()
            )
        )

        #expect(update.commandBatch?.commands == [
            .updateText(node: HTMLNodeID(0), value: "1"),
        ])
        #expect(update.hydrationIndex?.handlers.map(\.handlerID) == [handler.handlerID])
    }

    @Test
    func dispatchWithAnimationDeliversTheAnimationToTheDOMHost() throws {
        let host = AnimationRecordingHost()
        let bridge = ClientRuntimeBridge<WasmBridgeAnimatedCounter>(domHost: host) { _ in
            WasmBridgeAnimatedCounter()
        }
        let bootstrap = try bridge.bootstrap(
            ClientRuntimeBootstrapRequest(
                hydrationIndex: .empty,
                location: ClientRuntimeBootstrapLocation(
                    href: "http://127.0.0.1:8080/anim",
                    search: ""
                )
            )
        )
        let handler = try #require(bootstrap.hydrationIndex?.handlers.first)
        _ = try bridge.dispatch(
            ClientRuntimeEventRequest(handlerID: handler.handlerID, event: DOMEvent())
        )
        let record = host.state.withLock { $0 }
        #expect(record.applyCount == 1)
        #expect(record.lastAnimation?.css == "0.3s cubic-bezier(0.42, 0, 0.58, 1) 0s")
        #expect(record.lastAnimation?.durationMilliseconds == 300)
    }

    @Test
    func dispatchWithoutWithAnimationDeliversNoAnimationToTheDOMHost() throws {
        let host = AnimationRecordingHost()
        let bridge = ClientRuntimeBridge<WasmBridgeCounter>(domHost: host) { _ in
            WasmBridgeCounter()
        }
        let bootstrap = try bridge.bootstrap(
            ClientRuntimeBootstrapRequest(
                hydrationIndex: .empty,
                location: ClientRuntimeBootstrapLocation(
                    href: "http://127.0.0.1:8080/plain",
                    search: ""
                )
            )
        )
        let handler = try #require(bootstrap.hydrationIndex?.handlers.first)
        _ = try bridge.dispatch(
            ClientRuntimeEventRequest(handlerID: handler.handlerID, event: DOMEvent())
        )
        let record = host.state.withLock { $0 }
        #expect(record.applyCount == 1)
        #expect(record.lastAnimation == nil)
    }

    @Test
    func bridgeCanMountAClientComponentInsideAServerRenderedPage() throws {
        let serverArtifact = WasmBridgeMountedRoot().renderArtifact()
        let serverIndex = serverArtifact.browserHydrationIndex()
        let serverValueNode = try #require(serverIndex.nodes.first { node in
            node.role == .text && node.text == "0"
        })
        let bridge = ClientRuntimeBridge<WasmBridgeCounter>(
            componentMount: ClientComponentMount(WasmBridgeCounter.self)
        ) { _ in
            WasmBridgeCounter()
        }

        let bootstrap = try bridge.bootstrap(
            ClientRuntimeBootstrapRequest(
                hydrationIndex: serverIndex,
                location: ClientRuntimeBootstrapLocation(
                    href: "http://127.0.0.1:8080/counter",
                    search: ""
                )
            )
        )
        let handler = try #require(serverIndex.handlers.first)
        let update = try bridge.dispatch(
            ClientRuntimeEventRequest(
                handlerID: handler.handlerID,
                event: DOMEvent()
            )
        )

        #expect(bootstrap.hydrationIndex == serverIndex)
        #expect(update.hydrationIndex?.handlers.map(\.handlerID) == serverIndex.handlers.map(\.handlerID))
        #expect(update.hydrationIndex?.node(serverValueNode.id)?.text == "1")
        #expect(update.commandBatch?.commands == [
            .updateText(node: serverValueNode.id, value: "1"),
        ])
    }

    @Test
    func bridgeMatchesGeneratedUnqualifiedMountToQualifiedComponentType() throws {
        let serverIndex = WasmBridgeMountedRoot().renderArtifact().browserHydrationIndex()
        let mountedComponent = try #require(serverIndex.components.first { component in
            component.typeName == String(reflecting: WasmBridgeCounter.self)
        })
        let bridge = ClientRuntimeBridge<WasmBridgeCounter>(
            componentMount: ClientComponentMount(
                typeName: "WasmBridgeCounter",
                componentID: mountedComponent.id
            )
        ) { _ in
            WasmBridgeCounter()
        }

        let bootstrap = try bridge.bootstrap(
            ClientRuntimeBootstrapRequest(
                hydrationIndex: serverIndex,
                location: ClientRuntimeBootstrapLocation(
                    href: "http://127.0.0.1:8080/counter",
                    search: ""
                )
            )
        )

        #expect(bootstrap.hydrationIndex == serverIndex)
    }

    @Test
    func bridgeTranslatesMountedHandlerIDsWhenServerPageHasEarlierHandlers() throws {
        let serverArtifact = WasmBridgeMountedRootWithEarlierHandler().renderArtifact()
        let serverIndex = serverArtifact.browserHydrationIndex()
        let counterComponent = try #require(serverIndex.components.first { component in
            component.typeName == String(reflecting: WasmBridgeCounter.self)
        })
        let counterHandler = try #require(serverIndex.handlers.first { binding in
            binding.componentID == counterComponent.id
        })
        let serverValueNode = try #require(serverIndex.nodes.first { node in
            node.role == .text && node.text == "0"
        })
        let serverHandlerIDs = Set(serverIndex.handlers.map(\.handlerID))
        let bridge = ClientRuntimeBridge<WasmBridgeCounter>(
            componentMount: ClientComponentMount(WasmBridgeCounter.self)
        ) { _ in
            WasmBridgeCounter()
        }

        _ = try bridge.bootstrap(
            ClientRuntimeBootstrapRequest(
                hydrationIndex: serverIndex,
                location: ClientRuntimeBootstrapLocation(
                    href: "http://127.0.0.1:8080/counter",
                    search: ""
                )
            )
        )
        let firstUpdate = try bridge.dispatch(
            ClientRuntimeEventRequest(
                handlerID: counterHandler.handlerID,
                event: DOMEvent()
            )
        )
        let secondUpdate = try bridge.dispatch(
            ClientRuntimeEventRequest(
                handlerID: counterHandler.handlerID,
                event: DOMEvent()
            )
        )

        #expect(firstUpdate.commandBatch?.commands == [
            .updateText(node: serverValueNode.id, value: "1"),
        ])
        #expect(firstUpdate.hydrationIndex?.handlers.contains { binding in
            binding.handlerID == counterHandler.handlerID
        } == true)
        #expect(Set(firstUpdate.hydrationIndex?.handlers.map(\.handlerID) ?? []) == serverHandlerIDs)
        #expect(secondUpdate.commandBatch?.commands == [
            .updateText(node: serverValueNode.id, value: "2"),
        ])
        #expect(secondUpdate.hydrationIndex?.handlers.contains { binding in
            binding.handlerID == counterHandler.handlerID
        } == true)
        #expect(Set(secondUpdate.hydrationIndex?.handlers.map(\.handlerID) ?? []) == serverHandlerIDs)
    }

    @Test(arguments: [false, true])
    func bridgeReconcilesMountedContent(replacesPanel: Bool) throws {
        let serverArtifact = WasmBridgeMountedReplacementRoot(replacesPanel: replacesPanel).renderArtifact()
        let serverIndex = serverArtifact.browserHydrationIndex()
        let component = try #require(serverIndex.components.first { component in
            component.typeName == String(reflecting: WasmBridgeComponentReplacement.self)
        })
        let handler = try #require(serverIndex.handlers.first { binding in
            binding.componentID == component.id
        })
        let bridge = ClientRuntimeBridge<WasmBridgeComponentReplacement>(
            componentMount: ClientComponentMount(WasmBridgeComponentReplacement.self)
        ) { _ in
            WasmBridgeComponentReplacement(replacesPanel: replacesPanel)
        }

        _ = try bridge.bootstrap(
            ClientRuntimeBootstrapRequest(
                hydrationIndex: serverIndex,
                location: ClientRuntimeBootstrapLocation(
                    href: "http://127.0.0.1:8080/replacement",
                    search: ""
                )
            )
        )
        let update = try bridge.dispatch(
            ClientRuntimeEventRequest(
                handlerID: handler.handlerID,
                event: DOMEvent()
            )
        )
        let nextIndex = try #require(update.hydrationIndex)
        if !replacesPanel {
            let before = try #require(serverIndex.nodes.first { $0.text == "Before replacement" })
            #expect(update.commandBatch?.commands == [.updateText(node: before.id, value: "After replacement")])
            #expect(nextIndex.node(before.id)?.text == "After replacement")
            try assertCommandTargetsResolve(update)
            return
        }
        let replacement = try #require(update.commandBatch?.commands.compactMap(replacementSubtree).first { item in
            item.html.contains("After replacement")
        })
        let afterText = try #require(nextIndex.nodes.first { node in
            node.role == .text && node.text == "After replacement"
        })
        let afterParent = try #require(afterText.parentID)

        #expect(nextIndex.node(replacement.node)?.role == .component)
        #expect(replacement.html.contains("data-node=\"\(afterParent.rawValue)\""))
        try assertCommandTargetsResolve(update)
    }

    @Test
    func bridgeRebasesNestedChildComponentConditionalReplacement() throws {
        let serverArtifact = WasmBridgeMountedSelectionRoot().renderArtifact()
        let serverIndex = serverArtifact.browserHydrationIndex()
        let component = try #require(serverIndex.components.first { component in
            component.typeName == String(reflecting: WasmBridgeSelectionOwner.self)
        })
        let handler = try #require(serverIndex.handlers.first { binding in
            binding.componentID == component.id
        })
        let bridge = ClientRuntimeBridge<WasmBridgeSelectionOwner>(
            componentMount: ClientComponentMount(WasmBridgeSelectionOwner.self)
        ) { _ in
            WasmBridgeSelectionOwner()
        }

        _ = try bridge.bootstrap(
            ClientRuntimeBootstrapRequest(
                hydrationIndex: serverIndex,
                location: ClientRuntimeBootstrapLocation(
                    href: "http://127.0.0.1:8080/storyboard",
                    search: ""
                )
            )
        )
        let update = try bridge.dispatch(
            ClientRuntimeEventRequest(
                handlerID: handler.handlerID,
                event: DOMEvent()
            )
        )
        let nextIndex = try #require(update.hydrationIndex)
        let replacementHTML = (update.commandBatch?.commands ?? []).compactMap(replacementSubtree).map(\.html).joined()

        #expect(nextIndex.nodes.contains { node in
            node.role == .text && node.text == "Accent"
        })
        #expect(nextIndex.nodes.contains { node in
            node.role == .text && node.text == "Danger"
        })
        #expect(!nextIndex.nodes.contains { node in
            node.role == .text && node.text == "Page heading"
        })
        #expect(replacementHTML.contains("Accent"))
        #expect(replacementHTML.contains("Danger"))
        try assertCommandTargetsResolve(update, currentIndex: serverIndex)
    }

    @Test
    func bridgeKeepsPropertyBoundTextareaTargetsStableAfterInsertedContent() throws {
        let serverArtifact = WasmBridgeMountedTextareaRoot().renderArtifact()
        let serverIndex = serverArtifact.browserHydrationIndex()
        let inputHandler = try #require(serverIndex.handlers.first { binding in
            binding.eventName == "input"
                && serverIndex.node(binding.nodeID)?.name == "textarea"
        })
        let clickHandler = try #require(serverIndex.handlers.first { binding in
            binding.eventName == "click"
                && serverIndex.node(binding.nodeID)?.name == "button"
        })
        let bridge = ClientRuntimeBridge<WasmBridgeTextareaComposer>(
            environmentRegistry: .swiftWebUI,
            componentMount: ClientComponentMount(WasmBridgeTextareaComposer.self)
        ) { _ in
            WasmBridgeTextareaComposer()
        }

        _ = try bridge.bootstrap(
            ClientRuntimeBootstrapRequest(
                hydrationIndex: serverIndex,
                location: ClientRuntimeBootstrapLocation(
                    href: "http://127.0.0.1:8080/textarea",
                    search: ""
                )
            )
        )
        let firstInput = try bridge.dispatch(
            ClientRuntimeEventRequest(
                handlerID: inputHandler.handlerID,
                event: DOMEvent(value: "First")
            )
        )
        let afterFirstInputIndex = try #require(firstInput.hydrationIndex)
        let firstSend = try bridge.dispatch(
            ClientRuntimeEventRequest(
                handlerID: clickHandler.handlerID,
                event: DOMEvent()
            )
        )
        let afterFirstSendIndex = try #require(firstSend.hydrationIndex)
        let secondInput = try bridge.dispatch(
            ClientRuntimeEventRequest(
                handlerID: inputHandler.handlerID,
                event: DOMEvent(value: "Second")
            )
        )
        let afterSecondInputIndex = try #require(secondInput.hydrationIndex)
        let secondSend = try bridge.dispatch(
            ClientRuntimeEventRequest(
                handlerID: clickHandler.handlerID,
                event: DOMEvent()
            )
        )
        let afterSecondSendIndex = try #require(secondSend.hydrationIndex)

        try assertCommandTargetsResolve(firstInput, currentIndex: serverIndex)
        try assertCommandTargetsResolve(firstSend, currentIndex: afterFirstInputIndex)
        try assertCommandTargetsResolve(secondInput, currentIndex: afterFirstSendIndex)
        try assertCommandTargetsResolve(secondSend, currentIndex: afterSecondInputIndex)
        #expect(afterFirstSendIndex.node(inputHandler.nodeID)?.name == "textarea")
        #expect(secondInput.commandBatch?.commands.contains {
            if case .setProperty(let node, "value", "Second") = $0 {
                return node == inputHandler.nodeID
            }
            return false
        } == true)
        #expect(
            afterSecondSendIndex.node(inputHandler.nodeID)?.name == "textarea",
            "commands: \(String(describing: secondSend.commandBatch?.commands))"
        )
        #expect(afterSecondSendIndex.nodes.contains { node in
            node.role == .text && node.text == "Second"
        })
        #expect(secondSend.commandBatch?.commands.contains {
            if case .setProperty(let node, "value", "") = $0 {
                return node == inputHandler.nodeID
            }
            return false
        } == true)
    }

    @Test
    func bridgeAllocatesInsertedMountedNodesAboveDocumentReservationWhenBootstrapIndexIsPruned() throws {
        let fullArtifact = WasmBridgeMountedTextareaRootWithTrailingDocumentNodes().renderArtifact()
        let fullIndex = fullArtifact.browserHydrationIndex()
        let component = try #require(fullIndex.components.first { component in
            component.typeName == String(reflecting: WasmBridgeTextareaComposer.self)
        })
        let prunedIndex = prunedIndex(fullIndex, rootedAt: component.nodeID)
        let documentNodeIDUpperBound = try #require(fullIndex.nodes.map(\.id.rawValue).max())
        let outsideNodeIDs = Set(fullIndex.nodes.map(\.id)).subtracting(prunedIndex.nodes.map(\.id))
        let inputHandler = try #require(prunedIndex.handlers.first { binding in
            binding.eventName == "input"
                && prunedIndex.node(binding.nodeID)?.name == "textarea"
        })
        let clickHandler = try #require(prunedIndex.handlers.first { binding in
            binding.eventName == "click"
                && prunedIndex.node(binding.nodeID)?.name == "button"
        })
        let bridge = ClientRuntimeBridge<WasmBridgeTextareaComposer>(
            environmentRegistry: .swiftWebUI,
            componentMount: ClientComponentMount(WasmBridgeTextareaComposer.self)
        ) { _ in
            WasmBridgeTextareaComposer()
        }

        _ = try bridge.bootstrap(
            ClientRuntimeBootstrapRequest(
                hydrationIndex: prunedIndex,
                documentNodeIDUpperBound: documentNodeIDUpperBound,
                location: ClientRuntimeBootstrapLocation(
                    href: "http://127.0.0.1:8080/textarea",
                    search: ""
                )
            )
        )
        let firstInput = try bridge.dispatch(
            ClientRuntimeEventRequest(
                handlerID: inputHandler.handlerID,
                event: DOMEvent(value: "First")
            )
        )
        let firstSend = try bridge.dispatch(
            ClientRuntimeEventRequest(
                handlerID: clickHandler.handlerID,
                event: DOMEvent()
            )
        )
        let insertedNodeIDs = (firstSend.commandBatch?.commands ?? [])
            .compactMap(insertedHTML)
            .flatMap(dataNodeIDs)

        #expect(!outsideNodeIDs.isEmpty)
        #expect(!insertedNodeIDs.isEmpty)
        #expect(insertedNodeIDs.allSatisfy { $0.rawValue > documentNodeIDUpperBound })
        #expect(insertedNodeIDs.allSatisfy { !outsideNodeIDs.contains($0) })
        try assertCommandTargetsResolve(firstInput, currentIndex: prunedIndex)
        try assertCommandTargetsResolve(firstSend, currentIndex: firstInput.hydrationIndex)
    }

    @Test
    func bridgeHotReloadModeProducesTextPatchForCompatibleComponent() throws {
        WasmBridgeHotReloadFixture.text = "Before"
        let serverArtifact = WasmBridgeHotReloadComponent().renderArtifact()
        let serverIndex = serverArtifact.browserHydrationIndex()
        let textNode = try #require(serverIndex.nodes.first { node in
            node.role == .text && node.text == "Before"
        })
        WasmBridgeHotReloadFixture.text = "After"
        let bridge = ClientRuntimeBridge<WasmBridgeHotReloadComponent>(
            componentMount: ClientComponentMount(WasmBridgeHotReloadComponent.self)
        ) { _ in
            WasmBridgeHotReloadComponent()
        }

        let response = try bridge.bootstrap(
            ClientRuntimeBootstrapRequest(
                hydrationIndex: serverIndex,
                location: ClientRuntimeBootstrapLocation(
                    href: "http://127.0.0.1:8080/storyboard",
                    search: ""
                ),
                mode: .hotReload
            )
        )

        #expect(response.commandBatch?.commands.contains {
            $0 == .updateText(node: textNode.id, value: "After")
        } == true)
    }

    @Test
    func bridgeHotReloadModeProducesStructuralPatchForInsertedNode() throws {
        WasmBridgeHotReloadStructureFixture.showsDetail = false
        let serverArtifact = WasmBridgeHotReloadStructuralComponent().renderArtifact()
        let serverIndex = serverArtifact.browserHydrationIndex()
        WasmBridgeHotReloadStructureFixture.showsDetail = true
        let bridge = ClientRuntimeBridge<WasmBridgeHotReloadStructuralComponent>(
            componentMount: ClientComponentMount(WasmBridgeHotReloadStructuralComponent.self)
        ) { _ in
            WasmBridgeHotReloadStructuralComponent()
        }

        let response = try bridge.bootstrap(
            ClientRuntimeBootstrapRequest(
                hydrationIndex: serverIndex,
                location: ClientRuntimeBootstrapLocation(
                    href: "http://127.0.0.1:8080/storyboard",
                    search: ""
                ),
                mode: .hotReload
            )
        )

        #expect(response.commandBatch?.commands.contains { command in
            if case .insertHTML(_, _, let html) = command {
                return html.contains("Inserted")
            }
            return false
        } == true)
        #expect(response.hydrationIndex?.nodes.contains { node in
            node.role == .text && node.text == "Inserted"
        } == true)
        try assertCommandTargetsResolve(response)
    }

    @Test
    func bridgeHotReloadRestoresStateWhenSchemaMatches() throws {
        WasmBridgeHotReloadStateFixture.text = "Before"
        let serverArtifact = WasmBridgeHotReloadStatefulComponent().renderArtifact()
        let serverIndex = serverArtifact.browserHydrationIndex()
        let oldBridge = ClientRuntimeBridge<WasmBridgeHotReloadStatefulComponent>(
            componentMount: ClientComponentMount(WasmBridgeHotReloadStatefulComponent.self)
        ) { _ in
            WasmBridgeHotReloadStatefulComponent()
        }

        _ = try oldBridge.bootstrap(
            ClientRuntimeBootstrapRequest(
                hydrationIndex: serverIndex,
                location: ClientRuntimeBootstrapLocation(
                    href: "http://127.0.0.1:8080/storyboard",
                    search: ""
                )
            )
        )
        let handler = try #require(serverIndex.handlers.first)
        let incremented = try oldBridge.dispatch(
            ClientRuntimeEventRequest(
                handlerID: handler.handlerID,
                event: DOMEvent()
            )
        )
        let incrementedIndex = try #require(incremented.hydrationIndex)
        let incrementedTextNode = try #require(incremented.commandBatch?.commands.compactMap(textUpdateNode).first)
        let snapshot = try oldBridge.snapshotState()

        WasmBridgeHotReloadStateFixture.text = "After"
        let newBridge = ClientRuntimeBridge<WasmBridgeHotReloadStatefulComponent>(
            componentMount: ClientComponentMount(WasmBridgeHotReloadStatefulComponent.self)
        ) { _ in
            WasmBridgeHotReloadStatefulComponent()
        }

        let response = try newBridge.bootstrap(
            ClientRuntimeBootstrapRequest(
                hydrationIndex: incrementedIndex,
                location: ClientRuntimeBootstrapLocation(
                    href: "http://127.0.0.1:8080/storyboard",
                    search: ""
                ),
                mode: .hotReload,
                stateSnapshot: snapshot
            )
        )

        #expect(snapshot.values.count == 1)
        #expect(response.hydrationIndex?.nodes.contains { node in
            node.role == .text && node.text == "After 1"
        } == true)
        #expect(response.commandBatch?.commands.contains { command in
            command == .updateText(node: incrementedTextNode, value: "After 1")
        } == true)
    }

    @Test
    func bridgeHotReloadRebasesStateWhenComponentIDChangesButSourceMatches() throws {
        WasmBridgeHotReloadStateFixture.text = "Before"
        let serverArtifact = WasmBridgeHotReloadStatefulComponent().renderArtifact()
        let serverIndex = serverArtifact.browserHydrationIndex()
        let oldBridge = ClientRuntimeBridge<WasmBridgeHotReloadStatefulComponent>(
            componentMount: ClientComponentMount(WasmBridgeHotReloadStatefulComponent.self)
        ) { _ in
            WasmBridgeHotReloadStatefulComponent()
        }

        _ = try oldBridge.bootstrap(
            ClientRuntimeBootstrapRequest(
                hydrationIndex: serverIndex,
                location: ClientRuntimeBootstrapLocation(
                    href: "http://127.0.0.1:8080/storyboard",
                    search: ""
                )
            )
        )
        let handler = try #require(serverIndex.handlers.first)
        let incremented = try oldBridge.dispatch(
            ClientRuntimeEventRequest(
                handlerID: handler.handlerID,
                event: DOMEvent()
            )
        )
        let incrementedIndex = try #require(incremented.hydrationIndex)
        let incrementedTextNode = try #require(incremented.commandBatch?.commands.compactMap(textUpdateNode).first)
        let snapshot = try oldBridge.snapshotState()
        let snapshotWithChangedComponentID = ClientRuntimeStateSnapshot(
            schemaHash: "legacy-component-id",
            values: Dictionary(uniqueKeysWithValues: snapshot.values.map { key, value in
                let sourceSuffix = key.range(of: ":state:").map { range in
                    String(key[range.lowerBound...])
                } ?? key
                return ("legacy-component\(sourceSuffix)", value)
            })
        )

        WasmBridgeHotReloadStateFixture.text = "After"
        let newBridge = ClientRuntimeBridge<WasmBridgeHotReloadStatefulComponent>(
            componentMount: ClientComponentMount(WasmBridgeHotReloadStatefulComponent.self)
        ) { _ in
            WasmBridgeHotReloadStatefulComponent()
        }

        let response = try newBridge.bootstrap(
            ClientRuntimeBootstrapRequest(
                hydrationIndex: incrementedIndex,
                location: ClientRuntimeBootstrapLocation(
                    href: "http://127.0.0.1:8080/storyboard",
                    search: ""
                ),
                mode: .hotReload,
                stateSnapshot: snapshotWithChangedComponentID
            )
        )

        #expect(response.hydrationIndex?.nodes.contains { node in
            node.role == .text && node.text == "After 1"
        } == true)
        #expect(response.commandBatch?.commands.contains { command in
            command == .updateText(node: incrementedTextNode, value: "After 1")
        } == true)
    }

    @Test
    func bridgeHotReloadDropsStateWhenSchemaMismatches() throws {
        WasmBridgeHotReloadStateFixture.text = "Before"
        let serverArtifact = WasmBridgeHotReloadStatefulComponent().renderArtifact()
        let serverIndex = serverArtifact.browserHydrationIndex()
        let oldBridge = ClientRuntimeBridge<WasmBridgeHotReloadStatefulComponent>(
            componentMount: ClientComponentMount(WasmBridgeHotReloadStatefulComponent.self)
        ) { _ in
            WasmBridgeHotReloadStatefulComponent()
        }

        _ = try oldBridge.bootstrap(
            ClientRuntimeBootstrapRequest(
                hydrationIndex: serverIndex,
                location: ClientRuntimeBootstrapLocation(
                    href: "http://127.0.0.1:8080/storyboard",
                    search: ""
                )
            )
        )
        let handler = try #require(serverIndex.handlers.first)
        let incremented = try oldBridge.dispatch(
            ClientRuntimeEventRequest(
                handlerID: handler.handlerID,
                event: DOMEvent()
            )
        )
        let incrementedIndex = try #require(incremented.hydrationIndex)
        let incrementedTextNode = try #require(incremented.commandBatch?.commands.compactMap(textUpdateNode).first)
        let snapshot = try oldBridge.snapshotState()
        let snapshotValue = try #require(snapshot.values.first?.value)
        let incompatibleSnapshot = ClientRuntimeStateSnapshot(
            schemaHash: "incompatible",
            values: [
                "legacy-component:state:Other.swift:1:1": snapshotValue,
            ]
        )

        WasmBridgeHotReloadStateFixture.text = "After"
        let newBridge = ClientRuntimeBridge<WasmBridgeHotReloadStatefulComponent>(
            componentMount: ClientComponentMount(WasmBridgeHotReloadStatefulComponent.self)
        ) { _ in
            WasmBridgeHotReloadStatefulComponent()
        }

        let response = try newBridge.bootstrap(
            ClientRuntimeBootstrapRequest(
                hydrationIndex: incrementedIndex,
                location: ClientRuntimeBootstrapLocation(
                    href: "http://127.0.0.1:8080/storyboard",
                    search: ""
                ),
                mode: .hotReload,
                stateSnapshot: incompatibleSnapshot
            )
        )

        #expect(response.hydrationIndex?.nodes.contains { node in
            node.role == .text && node.text == "After 0"
        } == true)
        #expect(response.commandBatch?.commands.contains { command in
            command == .updateText(node: incrementedTextNode, value: "After 0")
        } == true)
    }

    @Test
    func bridgeRebasesMountedComponentHydrationIndexAfterInsertion() throws {
        let serverArtifact = WasmBridgeMountedListRoot().renderArtifact()
        let serverIndex = serverArtifact.browserHydrationIndex()
        let bridge = ClientRuntimeBridge<WasmBridgeAppendList>(
            componentMount: ClientComponentMount(WasmBridgeAppendList.self)
        ) { _ in
            WasmBridgeAppendList()
        }

        _ = try bridge.bootstrap(
            ClientRuntimeBootstrapRequest(
                hydrationIndex: serverIndex,
                location: ClientRuntimeBootstrapLocation(
                    href: "http://127.0.0.1:8080/list",
                    search: ""
                )
            )
        )
        let handler = try #require(serverIndex.handlers.first)

        let firstUpdate = try bridge.dispatch(
            ClientRuntimeEventRequest(
                handlerID: handler.handlerID,
                event: DOMEvent()
            )
        )
        let firstIndex = try #require(firstUpdate.hydrationIndex)

        #expect(firstUpdate.commandBatch?.commands.contains { command in
            if case .insertHTML = command {
                return true
            }
            return false
        } == true)
        #expect(firstIndex.nodes.contains { node in
            node.role == .text && node.text == "Item 3"
        })
        try assertCommandTargetsResolve(firstUpdate)

        let secondUpdate = try bridge.dispatch(
            ClientRuntimeEventRequest(
                handlerID: handler.handlerID,
                event: DOMEvent()
            )
        )
        let secondIndex = try #require(secondUpdate.hydrationIndex)

        #expect(secondIndex.nodes.contains { node in
            node.role == .text && node.text == "Item 4"
        })
        try assertCommandTargetsResolve(secondUpdate)
    }

    @Test
    func bridgePreservesMountedForEachAppendPairOrder() throws {
        let serverArtifact = WasmBridgeMountedAppendPairListRoot().renderArtifact()
        let serverIndex = serverArtifact.browserHydrationIndex()
        let bridge = ClientRuntimeBridge<WasmBridgeAppendPairList>(
            componentMount: ClientComponentMount(WasmBridgeAppendPairList.self)
        ) { _ in
            WasmBridgeAppendPairList()
        }

        _ = try bridge.bootstrap(
            ClientRuntimeBootstrapRequest(
                hydrationIndex: serverIndex,
                location: ClientRuntimeBootstrapLocation(
                    href: "http://127.0.0.1:8080/list",
                    search: ""
                )
            )
        )
        let handler = try #require(serverIndex.handlers.first)

        let firstUpdate = try bridge.dispatch(
            ClientRuntimeEventRequest(
                handlerID: handler.handlerID,
                event: DOMEvent()
            )
        )
        let firstIndex = try #require(firstUpdate.hydrationIndex)

        #expect(messageTextOrder(in: firstIndex) == ["a0", "u1", "a2", "u3", "a4"])
        #expect(insertedTextOrder(in: firstUpdate.commandBatch?.commands ?? []) == ["u3", "a4"])
        try assertCommandTargetsResolve(firstUpdate)

        let secondUpdate = try bridge.dispatch(
            ClientRuntimeEventRequest(
                handlerID: handler.handlerID,
                event: DOMEvent()
            )
        )
        let secondIndex = try #require(secondUpdate.hydrationIndex)

        #expect(messageTextOrder(in: secondIndex) == ["a0", "u1", "a2", "u3", "a4", "u5", "a6"])
        #expect(insertedTextOrder(in: secondUpdate.commandBatch?.commands ?? []) == ["u5", "a6"])
        try assertCommandTargetsResolve(secondUpdate)
    }

    @Test
    func bridgeRebasesKeyedForEachComponentRowsAcrossDisjointKeys() throws {
        let serverArtifact = WasmBridgeMountedPropertySelectionRoot().renderArtifact()
        let serverIndex = serverArtifact.browserHydrationIndex()
        let component = try #require(serverIndex.components.first { component in
            component.typeName == String(reflecting: WasmBridgePropertySelectionOwner.self)
        })
        let handler = try #require(serverIndex.handlers.first { binding in
            binding.componentID == component.id
        })
        let bridge = ClientRuntimeBridge<WasmBridgePropertySelectionOwner>(
            componentMount: ClientComponentMount(WasmBridgePropertySelectionOwner.self)
        ) { _ in
            WasmBridgePropertySelectionOwner()
        }

        _ = try bridge.bootstrap(
            ClientRuntimeBootstrapRequest(
                hydrationIndex: serverIndex,
                location: ClientRuntimeBootstrapLocation(
                    href: "http://127.0.0.1:8080/storyboard",
                    search: ""
                )
            )
        )
        let update = try bridge.dispatch(
            ClientRuntimeEventRequest(
                handlerID: handler.handlerID,
                event: DOMEvent()
            )
        )
        let nextIndex = try #require(update.hydrationIndex)
        let commands = update.commandBatch?.commands ?? []

        #expect(nextIndex.nodes.contains { node in
            node.role == .text && node.text == "title"
        })
        #expect(nextIndex.nodes.contains { node in
            node.role == .text && node.text == "prominence"
        })
        #expect(nextIndex.nodes.contains { node in
            node.role == .text && node.text == "action"
        })
        #expect(!nextIndex.nodes.contains { node in
            node.role == .text && node.text == "level"
        })
        #expect(commands.contains { command in
            if case .remove(let parent, _, _) = command {
                return serverIndex.node(parent)?.role == .fragment
            }
            return false
        })
        #expect(commands.contains { command in
            if case .insertHTML(let parent, _, let html) = command {
                return serverIndex.node(parent)?.role == .fragment && html.contains("title")
            }
            return false
        })
        try assertCommandTargetsResolve(update, currentIndex: serverIndex)
    }

    @Test(.timeLimit(.minutes(1)))
    func bridgeRebasesLargeKeyedHydrationTreeWithoutQuadraticLookupPaths() throws {
        let serverIndex = WasmBridgeMountedLargeKeyedListRoot()
            .renderArtifact()
            .browserHydrationIndex()
        let component = try #require(serverIndex.components.first {
            $0.typeName == String(reflecting: WasmBridgeLargeKeyedList.self)
        })
        let handler = try #require(serverIndex.handlers.first {
            $0.componentID == component.id
        })
        let bridge = ClientRuntimeBridge<WasmBridgeLargeKeyedList>(
            componentMount: ClientComponentMount(WasmBridgeLargeKeyedList.self)
        ) { _ in
            WasmBridgeLargeKeyedList()
        }

        _ = try bridge.bootstrap(
            ClientRuntimeBootstrapRequest(
                hydrationIndex: serverIndex,
                location: ClientRuntimeBootstrapLocation(href: "/large", search: "")
            )
        )
        let update = try bridge.dispatch(
            ClientRuntimeEventRequest(handlerID: handler.handlerID, event: DOMEvent())
        )
        let nextIndex = try #require(update.hydrationIndex)
        let textValues = nextIndex.nodes.compactMap { node in
            node.role == .text && node.text?.hasPrefix("Large item ") == true ? node.text : nil
        }
        #expect(textValues.count == 2_000)
        #expect(textValues.contains("Large item 1999"))
        #expect(textValues.contains("Large item 0"))
        #expect(update.commandBatch?.commands.isEmpty == false)
        try assertCommandTargetsResolve(update)
    }

    @Test
    func bridgeRestoresClientEnvironmentSnapshotFromBootstrapIndex() throws {
        let serverArtifact = WasmBridgeEnvironmentReader()
            .environment(\.wasmBridgeValue, "server")
            .renderArtifact()
        let registry = ClientEnvironmentRegistry()
            .registering(WasmBridgeEnvironmentKey.self)
        let bridge = ClientRuntimeBridge<WasmBridgeEnvironmentReader>(
            environmentRegistry: registry
        ) { _ in
            WasmBridgeEnvironmentReader()
        }

        let bootstrap = try bridge.bootstrap(
            ClientRuntimeBootstrapRequest(
                hydrationIndex: serverArtifact.browserHydrationIndex(),
                location: ClientRuntimeBootstrapLocation(
                    href: "http://127.0.0.1:8080/environment",
                    search: ""
                )
            )
        )
        let textNode = try #require(bootstrap.hydrationIndex?.nodes.first { node in
            node.role == .text
        })

        #expect(textNode.text == "server")
    }

    @Test
    func bridgeRestoresClientEnvironmentSnapshotsPerComponentPath() throws {
        let serverArtifact = WasmBridgeScopedEnvironmentRoot(
            left: "server-left",
            right: "server-right"
        )
        .renderArtifact()
        let registry = ClientEnvironmentRegistry()
            .registering(WasmBridgeEnvironmentKey.self)
        let bridge = ClientRuntimeBridge<WasmBridgeScopedEnvironmentRoot>(
            environmentRegistry: registry
        ) { _ in
            WasmBridgeScopedEnvironmentRoot(
                left: "client-left",
                right: "client-right"
            )
        }

        let bootstrap = try bridge.bootstrap(
            ClientRuntimeBootstrapRequest(
                hydrationIndex: serverArtifact.browserHydrationIndex(),
                location: ClientRuntimeBootstrapLocation(
                    href: "http://127.0.0.1:8080/environment",
                    search: ""
                )
            )
        )
        let textValues = bootstrap.hydrationIndex?.nodes.compactMap { node in
            node.role == .text ? node.text : nil
        } ?? []

        #expect(textValues.contains("server-left"))
        #expect(textValues.contains("server-right"))
        #expect(!textValues.contains("client-left"))
        #expect(!textValues.contains("client-right"))
    }

    @Test
    func mountedComponentReadsSceneEnvironmentAfterDispatch() throws {
        let serverArtifact = WasmBridgeEnvironmentPage()
            .environment(\.wasmBridgeValue, "scene-injected")
            .renderArtifact()
        let serverIndex = serverArtifact.browserHydrationIndex()
        let registry = ClientEnvironmentRegistry()
            .registering(WasmBridgeEnvironmentKey.self)
        let bridge = ClientRuntimeBridge<WasmBridgeRevealingBadge>(
            environmentRegistry: registry,
            componentMount: ClientComponentMount(WasmBridgeRevealingBadge.self)
        ) { _ in
            WasmBridgeRevealingBadge()
        }

        let bootstrap = try bridge.bootstrap(
            ClientRuntimeBootstrapRequest(
                hydrationIndex: serverIndex,
                location: ClientRuntimeBootstrapLocation(
                    href: "http://127.0.0.1:8080/environment",
                    search: ""
                )
            )
        )
        let bootstrapTexts = bootstrap.hydrationIndex?.nodes.compactMap { node in
            node.role == .text ? node.text : nil
        } ?? []
        #expect(bootstrapTexts.contains("waiting"))

        let handler = try #require(serverIndex.handlers.first)
        let update = try bridge.dispatch(
            ClientRuntimeEventRequest(
                handlerID: handler.handlerID,
                event: DOMEvent()
            )
        )
        let updatedTexts = update.hydrationIndex?.nodes.compactMap { node in
            node.role == .text ? node.text : nil
        } ?? []
        #expect(updatedTexts.contains("scene-injected"))
        #expect(!updatedTexts.contains("default"))
    }

    private func assertCommandTargetsResolve(
        _ response: ClientRuntimeResponse,
        currentIndex: BrowserHydrationIndex? = nil
    ) throws {
        let index = try #require(response.hydrationIndex)
        let commands = response.commandBatch?.commands ?? []
        #expect(!commands.isEmpty)
        for id in commands.flatMap(targetNodeIDs) {
            #expect(index.node(id) != nil || currentIndex?.node(id) != nil)
        }
    }

    private func targetNodeIDs(for command: BrowserDOMCommand) -> [HTMLNodeID] {
        switch command {
        case .replaceNode(let node, let replacement):
            [node, replacement]
        case .replaceSubtree(let node, _):
            [node]
        case .updateText(let node, _):
            [node]
        case .updateComment(let node, _):
            [node]
        case .updateAttributes(let node, _):
            [node]
        case .setProperty(let node, _, _):
            [node]
        case .insertNode(let parent, _, let node):
            [parent, node]
        case .insertHTML(let parent, _, _):
            [parent]
        case .remove(let parent, _, let node):
            [parent, node]
        case .move(let parent, _, _, _):
            [parent]
        case .moveKeyed(let parent, _, _):
            [parent]
        }
    }

    private func messageTextOrder(in index: BrowserHydrationIndex) -> [String] {
        let nodesByID = Dictionary(uniqueKeysWithValues: index.nodes.map { ($0.id, $0) })
        var values: [String] = []

        func visit(_ nodeID: HTMLNodeID) {
            guard let node = nodesByID[nodeID] else {
                return
            }
            if node.role == .text,
               let text = node.text,
               isMessageText(text) {
                values.append(text)
            }
            for childID in node.childIDs {
                visit(childID)
            }
        }

        visit(index.rootID)
        return values
    }

    private func insertedTextOrder(in commands: [BrowserDOMCommand]) -> [String] {
        commands
            .compactMap(insertedHTML)
            .flatMap(messageTextOrder(inHTML:))
    }

    // Matches only rendered text nodes (`>u3<`), never attribute or comment
    // noise: hashed atomic classes and component IDs ("…xd6f38a6f…",
    // "…cd4b9aa2…") contain two-character fragments like "a6"/"a2" and made
    // bare substring search report phantom insertions.
    private func messageTextOrder(inHTML html: String) -> [String] {
        ["a0", "u1", "a2", "u3", "a4", "u5", "a6"]
            .compactMap { value -> (String.Index, String)? in
                guard let range = html.range(of: ">\(value)<") else {
                    return nil
                }
                return (range.lowerBound, value)
            }
            .sorted { left, right in left.0 < right.0 }
            .map(\.1)
    }

    private func isMessageText(_ text: String) -> Bool {
        guard let first = text.first, first == "a" || first == "u" else {
            return false
        }
        return text.dropFirst().allSatisfy(\.isNumber)
    }

    private func textUpdateNode(_ command: BrowserDOMCommand) -> HTMLNodeID? {
        if case .updateText(let node, _) = command {
            return node
        }
        return nil
    }

    private func replacementSubtree(_ command: BrowserDOMCommand) -> (node: HTMLNodeID, html: String)? {
        if case .replaceSubtree(let node, let html) = command {
            return (node, html)
        }
        return nil
    }

    private func insertedHTML(_ command: BrowserDOMCommand) -> String? {
        if case .insertHTML(_, _, let html) = command {
            return html
        }
        return nil
    }

    private func dataNodeIDs(in html: String) -> [HTMLNodeID] {
        let marker = "data-node=\""
        var ids: [HTMLNodeID] = []
        var cursor = html.startIndex

        while let range = html[cursor...].range(of: marker) {
            var numberEnd = range.upperBound
            while numberEnd < html.endIndex, html[numberEnd].isNumber {
                numberEnd = html.index(after: numberEnd)
            }
            if numberEnd < html.endIndex,
               html[numberEnd] == "\"",
               let value = Int(html[range.upperBound..<numberEnd]) {
                ids.append(HTMLNodeID(value))
            }
            cursor = numberEnd
        }

        return ids
    }

    private func prunedIndex(
        _ index: BrowserHydrationIndex,
        rootedAt rootNodeID: HTMLNodeID
    ) -> BrowserHydrationIndex {
        let nodesByID = Dictionary(uniqueKeysWithValues: index.nodes.map { ($0.id, $0) })
        var keptNodeIDs: Set<HTMLNodeID> = []

        func keepSubtree(_ nodeID: HTMLNodeID) {
            guard keptNodeIDs.insert(nodeID).inserted,
                  let node = nodesByID[nodeID]
            else {
                return
            }
            for childID in node.childIDs {
                keepSubtree(childID)
            }
        }
        keepSubtree(rootNodeID)

        let components = index.components.filter { keptNodeIDs.contains($0.nodeID) }
        let componentIDs = Set(components.map(\.id))
        return BrowserHydrationIndex(
            rootID: rootNodeID,
            nodes: index.nodes
                .filter { keptNodeIDs.contains($0.id) }
                .map { node in
                    BrowserHydrationNodeRecord(
                        id: node.id,
                        parentID: node.parentID.flatMap { keptNodeIDs.contains($0) ? $0 : nil },
                        childIDs: node.childIDs.filter { keptNodeIDs.contains($0) },
                        role: node.role,
                        name: node.name,
                        text: node.text,
                        componentID: node.componentID,
                        serverSlotID: node.serverSlotID,
                        attributes: node.attributes,
                        eventBindings: node.eventBindings.filter { keptNodeIDs.contains($0.nodeID) },
                        key: node.key,
                        fingerprint: node.fingerprint
                    )
                },
            components: components,
            serverSlots: index.serverSlots.filter { slot in
                componentIDs.contains(slot.ownerComponentID) || keptNodeIDs.contains(slot.nodeID)
            },
            handlers: index.handlers.filter { keptNodeIDs.contains($0.nodeID) }
        )
    }
}
