/// Ordered, typed framing for a host's pre-load route plan. Never derived
/// from hydration IDs, reflected type names, or process-local hashes.
public struct PageDeliveryKey: Sendable {
    private var fields = ""
    private var valid = true

    public init(route: String) { append(route) }

    public mutating func append(_ value: String) {
        guard valid, value.utf8.count <= 512, value.utf8.allSatisfy({ (33...126).contains($0) }) else {
            valid = false
            return
        }
        fields += "s" + String(value.utf8.count) + ":" + value
    }
    public mutating func append(_ value: Int) { fields += "i" + String(value) + ";" }
    public mutating func append(_ value: Bool) { fields += value ? "b1" : "b0" }

    public func receipt(for policy: PageDelivery) -> String? {
        guard valid, !fields.isEmpty, fields.utf8.count <= 1024 else { return nil }
        switch policy {
        case .automatic: return nil
        case .static: return "s1" + fields
        case .versioned: return "v1" + fields
        }
    }
}
