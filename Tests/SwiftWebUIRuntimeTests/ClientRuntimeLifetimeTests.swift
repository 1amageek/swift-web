import SwiftHTML
import Synchronization
@testable import SwiftWebUIRuntime
import Testing

private final class ComponentLifetimeJournal: Sendable {
    private let values = Mutex<[String]>([])
    func append(_ value: String) { values.withLock { $0.append(value) } }
    var entries: [String] { values.withLock { $0 } }
}

private struct MountedLifetimeComponent: ClientComponent {
    let journal: ComponentLifetimeJournal
    var content: some Component {
        div(.event("appear") { _ in journal.append("start") },
            .event("disappear") { _ in journal.append("stop") }) { "Mounted" }
    }
}

@Suite
struct ClientRuntimeLifetimeTests {
    @Test
    func mountingAndTerminalShutdownInvokeCallbacksExactlyOnce() async throws {
        let journal = ComponentLifetimeJournal()
        let bridge = ClientRuntimeBridge<MountedLifetimeComponent> { _ in MountedLifetimeComponent(journal: journal) }
        let index = MountedLifetimeComponent(journal: journal).renderArtifact().browserHydrationIndex()
        _ = try bridge.bootstrap(.init(hydrationIndex: index, location: .init(href: "http://localhost/", search: "")))
        #expect(journal.entries.isEmpty)
        try bridge.startLifetime()
        try bridge.startLifetime()
        #expect(journal.entries == ["start"])
        try bridge.endLifetime()
        try await bridge.shutdown()
        try await bridge.shutdown()
        #expect(journal.entries == ["start", "stop"])
        #expect(throws: ClientRuntimeBridgeError.self) { try bridge.startLifetime() }
    }
}
