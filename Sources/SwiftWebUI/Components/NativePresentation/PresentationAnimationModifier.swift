import SwiftHTML
import SwiftWebStyle

/// A web-specific policy for browser-owned popover/details/hover state.
/// Unlike animation(_:value:), this does not observe Swift application state.
public struct PresentationAnimationModifier: ComponentModifier {
    private let animation: Animation?

    init(_ animation: Animation?) { self.animation = animation }

    public func content(_ content: ModifierContent) -> some Component {
        let _ = StyleRegistry.current?.registerStylesheet(NativePresentationStyle.css)
        return Element("div", attributes: [
            .class("swui-presentation-scope"),
            styleAttribute(.custom("--swui-native-presentation-animation", animation?.cssValue ?? "0s")),
        ]) { content }
    }
}

public extension Component {
    /// Sets native presentation timing without animating unrelated DOM changes.
    func presentationAnimation(_ animation: Animation?) -> ModifiedContent {
        modifier(PresentationAnimationModifier(animation))
    }
}
