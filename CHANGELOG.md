# Changelog

## 0.19.0 - 2026-12-18

SwiftWeb 0.19.0 is a source-package developer preview using [SwiftHTML 0.21.0](https://github.com/1amageek/swift-html/releases/tag/0.21.0).

- Enable opt-in, versioned page delivery using typed page inputs and document sharing restrictions. Supported hosts bind current-page links for each request.
- Coalesce concurrent public model loads and reuse validated entries. HTTP cache policy remains independent.
- Update the CLI, project templates and examples to the released packages.

## 0.18.0 - 2026-12-18

SwiftWeb 0.18.0 is a source-package developer preview using [SwiftHTML 0.20.0](https://github.com/1amageek/swift-html/releases/tag/0.20.0).

- Declare typed page inputs and an optional layout with a single content slot.
- Reuse public page models by input and publication revision with `loadCache`. Each request still builds its own document. HTTP caching remains independent.
- Update CLI templates and examples to use the released dependencies.

## 0.17.0 - 2026-12-16

SwiftWeb 0.17.0 is a source-package developer preview using [SwiftHTML 0.19.0](https://github.com/1amageek/swift-html/releases/tag/0.19.0).

- Server-only documents skip browser startup and graph export. Interactive documents carry only the mounted client projection.
- Publish reusable document resources and expand asset markers once over the original head.
- Keep failed document navigation recoverable without automatic replay.
- Update the CLI templates and examples to use the released dependencies.

## 0.16.0 - 2026-12-15

SwiftWeb 0.16.0 is a source-package developer preview using [SwiftHTML 0.18.0](https://github.com/1amageek/swift-html/releases/tag/0.18.0).

- Browser assets support content digests and response validators. A rejected cached module gets one network retry, and invalid modules stay out of persistent storage.
- Version mismatches during startup and deferred loads share a single recovery path. Automatic reloads are bounded per tab and URL until a successful interaction.
- Client runtime payloads use the shared wire codec. The browser module check guards compressed size and unexpected ICU data.
- The CLI and sample applications use the new package versions.

## 0.15.0 - 2026-12-10

| Area | Included |
|---|---|
| Browser navigation | Starts new routes at the top or the selected fragment, restores scroll by history entry, and moves focus to fragment targets. Cancels superseded document reads and keeps late refreshes from replacing a newer page. |
| Embedded SSR | Emits external browser-runtime descriptors, supports scene-bound Actor requests, and preserves mounted component identity and environment across SSR and browser hydration. The browser runtime uses standard WASM. |
| Client rendering | Reconciles separately mounted components against the committed document index. Applies animation transactions to scoped changes and native presentations. |
| Toolchain | Keeps the pinned Swift 6.4 development snapshot and supports explicitly selected official Swift 6.4.0 and 6.4.1 toolchain and SDK pairs. |
| Migration | Storyboard is maintained in [swift-web-storyboard](https://github.com/1amageek/swift-web-storyboard). Use the standalone package in place of the former SwiftWeb Storyboard products. |
| Dependencies | Uses the released SwiftHTML `0.17.0` package for scoped animations and client hydration. |

## 0.14.0 - 2026-09-08

Developer preview requiring the pinned Swift 6.4 2026-08-14 toolchain and matching SDKs.

| Area | Change |
|---|---|
| Document metadata | Adds an optional favicon URI to `PageMetadata` and `PageDocument`; applications continue to own the asset and its serving route. |

## 0.13.0 - 2026-09-07

Developer preview requiring the pinned Swift 6.4 2026-08-14 toolchain and matching SDKs.

| Area | Change |
|---|---|
| Dependencies | Adopts released SwiftHTML `0.16.1`, JavaScriptKit fork `0.57.3`, ActorSystem `0.2.0`, and TLSNIO `0.1.1`, preserving the reviewed runtime source commits. |
| State and scheduling | Fixes Embedded Debug Optional state ownership and Embedded WASI MainActor/default-executor installation while preserving common synchronization and Standard scheduling. |
| Actor calls | Supports authored typed failures and scoped `ActorCallOptions`; additive Hosting SPI supplies the Embedded platform clock without moving deadline ownership out of Core. |
| Browser transport | Reuses one outbound JavaScript typed array and initializes one final inbound Swift array. Controlled 0/1 MiB Standard/Embedded ABI probes measure one copy per direction; this is not a repository-wide zero-copy claim. |
| HTTPS and WSS | Completes authenticated TLS shutdown after application inbound consumption stops, retaining typed stalled/unclean-peer failures and application-data ordering. |
| Generation and development | Handles launcher module/type collisions, defers preparation while a build owns generated inputs, drains guarded process trees, and lets native EventSource own reconnection with cursor-preserving replay and terminal HMR cleanup. |
| Verification scope | Required full Chromium plus WebKit Standard-WASM Counter behavior, focused Native owners, controlled Standard/Embedded browser ABI, and the production-generated Embedded page/Actor local-workerd path remain distinct evidence. No full Embedded browser, release-profile optimization, or live deployment claim. |

## 0.12.0 - 2026-09-06

| Area | Change |
|---|---|
| HTTPS and WSS | Adds host-owned TLS transport configuration backed by `swift-tls-nio`, with one TLS session per accepted NIO channel and secure request-scheme propagation through HTTP and WebSocket upgrades. |
| Configuration | Validates server identity and HTTP/1.1 ALPN compatibility before binding; unsupported protocols fail with `HTTPServerTransportConfigurationError`. |
| Validation | Exercises HTTPS request translation and a real WSS binary round trip while retaining the existing plaintext HTTP/WS path. |
| Service adapters | Adds schema-version-3 Service applications and concrete Actor contract selections; deployment supplies route templates while Swift owns logical identity. |
| Actor authoring | Adds `.actor(Type.self, identity:)` for pages and scenes, reusing concrete `distributed actor` types and `@RemoteActor` without a separate Service client API. |
| Service Actor routing | Forwards authorized browser calls from the same-origin endpoint to `hostRoute` when no `clientRoute` is provided; only scene-bound addresses are eligible, and conflicting local hosting is rejected. Core retains timeout, cancellation, correlation, failure, and shutdown ownership. |
| Dependencies | Resolves released SwiftHTML `0.16.0`, ActorSystem `0.1.0`, TLS `2.1.0`, and TLSNIO `0.1.0` packages; ActorSystem runtime sources are owned by the standalone package. |
| Client runtime lifecycle | Keeps drop-without-shutdown cleanup through private callback owners and synchronous detachment; explicit shutdown retains awaited termination and failure reporting across Native, standard WASM, and Embedded profiles. |
| Verification scope | Adds host/Scene regression tests, a real standard-WASM Counter state/Actor flow, the generated Embedded Counter compile/link gate, the standalone Actor WASI loopback proof, and a Chromium HTTP-boundary gate with separate Main and Service hosts. These remain distinct evidence and do not claim Embedded browser or cloud end-to-end coverage; the pinned debug-only SIL verifier limitation is recorded in the toolchain contract. |

## 0.11.0 - 2026-08-15

| Area | Change |
|---|---|
| Endpoints | Adds `method:` and `security:` parameters to the `Endpoint` response form, registering routes for any HTTP method; the string form and defaulted call sites keep the existing GET contract unchanged. |
| Security | Adds `EndpointSecurity`: `.session` (default) validates request origin and CSRF token for methods the app's `CSRFPolicy` protects; `.external` runs no framework validation so the handler authenticates callers itself, typically by a signature over `Request.collectedBody()`. |
| Errors | Documents and E2E-tests that a thrown `Abort` becomes its status on POST endpoints, so webhook retry semantics can rely on non-2xx responses. |
| Validation | Native package suite passes; `SwiftWebCore` builds with the pinned Swift 6.4 snapshot on the Standard WASM SDK and, with default traits disabled, on the Embedded WASM SDK. |

## 0.10.0 - 2026-08-06

| Area | Change |
|---|---|
| Lifecycle | Makes `sweb prepare`, `build`, `dev`, and `deploy` operate on source-controlled environments. |
| Adapters | Discovers Host and Deployment components from direct SwiftPM dependencies through `Adapter/sweb.json`. |
| Artifacts | Validates Host output and Deployment input compatibility before materialization or execution. |
| Execution | Composes adapter and application tasks into a dependency-checked lifecycle plan. |
| Hosted builds | Replaces the Durable-Object-specific manifest switch with `SWIFTWEB_HOSTED_APPLICATION` and excludes host-only logging dependencies from Embedded graphs. |
| Project creation | Replaces provider presets with generic `--adapter <owner/repository>` package selection. |
| Toolchain | Aligns CLI, tests, E2E defaults, and documentation on the 2026-07-23 Swift 6.4 snapshot and matching SDKs. |
| Breaking cleanup | Removes template cloning, `.swiftweb/platform.json`, platform subcommands, and the old standalone build/dev parsers. |

## 0.9.0 - 2026-08-06

| Area | Change |
|---|---|
| Host rendering | Adds the single `AppRenderer.render(_:in:) -> RenderedApp` boundary and makes native serving begin with `HTTPServerHost.render(_:)`. |
| App ownership | Keeps `App` declarative and removes host router, logger, storage, and lifecycle ownership from the app definition. |
| Breaking cleanup | Removes `ApplicationProtocol`, the `Application` alias, app service containers, route-installer callbacks, `HTTPServerAppRunner`, and the obsolete HTTP application wrapper without compatibility shims. |
| Requests | Replaces the application reference on `Request` with the rendered app's framework-owned `RequestRuntimeContext`. |
| Actions | Registers form and page-owned actions through scenes and rendering context rather than an application container. |
| Dependencies | Resolves the released SwiftHTML `0.15.0` dependency and its SwiftSyntax `603.0.2` macro toolchain. |
| Validation | Verifies the Native package suite and Standard and Embedded WASM host builds with the pinned Swift 6.4 snapshot. |
| Documentation | Defines host rendering, request translation, ownership, failure, and lifecycle contracts for native and external platform adapters. |

## 0.8.0 - 2026-07-30

| Area | Included |
|---|---|
| SwiftHTML | Updates the released dependency to SwiftHTML `0.14.0`, including fixed `ComponentContent` runtime storage for Standard WASM generic builder paths. |
| Storyboard | Lowers preview frames, canvases, and the style root into fixed `ComponentContent` storage so generated Storyboard WASM reaches the browser-ready state. |
| SwiftWebUI | Preserves the public generic `Toggle` and `DisclosureGroup` APIs while storing their label and child builder results as `ComponentContent`. |
| Concurrency | Requires sendable metatypes for `App` and `Scene`, and includes the Embedded collection projection paths introduced after `0.7.0`. |
| Templates | Updates package examples, `sweb new`, Storyboard scaffolding, and generated package references to SwiftWeb `0.8.0` and SwiftHTML `0.14.0`. |
| Verification | Passes the full Native package suite, repeated focused tests, Standard and Embedded WASM builds, Storyboard browser bootstrap, and the complete Chromium development/HMR release gate. |
| Documentation | Rewrites installation examples for the current tagged releases and refreshes the P0/P1 production review. |

## 0.7.0 - 2026-07-28

Completed the SwiftHTML package migration, Standard WASM client runtime,
generation-based HMR transaction model, production artifact processing, and
the initial P0/P1 release gate.
