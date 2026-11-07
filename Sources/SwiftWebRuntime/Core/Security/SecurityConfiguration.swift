import SwiftHTML
import SwiftWebActors
@_spi(Hosting) import SwiftWebHost
#if canImport(FoundationEssentials)
import FoundationEssentials
#elseif canImport(Foundation)
import Foundation
#endif

public struct SecurityConfiguration: Sendable {
    public var actorGatewayAuthorization: SwiftWebActorAuthorization = .trustedOnly
    public var cors: CORSPolicy
    public var csrf: CSRFPolicy
    public var origin: OriginPolicy
    public var redirects: RedirectPolicy
    public var headers: SecurityHeadersPolicy
    public var forwardedHeaders: ForwardedHeadersPolicy
    #if SWIFTWEB_ACTORS
    public var actors: WebActorSecurityPolicy

    public init(
        cors: CORSPolicy = .sameOrigin,
        csrf: CSRFPolicy = .enabled,
        origin: OriginPolicy = .sameOrigin,
        redirects: RedirectPolicy = .sameOrigin,
        headers: SecurityHeadersPolicy = .browserDefaults,
        forwardedHeaders: ForwardedHeadersPolicy = .ignore,
        actors: WebActorSecurityPolicy = .defaults
    ) {
        self.cors = cors
        self.csrf = csrf
        self.origin = origin
        self.redirects = redirects
        self.headers = headers
        self.forwardedHeaders = forwardedHeaders
        self.actors = actors
    }
    #else
    public init(
        cors: CORSPolicy = .sameOrigin,
        csrf: CSRFPolicy = .enabled,
        origin: OriginPolicy = .sameOrigin,
        redirects: RedirectPolicy = .sameOrigin,
        headers: SecurityHeadersPolicy = .browserDefaults,
        forwardedHeaders: ForwardedHeadersPolicy = .ignore
    ) {
        self.cors = cors
        self.csrf = csrf
        self.origin = origin
        self.redirects = redirects
        self.headers = headers
        self.forwardedHeaders = forwardedHeaders
    }
    #endif

    public static let defaults = SecurityConfiguration()

    public static let strictSelfHosted = SecurityConfiguration(
        headers: .strictSelfHosted
    )

    public func installMiddleware(on middlewares: inout Middlewares) {
        if let corsMiddleware = cors.middleware(
            forwardedHeaders: forwardedHeaders,
            csrfHeaderName: csrf.isEnabled ? csrf.headerName : nil
        ) {
            middlewares.use(corsMiddleware)
        }
        middlewares.use(SecurityMiddleware(configuration: self))
    }

    func makeRequestContext(for request: Request) -> RequestSecurityContext {
        let csrfContext = makeCSRFContext(for: request)
        let nonce = headers.contentSecurityPolicy == nil ? nil : Self.randomToken(byteCount: 16)
        return RequestSecurityContext(
            csrfToken: csrfContext.token,
            csrfFieldName: csrf.formFieldName,
            cspNonce: nonce,
            shouldSetCSRFCookie: csrfContext.shouldSetCookie
        )
    }

    private func makeCSRFContext(for request: Request) -> (token: String?, shouldSetCookie: Bool) {
        guard csrf.isEnabled else {
            return (nil, false)
        }
        if let token = request.cookies[csrf.cookieName], Self.isValidToken(token) {
            return (token, false)
        }
        return (Self.randomToken(byteCount: csrf.tokenByteCount), true)
    }

    static func isValidToken(_ token: String) -> Bool {
        !token.isEmpty && token.allSatisfy { character in
            character.isLetter || character.isNumber || character == "-" || character == "_"
        }
    }

    static func randomToken(byteCount: Int) -> String {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<byteCount).map { _ in UInt8.random(in: UInt8.min...UInt8.max, using: &generator) }
        let token = Base64Coding.encode(bytes)
        return token
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

private struct SecurityConfigurationStorageKey: RuntimeStorageKey {
    typealias Value = SecurityConfiguration
}

extension RequestRuntimeContext {
    package var securityConfiguration: SecurityConfiguration {
        get {
            storage[SecurityConfigurationStorageKey.self] ?? .defaults
        }
        set {
            storage[SecurityConfigurationStorageKey.self] = newValue
        }
    }
}

extension Request {
    package var securityConfiguration: SecurityConfiguration {
        runtimeContext.securityConfiguration
    }

    package var serverConfiguration: ServerConfiguration {
        runtimeContext.serverConfiguration
    }
}
