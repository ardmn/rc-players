import RcNativePlayerTestDocuments
import Testing

@Suite struct NativeTestTimeLimitTests {
  @Test(arguments: twoDifferentLengthsInMinutes)
  func timeLimitWhereSupportedIsATimeLimitOfThoseMinutes(minutesBeforeAHangFails: Int) throws {
    let secondsPerMinute = 60

    let requestedTrait = timeLimitWhereSupported(minutes: minutesBeforeAHangFails)

    guard #available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *) else { return }

    let timeLimitTrait = try #require(requestedTrait as? TimeLimitTrait)
    #expect(timeLimitTrait.timeLimit == .seconds(minutesBeforeAHangFails * secondsPerMinute))
  }

  /// Two lengths, so a helper that ignores its argument fails.
  static let twoDifferentLengthsInMinutes = [1, 3]
}
