import Testing

/// `.timeLimit(.minutes(minutes))` where the OS has it (iOS 16, macOS 13), so a hang fails the test.
///
/// Xcode 26 builds this target for the package's iOS 13 floor, where a bare `.timeLimit` does not
/// compile; an older OS runs the test without a limit. `RcNativePlayerTestDocuments` has the same
/// helper for the UIKit suites, since this target also builds on Linux, where that one does not.
func timeLimitWhereSupported(minutes: Int) -> any SuiteTrait & TestTrait {
  if #available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *) {
    return .timeLimit(.minutes(minutes))
  }
  return .enabled(if: true)
}
