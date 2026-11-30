import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// Kotlin `RcSystemVariableTest` cases ported to the one-pass session (rc-players
/// `rc-player/runtime/src/commonTest/.../RcSystemVariableTest.kt`).
@Suite struct NativeSwiftSystemVariableReferenceTests {
  private typealias System = NativeSwiftSystemVariables

  /// `RcSystemVariableTest`'s fake clock fields and the values its first test expects from them.
  private enum KotlinFakeFields {
    static let offsetSeconds = 7_200
    static let continuousSeconds = KotlinReference.continuousSeconds
    static let timeInSeconds: Float = 1845
    static let timeInMinutes: Float = 990
    static let timeInHours: Float = 16
    static let calendarMonth: Float = 8
    static let weekDay: Float = 3
    static let dayOfMonth: Float = 19
    static let dayOfYear: Float = 231
    static let year: Float = 2026
  }

  private static let millisecondsPerSecond = NativeSwiftDocumentSession.millisecondsPerSecond
  private static let millisecondsPerDay: Int64 = 86_400_000
  /// A clock whose own fields are Kotlin's fake ones, 2026-08-19T16:30:45.250+02:00: a day and two
  /// hours before `EPOCH_MILLIS`, as Kotlin's fake clock returns those fields for any instant.
  private static let kotlinFakeFieldsClock = NativeSwiftWallClock(
    epochMillis: KotlinReference.epochMillis - millisecondsPerDay
      - Int64(KotlinFakeFields.offsetSeconds) * millisecondsPerSecond,
    offsetSeconds: KotlinFakeFields.offsetSeconds)

  /// `RcSystemVariableTest.everyTimeVariableAndroidXPublishesIsLoadedAtTheTopOfAFrame`.
  @Test func everyTimeVariableAndroidXPublishesIsLoadedAtTheTopOfAFrame() throws {
    typealias Fields = KotlinFakeFields
    let expected: [(id: Int, value: Float)] = [
      (System.continuousSeconds, Fields.continuousSeconds),
      (System.timeInSeconds, Fields.timeInSeconds), (System.timeInMinutes, Fields.timeInMinutes),
      (System.timeInHours, Fields.timeInHours), (System.calendarMonth, Fields.calendarMonth),
      (System.offsetToUTC, Float(Fields.offsetSeconds)), (System.weekDay, Fields.weekDay),
      (System.dayOfMonth, Fields.dayOfMonth), (System.dayOfYear, Fields.dayOfYear),
      (System.year, Fields.year),
    ]
    let session = try ResolutionTestDocument.sessionWithEmptyRoot { _ in }

    let values = try session.probeValues(timeSeconds: 0, wallClock: Self.kotlinFakeFieldsClock)

    for (id, value) in expected {
      #expect(values.floats[id] == value, "id \(id): \(values.floats[id] as Any)")
    }
  }

  /// The same test's `EPOCH_SECOND == EPOCH_MILLIS / 1000`, read at `EPOCH_MILLIS` itself: Kotlin's
  /// fake fields belong to another instant, so they cannot share one clock here.
  @Test func epochSecondIsTheFramesInstantInWholeSeconds() throws {
    let session = try ResolutionTestDocument.sessionWithEmptyRoot { _ in }

    let values = try session.probeValues(
      timeSeconds: 0, wallClock: NativeSwiftWallClock(epochMillis: KotlinReference.epochMillis))

    /// The spec under test, so not the session's own constant: Kotlin's `EPOCH_MILLIS / 1000`.
    let kotlinMillisecondsPerSecond: Int64 = 1000
    let expected = Int(KotlinReference.epochMillis / kotlinMillisecondsPerSecond)
    #expect(
      values.integers[System.epochSecond] == expected,
      "\(values.integers[System.epochSecond] as Any)")
  }

  /// `RcSystemVariableTest.aDocumentsOwnDeclarationOutranksTheSystemVariableAtTheSameId`: a
  /// constant at WEEK_DAY stands; ids it did not claim still read the clock.
  @Test func aDocumentsOwnDeclarationOutranksTheSystemVariableAtTheSameId() throws {
    let declaredWeekDay: Float = 20
    let session = try ResolutionTestDocument.sessionWithEmptyRoot { document in
      document.floatConstant(System.weekDay, declaredWeekDay)
    }

    let values = try session.probeValues(timeSeconds: 0, wallClock: Self.kotlinFakeFieldsClock)

    #expect(values.floats[System.weekDay] == declaredWeekDay)
    #expect(values.floats[System.continuousSeconds] == KotlinFakeFields.continuousSeconds)
  }

  /// `RcSystemVariableTest.aClaimedSystemIdIsNotAClock`: a constant at TIME_IN_SEC reads 7 and
  /// does not make the document a clock. The rect is the read Kotlin's `state.system` makes.
  @Test func aClaimedSystemIdIsNotAClock() throws {
    let declaredSeconds: Float = 7
    let session = try ResolutionTestDocument.sessionWithEmptyRoot { document in
      document.floatConstant(System.timeInSeconds, declaredSeconds)
      document.drawRect(widthFrom: System.timeInSeconds)
    }

    let snapshot = try session.snapshot(timeSeconds: 0, wallClock: Self.kotlinFakeFieldsClock)

    #expect(snapshot.drawnWidths == [declaredSeconds], "\(snapshot.drawnWidths)")
    withKnownIssue("the wall-clock refresh scan counts a read of a claimed system id") {
      #expect(!snapshot.needsWallClockRefresh)
    }
  }

  /// `RcSystemVariableTest.anUnsetIdBelowFortyTwoIsItsOwnValue`, read where `integer(id)` is read:
  /// a visibility. Unwritten 40 and the clock's 1 would read themselves (OVERRIDE_VISIBLE, VISIBLE).
  @Test func anUnsetIdBelowFortyTwoIsItsOwnValue() throws {
    let (unwrittenBoxID, clockBoxID) = (5, 6)
    /// Kotlin's unwritten id below 42.
    let unwrittenID = 40
    /// Kotlin's `beginFrame(0f, epochMillis = 1_787_157_045_000L)`.
    let clockEpochMillis: Int64 = 1_787_157_045_000
    let session = try ResolutionTestDocument.session { document in
      document.root { root in
        root.box(componentID: unwrittenBoxID) { $0.visibility(unwrittenID) }
        root.box(componentID: clockBoxID) { $0.visibility(System.continuousSeconds) }
      }
    }
    session.setVisibilityAnimationsEnabled(false)

    let unclocked = try session.snapshot(timeSeconds: 0).root
    let clocked = try session.snapshot(
      timeSeconds: 0, wallClock: NativeSwiftWallClock(epochMillis: clockEpochMillis)
    ).root

    let unwrittenBox = try #require(unclocked.node(withComponentID: unwrittenBoxID))
    let clockBox = try #require(clocked.node(withComponentID: clockBoxID))
    withKnownIssue("an unset integer id below 42 reads 0, not itself") {
      #expect(unwrittenBox.visibility == NativeSwiftVisibility.visible)
      #expect(clockBox.visibility == NativeSwiftVisibility.visible)
    }
  }

  /// The same test's `integer(142) == null`, at 42, the first id not below 42: read as itself it
  /// would have OVERRIDE_VISIBLE (42 & 32), so only an unset read draws it GONE. 142 has no
  /// override bit, so it is GONE either way.
  @Test func anUnsetIdFromFortyTwoUpIsUnset() throws {
    let boxID = 5
    let firstIDNotBelowFortyTwo = 42
    let session = try ResolutionTestDocument.session { document in
      document.root { root in
        root.box(componentID: boxID) { $0.visibility(firstIDNotBelowFortyTwo) }
      }
    }
    session.setVisibilityAnimationsEnabled(false)

    let root = try session.snapshot(timeSeconds: 0).root

    #expect(root.node(withComponentID: boxID)?.visibility == NativeSwiftVisibility.gone)
  }
}

extension Writer {
  /// A visibility modifier that follows the integer at `valueID`.
  fileprivate func visibility(_ valueID: Int) {
    u8(NativeSwiftWireOpcode.modifierVisibility).int(valueID)
  }
}
