import SwiftWebCore
import Testing

struct PageDeliveryTests {
    @Test func typedFieldsAndScopesAreUnambiguous() {
        var first = PageDeliveryKey(route: "/events/:id")
        first.append("a"); first.append("bc"); first.append(1); first.append(false)
        var second = PageDeliveryKey(route: "/events/:id")
        second.append("ab"); second.append("c"); second.append("1"); second.append(false)
        #expect(first.receipt(for: .versioned) == "v1s11:/events/:ids1:as2:bci1;b0")
        #expect(first.receipt(for: .versioned) != second.receipt(for: .versioned))
        #expect(first.receipt(for: .versioned) != first.receipt(for: .static))
        #expect(first.receipt(for: .automatic) == nil)
        first.append("not\na header")
        #expect(first.receipt(for: .versioned) == nil)
    }
}
