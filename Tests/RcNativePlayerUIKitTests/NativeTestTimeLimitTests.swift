import RcNativePlayerTestDocuments
import Testing

@Suite struct NativeTestTimeLimitTests {
  @Test(arguments: [1, 3])
  func timeLimitWhereSupportedIsATimeLimitOfThoseMinutes(minutesBeforeAHangFails: Int) throws {
    let secondsPerMinute = 60

    let suiteTrait = timeLimitWhereSupported(minutes: minutesBeforeAHangFails)

    guard #available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *) else { return }

    let timeLimit = try #require(suiteTrait as? TimeLimitTrait)
    #expect(timeLimit.timeLimit == .seconds(minutesBeforeAHangFails * secondsPerMinute))
  }
}
