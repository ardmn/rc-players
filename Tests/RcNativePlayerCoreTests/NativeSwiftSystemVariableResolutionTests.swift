import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// Kotlin system-variable, clock, density and particle tests ported to the one-pass session.
@Suite struct NativeSwiftSystemVariableResolutionTests {
  private typealias System = NativeSwiftSystemVariables

  /// CONTINUOUS_SEC at `KotlinReference.epochMillis`: 30:45.250 into the hour.
  private static let kotlinSecondsIntoTheHour: Float = 30 * 60 + 45.25
  /// `EPOCH_MILLIS` read in UTC (the 20th), unlike Kotlin's fake fields (the 19th at +02:00).
  private static let kotlinEpochUTCClock = NativeSwiftWallClock(
    epochMillis: KotlinReference.epochMillis)
  /// Kotlin's unscaled FONT_SIZE (`RcSystemVariableTest.kt:661`).
  private static let unscaledFontSize: Float = 14
  private static let millisecondsPerSecond = NativeSwiftDocumentSession.millisecondsPerSecond
  private static let secondsPerMillisecond = NativeSwiftDocumentSession.floatSecondsPerMillisecond

  /// A conversion of `TIME_IN_SEC` is drawn and asks for a wall-clock refresh, at the root and in
  /// layout content: both the resolution steps and the clock scan must see it.
  @Test func aClockConversionIsDrawnAndAsksForAWallClockRefresh() throws {
    let (formattedID, contentID) = (4, 2)
    let epochSeconds = 1_789_821_296
    let millisecondsPastTheSecond = 789
    let secondsPerHour = 3600
    let wallClock = NativeSwiftWallClock(
      epochMillis: Int64(epochSeconds) * Self.millisecondsPerSecond
        + Int64(millisecondsPastTheSecond),
      offsetSeconds: 0)
    /// `TIME_IN_SEC` is the second of the hour.
    let expected = "\(epochSeconds % secondsPerHour)"

    for inLayoutContent in [false, true] {
      let documentBytes = ResolutionTestDocument.data { document in
        document.root { root in
          let formatClock = { (writer: Writer) in
            writer.textFromFloat(formattedID, .variable(System.timeInSeconds))
          }
          if inLayoutContent {
            root.content(componentID: contentID, formatClock)
          } else {
            formatClock(root)
          }
          root.drawText(formattedID)
        }
      }

      let snapshot = try NativeSwiftDocumentSession.open(data: documentBytes).snapshot(
        wallClock: wallClock)
      #expect(snapshot.drawnTexts == [expected], "layoutContent=\(inLayoutContent)")
      #expect(snapshot.needsWallClockRefresh, "layoutContent=\(inLayoutContent)")
    }
  }

  /// `RcSystemVariableTest.namingASystemVariableDoesNotClaimIt`: a named DAY_OF_MONTH or YEAR
  /// still reads the clock.
  @Test func namingASystemVariableDoesNotClaimIt() throws {
    let session = try ResolutionTestDocument.sessionWithEmptyRoot { document in
      document.namedVariable(
        id: System.dayOfMonth, type: NativeSwiftNamedVariableType.float, name: "cal_day")
      document.namedVariable(
        id: System.year, type: NativeSwiftNamedVariableType.float, name: "cal_year")
    }

    let values = try session.probeValues(timeSeconds: 0, wallClock: Self.kotlinEpochUTCClock)
    #expect(
      values.floats[System.dayOfMonth] == Float(ReferenceEpochUTC.dayOfMonth)
        && values.floats[System.year] == Float(ReferenceEpochUTC.year),
      "\(values.floats[System.dayOfMonth] as Any) \(values.floats[System.year] as Any)")
  }

  /// `RcSystemVariableTest`'s continuous-clock test: [CONTINUOUS_SEC] * 2 is 3690.5 at 30:45.250
  /// into the hour and 3691.5 half a second on.
  @Test func anExpressionOverTheContinuousClockMovesBetweenFrames() throws {
    let doubledID = 100
    let halfSecond: Float = 0.5
    let halfSecondMillis = Int64(halfSecond * Float(Self.millisecondsPerSecond))
    let session = try ResolutionTestDocument.sessionWithEmptyRoot { document in
      document.floatExpression(
        doubledID, [.variable(System.continuousSeconds), .literal(2), .multiply])
    }

    let first = try session.probeValues(timeSeconds: 0, wallClock: Self.kotlinEpochUTCClock)
    let halfASecondOn = try session.probeValues(
      timeSeconds: 1,
      wallClock: NativeSwiftWallClock(
        epochMillis: KotlinReference.epochMillis + halfSecondMillis))
    #expect(
      first.floats[doubledID] == Self.kotlinSecondsIntoTheHour * 2,
      "\(first.floats[doubledID] as Any)")
    #expect(
      halfASecondOn.floats[doubledID] == (Self.kotlinSecondsIntoTheHour + halfSecond) * 2,
      "\(halfASecondOn.floats[doubledID] as Any)")
  }

  /// `RcSystemVariableTest.aHostWriteToASystemIdClaimsItForGood`: a host write to OFFSET_TO_UTC
  /// before the first frame survives the clock's load; CONTINUOUS_SEC is 30:45.250 into the hour.
  @Test func aHostWriteToASystemIdClaimsIt() throws {
    let hostOffset: Float = 2
    let session = try ResolutionTestDocument.sessionWithEmptyRoot { document in
      document.drawRect(widthFrom: System.offsetToUTC)
      document.drawRect(widthFrom: System.continuousSeconds)
    }

    #expect(session.setFloat(hostOffset, forID: System.offsetToUTC))
    let widths = try session.snapshot(timeSeconds: 0, wallClock: Self.kotlinEpochUTCClock).drawnWidths
    #expect(widths == [hostOffset, Self.kotlinSecondsIntoTheHour], "\(widths)")
  }

  /// `RcSystemVariableTest.theDensityBuiltInsAreLoadedAndDefaultToAnUnscaledHost`.
  @Test func theDensityBuiltInsDefaultToAnUnscaledHost() throws {
    let (hostDensity, fontScale): (Float, Float) = (2.2625, 1.3)
    let session = try ResolutionTestDocument.sessionWithEmptyRoot { _ in }
    let unscaled = try session.probeValues(timeSeconds: 0)
    #expect(
      unscaled.floats[System.density] == 1
        && unscaled.floats[System.fontSize] == Self.unscaledFontSize)

    session.setHostDensity(hostDensity, fontScale: fontScale)
    let scaled = try session.probeValues(timeSeconds: 0)
    #expect(scaled.floats[System.density] == hostDensity)
    #expect(scaled.floats[System.fontSize] == Self.unscaledFontSize * fontScale * hostDensity)
  }

  /// `RcSystemVariableTest.aDensityThatWouldPoisonADocumentIsIgnoredRatherThanStored` and
  /// `eachHostDensityArgumentIsJudgedOnItsOwn`: a bad density or font scale is dropped on its own.
  @Test func eachHostDensityArgumentIsJudgedOnItsOwn() throws {
    let (goodDensity, goodFontScale): (Float, Float) = (3, 1.5)
    let (negativeFontScale, laterFontScale): (Float, Float) = (-2, 2)
    let session = try ResolutionTestDocument.sessionWithEmptyRoot { _ in }
    session.setHostDensity(goodDensity, fontScale: goodFontScale)
    session.setHostDensity(.nan, fontScale: .nan)
    session.setHostDensity(-.infinity, fontScale: negativeFontScale)

    let afterBadPairs = try session.probeValues(timeSeconds: 0)
    #expect(afterBadPairs.floats[System.density] == goodDensity)
    #expect(
      afterBadPairs.floats[System.fontSize] == Self.unscaledFontSize * goodFontScale * goodDensity)
    session.setHostDensity(0, fontScale: laterFontScale)
    let afterZeroDensity = try session.probeValues(timeSeconds: 0)
    let fontSize = afterZeroDensity.floats[System.fontSize]
    #expect(
      afterZeroDensity.floats[System.density] == goodDensity,
      "\(afterZeroDensity.floats[System.density] as Any)")
    #expect(fontSize == Self.unscaledFontSize * laterFontScale * goodDensity, "\(fontSize as Any)")
  }

  /// A frame with no wall clock leaves EPOCH_SECOND unset, as it leaves the calendar.
  @Test func anUnclockedFrameLeavesTheEpochSecondUnset() throws {
    let session = try ResolutionTestDocument.sessionWithEmptyRoot { _ in }
    let clocked = try session.probeValues(timeSeconds: 0, wallClock: Self.kotlinEpochUTCClock)
    #expect(clocked.integers[System.epochSecond] != nil)

    let unclocked = try session.probeValues(timeSeconds: 1)
    #expect(unclocked.integers[System.epochSecond] == nil)
    #expect(unclocked.floats[System.epochSecond] == nil && unclocked.floats[System.year] == nil)
  }

  /// `RcParticleRuntimeTest.initializationCanReadInjectedFrameClock`: a particle's first value is
  /// [CONTINUOUS_SEC] at the first frame, 4.5 s.
  @Test func aParticleInitialisesFromTheFrameClock() throws {
    let (systemID, particleValueID) = (9, 70)
    let firstFrameSeconds = 4.5
    let session = try ResolutionTestDocument.sessionWithEmptyRoot { document in
      document.particles(
        systemID, variableID: particleValueID, initially: [.variable(System.continuousSeconds)])
      document.particleLoop(systemID, restart: [.literal(0)], update: [.variable(particleValueID)])
      document.drawRect(widthFrom: particleValueID)
    }

    let widths = try session.snapshot(timeSeconds: firstFrameSeconds).drawnWidths
    #expect(widths == [Float(firstFrameSeconds)], "\(widths)")
  }

  /// `TIME_FROM_LOAD_SEC` multiplies in Float (`delta * 1E-3f`, `TimeAttribute.java:314`). Kotlin's
  /// case, 1,000,000 ms after load, where the Float and Double products differ:
  /// `RcPlayerStateTest.evaluatesEveryAndroidXTimeAttributeAgainstAnInjectedFrameClock`.
  @Test func aFromLoadIntervalRoundsAsAFloatProduct() throws {
    let millisecondsAfterLoad: Int64 = 1_000_000
    let floatProduct = Float(millisecondsAfterLoad) * Self.secondsPerMillisecond
    try #require(
      floatProduct
        != Float(Double(millisecondsAfterLoad) * NativeSwiftDocumentSession.secondsPerMillisecond))

    let interval = try Self.fromLoadInterval(
      instantAfterNow: millisecondsAfterLoad, elapsedSeconds: 0)

    #expect(interval == floatProduct, "\(interval as Any)")
  }

  /// The document loaded `elapsedSeconds` before the wall clock's instant, so that instant reads
  /// the elapsed time.
  @Test func aFromLoadIntervalIsTheTimeSinceTheDocumentLoaded() throws {
    let elapsedSeconds = 2.5
    let elapsedMilliseconds = Int64(elapsedSeconds * Double(Self.millisecondsPerSecond))

    let interval = try Self.fromLoadInterval(instantAfterNow: 0, elapsedSeconds: elapsedSeconds)

    #expect(
      interval == Float(elapsedMilliseconds) * Self.secondsPerMillisecond, "\(interval as Any)")
  }

  /// A from-load time attribute over an instant `instantAfterNow` ms after the wall clock, read
  /// `elapsedSeconds` after the document loaded.
  private static func fromLoadInterval(instantAfterNow: Int64, elapsedSeconds: Double) throws
    -> Float?
  {
    let (instantID, intervalID) = (1, 2)
    let now = KotlinReference.epochMillis
    let document = Writer()
    document.header(width: ResolutionTestDocument.side, height: ResolutionTestDocument.side)
    document.u8(NativeSwiftWireOpcode.dataLong).int(instantID).int64(now + instantAfterNow)
    document.u8(NativeSwiftWireOpcode.attributeTime).int(intervalID).int(instantID)
      .u16(NativeSwiftTimeAttributeType.fromLoadSeconds).u16(0)
    let values = try NativeSwiftDocumentSession.open(
      data: document.data, toleratingRootlessData: true
    ).probeValues(timeSeconds: elapsedSeconds, wallClock: NativeSwiftWallClock(epochMillis: now))
    return values.floats[intervalID]
  }
}

extension Writer {
  /// `ParticlesCreate` of one particle with one variable, `variableID`, set to `initially`.
  fileprivate func particles(_ systemID: Int, variableID: Int, initially: [FloatWord]) {
    let (particleCount, variableCount) = (1, 1)
    u8(NativeSwiftWireOpcode.particleDefine).int(systemID).int(particleCount).int(variableCount)
      .int(variableID).int(initially.count)
    for expressionToken in initially { int(expressionToken.wireWord) }
  }

  /// `ParticlesLoop` over `systemID`: its `restart` expression, then one variable's `update`.
  fileprivate func particleLoop(_ systemID: Int, restart: [FloatWord], update: [FloatWord]) {
    let updatedVariables = 1
    u8(NativeSwiftWireOpcode.particleLoop).int(systemID).int(restart.count)
    for expressionToken in restart { int(expressionToken.wireWord) }
    int(updatedVariables).int(update.count)
    for expressionToken in update { int(expressionToken.wireWord) }
  }
}
