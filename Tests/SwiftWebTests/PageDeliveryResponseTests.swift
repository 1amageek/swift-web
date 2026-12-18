import SwiftHTML
import SwiftWeb
import Testing
@testable import SwiftWebCore

private struct PublicArticle: HTMLDocument {
    let restriction: ComponentCachePolicy
    var componentResources: ComponentResources? {
        ComponentResources(deployment: "build", entries: [:])
    }
    var head: some Component { title("Article") }
    var body: some Component { div { p("body").cache(restriction) } }
}

struct PageDeliveryResponseTests {
    @Test func onlyMatchedBuildAndCompatibleGraphCanAuthorizeDelivery() async throws {
        let runtime = TestWebRuntime()
        let request = Request(runtime: runtime)
        let input = HTTPField.Name("X-SwiftWeb-Resources")!
        let output = HTTPField.Name("X-SwiftWeb-Delivery")!
        var key = PageDeliveryKey(route: "/article")
        key.append(123)
        let article = PublicArticle(restriction: .versioned)
        let direct = try await article.encodeResponse(for: request, delivery: .versioned, key: key)
        #expect(direct.headers[output] == nil)
        request.headers[input] = "old"
        let stale = try await article.encodeResponse(for: request, delivery: .versioned, key: key)
        #expect(stale.headers[output] == "deny")
        request.headers[input] = "build"
        let valid = try await article.encodeResponse(for: request, delivery: .versioned, key: key)
        #expect(valid.headers[output] == "v1s8:/articlei123;")
        let downgrade = try await article.encodeResponse(for: request, delivery: .static, key: key)
        #expect(downgrade.headers[output] == "deny")
        let personal = try await PublicArticle(restriction: .never)
            .encodeResponse(for: request, delivery: .versioned, key: key)
        #expect(personal.headers[output] == "deny")
        let fixed = try await PublicArticle(restriction: .static)
            .encodeResponse(for: request, delivery: .static, key: key)
        #expect(fixed.headers[output] == "s1s8:/articlei123;")
    }
}
