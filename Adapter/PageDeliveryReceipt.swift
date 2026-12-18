// Standalone reader for small host policies. Build alongside the policy
// without linking the document renderer or allocating a second input buffer.
// The accessor returns an ASCII code unit or -1 at the end of the field.
struct PageDeliveryReceipt {
    let read: (Int32) -> Int32
    private var position: Int32 = 0

    init(read: @escaping (Int32) -> Int32) { self.read = read }

    mutating func consume(_ literal: StaticString) -> Bool {
        literal.withUTF8Buffer { bytes in
            for byte in bytes {
                guard read(position) == Int32(byte) else { return false }
                position += 1
            }
            return true
        }
    }

    mutating func versioned(route: StaticString) -> Bool {
        consume("v1") && string(route)
    }

    mutating func string(_ value: StaticString) -> Bool {
        value.withUTF8Buffer { bytes in
            string(count: Int32(bytes.count)) { Int32(bytes[Int($0)]) }
        }
    }

    mutating func string(count: Int32, input: (Int32) -> Int32) -> Bool {
        guard (0...512).contains(count), consume("s"), decimal(count), consume(":") else { return false }
        for i: Int32 in 0..<count {
            let byte = input(i)
            guard (33...126).contains(byte), read(position) == byte else { return false }
            position += 1
        }
        return true
    }

    mutating func integer(_ value: Int32) -> Bool {
        consume("i") && decimal(value) && consume(";")
    }

    private mutating func decimal(_ value: Int32) -> Bool {
        if value < 0 && !consume("-") { return false }
        var n = value.magnitude
        var divisor: UInt32 = 1
        while n / divisor >= 10 { divisor *= 10 }
        while divisor > 0 {
            guard read(position) == 48 + Int32(n / divisor) else { return false }
            position += 1
            n %= divisor
            divisor /= 10
        }
        return true
    }

    var complete: Bool { position <= 1026 && read(position) == -1 }
}
