# Bound Actor Frame Gateway

## Purpose and Scope
Own exact scene-bound request/reply forwarding for Embedded SSR. Parent:
[Actors](../DESIGN.md). No children. The user explicitly authorized this missing
platform capability for Calendar.

## Responsibilities and Boundaries
Use Core's frame codec and generated descriptors. The existing installed request
client owns network delivery and host credentials; the receiving Actor owns
execution. The gateway owns bounded binding/in-flight admission and application
authorization. It never executes business methods, persists results or invents
method IDs. Native host dispatch remains its existing implementation.

## Related Designs
| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Actors](../DESIGN.md) | parent | scene, route, authorization and Core frames | Shared remote contract | Registration grants no authority |
| [Browser Runtime](../../../SwiftWebBrowser/Runtime/DESIGN.md) | coordinates with | typed Actor binding descriptor | Hydrated caller | No arbitrary browser destination |

## Architecture
```text
scene binding -> generated descriptor + private host route -> bounded gateway
browser frame -> security validation -> exact binding/method/schema + authorization
    -> installed request client -> Service Actor host -> correlated Core result
```

## Contracts and Invariants
Only explicitly bound addresses and generated method/fingerprint matches can
forward. Host routes never enter browser metadata unless explicitly clientRoute.
Default trusted-only policy refuses remote/browser invocation. Origin and CSRF
validation precede dispatch. Validate complete frame and bounded bytes with Core;
reject noninvocation/nonmatching replies. Cancellation can reach only the same
peer's active call route; a timeout/disconnect is not storage rollback. Duplicate
active call IDs, unknown addresses and capacity overflow fail before forwarding.

## State, Ownership, and Lifecycle
One gateway belongs to its AppRuntime; bindings have application lifetime and
active routes have invocation lifetime. Mutex owns shared state on every target;
no I/O or callbacks under its lock. Teardown closes admission and drains/cancels
owned waits before transport shutdown. There is no Embedded raw-state bypass.

## Failure, Concurrency, and Constraints
Frame, binding and pending-call limits derive from ActorSystemConfiguration.
No response cache or retry loop. Transport and application failures preserve
their Core wire distinctions. Missing request client/route is an explicit error.
Once an invocation has a decoded call identity, gateway admission/authorization
failures are correlated Core system-failure results. Malformed frames without a
usable call identity remain ingress errors. Downstream results must match the
original call; an unrelated reply cannot settle that caller successfully.

## Verification and Change Impact
Test actual encoded calls and replies, unknown/foreign type/identity/method/schema,
origin/CSRF denial, cancellation ownership, overload/duplicate IDs, shutdown and
reentrancy; execute on the pinned Embedded WASM target. Real generated browser
client -> Embedded gateway -> separate Service host is the integration gate.

The Embedded HTTP adapter validates the collected body count before constructing
a Core buffer, including bodies precollected by the host. The outer host may
enforce a smaller request ceiling; both failures remain bounded and precede
service I/O. A valid invocation denied by binding/method/schema policy returns
a correlated Core system-failure frame, separating transport and invocation outcomes.
