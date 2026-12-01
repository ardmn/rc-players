import Testing

/// A time limit of `minutes` where the OS has `.timeLimit` (iOS 16, macOS 13), none below it:
/// a bare `.timeLimit` does not compile at the package's iOS 13 floor.
/// A copy of `RcNativePlayerTestDocuments`' helper, which the Linux manifest leaves out.
/// - Parameter minutes: How long the suite may run before it fails.
/// - Returns: `.timeLimit(.minutes(minutes))`, or a trait that changes nothing.
func timeLimitWhereSupported(minutes: Int) -> any SuiteTrait & TestTrait {
  if #available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *) {
    return .timeLimit(.minutes(minutes))
  }
  return .enabled(if: true)
}
