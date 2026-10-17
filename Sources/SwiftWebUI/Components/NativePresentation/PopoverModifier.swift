import SwiftHTML
import SwiftWebStyle

private struct PopoverModifier<Panel: Component>: ComponentModifier {
    let isPresented: Binding<Bool>
    let arrowEdge: Edge
    let panel: Panel

    func content(_ content: ModifierContent) -> some Component {
        let _ = StyleRegistry.current?.registerStylesheet(PopoverStyle.css)
        let _ = StyleRegistry.current?.registerStylesheet(NativePresentationStyle.css)
        return Element("div", attributes: [.class("swui-bound-popover-anchor")]) {
            content
            Element("div", attributes: [
                .class("swui-popover"),
                .attribute("popover", "auto"),
                .data("placement", placement),
                .data("swui-presented", isPresented.wrappedValue ? "true" : "false"),
                .event("toggle") { event in
                    guard let state = event["newState"] else { return }
                    let presented = state == "open"
                    if isPresented.wrappedValue != presented { isPresented.wrappedValue = presented }
                },
            ]) { panel }
        }
    }

    private var placement: String {
        switch arrowEdge {
        case .top: "bottom"
        case .bottom: "top"
        case .leading: "trailing"
        case .trailing: "leading"
        }
    }
}

public extension Component {
    /// Presents a native popover from a Binding. Requires client hydration for
    /// programmatic changes; native dismissal writes false back into the Binding.
    /// arrowEdge is the panel edge facing its invoking content.
    func popover<Panel: Component>(
        isPresented: Binding<Bool>,
        arrowEdge: Edge = .top,
        @HTMLBuilder content: () -> Panel
    ) -> ModifiedContent {
        modifier(PopoverModifier(isPresented: isPresented, arrowEdge: arrowEdge, panel: content()))
    }
}
