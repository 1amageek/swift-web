import SwiftWebUITheme
import SwiftHTML
import SwiftWebStyle

/// Wraps a conditionally-present view so it animates on insertion and removal.
///
/// Insertion is pure CSS: `@starting-style` applies the transition's "from" state
/// to the freshly-inserted `.swui-transition` element, which the browser then
/// animates to the normal state. Removal needs the runtime: the element carries
/// the markers (`data-swui-transition`, `data-swui-exit-ms`) the runtime reads to
/// add `.swui-exiting` and detach the node only after the exit animation.
public struct TransitionModifier: ComponentModifier {
    private let transition: AnyTransition

    init(_ transition: AnyTransition) {
        self.transition = transition
    }

    @ComponentBuilder
    public func content(_ content: ModifierContent) -> some Component {
        if transition.isIdentity {
            content
        } else {
            let _ = StyleRegistry.current?.registerStylesheet(NativePresentationStyle.css)
            Element("div", attributes: attributes) {
                content
            }
        }
    }

    private var attributes: [HTMLAttribute] {
        var style = Style()
        if let opacity = transition.insertionOpacity {
            style.append(.custom("--swui-enter-opacity", trimmedNumber(opacity)))
        }
        if let transform = transition.insertionTransform {
            style.append(.custom("--swui-enter-transform", transform))
        }
        if let opacity = transition.removalOpacity {
            style.append(.custom("--swui-exit-opacity", trimmedNumber(opacity)))
        }
        if let transform = transition.removalTransform {
            style.append(.custom("--swui-exit-transform", transform))
        }
        if let origin = transition.transformOrigin {
            style.append(.custom("transform-origin", origin))
            style.append(.custom("--swui-presentation-origin", origin))
        }
        style.append(.custom("--swui-transition", animation.cssValue))
        style.append(.custom("--swui-presentation-animation", transition.transitionAnimation?.cssValue ?? "initial"))
        return [
            .class("swui-transition"),
            styleAttribute(style),
            HTMLAttribute("data-swui-transition", "1"),
            HTMLAttribute("data-swui-exit-ms", "\(animation.totalDurationMilliseconds)"),
        ]
    }

    private var animation: Animation {
        transition.transitionAnimation ?? .easeInOut(duration: 0.3)
    }
}

public extension Component {
    /// Associates a transition with this view's insertion and removal while it is
    /// conditionally present in its container. When wrapping a native popover
    /// or details control, the same effects apply to its content on open/close.
    func transition(_ transition: AnyTransition) -> ModifiedContent {
        modifier(TransitionModifier(transition))
    }
}
