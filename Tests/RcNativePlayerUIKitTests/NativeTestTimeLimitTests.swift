import RcNativePlayerTestDocuments
import Testing

@Suite struct NativeTestTimeLimitTests {
  @Test func theHelperIsTheTimeLimitOfThoseMinutesWhereTheOSHasOne() throws {
    let minutesBeforeAHangFails = 3
    let secondsPerMinute = 60

    let trait = timeLimitWhereSupported(minutes: minutesBeforeAHangFails)

    guard #available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *) else { return }
    let timeLimit = try #require(trait as? TimeLimitTrait)
    #expect(timeLimit.timeLimit == .seconds(minutesBeforeAHangFails * secondsPerMinute))
  }
}
