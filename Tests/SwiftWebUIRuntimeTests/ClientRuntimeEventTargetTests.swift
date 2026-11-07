import Foundation
import SwiftHTML
import SwiftWebUIRuntime
import Testing

private struct ResizingEventControls: ClientComponent {
    @State private var count = 64
    @State private var accepted = false
    var content: some Component {
        div {
            button(.id("resize"), .onClick { count = count == 64 ? 1 : 64 }) { "Resize" }
            ForEach(Array(0..<count), id: { $0 }) { index in
                button(.onClick {}) { "Item \(index)" }
            }
            input(.id("consent"), .type(InputType.checkbox), .onChange { accepted = $0.checked ?? false })
            p { accepted ? "Accepted" : "Declined" }
        }
    }
}
private struct MountedEventControls: Component {
    var content: some Component {
        div {
            button(.onClick {}) { "Outside" }
            ResizingEventControls()
        }
    }
}

@Suite
struct ClientRuntimeEventTargetTests {
    @Test
    func eventTargetsRetainTheirMeaningAfterHandlerIDsAreReused() async throws {
        let server = MountedEventControls().renderArtifact().browserHydrationIndex()
        let bridge = ClientRuntimeBridge<ResizingEventControls>(componentMount: ClientComponentMount(ResizingEventControls.self)) { _ in ResizingEventControls() }
        _ = try bridge.bootstrap(.init(hydrationIndex: server, location: .init(href: "http://localhost/", search: "")))
        var index = server
        for _ in 0..<2 {
            let node = try #require(index.nodes.first { $0.attributes.contains { $0.name == "id" && $0.value == "resize" } })
            let binding = try #require(index.handlers.first { $0.nodeID == node.id && $0.eventName == "click" })
            let update = try bridge.dispatch(.init(handlerID: binding.handlerID,
                event: .init(metadata: ["swiftweb.targetNode": String(node.id.rawValue), "swiftweb.eventName": "click"])))
            index = try #require(update.hydrationIndex)
        }
        let consent = try #require(index.nodes.first { $0.attributes.contains { $0.name == "id" && $0.value == "consent" } })
        // The local island has 66 handlers; the document has a different ID space.
        let update = try bridge.dispatch(.init(handlerID: HandlerID("h66"), event: .init(checked: true,
            metadata: ["swiftweb.targetNode": String(consent.id.rawValue), "swiftweb.eventName": "change"])))
        #expect(update.hydrationIndex?.nodes.contains { $0.role == .text && $0.text == "Accepted" } == true)
        try await bridge.shutdown()
    }
}

private struct SavedRegionControls: ClientComponent {
    @State private var saved = false
    var content: some Component {
        section {
            div { button(.id("switch"), .onClick { saved.toggle() }) { "Saved" } }
            div { ForEach(Array(0..<(saved ? 1 : 64)), id: { $0 }) { index in div { "Card \(index)" } } }
            if saved {
                div(.class("empty-controls")) {
                    if false { button { "Previous" } }
                    if false { button { "Next" } }
                }
                if false { p { "Missing" } }
            }
            div { input(.type(InputType.checkbox), .onChange { _ in }) }
        }
    }
}

extension ClientRuntimeEventTargetTests {
    @Test
    func insertedMarkersAndLaterRemovalUseTheSameMountedIdentity() async throws {
        let index = div { button(.onClick {}) { "Outside" }; SavedRegionControls() }.renderArtifact().browserHydrationIndex()
        let bridge = ClientRuntimeBridge<SavedRegionControls>(componentMount: ClientComponentMount(SavedRegionControls.self)) { _ in SavedRegionControls() }
        _ = try bridge.bootstrap(.init(hydrationIndex: index, location: .init(href: "/", search: "")))
        var current = index
        for _ in 0..<2 {
            let node = try #require(current.nodes.first { $0.attributes.contains { $0.name == "id" && $0.value == "switch" } })
            let handler = try #require(current.handlers.first { $0.nodeID == node.id && $0.eventName == "click" })
            let update = try bridge.dispatch(.init(handlerID: handler.handlerID, event: .init(metadata: ["swiftweb.targetNode": String(node.id.rawValue), "swiftweb.eventName": "click"])))
            let next = try #require(update.hydrationIndex)
            for command in update.commandBatch?.commands ?? [] {
                if case .insertHTML(_, _, let html) = command {
                    for match in html.matches(of: /data-node="([0-9]+)"/) {
                        let id = try #require(Int(match.1))
                        #expect(next.node(HTMLNodeID(id)) != nil, "Inserted DOM marker must be present in the committed hydration index")
                    }
                }
                if case .remove(_, _, let id) = command { #expect(current.node(id) != nil, "Removed target must exist in the previous hydration index") }
            }
            current = next
        }
        try await bridge.shutdown()
    }
}
