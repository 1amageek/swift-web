# Mounted Document Reconciliation

This task adds the following acceptance contract to the existing SwiftWeb client runtime design. Existing package behavior remains owned by DESIGN.md and its child designs.

## Requirement
Independent mounted client components owned by the same bundle runtime must preserve each other's committed DOM and hydration data. Node identities are document-wide. Dynamic controls must dispatch to their own component even when local handler spellings repeat.

## Owner and Invariants
The existing bundle access gate owns document reconciliation. Typed and byte-oriented entry points enter the same gate exactly once. Every synchronous or scheduled component reconciliation reads the latest committed document index inside that gate, allocates against that index and the existing document upper bound, applies its scoped DOM change, and commits the complete resulting index before another component reconciles. Component StateStores and local maps retain their existing owners. No I/O or await occurs while the bundle gate is held.

Scheduled invalidation requests work from the bundle owner; it must not precompute a response or allocate IDs from a stale component copy before admission. Terminal failures retain the existing error/lifecycle contract. No public event wire, actor schema, SSR format, layout, or handler spelling changes.

## Acceptance
- Two independently mounted components can insert controls sequentially and asynchronously without duplicate document node IDs or lost sibling nodes.
- Dynamic controls with repeated local handler IDs invoke their own state transition.
- Existing cancellation, owner detachment, reentry rejection, explicit shutdown and asynchronous failure tests remain valid.
- Common state, synchronization and Sendable contracts remain identical on Native, standard WASM and Embedded.
- Native behavioral regressions plus actual generated standard browser WASM with Embedded SSR prove the Calendar erasure/likes counterexample; build/link coverage is identified separately.

## Evidence Scope
The Calendar composition uses one standard browser bundle with Embedded SSR. This change verifies sibling document coordination inside that bundle owner; cross-bundle live-index coordination is not changed or certified by this task.

## Client Navigation Scroll

- A new enhanced route starts at the document top or at its URL fragment after the destination body is ready.
- Back and forward restore the position recorded for the destination history entry, including repeated URLs and native fragment entries. A history selection supersedes earlier queued link and NavigationStack requests and cancels superseded document reads, including response bodies.
- A handled navigation retrieves the document once. Commit valid same-origin redirects at the selected entry. Failures must be visible, with no automatic reload or retry. Retain the current page on failed pushes and provide a destination error on failed traversals.
- Same-document fragment links use the browser's behavior. Superseding a route request with a fragment leaves the displayed document ready. An enhanced navigation to a fragment moves keyboard focus to its target when the fragment is applied.
- Invalidation preserves scroll on its owning document. A response from an invalidation interrupted by a document replacement cannot update the new document.

The [browser navigation contract](docs/ClientNavigationDesign.md#browser-behavior) defines ownership and fallback behavior. [Browser E2E](Tests/BrowserE2E/README.md#client-navigation-scroll) exercises the runtime with real history entries.

### Browser bundle validity and recovery

A manifest may identify decoded bytes with a SHA-256 digest (64 hex
digits). An SSR host can bind a single same-origin asset path to its
strong response ETag using data-swiftweb-wasm-path and
data-swiftweb-wasm-etag on the same element. Check declared validators
before execution. Missing declarations preserve unversioned operation.
Native representation validators track bytes, including compressed variants.
When transport decoding weakens or removes the tag, require a declared SHA-256
and verify the decoded module before execution. Reject a different entity tag.
Only matching public artifacts may be reused. Hot updates retain their
own versioned URL contract.

When a required DOM target cannot be resolved, abort the batch, mark the
document failed and require fresh bootstrap. Allow at most one automatic
reload per tab and URL until a successful interaction. Do not replay
events. Storage denial must leave an explicit failure without a reload loop.
Check the built browser artifact for ICU and compressed size regressions.

Only publish a reusable WASM response after successful compilation and
instantiation. A cached module rejected by WebAssembly must be evicted and
retried from the network once, bypassing HTTP caches. A bad network module
must not be persisted. Startup and deferred loads (visible, idle, interaction
and event dispatch) share a terminal document failure on version mismatch.
Ignore further load triggers in a failed document. Store the reload guard
separately for each URL until a successful interaction on that URL.

## Server-only documents

An HTML response configured for a browser bundle with no rendered client
components must issue zero runtime preloads and zero host script requests.
Skip full graph export on that path. Retain an inert empty navigation descriptor
so a previously active host can replace the outgoing document index on history
navigation. Preserve host startup for explicit clients including lifecycle-only
components. Verify both paths through HTMLDocument.encodeResponse and direct
loads plus history transitions with the actual browser.

## Document asset expansion
Resolve each original head asset marker once in source order. Preserve nonce,
dynamic style order, UTF-8 content and literal markers outside the head. Never
rescan generated assets or materialize the document as a character array.
Test through encodeResponse and the Embedded document runtime.

## Document delivery

SwiftHTML owns projected nodes, events, slot boundaries and the allocation
ceiling. SwiftWeb owns their lossless transport to the matching browser host.
Default documents preserve the original descriptor and inline style bootstrap.
An opted-in document can reference integrity-bound bootstrap assets for its
theme and use versioned compact hydration. The browser expands it before
mount or replacement. Keep original text bytes, keys, child order, bindings,
actor routes and state. Reject unknown formats and invalid references.
The regular browser bundle sees its existing index. Keep the empty server
descriptor free of a runtime download.

DocumentStyle owns the immutable delivery choice inside its existing per-render
mutex. Only matching themes externalize bootstrap resources. Dynamic styles,
security nonces and document order remain per request. The CLI exports the
same provider's CSS and scripts. Reject incompatible resource transitions.
Report graph, head, projection and serialization durations via Server-Timing
on opted-in responses. A missing clock is not a zero-duration measurement.
Verify projection, escaping, resource isolation, browser navigation, real client
interactions and current page content using the paired Calendar workload.

## Input-bound page delivery
An input page evaluates its input once. Optional loadCache retains only explicitly
public, revision-bearing models, bounded per page and isolated by the entire typed
input. Validate hits against current publication. Reject unavailable revisions.
Never hold a lock during IO. Legacy pages do not consult this cache. HTTP policy
remains independent. An optional layout wraps the document body once in the same
render pass. Preserve head, attributes, style registry, status, headers and browser
identity. Placement is a constraint, never implicit component RPC. Test revision
changes, failed validation, distinct inputs, layout cardinality and unchanged routes.

### Concurrent public loads
For one owner and complete input, admit one authoritative read at a time.
A follower validates a shared revision independently. Retain one entry per
input and evict the least recently validated or inserted entry. A cold leader
performs no extra probe. Never publish cancelled, failed or unstamped results.
Waiter cancellation is independent. Release the flight on every exit, allowing
retry after cancellation, and propagate loader and validation errors.

## Page delivery
A page may opt into static or versioned public delivery using an immutable
flat Input of String, Bool or Int. The route and ordered typed values identify
the result within a build. Only an explicitly matched host plan may share it.
Render once with the same input used for loading. The graph may veto reuse.
Unknown bindings and missing version evidence preclude sharing. HTTP cache
directives and projection lifetime remain independent.

# Application setup with Xcode

A fresh minimal project and HelloWorld must serve HTML through `sweb dev`
using the Swift 6.4 release in Xcode without a browser SDK. CounterApp must
hydrate and update a remote counter with the matching standard WebAssembly
SDK. A different patch, profile, or unrecognized development compiler must
fail before a browser build. See [toolchain selection](docs/Toolchain.md).

## Interaction-only startup

When a single-bundle manifest contains components and every component
requests interaction, omit the runtime preload. Keep rendered HTML and native
links usable until activation. An explicit early activation request on the
document, a swiftweb:activate event, or the first pointer, keyboard or click
activation starts the client once. Mixed and eager documents start immediately.
Application controls that queue early input own replay after readiness.
A failed initial module load must preserve SSR, expose failure, reject stale
validators and avoid reloading a document that has not been hydrated.
Keep existing bounded recovery for failures after bootstrap.
