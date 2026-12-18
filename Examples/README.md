# SwiftWeb Examples

| Example | Purpose |
|---|---|
| `HelloWorld` | Minimal `@Page` and SwiftWebUI rendering example. |
| `CounterApp` | Canonical `.actor(Type.self, identity:)` sample with local Actor hosting, server and browser `@RemoteActor` calls, WASM hydration, and Server Actions. |

For a native server with Xcode alone, follow the
[quick start](../README.md#quick-start).

These examples use the [optional CLI](../README.md#using-the-optional-cli)
and resolve released SwiftWeb and SwiftHTML packages through SwiftPM.
HelloWorld serves HTML directly. CounterApp also builds a browser runtime
and needs the matching standard Swift SDK for WebAssembly.

Build the CLI from the repository root and add it to this shell's path.

```bash
xcrun swift build --product sweb
export PATH="$(xcrun swift build --show-bin-path):$PATH"
```

Run either example from the repository root. Use the port printed by
`sweb dev` if the default port is busy.

Run the hello world sample:

```bash
cd Examples/HelloWorld
sweb dev
```

Open `http://127.0.0.1:3000/`.

Run the counter sample:

```bash
cd Examples/CounterApp
sweb dev
```

Open `http://127.0.0.1:3000/counter`.
