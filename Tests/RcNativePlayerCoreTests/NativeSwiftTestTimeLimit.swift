import Testing

/// `.timeLimit(.minutes(minutes))` where the OS has it, so a hang fails the test: at the package's
/// iOS 13 / macOS 12 floor a bare `.timeLimit` does not compile. Copied from
/// `RcNativePlayerTestDocuments`, which the Linux manifest leaves out.
func timeLimitWhereSupported(minutes: Int) -> any SuiteTrait & TestTrait {
  if #available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *) {
    return .timeLimit(.minutes(minutes))
  }
  return .enabled(if: true)
}
