# SwiftWebUI Components

## Purpose and Scope

This SwiftPM module owns SwiftUI-shaped component and modifier authoring.
Parent: [SwiftWeb](../../../DESIGN.md).
Child: [NativePresentation](NativePresentation/DESIGN.md).

## Responsibilities and Boundaries

Components lower declarations to semantic SSR HTML and shared browser styles.
The module does not own application state, routing or the browser DOM reconciler.

## Related Designs

| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [SwiftWeb](../../../DESIGN.md) | parent | SwiftPM and rendering composition | Publishes the module. | Preserve existing API semantics. |
| [NativePresentation](NativePresentation/DESIGN.md) | child | Native animation lowering | Connects modifiers to browser-owned open state. | Requires no client hydration. |
| [Client runtime](../../SwiftWebBrowser/ClientRuntime/DESIGN.md) | coordinates with | DOM insertion/removal and transaction animation | Owns client-driven updates. | Native toggles are not DOM insertion/removal. |

## Architecture

```text
Swift components/modifiers -> SSR HTML + shared CSS -> browser native controls
client components -> existing DOM runtime -> browser DOM updates
```

## Contracts and Invariants

Animation value comparison and mutation-scoped transactions follow the contracts
in NativePresentation and the client runtime. Existing call-site labels remain;
the monitored value must be Sendable, consistent with Component ownership.
Native presentation remains operable without client WASM or application script.
Application-specific geometry and content remain application-owned.

## Verification and Change Impact

SwiftWebUITests owns rendered component contracts. NativePresentation's design
owns the additional real-browser proof. Recheck the package and client runtime
only when their actual contracts change.
