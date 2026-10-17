import SwiftHTML
import SwiftWebStyle

/// Animates a subtree only when its monitored value changes during an update.
public struct AnimationModifier<Value: Equatable & Sendable>: ComponentModifier {
    private let animation: Animation?
    private let value: Value

    init(_ animation: Animation?, value: Value) {
        self.animation = animation
        self.value = value
    }

    public func content(_ content: ModifierContent) -> some Component {
        let _ = StyleRegistry.current?.registerStylesheet(NativePresentationStyle.css)
        return AnimationValueScope(animation: animation, value: value, child: content)
    }
}

private struct AnimationValueScope<Value: Equatable & Sendable>: Component {
    typealias Content = Never
    let animation: Animation?
    let value: Value
    let child: ModifierContent

    static func _buildNode(_ html: Self, in builder: inout HTMLGraphBuilder) -> HTMLNodeID {
        let revision = builder.valueRevision(html.value)
        return Element._buildNode(Element("div", attributes: [
            .class("swui-animation-scope"),
            .data("swui-animation-revision", "\(revision)"),
            .data("swui-animation", html.animation?.cssValue ?? "0s"),
        ]) { html.child }, in: &builder)
    }
}

public extension Component {
    /// Applies animation when value changes; first rendering and equal values
    /// do not animate. A changed nil scope suppresses inherited animation.
    /// Requires client hydration for value-driven updates.
    func animation<Value: Equatable & Sendable>(
        _ animation: Animation?,
        value: Value
    ) -> ModifiedContent {
        modifier(AnimationModifier(animation, value: value))
    }
}
