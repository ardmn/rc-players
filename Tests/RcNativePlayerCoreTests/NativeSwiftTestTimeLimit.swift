import Testing

/// `.timeLimit(.minutes(minutes))` where the OS has it, so a hang fails the test: Xcode 26 builds
/// tests for the iOS 13 floor, where a bare `.timeLimit` does not compile. Copied from
/// `RcNativePlayerTestDocuments`, which this target cannot import on Linux.
func timeLimitWhereSupported(minutes: Int) -> any SuiteTrait & TestTrait {
  if #available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *) {
    return .timeLimit(.minutes(minutes))
  }
  return .enabled(if: true)
}
