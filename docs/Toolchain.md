# Toolchain

## Version Contract

For a server-only project, install Xcode with Swift 6.4 and run
`xcrun swift --version`. The CLI uses the active macOS SDK for native
compiler probes. HelloWorld and the default `sweb new` template need no
WebAssembly tools.

For a browser component, install the [Swift SDK for WebAssembly](https://www.swift.org/documentation/articles/wasm-getting-started.html)
for the **same release** as the host compiler. Check the identifiers with
`xcrun swift sdk list`. The CLI selects the SDK from the host version and
runtime profile when preparing and building the app.

| Host compiler | Standard SDK | Embedded SDK |
|---|---|---|
| Swift 6.4 (reported without a patch) | `swift-6.4.0-RELEASE_wasm` | `swift-6.4.0-RELEASE_wasm-embedded` |
| Swift 6.4.x release, where x is the patch number | `swift-6.4.x-RELEASE_wasm` | `swift-6.4.x-RELEASE_wasm-embedded` |
| Pinned development snapshot (`424cae54c1a10da`) | `swift-6.4.x-DEVELOPMENT-SNAPSHOT-2026-08-14-a_wasm` | `swift-6.4.x-DEVELOPMENT-SNAPSHOT-2026-08-14-a_wasm-embedded` |

For example, Swift 6.4.1 uses `swift-6.4.1-RELEASE_wasm` for CounterApp.
If the matching SDK or linker is unavailable, select a complete release
toolchain with its own SDK. A different patch or profile fails validation.

## Automatic discovery

After explicit overrides, `sweb` checks the pinned snapshot under
`~/Library/Developer/Toolchains`, then `xcrun`, then `PATH`. The repository's
`.swift-version` selects that snapshot for Swiftly users. Use
`xcrun swift build --product sweb` to build with the active Xcode selection.

For WebAssembly, the CLI checks the matching toolchain directory and then
the SDK bundle for both `swift` and `wasm-ld`. The development server uses
the standard profile. Select Embedded explicitly for a supported build.

## Optional overrides

For a nonstandard installation, override only the paths that automatic discovery
cannot find. These settings are not part of the normal startup procedure.

| Variable | Override |
|---|---|
| `SWIFT_WEB_HOST_SWIFT` | Host Swift executable |
| `SWIFT_WEB_HOST_TOOLCHAIN_BIN` | Host toolchain directory, when no executable override is set |
| `SWIFT_WEB_WASM_SWIFT` | WASM Swift executable, with `wasm-ld` in the same directory |
| `SWIFT_WEB_WASM_TOOLCHAIN_BIN` | WASM toolchain directory, when no executable override is set |
| `SWIFT_WEB_WASM_SDK` | Supported matching SDK identifier; defaults to the host release and selected profile |

Use real toolchain paths for overrides. A Swiftly shim directory does not contain
`wasm-ld`. Explicit invalid overrides fail rather than falling back silently.

## Selecting a release for CounterApp

When several toolchains are installed, explicitly select the compiler from
the same release as the installed SDK. For Swift 6.4.1 on macOS, run the
following from `Examples/CounterApp` with the updated CLI on your path.

```bash
SWIFT_WEB_HOST_SWIFT="$HOME/Library/Developer/Toolchains/swift-6.4.1-RELEASE.xctoolchain/usr/bin/swift" \
  sweb dev
```

## Validation

Validate every supported manifest mode:

```bash
swift package dump-package
SWIFTWEB_CORE_ONLY=1 swift package dump-package
SWIFTWEB_HOSTED_APPLICATION=1 swift package dump-package
```

Build the CLI:

```bash
swift build --product sweb --jobs 2
```

Validate the Embedded capability surface without the browser-only or external
actor runtime graph:

```bash
SWIFTWEB_CORE_ONLY=1 swift build \
  --swift-sdk swift-6.4.x-DEVELOPMENT-SNAPSHOT-2026-08-14-a_wasm-embedded \
  --product SwiftWebCore \
  --disable-default-traits \
  --jobs 2
```

The public browser runtime remains Standard WASM. The Embedded command checks
the shared core capability contract; disabling default traits intentionally
keeps the Foundation-dependent external actor runtime outside that graph.

Build and process a real browser runtime:

```bash
swift run sweb build \
  --package-path Examples/CounterApp \
  --environment local
```

SwiftPM 6.4 writes release WASM products under:

```text
.swiftweb/generated/.build/wasm/
└─ out/Products/Release-webassembly-wasm32/
   ├─ <product>.wasm
   ├─ <product>.wasm.size.json
   ├─ <product>.wasm.compression.json
   ├─ <product>.wasm.gz
   └─ <product>.wasm.br
```

## Updating a Supported Tuple

Update these values together:

1. `Package.swift` tools version and platform requirements.
2. `.swift-version` only when changing the default tuple.
3. Toolchain and SDK names in package-generation and development sources.
4. CLI templates and generated manifest fixtures when defaults change.
5. `AGENTS.md`, this document, and executable verification commands.
6. Native tests, standard WASM build/link, and browser E2E evidence.

Do not change only the host compiler or only the WASM SDK. A mixed compiler/SDK
tuple is an unsupported build configuration.
