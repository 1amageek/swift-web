import Foundation
import SwiftHTML
import SwiftWebUI
import SwiftWebStyle
import Testing

@Suite("Native presentation animation")
struct NativePresentationTests {
    @Test
    func rendersScopedNativeControlsAndSharedMotion() throws {
        let registry = StyleRegistry()
        let body = StyleRegistry.withCurrent(registry) { fixture().render() }
        SwiftWebUIDocumentStyle.install()
        let bootstrap = try #require(DocumentStyleBootstrap.installed)
        let atoms = registry.rules().map { ".\($0.className){\($0.body)}" }.joined(separator: "\n")
        let html = "<style>" + bootstrap.stylesheet + registry.stylesheets().joined(separator: "\n") + atoms + "</style><div class=\"swui-root\">" + body + "</div>"
        #expect(html.contains("popover=\"auto\""))
        #expect(html.contains("popovertarget=\"press-panel\""))
        #expect(html.contains("<details"))
        #expect(html.contains("<summary"))
        #expect(html.contains("Native panel content"))
        #expect(html.contains("Disclosure content"))
        #expect(html.contains("--swui-native-presentation-animation: 0.6s linear 0s"))
        #expect(html.contains("--swui-native-presentation-animation: 0s"))
        #expect(html.contains("content-visibility"))
        #expect(html.contains("overlay var(--swui-presentation-timing) allow-discrete"))
        #expect(html.contains("::details-content"))
        #expect(html.contains("interpolate-size: allow-keywords"))
        #expect(html.contains("--swui-presentation-timing"))
        #expect(!html.contains(".swui-transition:has(> :is([popover], details))"))
        #expect(html.components(separatedBy: "/* SwiftWeb native presentation */").count == 2)
        #expect(!html.contains("<script"))
        if let path = ProcessInfo.processInfo.environment["SWIFTWEB_NATIVE_MOTION_FIXTURE"] {
            try ("<!doctype html><html><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\"></head><body>" + html + "</body></html>")
                .write(toFile: path, atomically: true, encoding: .utf8)
        }
    }

    @Test
    func identityRetainsNativeContentWithoutTransitionMarkers() {
        let html = Popover(id: "identity") { Text("Identity content") }
            .transition(.identity).render()
        #expect(html.contains("popover=\"auto\""))
        #expect(html.contains("Identity content"))
        #expect(!html.contains("data-swui-transition"))
    }

    private func fixture() -> some Component {
        main {
            h1 { "SwiftWeb native presentation" }
            section(.id("animated")) {
                Element("button", attributes: [.popoverTarget("press-panel")]) { "Open native popup" }
                Popover(id: "press-panel") {
                    div {
                        Text("Native panel content")
                        a(.href("#destination")) { "Popup destination" }
                    }
                }
                DisclosureGroup("Expand native disclosure") {
                    VStack { Text("Disclosure content") }.frame(height: 180)
                }
                .attribute("id", "disclosure")
                section(.id("disabled")) {
                    DisclosureGroup("Expand without motion") {
                        VStack { Text("Disabled content") }.frame(height: 140)
                    }
                }.presentationAnimation(nil)
                Text("Hover preview").hoverPopover {
                    Text("Hover content")
                }
            }.presentationAnimation(.linear(duration: 0.6))
            section(.id("explicit")) {
                Element("button", attributes: [.popoverTarget("explicit-panel")]) { "Open explicit popup" }
                Popover(id: "explicit-panel") {
                    div { Text("Explicit panel content") }
                }
                .transition(.opacity.combined(with: .scale(0.95)).animation(.linear(duration: 0.8)))
                DisclosureGroup("Expand explicit disclosure") {
                    VStack { Text("Explicit disclosure content") }.frame(height: 160)
                }
                .attribute("id", "explicit-disclosure")
                .transition(.opacity.animation(.linear(duration: 0.8)))
            }.presentationAnimation(.linear(duration: 0.2))
            section(.id("plain")) {
                DisclosureGroup("Expand plain disclosure") {
                    Text("Plain content")
                }
            }
            section(.id("ordered")) {
                Element("button", attributes: [.popoverTarget("ordered-panel")]) { "Open inherited transition popup" }
                Popover(id: "ordered-panel") {
                    div { Text("Inherited timing content") }
                }
                .presentationAnimation(.linear(duration: 0.4))
                .transition(.scale(0.9))
            }
            div(.id("destination")) { "Destination" }
            Element("button", attributes: [.id("verify-conditional-exit")]) { "Verify conditional disclosure exit" }
        }
    }
}
