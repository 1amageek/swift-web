/// Eligibility for a host-verified public document. Independent of HTTP caching.
/// Opt in only when all public output is determined by Input and the build
/// (plus a verified data revision for versioned pages).
public enum PageDelivery: Sendable, Equatable {
    case automatic, `static`, versioned
}
