import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// Kotlin `RcSystemVariableTest` cases ported to the one-pass session (rc-players
/// `rc-player/runtime/src/commonTest/.../RcSystemVariableTest.kt`).
@Suite struct NativeSwiftSystemVariableReferenceTests {
  private typealias System = NativeSwiftSystemVariables

  /// The offset of Kotlin's fake zone: `offsetSeconds = 7_200`.
  private static let kotlinOffsetSeconds = 7_200
  private static let millisecondsPerSecond = NativeSwiftDocumentSession.millisecondsPerSecond
  private static let millisecondsPerDay: Int64 = 86_400_000
  /// Kotlin's fake clock hard-codes 2026-08-19T16:30:45.250 at +02:00, a day and two hours before
  /// its `EPOCH_MILLIS`; a real clock needs that instant to read the same fields.
  private static let kotlinFieldsEpochMillis =
    KotlinReference.epochMillis - millisecondsPerDay
    - Int64(kotlinOffsetSeconds) * millisecondsPerSecond
  private static let kotlinClock = NativeSwiftWallClock(
    epochMillis: kotlinFieldsEpochMillis, offsetSeconds: kotlinOffsetSeconds)
  /// `RcSystemVariableTest`'s CONTINUOUS_SEC at that clock.
  private static let kotlinContinuousSeconds: Float = 1845.25

  /// `RcSystemVariableTest.everyTimeVariableAndroidXPublishesIsLoadedAtTheTopOfAFrame`.
  @Test func everyTimeVariableAndroidXPublishesIsLoadedAtTheTopOfAFrame() throws {
    let expected: [(id: Int, value: Float)] = [
      (System.continuousSeconds, Self.kotlinContinuousSeconds), (System.timeInSeconds, 1845),
      (System.timeInMinutes, 990), (System.timeInHours, 16), (System.calendarMonth, 8),
      (System.offsetToUTC, 7200), (System.weekDay, 3), (System.dayOfMonth, 19),
      (System.dayOfYear, 231), (System.year, 2026),
    ]
    /// Kotlin's `EPOCH_MILLIS / 1000`: the frame's instant in whole seconds.
    let expectedEpochSecond = Int(Self.kotlinFieldsEpochMillis / Self.millisecondsPerSecond)
    let session = try ResolutionTestDocument.sessionWithEmptyRoot { _ in }

    let values = try session.probeValues(timeSeconds: 0, wallClock: Self.kotlinClock)

    for (id, value) in expected {
      #expect(values.floats[id] == value, "id \(id): \(values.floats[id] as Any)")
    }
    #expect(values.integers[System.epochSecond] == expectedEpochSecond)
  }

  /// `RcSystemVariableTest.aDocumentsOwnDeclarationOutranksTheSystemVariableAtTheSameId`: a
  /// constant at WEEK_DAY stands; ids it did not claim still read the clock.
  @Test func aDocumentsOwnDeclarationOutranksTheSystemVariableAtTheSameId() throws {
    let declaredWeekDay: Float = 20
    let session = try ResolutionTestDocument.sessionWithEmptyRoot { document in
      document.floatConstant(System.weekDay, declaredWeekDay)
    }

    let values = try session.probeValues(timeSeconds: 0, wallClock: Self.kotlinClock)

    #expect(values.floats[System.weekDay] == declaredWeekDay)
    #expect(values.floats[System.continuousSeconds] == Self.kotlinContinuousSeconds)
  }

  /// `RcSystemVariableTest.aClaimedSystemIdIsNotAClock`: a constant at TIME_IN_SEC reads 7 and
  /// does not make the document a clock. The rect is the read Kotlin's `state.system` makes.
  @Test func aClaimedSystemIdIsNotAClock() throws {
    let declaredSeconds: Float = 7
    let session = try ResolutionTestDocument.sessionWithEmptyRoot { document in
      document.floatConstant(System.timeInSeconds, declaredSeconds)
      document.drawRect(widthFrom: System.timeInSeconds)
    }

    let snapshot = try session.snapshot(timeSeconds: 0, wallClock: Self.kotlinClock)

    #expect(snapshot.drawnWidths == [declaredSeconds], "\(snapshot.drawnWidths)")
    withKnownIssue("the wall-clock refresh scan counts a read of a claimed system id") {
      #expect(!snapshot.needsWallClockRefresh)
    }
  }

  /// `RcSystemVariableTest.anUnsetIdBelowFortyTwoIsItsOwnValue`, read where `integer(id)` is read:
  /// a visibility (`androidXVisibility`): 40 has OVERRIDE_VISIBLE, 1 is VISIBLE, unset 142 is GONE.
  @Test func anUnsetIdBelowFortyTwoIsItsOwnValue() throws {
    let (unwrittenBoxID, clockBoxID, unsetBoxID) = (5, 6, 7)
    let (unwrittenID, unsetID) = (40, 142)
    let clockEpochMillis: Int64 = 1_787_157_045_000
    let session = try ResolutionTestDocument.session { document in
      document.root { root in
        root.box(componentID: unwrittenBoxID) { $0.visibility(unwrittenID) }
        root.box(componentID: clockBoxID) { $0.visibility(System.continuousSeconds) }
        root.box(componentID: unsetBoxID) { $0.visibility(unsetID) }
      }
    }
    session.setVisibilityAnimationsEnabled(false)

    let unclocked = try session.snapshot(timeSeconds: 0).root
    let clocked = try session.snapshot(
      timeSeconds: 0, wallClock: NativeSwiftWallClock(epochMillis: clockEpochMillis)
    ).root

    withKnownIssue("an unset integer id below 42 reads 0, not itself") {
      #expect(
        unclocked.node(withComponentID: unwrittenBoxID)?.visibility == NativeSwiftVisibility.visible
      )
      #expect(
        clocked.node(withComponentID: clockBoxID)?.visibility == NativeSwiftVisibility.visible)
    }
    #expect(clocked.node(withComponentID: unsetBoxID)?.visibility == NativeSwiftVisibility.gone)
  }
}

extension Writer {
  /// A visibility modifier that follows the integer at `valueID`.
  fileprivate func visibility(_ valueID: Int) {
    u8(NativeSwiftWireOpcode.modifierVisibility).int(valueID)
  }
}
