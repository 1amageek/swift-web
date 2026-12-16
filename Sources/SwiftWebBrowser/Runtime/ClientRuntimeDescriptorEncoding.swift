import SwiftHTML
import SwiftWebActors

/// Foundation-free encoding of the existing browser descriptor contract.
package enum ClientRuntimeDescriptorEncoding {
    package static func encode(_ descriptor: SwiftWebClientRuntimeDescriptor, compact: Bool = false) -> String {
        var value: [String: ClientRuntimeDescriptorValue] = [
            "mode": .string(descriptor.mode.rawValue),
            "hydrationIndex": compact ? clientRows(descriptor.hydrationIndex) : hydrationIndexObject(descriptor.hydrationIndex),
            "actorBindings": .array(descriptor.actorBindings.map { binding in
                .object(["contractKey": .string(binding.contractKey), "actorTypeHigh": .string(String(binding.actorID.type.high)),
                    "actorTypeLow": .string(String(binding.actorID.type.low)), "actorIdentity": .string(binding.actorID.identity)])
            }),
            "actorRouteBindings": .array(descriptor.actorRouteBindings.map { binding in
                .object(["actorTypeHigh": .string(String(binding.actorID.type.high)), "actorTypeLow": .string(String(binding.actorID.type.low)),
                    "actorIdentity": .string(binding.actorID.identity), "transport": .string(binding.route.transport.rawValue),
                    "endpoint": .string(binding.route.endpoint.transportSpecificAddress)])
            }),
        ]
        if let upper = descriptor.documentNodeIDUpperBound { value["documentNodeIDUpperBound"] = .number(String(upper)) }
        if let manifest = descriptor.manifest { value["manifest"] = manifestObject(manifest) }
        if let runtime = descriptor.wasm { value["wasm"] = runtimeObject(runtime) }
        if let security = descriptor.security {
            var fields: [String: ClientRuntimeDescriptorValue] = ["csrfHeaderName": .string(security.csrfHeaderName), "csrfFieldName": .string(security.csrfFieldName)]
            if let token = security.csrfToken { fields["csrfToken"] = .string(token) }
            value["security"] = .object(fields)
        }
        var output = ""
        ClientRuntimeDescriptorValue.object(value).append(to: &output)
        return output
    }

    private static func runtimeObject(_ runtime: SwiftWebWasmClientRuntime) -> ClientRuntimeDescriptorValue {
        var values: [String: ClientRuntimeDescriptorValue] = ["runtimeBundleID": .string(runtime.runtimeBundleID.rawValue),
            "manifestPath": .string(runtime.manifestPath), "runtimeAssetPath": .string(runtime.runtimeAssetPath),
            "additionalBundles": .array(runtime.additionalBundles.map { bundle in .object([
                "id": .string(bundle.id.rawValue),
                "componentTypeNames": .array(bundle.componentTypeNames.map(ClientRuntimeDescriptorValue.string)), "assetPath": .string(bundle.assetPath)]) }),
            "hostScriptPath": .string(runtime.hostScriptPath), "javaScriptKitRuntimePath": .string(runtime.javaScriptKitRuntimePath),
            "importNamespace": .string(runtime.importNamespace), "metricsMode": .string(runtime.metricsMode.rawValue)]
        if let digests = runtime.assetDigests {
            values["assetDigests"] = .object(digests.mapValues(ClientRuntimeDescriptorValue.string))
        }
        return .object(values)
    }

    private static func manifestObject(_ manifest: ClientBundleManifest) -> ClientRuntimeDescriptorValue {
        var value: [String: ClientRuntimeDescriptorValue] = [
            "bundles": .array(manifest.bundles.map { bundle in
                var fields: [String: ClientRuntimeDescriptorValue] = ["id": .string(bundle.id.rawValue),
                    "kind": .string(bundle.kind.rawValue), "symbols": .array(bundle.symbols.map { .string($0.rawValue) }),
                    "dependencies": .array(bundle.dependencies.map { .string($0.rawValue) }),
                    "components": .array(bundle.components.map(componentObject)), "loadPolicy": .string(bundle.loadPolicy.rawValue),
                    "estimatedByteSize": .number(String(bundle.estimatedByteSize))]
                if let asset = bundle.asset {
                    var values: [String: ClientRuntimeDescriptorValue] = ["path": .string(asset.path)]
                    if let hash = asset.contentHash { values["contentHash"] = .string(hash) }
                    if let size = asset.byteSize { values["byteSize"] = .number(String(size)) }
                    fields["asset"] = .object(values)
                }
                return .object(fields)
            }),
            "components": .array(manifest.components.map { component in .object([
                "componentID": componentObject(component.componentID), "typeName": .string(component.typeName),
                "bundleID": .string(component.bundleID.rawValue), "loadPolicy": .string(component.loadPolicy.rawValue),
                "entrySymbols": .array(component.entrySymbols.map { .string($0.rawValue) }),
                "serverSlots": .array(component.serverSlots.map { .string($0.rawValue) }),
                "stateSchemaHash": .string(component.stateSchemaHash), "environmentSchemaHash": .string(component.environmentSchemaHash)]) }),
            "serverSlots": .array(manifest.serverSlots.map(serverSlotObject)),
        ]
        if let id = manifest.runtimeBundleID { value["runtimeBundleID"] = .string(id.rawValue) }
        return .object(value)
    }
    // Rows retain the exact children and fingerprints used by the differ.
    // Intern byte-identical values only. Swift String equality also matches
    // canonically equivalent but byte-distinct user input.
    private static func clientRows(_ index: BrowserHydrationIndex) -> ClientRuntimeDescriptorValue {
        typealias Value = ClientRuntimeDescriptorValue
        var offsets: [[UInt8]: Int] = [:]
        var strings: [Value] = []
        func reference(_ text: String?) -> Value {
            guard let text else { return .null }
            let key = Array(text.utf8)
            if let offset = offsets[key] { return .number(String(offset)) }
            let offset = strings.count
            strings.append(.string(text))
            offsets[key] = offset
            return .number(String(offset))
        }
        func identifier(_ id: HTMLNodeID) -> Value { .number(String(id.rawValue)) }
        let rows = index.nodes.map { node -> Value in
            let attributes = node.attributes.map { attribute -> Value in
                var fields = [reference(attribute.name), reference(attributeKindName(attribute.kind)), reference(attribute.value)]
                if attribute.handlerID != nil || attribute.eventName != nil {
                    fields.append(reference(attribute.handlerID?.rawValue))
                    fields.append(reference(attribute.eventName))
                }
                return .array(fields)
            }
            var fields: [Value] = [identifier(node.id), node.parentID.map(identifier) ?? .null,
                .array(node.childIDs.map(identifier)), reference(node.role.rawValue),
                .number(String(node.fingerprint.rawValue)), reference(node.name ?? node.text), .array(attributes)]
            if node.componentID != nil || node.serverSlotID != nil || node.key != nil {
                fields.append(reference(node.componentID?.rawValue))
                fields.append(reference(node.serverSlotID?.rawValue))
                if let key = node.key { fields.append(keyObject(key)) }
            }
            return .array(fields)
        }
        let components = index.components.map { component -> Value in
            let values = component.environmentSnapshot.values.map { entry -> Value in
                .array([reference(entry.key), reference(entry.valueType), reference(entry.encoding), reference(entry.encodedValue)])
            }
            return hydrationComponentObject(component, environment: .array(values))
        }
        return .object(["version": .number("1"), "strings": .array(strings), "rows": .array(rows),
            "rootID": nodeObject(index.rootID), "components": .array(components),
            "serverSlots": .array(index.serverSlots.map(serverSlotObject)),
            "handlers": .array(index.handlers.map(eventBindingObject))])
    }

    private static func hydrationIndexObject(
        _ index: BrowserHydrationIndex
    ) -> ClientRuntimeDescriptorValue {
        .object([
            "rootID": nodeObject(index.rootID),
            "nodes": .array(index.nodes.map(hydrationNodeObject)),
            "components": .array(index.components.map { hydrationComponentObject($0) }),
            "serverSlots": .array(index.serverSlots.map(serverSlotObject)),
            "handlers": .array(index.handlers.map(eventBindingObject)),
        ])
    }

    private static func hydrationNodeObject(
        _ node: BrowserHydrationNodeRecord
    ) -> ClientRuntimeDescriptorValue {
        var value: [String: ClientRuntimeDescriptorValue] = [
            "id": nodeObject(node.id),
            "childIDs": .array(node.childIDs.map(nodeObject)),
            "role": .string(node.role.rawValue),
            "attributes": .array(node.attributes.map(attributeObject)),
            "eventBindings": .array(node.eventBindings.map(eventBindingObject)),
            "fingerprint": .object(["rawValue": .number(String(node.fingerprint.rawValue))]),
        ]
        if let parentID = node.parentID {
            value["parentID"] = nodeObject(parentID)
        }
        if let name = node.name {
            value["name"] = .string(name)
        }
        if let text = node.text {
            value["text"] = .string(text)
        }
        if let componentID = node.componentID {
            value["componentID"] = componentObject(componentID)
        }
        if let serverSlotID = node.serverSlotID {
            value["serverSlotID"] = .string(serverSlotID.rawValue)
        }
        if let key = node.key {
            value["key"] = keyObject(key)
        }
        return .object(value)
    }

    private static func hydrationComponentObject(
        _ component: BrowserHydrationComponentRecord, environment: ClientRuntimeDescriptorValue? = nil
    ) -> ClientRuntimeDescriptorValue {
        var value: [String: ClientRuntimeDescriptorValue] = [
            "id": componentObject(component.id),
            "typeName": .string(component.typeName),
            "path": .string(component.path),
            "nodeID": nodeObject(component.nodeID),
            "loadPolicy": .string(component.loadPolicy.rawValue),
            "serverSlotIDs": .array(component.serverSlotIDs.map { .string($0.rawValue) }),
            "stateSlots": .array(component.stateSlots.map(stateSlotObject)),
            "environmentSnapshot": environment ?? environmentSnapshotObject(component.environmentSnapshot),
        ]
        if let bundleID = component.bundleID {
            value["bundleID"] = .string(bundleID.rawValue)
        }
        return .object(value)
    }

    private static func serverSlotObject(
        _ slot: ServerSlotRecord
    ) -> ClientRuntimeDescriptorValue {
        .object([
            "id": .string(slot.id.rawValue),
            "ownerComponentID": componentObject(slot.ownerComponentID),
            "componentType": .string(slot.componentType),
            "path": .string(slot.path),
            "nodeID": nodeObject(slot.nodeID),
        ])
    }

    private static func eventBindingObject(
        _ binding: BrowserHydrationEventBinding
    ) -> ClientRuntimeDescriptorValue {
        var value: [String: ClientRuntimeDescriptorValue] = [
            "nodeID": nodeObject(binding.nodeID),
            "handlerID": handlerObject(binding.handlerID),
            "eventName": .string(binding.eventName),
        ]
        if let componentID = binding.componentID {
            value["componentID"] = componentObject(componentID)
        }
        return .object(value)
    }

    private static func attributeObject(
        _ attribute: HTMLAttributeRecord
    ) -> ClientRuntimeDescriptorValue {
        var value: [String: ClientRuntimeDescriptorValue] = [
            "name": .string(attribute.name),
            "kind": .object([attributeKindName(attribute.kind): .object([:])]),
        ]
        if let attributeValue = attribute.value {
            value["value"] = .string(attributeValue)
        }
        if let handlerID = attribute.handlerID {
            value["handlerID"] = handlerObject(handlerID)
        }
        if let eventName = attribute.eventName {
            value["eventName"] = .string(eventName)
        }
        return .object(value)
    }

    private static func attributeKindName(_ kind: HTMLAttributeKind) -> String {
        switch kind {
        case .string: "string"
        case .boolean: "boolean"
        case .tokenList: "tokenList"
        case .url: "url"
        case .urlList: "urlList"
        case .propertyBinding: "propertyBinding"
        case .eventBinding: "eventBinding"
        case .raw: "raw"
        }
    }

    private static func stateSlotObject(
        _ slot: StateSlotRecord
    ) -> ClientRuntimeDescriptorValue {
        .object([
            "id": .object(["rawValue": .string(slot.id.rawValue)]),
            "componentID": componentObject(slot.componentID),
            "valueType": .string(slot.valueType),
            "source": .object([
                "fileID": .string(slot.source.fileID),
                "line": .number(String(slot.source.line)),
                "column": .number(String(slot.source.column)),
            ]),
        ])
    }

    private static func environmentSnapshotObject(
        _ snapshot: ClientEnvironmentSnapshot
    ) -> ClientRuntimeDescriptorValue {
        .object([
            "values": .array(snapshot.values.map { value in
                .object([
                    "key": .string(value.key),
                    "valueType": .string(value.valueType),
                    "encoding": .string(value.encoding),
                    "encodedValue": .string(value.encodedValue),
                ])
            }),
        ])
    }

    private static func nodeObject(
        _ id: HTMLNodeID
    ) -> ClientRuntimeDescriptorValue {
        .object(["rawValue": .number(String(id.rawValue))])
    }

    private static func componentObject(
        _ id: ComponentID
    ) -> ClientRuntimeDescriptorValue {
        .object(["rawValue": .string(id.rawValue)])
    }

    private static func handlerObject(
        _ id: HandlerID
    ) -> ClientRuntimeDescriptorValue {
        .object(["rawValue": .string(id.rawValue)])
    }

    private static func keyObject(
        _ key: Key
    ) -> ClientRuntimeDescriptorValue {
        .object([
            "rawValue": .string(key.rawValue),
            "identity": .string(key.identity),
        ])
    }
}
