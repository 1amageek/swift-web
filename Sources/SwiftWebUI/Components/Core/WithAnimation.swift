import SwiftWebUITheme
import SwiftHTML

/// Runs `body`, animating the state changes it makes with the given animation.
///
/// State captures timing at mutation, so changes before/after this synchronous
/// closure retain their own transaction. Nested calls restore the outer context,
/// including when body throws. Returns/rethrows the closure's result.
@discardableResult
public func withAnimation<Result>(
    _ animation: Animation? = .default,
    _ body: () throws -> Result
) rethrows -> Result {
    let transaction = Transaction()
    transaction.animation = animation.map {
        TransactionAnimation(css: $0.cssValue, durationMilliseconds: $0.totalDurationMilliseconds)
    }
    defer { transaction.animation = nil }
    return try Transaction.withValue(transaction, operation: body)
}
