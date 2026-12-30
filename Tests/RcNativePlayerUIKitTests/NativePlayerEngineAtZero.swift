@testable import RcNativePlayerUIKit

extension NativePlayerEngine {
  /// Applies `input` at the time a document opens, for the tests where the time plays no part.
  func apply(_ input: Input) throws -> Update { try apply(input, at: 0) }
}
