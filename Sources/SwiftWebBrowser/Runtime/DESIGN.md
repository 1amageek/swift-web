# Browser Runtime Host

## Purpose and Scope

Own the served browser host script, asset routes and document descriptor adapter.
Parent: [SwiftWeb](../../../DESIGN.md). Children: none.

## Responsibilities and Boundaries

The host owns browser event capture and the DOM animation platform adapter.
Swift mutation transactions and reconciliation remain owned by
[ClientRuntime](../ClientRuntime/DESIGN.md); UI descriptions remain owned by
[Components](../../SwiftWebUI/Components/DESIGN.md). Content and routing policy
belong to applications.

## Related Designs

| Design | Relationship | Contract used | Summary | Cautions |
|---|---|---|---|---|
| [SwiftWeb](../../../DESIGN.md) | parent | product composition | Serves this module | Host and client assets must match |
| [ClientRuntime](../ClientRuntime/DESIGN.md) | coordinates with | ordered DOM batches and resolved timing | Calls synchronous scoped browser hooks | Do not use event-wide or document-wide animation |
| [NativePresentation](../../SwiftWebUI/Components/NativePresentation/DESIGN.md) | depends on | descriptors, native controls and policy | Supplies HTML and native styling | Native and bound controls have different state owners |

## Architecture

```text
SSR descriptor -> host -> matching WASM client -> ordered DOM batches
native events -> actual-state payload -> Swift Binding -> desired-state patch
DOM targets + changed value descriptors -> CSS keyframes -> owned browser effects
```

## Contracts and Invariants

The host exposes synchronous update preparation/cleanup hooks to the matching
client. Only affected elements receive temporary timing; browser CSS determines
interpolatable properties. Temporary attributes/styles are removed before return.
Owned effects are retained in a WeakMap and released at finish/cancel; no timer
can remove another update's scope. Retargeting samples the current presentation.
Reduced motion is checked for each update. Invalid timing fails explicitly.
Acknowledgements whose DOM attributes already match do not change animation
policy or interrupt native motion. Retargeted effects retain the requested
duration and delay rather than CSS reversal-shortening, and replace the
captured CSS effect instead of running two effects for the same change.
Native toggle payloads carry actual details.open or popover newState. Popover
bootstrap/patch synchronization performs no operation when state already matches.

## Runtime Flows

Capture targets and changed scopes -> prepare CSS -> apply synchronous batch
-> synchronize native presentation -> capture browser keyframes -> cleanup.
No network request or Swift frame callback is needed to interpolate.

## State, Ownership, and Lifecycle

Each document owns its WeakMap and monotonically increasing scope identity.
Effects own their targets until completion; disconnected targets are not placed
in a global strong collection. Temporary update state has synchronous lifetime.
Native focus, Escape and light-dismiss remain browser-owned.

## Failure, Concurrency, and Constraints

Browser JavaScript executes each preparation/application/cleanup synchronously.
Cleanup uses finally; a failed client host application is reported by its owner,
not treated as successful reconciliation. Work scales with affected subtrees,
not the document, and with mutation timing groups, not animation frames.

## Verification and Change Impact

Real browser tests use the served host source, public Swift WASM client bridge,
and Swift-rendered hydration identity. Verify mixed/plain/nested value scopes,
rapid interruption, native binding convergence, reduced motion and temporary
resource cleanup. Recheck client and UI contracts after descriptor/hook edits.
