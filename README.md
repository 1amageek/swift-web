# SwiftWeb

SwiftWeb is a Swift framework for server-rendered web applications with an
optional Swift WASM browser runtime. Applications describe routes and complete
HTML documents in Swift, use SwiftWebUI for higher-level components, and opt
individual client components into hydration, local state, and browser events.

> SwiftWeb 0.19.0 is a developer preview. Use the pinned Swift 6.4 snapshot
> or an explicitly supported Swift release with its matching WASM SDK.
> See [0.19.0](CHANGELOG.md#0190---2026-12-18).

## What You Build

```mermaid
flowchart LR
  App["SwiftWeb.App"] --> Scene["Scene and routes"]
  Scene --> Page["@Page"]
  Page --> Document["HTMLDocument"]
  Document --> HTML["server-rendered HTML"]
  Document --> Island["ClientComponent"]
  Island --> WASM["Swift WASM runtime"]
  WASM --> Browser["hydration, state, and events"]
```

| Layer | Responsibility |
|---|---|
| `SwiftHTML` | HTML elements, reusable `Component` values, documents, and rendering |
| `SwiftWeb` | Application scenes, pages, routing, request context, actions, and actors |
| `SwiftWebUI` | Layout, controls, themes, modifiers, and client components |
| `sweb` | Project generation, generated packages, development server, independent services, Storyboard, and production builds |

## Requirements

The host toolchain and WASM SDK use the same version. The defaults below
apply when a supported official release pair is not explicitly selected.

| Item | Required value |
|---|---|
| Swift tools version | `6.4` |
| Swiftly selector | `6.4.x-snapshot-2026-08-14` |
| Swift toolchain | `swift-6.4.x-DEVELOPMENT-SNAPSHOT-2026-08-14-a` |
| Browser SDK | `swift-6.4.x-DEVELOPMENT-SNAPSHOT-2026-08-14-a_wasm` |
| Package platform | macOS 26.2 or newer |

Select the pinned Swift toolchain and install the matching WASM SDK. SwiftWeb
automatically detects the toolchain in its standard macOS installation location.
See [Toolchain](docs/Toolchain.md) for discovery rules and optional overrides.

## Quick Start

### Release 0.19.0

Install the `sweb` executable from the 0.19.0 release with
[Mint](https://github.com/yonaskolb/Mint):

```bash
export PATH="$SWIFT_WEB_TOOLCHAIN_BIN:$PATH"
mint install 1amageek/swift-web@0.19.0 sweb
sweb --help
```

Create and run an application:

```bash
sweb new MyApp --output .
cd MyApp
sweb dev
```

Open [http://127.0.0.1:3000](http://127.0.0.1:3000). If port 3000 is
occupied, `sweb dev` selects the next available port and prints it.

The generated package depends on released versions of SwiftWeb and SwiftHTML:

```swift
// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "MyApp",
    platforms: [.macOS("26.2")],
    products: [
        .library(name: "MyApp", targets: ["MyApp"]),
    ],
    dependencies: [
        .package(url: "https://github.com/1amageek/swift-web.git", from: "0.19.0"),
        .package(url: "https://github.com/1amageek/swift-html.git", from: "0.21.0"),
    ],
    targets: [
        .target(
            name: "MyApp",
            dependencies: [
                .product(name: "SwiftHTML", package: "swift-html"),
                .product(name: "SwiftWeb", package: "swift-web"),
            ],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
```

### Try the current checkout

To try changes from a checkout, build the CLI and run the example from that
same checkout instead of mixing a released CLI with source from `main`:

```bash
git clone https://github.com/1amageek/swift-web.git
cd swift-web
swift build --product sweb --jobs 2
export PATH="$PWD/.build/debug:$PATH"
cd Examples/CounterApp
sweb dev
```

The bundled examples resolve SwiftWeb from the repository root. See
[CounterApp](Examples/CounterApp/README.md) for its local hosting model.

## Authoring Model

### Application and routes

An application declares its route topology through `App.body`:

```swift
import SwiftWeb

public struct MyApp: SwiftWeb.App {
    public init() {}

    public var body: some Scene {
        HomePage()
        AboutPage()
    }
}
```

`App` owns only the declarative application definition. The host owns its
server configuration and lifecycle, then renders the app through SwiftWeb's
common rendering boundary:

```swift
import SwiftWebHTTPServerHost

let host = HTTPServerHost(hostname: "127.0.0.1", port: 8080)
try await host.run(MyApp())
```

`App.run()` is the command-line convenience over this same path. Host adapter
authors should follow the [Host Rendering Contract](docs/HostRenderingContract.md).

### Actor connections

SwiftWeb uses Swift Distributed Actors for identity-scoped remote state. The
concrete actor declaration remains the interface whether the actor is local or
hosted by another Service application.

```swift
import Distributed
import SwiftWeb

distributed actor CounterService {
    typealias ActorSystem = WebActorSystem

    private var value = 0

    distributed func increment() async throws -> Int {
        value += 1
        return value
    }
}
```

Bind an externally hosted actor at the page or scene that consumes it:

```swift
CounterPage()
    .actor(CounterService.self, identity: "primary")
```

Inside a bound page, Server Action, or client component, resolve and call the
same concrete type:

```swift
@RemoteActor private var counter: CounterService

func increment() async throws -> Int {
    try await counter.increment()
}
```

`ActorGroup` registers construction and hosting policy in the application that
owns the actor; `.actor(Type.self, identity:)` selects a reference in the caller.
Swift code owns the type and logical identity. `sweb.json` selects the Service
build/deploy unit, and the deployment adapter supplies transport and endpoint templates. URLs,
credentials, adapter names, and artifact names do not enter the actor call
site. An application-owned actor can also coordinate an external API as a
resource. The [connection policy and destination examples](Sources/SwiftWebRuntime/Actors/DESIGN.md#destination-examples)
describe Native hosts, Durable Objects, containers, connected peers, functions,
queues, and external APIs, with their different ownership and failure contracts.

When the deployment supplies only a `hostRoute`, browser calls go through the
primary application's same-origin Actor endpoint and authorization before the
Service hop. An explicit `clientRoute` selects direct browser routing. See
[browser Service routing](Sources/SwiftWebRuntime/Actors/README.md#browser-service-routing)
for the binding, authorization, and ownership requirements.

See the [Actor authoring guide](Sources/SwiftWebRuntime/Actors/README.md) and
the [adapter contract](docs/AdapterContract.md).

### HTTPS and WSS

The native host can terminate TLS directly through
[`swift-tls-nio`](https://github.com/1amageek/swift-tls-nio). Supply a
server-side `TLSConfiguration` through the host-owned transport configuration:

```swift
import SwiftWebHTTPServerHost
import TLS

let identity = TLSIdentity(
    privateKey: privateKeyBytes,
    keyType: .ecdsaP256,
    certificateChain: [Certificate(der: leafCertificateDER)]
)
let transport = try HTTPServerTransportConfiguration.tls(
    .server(identity: identity, alpn: ["http/1.1"])
)
let host = HTTPServerHost(
    hostname: "0.0.0.0",
    port: 8443,
    transport: transport
)

try await host.run(MyApp())
```

The same listener serves HTTPS routes and WSS upgrades. TLS is installed before
the HTTP/1.1 and WebSocket handlers, so route and WebSocket APIs continue to
receive plaintext while transport bytes remain encrypted. An empty ALPN list is
normalized to `http/1.1`; unsupported protocols fail during transport
configuration instead of selecting a codec the host cannot serve.

Browser clients should derive WebSocket URLs from the page origin. An HTTPS
page therefore resolves its socket endpoint to `wss://`; HTTP continues to use
`ws://` for explicitly plaintext development listeners.

Binary callbacks receive `WebSocketBinaryBuffer`, an immutable owner plus a
readable range. Slicing and forwarding that value retain adapter-native storage
without materializing `[UInt8]`; `withUnsafeBytes` provides a scoped borrow and
`copyBytes()` is the explicit conversion for APIs that require an array.

### Page documents

A static page returns a complete `HTMLDocument`:

```swift
import SwiftHTML
import SwiftWeb

@Page("/")
struct HomePage {
    var document: some HTMLDocument {
        PageDocument(
            title: "Home",
            description: "A SwiftWeb application."
        ) {
            main {
                h1 { "Hello SwiftWeb" }
                p { "Rendered on the server with SwiftHTML." }
            }
        }
    }
}
```

Use `load()` and `document(_:)` when rendering needs asynchronous data:

```swift
import SwiftHTML
import SwiftWeb

@Page("/profile")
struct ProfilePage {
    struct Model: Sendable {
        let displayName: String
    }

    func load() async throws -> Model {
        Model(displayName: "Taylor")
    }

    func document(_ model: Model) -> some HTMLDocument {
        PageDocument(title: model.displayName) {
            main {
                h1 { model.displayName }
            }
        }
    }
}
```

`Component` is the reusable, nestable authoring unit. `HTMLDocument` owns a
complete page and cannot be nested inside a component. The full contract is in
[HTML Authoring Model](docs/HTMLAuthoringModel.md).

### Reusing a public page model

> Available in SwiftWeb 0.19.0 with SwiftHTML 0.21.0.

When several URLs display the same public article, share the article data
and build the document for each request. Declare `input` and `load(_:)` on
the page. Add `loadCache` for model reuse and `layout(_:content:)` for a
common body wrapper. Each is optional.

Here the application's `Articles` store serves one language. It returns the
title and revision from the same snapshot. Its `currentRevision()` reads the
active catalog revision and throws if the authority is unreachable.

```swift
import SwiftHTML
import SwiftWeb

struct Article: Sendable {
    let title: String
    let revision: String
}

@Page("/articles/:slug")
struct ArticlePage {
    struct Params { let slug: String }

    var input: String { params.slug }
    var cache: CachePolicy {
        get async throws { .noStore }
    }

    private static let articles = PageLoadCache<String, Article>(
        capacity: 32,
        currentRevision: { try await Articles.currentRevision() },
        revision: { $0.revision }
    )
    var loadCache: PageLoadCache<String, Article> { Self.articles }

    func load(_ slug: String) async throws -> Article {
        try await Articles.article(slug: slug)
    }

    func document(_ article: Article) -> some HTMLDocument {
        PageDocument(title: article.title) {
            h1 { article.title }
        }
    }

    func layout(_ slug: String, content: some Component) -> some Component {
        main { content }
    }
}
```

| Step | What runs |
|---|---|
| Resolve input | `@Page` reads `input` once. Include every value that changes the model, such as locale or reference date. |
| Find a model | A miss calls `load(_:)` directly. A potential hit checks `currentRevision()`. A changed or missing revision triggers a fresh load. A thrown error propagates. |
| Compose the page | Both paths run `document(_:)` and the optional layout. Insert `content` exactly once. The original head, attributes and assets stay with the document. |
| Deliver the response | `Page.cache` controls HTTP caching independently. The example reuses public data even with `.noStore`. |

Keep one cache per data authority across requests. Inputs must be `Equatable`
and `Sendable`, and models must be `Sendable`. A positive capacity bounds the
entry count. A validated hit promotes the entry to most recently used. Overlapping
misses for one input share the active read. Each waiting request checks the
revision before returning. Cancelling a waiter leaves the read running. Cancelling
the loader lets waiters retry. Failed reads release their slot. Models without a
nonempty revision are never stored or returned to other callers.
Keep cookies, credentials, personal state and request-specific navigation out
of the shared model. Existing `document` and `load()` pages need no changes.

### Public page delivery (development branch)

For a public `@Page` with `input` and `load(_:)`, opt in with
`var delivery: PageDelivery { .versioned }`. Use `.static` only for
build-bound data. The default, `.automatic`, requests no new sharing.
Declare a nested `struct Input: Sendable, Equatable` with one immutable
String, Int or Bool field per declaration. The macro evaluates the input
once, then frames the route and each value in source order. Only printable
ASCII without spaces is supported for receipt strings. Unsupported values
disable reuse. The receipt contains public values, never secrets.

The host must know how to derive the same public inputs before loading.
Only a matched build and approved route with a complete input and validated
revision can skip rendering. Use
`NavigationLink(destination: .currentPage(localURL))` for local links whose
query follows the request. The host validates and binds each occurrence
and issues visitor credentials after shared work. For any unaccounted
request dependency, leave delivery automatic. A declaration cannot prove
that arbitrary Swift code is independent of cookies or global state.
Component vetoes prohibit sharing. HTTP and model caches remain separate.

### Reusing markup at the edge

For immutable markup, use SwiftHTML's
[`Component.cache` and `renderer`](https://github.com/1amageek/swift-html/blob/main/README.md#reusing-published-components).
The document supplies `componentResources`. The host must strip any incoming
`X-SwiftWeb-Resources` header, advertise only its own matching deployment to
the renderer, and replace reserved markers before storing or serving HTML.
An invalid body count or unsatisfied renderer placement fails the HTTP render.

Component modifiers constrain placement within a page. They never dispatch
individual components remotely. A model hit skips the data loader, a resource
hit skips that component's content, and a complete document hit at the host
can skip the page renderer entirely.

### SwiftWebUI

Add the `SwiftWebUI` product when you want higher-level layout and controls:

```swift
.product(name: "SwiftWebUI", package: "swift-web")
```

SwiftWebUI components lower into the same SwiftHTML graph, so raw HTML elements
and SwiftWebUI values can be composed at one page boundary.

```swift
import Foundation
import SwiftHTML
import SwiftWeb
import SwiftWebUI

@Page("/")
struct HomePage {
    var document: some HTMLDocument {
        PageDocument(title: "Home") {
            main {
                VStack(spacing: .large) {
                    Text("Hello SwiftWeb").as(.h1)
                    Link("About", destination: URL(string: "/about")!)
                }
                .frame(maxWidth: 720)
            }
        }
    }
}
```

### Browser components

`ClientComponent` runs in the generated standard Swift WASM runtime. Its
`@State` values and event handlers remain in the browser:

```swift
import SwiftHTML
import SwiftWebUI

public struct Counter: ClientComponent {
    @State private var count = 0

    public init() {}

    public var content: some Component {
        VStack(spacing: .small) {
            Text("Count: \(count)")
            Button("Increment") {
                count += 1
            }
        }
    }
}
```

The default contract places small client components in the eager main bundle.
Large or deferred islands can declare a loading and bundle policy:

```swift
public static let loadPolicy: LoadPolicy = .visible
public static let bundle: BundlePolicy = .named("analytics")
```

Available load policies are `.eager`, `.visible`, `.interaction`, `.idle`, and
`.manual`. See [Client Bundle Loading](docs/ClientBundleLoadingDesign.md) for
bundle resolution, ownership, and production behavior.

## Development Workflow

`sweb dev` maintains desired source state and the currently serving worker. It
materializes generated packages, rebuilds changed browser/server paths, swaps a
ready worker, and recovers from build failures without discarding the last good
application.

```mermaid
flowchart LR
  Edit["edit Sources"] --> Dev["sweb dev"]
  Dev --> Prepare["materialize .swiftweb/generated"]
  Prepare --> Build["build WASM and server worker"]
  Build --> Serve["serve latest successful generation"]
  Serve --> HMR["browser HMR or page patch"]
  HMR --> Edit
```

Generated content is build output. Keep application changes in `Package.swift`
and `Sources`; do not edit `.swiftweb/generated` directly.

| Command | Purpose |
|---|---|
| `sweb new <Name> [--output <directory>]` | Create a minimal application |
| `sweb new <Name> --ai` | Create a chat-oriented SwiftWebUI application |
| `sweb new <Name> --adapter <owner/repository>` | Add an adapter package and configured production environment |
| `sweb prepare [--environment <name>] [--runtime standard|embedded]` | Resolve adapters and materialize configured environments |
| `sweb xcode` | Refresh and open `.swiftweb/generated/dev` |
| `sweb dev [--environment <name>] [--host <host>] [--port <port>]` | Build and run the selected environment locally |
| `sweb storyboard` | Runs the declared application through the [Storyboard selection contract](Sources/SwiftWebCLI/DESIGN.md); the [catalog](https://github.com/1amageek/swift-web-storyboard) is an independent repository |
| `sweb build [--environment <name>] [--runtime standard|embedded]` | Build and verify the selected environment |
| `sweb deploy [--environment <name>] [--runtime standard|embedded]` | Build, verify, and deploy the selected environment |
| `sweb clean [--storyboard] [--swiftpm] [--all]` | Remove selected generated output |

All package commands accept `--package-path <directory>`. Lifecycle commands
select their default environment from the source-controlled `sweb.json`.

Run `sweb xcode` to use the generated `<AppName>-dev` scheme in Xcode:

```bash
cd MyApp
sweb xcode
```

## Production Builds and Deployment

Build the complete selected environment. Service adapters build independent
service applications, the Host adapter owns primary application compilation,
and the Deployment adapter owns platform validation:

```bash
cd MyApp
sweb build --environment production
```

Deploy only after the same environment has passed prepare and build:

```bash
sweb deploy --environment production
```

`sweb deploy` reruns prepare and build before the deployment operation. Remote
state changes remain isolated to selected Service and Deployment adapter deploy
tasks.

The browser runtime profile is selected at the build boundary. Application
source keeps the same actor call surface in both profiles:

```bash
sweb build --environment production --runtime embedded
```

Embedded builds use the pinned matching Embedded WASM SDK. The development
server remains a Standard WASM workflow; use `prepare`, `build`, or `deploy` for
Embedded artifacts.

## Project Layout

```text
MyApp/
├─ Package.swift
├─ sweb.json                  source-controlled environments
├─ Sources/MyApp/
│  ├─ App.swift
│  ├─ Routes/
│  └─ Components/
└─ .swiftweb/                 generated; do not edit
   └─ generated/
      ├─ environments/<name>/workspace/
      │  └─ services/<service-name>/
      ├─ dev/
      ├─ server/
      └─ wasm/
```

SwiftWeb itself is split into runtime, browser, UI, development, and host
targets. The [documentation index](docs/README.md) maps each current contract
to its owning area.

## Host, Deployment, and Service Adapters

Deployment integrations live outside the core package. `sweb new` adds the
selected adapter as a SwiftPM dependency and writes its environment selection
to `sweb.json`:

```bash
sweb new Chat --ai --adapter owner/repository --output .
sweb new App --adapter owner/repository --output .
```

The adapter repository contract is documented in
[Host, Deployment, and Service Adapter Contract](docs/AdapterContract.md).
Service applications remain build/deploy units rather than Swift-facing
interfaces. Actor connections retain the concrete Swift Distributed Actor
surface described by the
[Actor integration design](Sources/SwiftWebRuntime/Actors/DESIGN.md).

## Examples

| Example | Demonstrates |
|---|---|
| [HelloWorld](Examples/HelloWorld) | Minimal app, static `@Page`, SwiftHTML, and SwiftWebUI rendering |
| [CounterApp](Examples/CounterApp) | `.actor(Type.self, identity:)`, local Actor hosting, browser and server `@RemoteActor` calls, hydration, and Server Actions |

```bash
cd Examples/HelloWorld
sweb dev
```

## Documentation

Read the [changelog](CHANGELOG.md) for release-level changes, then use the
[documentation index](docs/README.md) for current public contracts,
architecture decisions, and verification runbooks.

## Contributing

Use the pinned toolchain for every validation command. Run the non-Metal
Native tests with SwiftPM. Bound compilation separately so a cold build does
not consume the test execution budget:

```bash
scripts/swift-test-timeout.sh 1200 -- swift build --build-tests --jobs 2
scripts/swift-test-timeout.sh 120 -- swift test --skip-build
```

Use `--filter <SuiteOrTestName>` for focused runs. Browser tests are opt-in;
the [Service Actor HTTP boundary gate](Tests/BrowserE2E/README.md#service-actor-http-boundary)
checks forwarding between two native hosts through Chromium. It is separate
from the Swift-WASM hydration and development-loop gate, which requires the
full Chromium suite plus WebKit hydration, navigation-free Actor mutation,
and reload persistence. WebKit launch is checked before Swift builds; both
counter npm commands select this same required gate:

```bash
cd Tests/BrowserE2E
npm run install-webkit
npm run counter-wasm
```

See [Development Reconciler Verification](docs/DevServerReconcilerVerification.md)
for the required environment and acceptance conditions.

## License

SwiftWeb is available under the [MIT License](LICENSE).
