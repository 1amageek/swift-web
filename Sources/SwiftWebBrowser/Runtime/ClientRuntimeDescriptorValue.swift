/// JSON values owned by the browser descriptor encoder; numeric values are generated from integers.
package indirect enum ClientRuntimeDescriptorValue {
    case object([String: ClientRuntimeDescriptorValue])
    case array([ClientRuntimeDescriptorValue])
    case string(String)
    case number(String)

    package func append(to output: inout String) {
        switch self {
        case .object(let values):
            output += "{"
            for (index, key) in values.keys.sorted().enumerated() {
                if index > 0 { output += "," }
                Self.string(key).append(to: &output)
                output += ":"
                values[key]!.append(to: &output)
            }
            output += "}"
        case .array(let values):
            output += "["
            for (index, value) in values.enumerated() {
                if index > 0 { output += "," }
                value.append(to: &output)
            }
            output += "]"
        case .number(let value): output += value
        case .string(let value):
            output += "\""
            for scalar in value.unicodeScalars {
                switch scalar.value {
                case 34: output += "\\\""
                case 92: output += "\\\\"
                case 0...31, 38, 60, 62:
                    let hex = String(scalar.value, radix: 16)
                    output += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
                default: output.unicodeScalars.append(scalar)
                }
            }
            output += "\""
        }
    }
}
