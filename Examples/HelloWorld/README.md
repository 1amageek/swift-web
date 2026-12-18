# HelloWorld

HelloWorld is the minimal SwiftWeb example. It mounts a single page at `/` and renders a static SwiftWebUI view.

This project uses released SwiftWeb and SwiftHTML packages and the generated
CLI host. Xcode with Swift 6.4 is sufficient for this sample. To run a native server directly in Xcode, see the
[quick start](../../README.md#quick-start).

## Structure

```text
HelloWorld
├─ Package.swift
├─ sweb.json
└─ Sources/HelloWorld
   ├─ App.swift
   └─ Routes/HelloPage.swift
```

## Run

Set up the [CLI](../../README.md#using-the-optional-cli), then run the
following command in `Examples/HelloWorld`.

```bash
sweb dev
```

Open the URL printed by `sweb dev`, usually
[http://127.0.0.1:3000/](http://127.0.0.1:3000/).

## Build

```bash
sweb build --environment local
```

The lifecycle builds the server and verifies the selected local deployment.
HelloWorld has no client island, so it skips the optional browser WASM runtime.
