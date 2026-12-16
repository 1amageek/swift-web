/// JSON values owned by the browser descriptor encoder; numeric values are generated from integers.
package indirect enum ClientRuntimeDescriptorValue {
    case object([String: ClientRuntimeDescriptorValue])
    case array([ClientRuntimeDescriptorValue])
    case string(String)
    case number(String)
    case null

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
        case .null: output += "null"
        case .number(let value): output += value
        case .string(let value):
            output += "\""
            let bytes = value.utf8
            var start = bytes.startIndex
            var cursor = start
            while cursor < bytes.endIndex {
                let byte = bytes[cursor]
                if byte < 32 || byte == 34 || byte == 92 || byte == 38 || byte == 60 || byte == 62 {
                    output.append(contentsOf: value[start..<cursor])
                    switch byte {
                    case 34: output += "\\\""
                    case 92: output += "\\\\"
                    default:
                        output += byte < 16 ? "\\u000" : "\\u00"
                        output += String(byte, radix: 16)
                    }
                    start = bytes.index(after: cursor)
                }
                bytes.formIndex(after: &cursor)
            }
            output.append(contentsOf: value[start...])
            output += "\""
        }
    }
}
