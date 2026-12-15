#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// A clock the test moves by hand, so document time never depends on how long the test ran.
  private final class ManualClock: RemoteComposeNativePlayerClock, @unchecked Sendable {
    private let lock = NSLock()
    private var monotonicSeconds: TimeInterval
    private let wallClockReading: NativeSwiftWallClock?

    init(monotonicSeconds: TimeInterval, wallClock: NativeSwiftWallClock? = nil) {
      self.monotonicSeconds = monotonicSeconds
      wallClockReading = wallClock
    }

    func now() -> TimeInterval { lock.withLock { monotonicSeconds } }

    func wallClock() -> NativeSwiftWallClock? { wallClockReading }

    func advance(by seconds: TimeInterval) { lock.withLock { monotonicSeconds += seconds } }
  }

  /// The AppKit player reads all of its time from the host's clock, as AndroidX
  /// `RemoteComposeView` reads `mClock` (RemoteComposeView.java:1337-1351).
  @MainActor @Suite struct NativeAppKitInjectedClockTests {
    /// Far from zero, so a player that reads process time instead of the clock is caught.
    private static let clockStartSeconds: TimeInterval = 1_000
    /// Exact in binary, so the formatted label has one reading.
    private static let clockAdvanceSeconds: TimeInterval = 2.5
    /// Half of the label's last printed digit.
    private static let labelTolerance = 0.0005
    /// Time the app spends inactive; document time must not count it.
    private static let inactiveSeconds: TimeInterval = 5
    /// Small and whole, so its float value and its text are exact.
    private static let wallClockEpochSeconds: Int64 = 4_096
    private static let millisecondsPerSecond: Int64 = 1_000
    /// Any timestamp a display link could report.
    private static let displayLinkTargetSeconds: TimeInterval = 123.25

    private static let documentSize = 100
    private static let labelTextID = 42
    private static let metadataTextID = 43
    private static let clickAreaID = 44
    /// Any component, so the document has a layout to resolve.
    private static let contentBoxID = 10
    private static let labelDigitsBefore = 10
    private static let labelDigitsAfter = 3
    /// TEXT_FROM_FLOAT packs digits-before into the high half of its digits word.
    private static let digitsBeforeShift = 16

    /// One click area over the whole document, described by the variable `variableID` as text.
    private static func clickAreaDescribedBy(variableID: Int) -> Data {
      typealias Op = NativeSwiftWireOpcode
      let wire = NativeTestWire()
      let side = Float(documentSize)
      wire.header(width: documentSize, height: documentSize)
      wire.u8(Op.textFromFloat).int(labelTextID).int(NativeTestWire.reference(variableID))
        .int((labelDigitsBefore << digitsBeforeShift) | labelDigitsAfter).int(0)
      wire.u8(Op.dataText).int(metadataTextID).utf8("clock")
      wire.u8(Op.clickArea).int(clickAreaID).int(labelTextID)
        .float(0).float(0).float(side).float(side).int(metadataTextID)
      wire.u8(Op.layoutRoot).int(1)
      wire.box(id: contentBoxID, size: side)
      wire.u8(Op.containerEnd)
      return wire.data
    }

    private static func laidOutView(
      describing variableID: Int, clock: any RemoteComposeNativePlayerClock
    ) throws -> NSView {
      let view = try NativeAppKitWindowController.makeView(
        data: clickAreaDescribedBy(variableID: variableID), clock: clock)
      view.frame.size = CGSize(width: documentSize, height: documentSize)
      view.layoutSubtreeIfNeeded()
      return view
    }

    private static func clickAreaElement(in view: NSView) throws -> NSAccessibilityElement {
      let elements = (view.accessibilityChildren() ?? []).compactMap {
        $0 as? NSAccessibilityElement
      }
      return try #require(elements.first { $0.accessibilityRole() == .button })
    }

    /// The click area's description as last resolved, read as a number.
    private static func clickAreaValue(in view: NSView) throws -> Double {
      let label = try #require(try clickAreaElement(in: view).accessibilityLabel())
      return try #require(Double(label.trimmingCharacters(in: .whitespaces)), "label \(label)")
    }

    /// Activates the click area, which resolves the document again at the clock's time.
    private static func press(in view: NSView) throws {
      #expect(try clickAreaElement(in: view).accessibilityPerformPress())
    }

    @Test func documentTimeIsTheInjectedClockTimeSinceTheViewWasMade() throws {
      let clock = ManualClock(monotonicSeconds: Self.clockStartSeconds)
      let view = try Self.laidOutView(
        describing: NativeSwiftSystemVariables.animationTime, clock: clock)
      clock.advance(by: Self.clockAdvanceSeconds)

      try Self.press(in: view)

      let documentTime = try Self.clickAreaValue(in: view)
      #expect(abs(documentTime - Self.clockAdvanceSeconds) <= Self.labelTolerance)
    }

    @Test func aFrozenInjectedClockFreezesDocumentTime() throws {
      let clock = ManualClock(monotonicSeconds: Self.clockStartSeconds)
      let view = try Self.laidOutView(
        describing: NativeSwiftSystemVariables.animationTime, clock: clock)

      try Self.press(in: view)
      let firstTime = try Self.clickAreaValue(in: view)
      try Self.press(in: view)
      let secondTime = try Self.clickAreaValue(in: view)

      #expect(abs(firstTime) <= Self.labelTolerance)
      #expect(abs(secondTime) <= Self.labelTolerance)
    }

    @Test func wallClockVariablesComeFromTheInjectedClock() throws {
      let instant = NativeSwiftWallClock(
        epochMillis: Self.wallClockEpochSeconds * Self.millisecondsPerSecond)
      let clock = ManualClock(monotonicSeconds: Self.clockStartSeconds, wallClock: instant)
      let view = try Self.laidOutView(
        describing: NativeSwiftSystemVariables.epochSecond, clock: clock)

      let firstFrameEpochSecond = try Self.clickAreaValue(in: view)
      try Self.press(in: view)
      let pressedEpochSecond = try Self.clickAreaValue(in: view)

      let expected = Double(Self.wallClockEpochSeconds)
      #expect(abs(firstFrameEpochSecond - expected) <= Self.labelTolerance)
      #expect(abs(pressedEpochSecond - expected) <= Self.labelTolerance)
    }

    @Test func documentTimeStandsStillWhileTheAppIsInactive() throws {
      let clock = ManualClock(monotonicSeconds: Self.clockStartSeconds)
      let view = try Self.laidOutView(
        describing: NativeSwiftSystemVariables.animationTime, clock: clock)
      let center = NotificationCenter.default

      center.post(name: NSApplication.didResignActiveNotification, object: nil)
      clock.advance(by: Self.inactiveSeconds)
      center.post(name: NSApplication.didBecomeActiveNotification, object: nil)
      clock.advance(by: Self.clockAdvanceSeconds)
      try Self.press(in: view)

      let documentTime = try Self.clickAreaValue(in: view)
      #expect(abs(documentTime - Self.clockAdvanceSeconds) <= Self.labelTolerance)
    }

    @Test func frameTimeIsTheDisplayLinkTargetForTheSystemClock() {
      let frameTime = nativeMacFrameTime(
        displayLinkTarget: Self.displayLinkTargetSeconds, clock: RemoteComposeNativeSystemClock())

      #expect(frameTime == Self.displayLinkTargetSeconds)
    }

    @Test func frameTimeIsTheInjectedClockTimeWhateverTheDisplayLinkTarget() {
      let clock = ManualClock(monotonicSeconds: Self.clockStartSeconds)

      let frameTime = nativeMacFrameTime(
        displayLinkTarget: Self.displayLinkTargetSeconds, clock: clock)

      #expect(frameTime == Self.clockStartSeconds)
    }
  }
#endif
