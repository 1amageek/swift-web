#if os(WASI)
import WASILibc
#else
import Dispatch
#endif

enum DocumentRenderTiming {
    static func now() -> UInt64? {
        #if os(WASI)
        var value: UInt64 = 0
        guard __wasi_clock_time_get(1, 1_000, &value) == 0 else { return nil }
        return value
        #else
        return DispatchTime.now().uptimeNanoseconds
        #endif
    }

    static func header(_ samples: [UInt64?]) -> String? {
        let names = ["graph", "head", "projection", "serialization"]
        guard samples.count == names.count + 1 else { return nil }
        var phases: [String] = []
        for (offset, name) in names.enumerated() {
            guard let start = samples[offset], let end = samples[offset + 1], start <= end else { return nil }
            let microseconds = (end - start) / 1_000
            phases.append(name + ";dur=" + String(Double(microseconds) / 1_000))
        }
        return phases.joined(separator: ", ")
    }
}
