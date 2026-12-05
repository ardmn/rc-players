import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// Any value AndroidX's `setNamed*Override` takes (NaN, infinities, strings over 4000 bytes)
/// reaches every consumer without failing the frame, on the Kotlin `RcHostValueEdgeRenderTest`
/// documents.
@Suite(timeLimitWhereSupported(minutes: 2)) struct NativeSwiftHostValueEdgeTests {
  private typealias Documents = HostValueEdgeDocuments
  private typealias Spec = HostValueSpec

  /// Above `Int32.max` (about 2.1e9), so the integer view saturates.
  static let pastInt32: Float = 3e9
  static let edgeFloats: [Float] = [.nan, .infinity, -.infinity, -0.0, pastInt32]
  static let longTexts = [
    // One byte past a document string's limit.
    String(repeating: "x", count: NativeSwiftDocumentDecoder.maximumStringBytes + 1),
    // 100 000 bytes of short words: many wrapped lines.
    String(repeating: "word ", count: 20_000),
    // 50 000 surrogate pairs: 100 000 UTF-16 units, 200 000 UTF-8 bytes.
    String(repeating: "\u{1F600}", count: 50_000),
  ]

  @Test(arguments: try HostValueEdgeFixtures.names(kind: "float"))
  func everyFloatConsumerTakesNonFiniteHostValues(_ fixture: String) throws {
    let document = try HostValueEdgeFixtures.document(fixture)

    for hostFloat in Self.edgeFloats {
      let session = try NativeSwiftDocumentSession.open(data: document, writing: hostFloat)

      HostValueEdgeFixtures.renderFrames(session, "\(fixture) with \(hostFloat)")
    }
  }

  @Test(arguments: try HostValueEdgeFixtures.names(kind: "text"))
  func everyTextConsumerTakesAStringFarOverADocumentString(_ fixture: String) throws {
    let document = try HostValueEdgeFixtures.document(fixture)

    for text in Self.longTexts {
      let session = try NativeSwiftDocumentSession.open(data: document)
      #expect(session.setString(text, for: HostValueEdgeFixtures.textName), "\(fixture)")

      HostValueEdgeFixtures.renderFrames(session, "\(fixture) with \(text.utf16.count) units")
    }
  }

  // MARK: - Marquee

  /// A NaN or 0 velocity gives no finite sweep, so the marquee stands still, as Kotlin's
  /// `androidXMarqueeOffset` does (AndroidX divides by it, MarqueeModifierOperation.java:180).
  @Test func aHostMarqueeVelocityWithoutAFiniteSweepStandsStill() throws {
    let stillVelocities: [Float] = [.nan, 0]

    for velocity in stillVelocities {
      let marquee = try Self.hostMarquee(velocity: velocity)

      #expect(Self.midSweepOffset(marquee) == 0, "\(velocity)")
    }
  }

  /// A negative velocity only flips the sign of AndroidX's phase, which feeds a cosine, so it
  /// sweeps as its magnitude does (MarqueeModifierOperation.java:180-184).
  @Test func aNegativeHostMarqueeVelocitySweepsAsItsMagnitude() throws {
    let velocity = Documents.Marquee.velocity

    let forwards = Self.midSweepOffset(try Self.hostMarquee(velocity: velocity))
    let backwards = Self.midSweepOffset(try Self.hostMarquee(velocity: -velocity))

    #expect(forwards != 0)
    #expect(backwards == forwards)
  }

  /// A marquee moves, and so needs frames, only with a finite sweep: overflowing content and a
  /// velocity that is neither 0 nor NaN, as `androidXMarqueeOffset` reads the duration.
  @Test func aMarqueeWithoutAFiniteSweepNeedsNoFrames() {
    typealias Marquee = Documents.Marquee
    let velocitiesWithoutASweep: [Float] = [0, .nan, .infinity]
    let velocitiesWithASweep = [Marquee.velocity, -Marquee.velocity]
    let overflowsWithoutASweep: [Float] = [0, Marquee.negativeOverflow, .infinity, .nan]

    for velocity in velocitiesWithoutASweep {
      let marquee = Marquee.snapshot(velocity: velocity)
      #expect(!marquee.moves(overflowDistance: Marquee.overflow, density: Marquee.density))
    }
    for velocity in velocitiesWithASweep {
      let marquee = Marquee.snapshot(velocity: velocity)
      #expect(marquee.moves(overflowDistance: Marquee.overflow, density: Marquee.density))
    }
    for overflow in overflowsWithoutASweep {
      let marquee = Marquee.snapshot(velocity: Marquee.velocity)
      #expect(!marquee.moves(overflowDistance: overflow, density: Marquee.density), "\(overflow)")
    }
  }

  // MARK: - Writes equal to a computed value

  /// A host write equal to the value an expression gives its id changes nothing, so the expression
  /// keeps driving it: AndroidX's `overrideFloat` marks an override only for a value `!=` the one
  /// held (RemoteComposeState.java:318-324).
  @Test func aHostWriteEqualToAnExpressionsValueLeavesItDriven() throws {
    typealias Copied = Documents.CopiedByExpression
    let session = try NativeSwiftDocumentSession.open(data: Copied.document())
    let nextInput = Copied.inputDefault + 1
    // A frame computes the value the host's write is compared with.
    let outputBeforeWrites = try session.probeValues(timeSeconds: 0).floats[Copied.outputID]

    try #require(session.setFloat(Copied.inputDefault, for: Copied.outputName))
    try #require(session.setFloat(nextInput, for: HostValueEdgeFixtures.floatName))
    let outputAfterWrites = try session.probeValues(timeSeconds: 0).floats[Copied.outputID]

    #expect(outputBeforeWrites == Copied.inputDefault)
    #expect(outputAfterWrites == nextInput)
  }

  /// `RcHostFloatPinTest.aHostWriteEqualToADocumentConstantDoesNotPinIt`: the rule compares with
  /// the value held, whoever wrote it, so a write equal to a constant is not the host's.
  @Test func aHostWriteEqualToADocumentConstantIsNotTheHosts() throws {
    typealias Copied = Documents.CopiedByExpression
    let session = try NativeSwiftDocumentSession.open(data: Copied.document())

    try #require(session.setFloat(Copied.inputDefault, for: HostValueEdgeFixtures.floatName))
    let written = session.writtenNamedValues().map(\.name)

    #expect(!written.contains(HostValueEdgeFixtures.floatName), "\(written)")
  }

  /// The same for an id a float `DataMapLookup` loads: AndroidX loads it into the map
  /// `overrideFloat` compares with (DataMapLookup.java:142), so the write is not the host's.
  @Test func aHostWriteEqualToADataMapLookupIsNotTheHosts() throws {
    typealias Lookup = Documents.FloatFromDataMap
    let session = try NativeSwiftDocumentSession.open(data: Lookup.document())
    _ = try session.snapshot(timeSeconds: 0)

    try #require(session.setFloat(Lookup.lookedUpValue, for: Lookup.outputName))
    let written = session.writtenNamedValues().map(\.name)

    #expect(!written.contains(Lookup.outputName), "\(written)")
  }

  /// The same after another call resolves the floats between the frame and the write: AndroidX
  /// keeps a lookup's value until the next paint loads it again.
  @Test func aHostWriteEqualToADataMapLookupAfterAProbeIsNotTheHosts() throws {
    typealias Lookup = Documents.FloatFromDataMap
    let session = try NativeSwiftDocumentSession.open(data: Lookup.document())
    let matrixTheDocumentDoesNotHave = 999
    _ = try session.snapshot(timeSeconds: 0)
    _ = try session.probeMatrix(id: matrixTheDocumentDoesNotHave, timeSeconds: 0)

    try #require(session.setFloat(Lookup.lookedUpValue, for: Lookup.outputName))
    let written = session.writtenNamedValues().map(\.name)

    #expect(!written.contains(Lookup.outputName), "\(written)")
  }

  /// After the host overrides a lookup's id and clears it, AndroidX's map holds the host's value
  /// (`updateFloat` skips an overridden id), so a write of the lookup's value is the host's.
  @Test func aHostWriteOfTheLookupsValueAfterAClearedOverrideIsTheHosts() throws {
    typealias Lookup = Documents.FloatFromDataMap
    let session = try NativeSwiftDocumentSession.open(data: Lookup.document())
    let hostValue = Lookup.lookedUpValue + 1
    _ = try session.snapshot(timeSeconds: 0)
    try #require(session.setFloat(hostValue, for: Lookup.outputName))
    _ = try session.snapshot(timeSeconds: 0)
    try #require(session.clearNamedValue(Lookup.outputName))

    try #require(session.setFloat(Lookup.lookedUpValue, for: Lookup.outputName))
    let written = session.writtenNamedValues().map(\.name)

    #expect(written.contains(Lookup.outputName), "\(written)")
  }

  /// The same for an id a `TextLength` computes; a different value pins it, as AndroidX keeps it.
  @Test func aHostWriteEqualToATextLengthLeavesItDriven() throws {
    typealias Length = Documents.TextLengthOfHostText
    let session = try NativeSwiftDocumentSession.open(data: Length.document())
    let initialLength = Float(Length.initialText.utf16.count)
    let longerText = Length.initialText + Length.initialText
    let hostLength = initialLength - 1
    let lengthBeforeWrites = try session.probeValues(timeSeconds: 0).floats[Length.lengthID]

    try #require(session.setFloat(initialLength, for: Length.lengthName))
    try #require(session.setString(longerText, for: HostValueEdgeFixtures.textName))
    let lengthAfterEqualWrite = try session.probeValues(timeSeconds: 0).floats[Length.lengthID]
    try #require(session.setFloat(hostLength, for: Length.lengthName))
    let lengthAfterDifferentWrite = try session.probeValues(timeSeconds: 0).floats[Length.lengthID]

    #expect(lengthBeforeWrites == initialLength)
    #expect(lengthAfterEqualWrite == Float(longerText.utf16.count))
    #expect(lengthAfterDifferentWrite == hostLength)
  }

  // MARK: - Text

  /// A host's autosize bounds as Kotlin's `rcAutoSizeRange` takes them: `CoreText`'s defaults for a
  /// NaN or non-positive bound, each at most `RC_MAX_TEXT_SIZE_PX`, the minimum never above the
  /// maximum.
  @Test func aHostAutosizeBoundIsCappedAsTheKotlinPlayerCapsIt() throws {
    typealias Bounds = Documents.AutosizeBetweenHostBounds
    let largest = Spec.largestTextSize
    // A minimum above the maximum.
    let aboveMaximum: Float = 900
    let belowMinimum: Float = 20
    let cases: [(minimum: Float, maximum: Float, expected: ClosedRange<Float>)] = [
      (.infinity, .infinity, largest...largest),
      (.nan, .nan, Spec.autosizeDefaultMinimum...Spec.autosizeDefaultMaximum),
      (-.infinity, Self.pastInt32, Spec.autosizeDefaultMinimum...largest),
      (aboveMaximum, belowMinimum, belowMinimum...belowMinimum),
    ]

    for (minimum, maximum, expected) in cases {
      let session = try NativeSwiftDocumentSession.open(
        data: Bounds.document(), writing: minimum, to: Bounds.minimumName)
      try #require(session.setFloat(maximum, for: Bounds.maximumName))
      let autosize = try Self.firstText(session).autosize

      #expect(
        autosize
          == NativeSwiftTextAutosize(
            minimumFontSize: expected.lowerBound, maximumFontSize: expected.upperBound),
        "\(minimum)...\(maximum)")
    }
  }

  /// Android's `Paint.setTextSize` ignores a size below 0 or NaN (hwui `jni/Paint.cpp:1001`) on a
  /// just-reset paint (AndroidPaintContext.java:533), so such text draws at Skia's default, in
  /// pixels; Kotlin's `rcTextSizePixels` caps a size at `RC_MAX_TEXT_SIZE_PX`.
  @Test func aHostTextSizeBelowZeroIsAndroidsDefaultSize() throws {
    let skia = Spec.skiaDefaultTextSize
    let largest = Spec.largestTextSize
    let hugeNegative: Float = -1e30
    let hugePositive: Float = 1e30
    // Any size inside the range Android takes as it is.
    let ordinary: Float = 18
    let cases: [(hostSize: Float, expected: Float)] = [
      (.nan, skia), (-.infinity, skia), (hugeNegative, skia), (-1, skia), (0, 0),
      (hugePositive, largest), (.infinity, largest), (largest, largest), (ordinary, ordinary),
    ]

    for (hostSize, expected) in cases {
      let session = try NativeSwiftDocumentSession.open(
        data: Documents.textSizedByHostFloat(), writing: hostSize)
      let text = try Self.firstText(session)

      #expect(text.size == expected, "\(hostSize)")
      let androidIgnoresTheSize = hostSize.isNaN || hostSize < 0
      if androidIgnoresTheSize { #expect(!text.sizeIsDensityTyped, "\(hostSize)") }
    }
  }

  /// A host's text weight takes Kotlin's `rcFontWeight`: NaN is the normal weight, and any other
  /// value is held to the range `FontWeight` takes.
  @Test func aHostTextWeightIsNormalised() throws {
    let hugePositive: Float = 1e30
    // `FontWeight.Bold`, inside the range.
    let bold: Float = 700
    let cases: [(hostWeight: Float, expected: Float)] = [
      (.nan, Spec.normalWeight), (.infinity, Spec.heaviestWeight),
      (-.infinity, Spec.lightestWeight), (hugePositive, Spec.heaviestWeight),
      (-1, Spec.lightestWeight), (bold, bold),
    ]

    for (hostWeight, expected) in cases {
      let session = try NativeSwiftDocumentSession.open(
        data: Documents.textWeightedByHostFloat(), writing: hostWeight)

      #expect(try Self.firstText(session).weight == expected, "\(hostWeight)")
    }
  }

  /// A text snapshot a host builds itself follows the same rules, so no platform player has to
  /// refuse a NaN size or weight; Skia's default size is in pixels, never density-scaled.
  @Test func aTextSnapshotNormalisesItsSizeAndWeight() {
    let ordinarySize: Float = 18
    let bold: Float = 700
    let cases: [(size: Float, weight: Float, expectedSize: Float, expectedWeight: Float)] = [
      (.nan, .nan, Spec.skiaDefaultTextSize, Spec.normalWeight),
      (-1, -.infinity, Spec.skiaDefaultTextSize, Spec.lightestWeight),
      (.infinity, .infinity, Spec.largestTextSize, Spec.heaviestWeight),
      (ordinarySize, bold, ordinarySize, bold),
    ]

    for entry in cases {
      let text = NativeSwiftTextSnapshot(
        value: "a", colorARGB: Documents.opaqueBlackARGB, size: entry.size, style: 0,
        weight: entry.weight, familyID: -1, alignment: .start, overflow: 1, maximumLines: 1,
        sizeIsDensityTyped: true)

      #expect(text.size == entry.expectedSize, "\(entry)")
      #expect(text.weight == entry.expectedWeight, "\(entry)")
      #expect(text.sizeIsDensityTyped == (entry.size >= 0), "\(entry)")
    }
  }

  /// A fractional weight is truncated toward zero, as both AndroidX players take it:
  /// `weight.toInt()` (RcPlayerTextLayout.kt:354) and `(int) mFontWeightValue` (CoreText.java:517).
  @Test func aFractionalTextWeightIsTruncated() throws {
    // Above a half, and exactly a half: rounding half up would carry them to 451 and 700.
    let aboveAHalf: Float = 450.7
    let atAHalf: Float = 699.5
    // Below the lightest weight and past the heaviest by a fraction: the clamp still holds.
    let belowTheLightest: Float = 0.5
    let pastTheHeaviest: Float = 1_000.9
    let cases: [(weight: Float, expected: Float)] = [
      (aboveAHalf, 450), (atAHalf, 699), (belowTheLightest, Spec.lightestWeight),
      (pastTheHeaviest, Spec.heaviestWeight),
    ]

    for (weight, expected) in cases {
      let session = try NativeSwiftDocumentSession.open(
        data: Documents.textWeightedByHostFloat(), writing: weight)
      let text = NativeSwiftTextSnapshot(
        value: "a", colorARGB: Documents.opaqueBlackARGB, size: 1, style: 0, weight: weight,
        familyID: -1, alignment: .start, overflow: 1, maximumLines: 1)

      #expect(try Self.firstText(session).weight == expected, "\(weight)")
      #expect(text.weight == expected, "\(weight)")
    }
  }

  /// A canvas paint's text size, as the AppKit player draws it, follows Android's rule with the
  /// paint's default for a size Android ignores: Kotlin's `rcTextSizePixels`.
  @Test func aPaintTextSizeTakesAndroidsRule() {
    let paintDefault = Spec.paintDefaultTextSize
    let largest = Spec.largestTextSize
    let ordinary: Float = 18
    let hugePositive: Float = 1e30
    let cases: [(size: Float, expected: Float)] = [
      (.nan, paintDefault), (-1, paintDefault), (-.infinity, paintDefault), (0, 0),
      (ordinary, ordinary), (hugePositive, largest), (.infinity, largest),
    ]

    for (size, expected) in cases {
      let capped = NativeSwiftTextSnapshot.cappedTextSize(size, unset: paintDefault)
      #expect(capped == expected, "\(size)")
    }
  }

  // MARK: - Layout

  /// A host offset reaches the snapshot as a finite number: NaN reads 0 and an infinity is the
  /// largest finite float of its sign, as Kotlin's `roundHalfUpToInt` reads it.
  @Test func aHostOffsetIsSaturatedInTheSnapshot() throws {
    let document = try HostValueEdgeFixtures.document("offset")
    let ordinary: Float = -12.5
    let largest = Float.greatestFiniteMagnitude
    let cases: [(hostOffset: Float, expected: Float)] = [
      (.nan, 0), (.infinity, largest), (-.infinity, -largest), (Self.pastInt32, Self.pastInt32),
      (ordinary, ordinary),
    ]

    for (hostOffset, expected) in cases {
      let session = try NativeSwiftDocumentSession.open(data: document, writing: hostOffset)
      let nodes = try session.snapshot(timeSeconds: 0).root.subtree
      let offsets = nodes.map { [$0.offsetX, $0.offsetY] }

      #expect(offsets.joined().allSatisfy { $0.isFinite }, "\(hostOffset)")
      #expect(offsets.contains([expected, expected]), "\(hostOffset)")
    }
  }

  /// Kotlin passes `NaN.dp`, `Dp.Unspecified`, to `widthIn(max =)` and `heightIn`
  /// (`applyWidthRange`), which leaves the bound unset.
  @Test func aNaNSizeInMaximumIsUnbounded() throws {
    let ordinaryMaximum: Float = 50
    let cases: [(hostMaximum: Float, expected: Float)] = [
      (.nan, NativeSwiftNodeSnapshot.noMaximum), (ordinaryMaximum, ordinaryMaximum),
    ]

    for opcode in [NativeSwiftWireOpcode.modifierWidthIn, NativeSwiftWireOpcode.modifierHeightIn] {
      for (hostMaximum, expected) in cases {
        let session = try NativeSwiftDocumentSession.open(
          data: Documents.canvasUnderHostMaximum(opcode), writing: hostMaximum)
        let root = try session.snapshot(timeSeconds: 0).root
        let canvas = try #require(root.component(Documents.componentID))

        let isWidth = opcode == NativeSwiftWireOpcode.modifierWidthIn
        let maximum = isWidth ? canvas.maximumWidth : canvas.maximumHeight
        #expect(maximum == expected, "opcode \(opcode), \(hostMaximum)")
      }
    }
  }

  // MARK: - Springs

  /// A spring towards a non-finite target reads it, as AndroidX's `SpringStopEngine` does, but
  /// stops requesting frames.
  @Test func aSpringTowardsANonFiniteTargetStopsThere() throws {
    for target in [Float.nan, .infinity, -.infinity] {
      var spring = try SpringProbe()

      try spring.retarget(target)
      let held = try spring.frame()

      #expect(!held.isMoving, "\(target)")
      #expect(HostValueParityFixture.same(try #require(held.value), target), "\(target)")
    }
  }

  /// After a non-finite target, a finite one settles the spring at rest there, as Kotlin's
  /// `settleAt` does, and the next target springs again rather than jumping.
  @Test func aSpringRecoversFromANonFiniteTarget() throws {
    let recoveredTarget: Float = 2
    let nextTarget: Float = 3

    for target in [Float.nan, .infinity, -.infinity] {
      var spring = try SpringProbe()
      try spring.retarget(target)
      _ = try spring.frame()

      try spring.retarget(recoveredTarget, framesAfter: 0)
      let recovered = try spring.frame()
      let settled = try spring.frame()
      try spring.retarget(nextTarget, framesAfter: 0)
      let moving = try spring.frame()

      #expect(recovered.value == recoveredTarget, "after \(target)")
      #expect(!settled.isMoving, "after \(target)")
      #expect(moving.isMoving, "after \(target)")
      let isBetweenTargets = moving.value.map { $0 > recoveredTarget && $0 < nextTarget } ?? false
      #expect(isBetweenTargets, "after \(target): \(String(describing: moving.value))")
    }
  }

  /// Kotlin's `aSpringConvergesAtCoarseFrameIntervals`: AndroidX over-samples each frame by the
  /// spring's frequency, capped at 1000 (SpringStopEngine.java:231-232, mass 1 at :102).
  @Test func aStiffSpringConvergesAtCoarseFrameIntervalsAsAndroidXDoes() throws {
    typealias Spring = Documents.Spring
    let frameSeconds = 0.1
    // 2 s of coarse frames: long enough to settle.
    let frameCount = 20
    // Float rounding of the integrator against the Double reference.
    let tolerance = 1e-3
    let start: Float = 0
    let target: Float = 1
    // Critically damped, the spring never passes its target; the margin is float rounding.
    let overshootMargin: Float = 0.01
    let withoutOvershoot = (start - overshootMargin)...(target + overshootMargin)
    let session = try NativeSwiftDocumentSession.open(
      data: Spring.document(
        initial: start, stiffness: Spring.stiffStiffness, damping: Spring.stiffDamping))
    var reference = AndroidXSpring(
      stiffness: Double(Spring.stiffStiffness), damping: Double(Spring.stiffDamping),
      target: Double(target))
    var time = 0.0
    _ = try session.snapshot(timeSeconds: time)
    _ = try session.probeValues(timeSeconds: time)
    try #require(session.setFloat(target, for: HostValueEdgeFixtures.floatName))

    for _ in 0..<frameCount {
      time += frameSeconds
      _ = try session.snapshot(timeSeconds: time)
      let floats = try session.probeValues(timeSeconds: time).floats
      let springValue = try #require(floats[Spring.springID])
      let expected = reference.position(afterFrameOf: frameSeconds)

      #expect(withoutOvershoot.contains(springValue), "t=\(time): \(springValue)")
      #expect(abs(Double(springValue) - expected) < tolerance, "t=\(time): AndroidX \(expected)")
    }
    #expect(try session.probeValues(timeSeconds: time).floats[Spring.springID] == target)
    #expect(!(try session.snapshot(timeSeconds: time)).needsContinuousFrames)
  }

  // MARK: - Loops

  /// The cases of Kotlin's `RcPlayerStateEdgeValueTest`
  /// (`aLoopThatNeverEndsInJavaStopsAtTheFrameBudget`,
  /// `aLoopLongerThanTheBudgetRunsItsFirstPasses`, `aNaNBoundRunsWhatJavasLoopRuns`): AndroidX
  /// counts a pass and each body operation (LoopOperation.java:126-140) and fails the frame past
  /// its budget; here the loop stops there.
  @Test func aLoopStopsAtTheDocumentsOperationBudget() throws {
    let capped = Documents.Loop.cappedSquarePasses
    // 1 / step = 100 000 passes, past the budget.
    let tinyStep: Float = 0.000_01
    // The float spacing at 1e9 is 64, so a step of 1 never moves the index.
    let stuckStart: Float = 1e9
    let stuckEnd: Float = 2e9
    let shortLoopEnd: Float = 3
    let cases: [(from: Float, until: Float, step: Float, passes: Int)] = [
      (0, 1, tinyStep, capped), (0, .infinity, 1, capped), (0, 1, 0, capped),
      (stuckStart, stuckEnd, 1, capped), (-.infinity, 0, 1, capped),
      (.infinity, .infinity, 1, 0), (0, 1, -1, capped), (0, shortLoopEnd, 1, Int(shortLoopEnd)),
    ]

    for (from, until, step, passes) in cases {
      let document = Documents.Loop.squares(from: from, step: step, until: until)

      let draws = try NativeSwiftDocumentSession.open(data: document).snapshot().root.commands

      #expect(draws.count == passes + 1, "from \(from) until \(until) step \(step)")
    }
  }

  /// The budget is the document's, every loop's passes and body operations together, charged in
  /// the order AndroidX runs them.
  @Test func everyLoopInTheDocumentSharesOneOperationBudget() throws {
    let budget = Spec.loopOperationBudget
    let squaresPerPass = 3
    let operationsPerPass = 1 + squaresPerPass
    // Each loop alone would take 1.5 times the budget.
    let passesPerLoop = Float(budget) * 3 / 4

    let squaresInOneLoop = try Self.drawCount { writer in
      writer.loop(from: 0, step: 1, until: .infinity) { body in
        for _ in 0..<squaresPerPass { Documents.drawUnitSquare(body) }
      }
    }
    let squaresInTwoLoops = try Self.drawCount { writer in
      for _ in 0..<2 {
        writer.loop(from: 0, step: 1, until: passesPerLoop, Documents.drawUnitSquare)
      }
    }

    #expect(NativeSwiftDocumentDecoder.maxOpCount == budget)
    #expect(squaresInOneLoop == budget / operationsPerPass * squaresPerPass)
    #expect(squaresInTwoLoops == Documents.Loop.cappedSquarePasses)
  }

  /// The budget is spent once per document, when the loops are unrolled at decode: a loop in a GONE
  /// component still uses its share. AndroidX counts per paint (RemoteContext.java:1146) and paints
  /// no GONE component; a known divergence (`maxOpCount`).
  @Test func aLoopInAGoneCanvasStillUsesItsShareOfTheBudget() throws {
    let goneCanvasID = 2
    let shownCanvasID = 3
    let visibilityID = 70
    // More passes than the budget allows; then a loop that would fit on its own.
    let goneLoopEnd: Float = 15_000
    let shownLoopEnd: Float = 5_000

    let document = Self.document { writer in
      writer.u8(NativeSwiftWireOpcode.dataInt).int(visibilityID).int(NativeSwiftVisibility.gone)
      writer.u8(NativeSwiftWireOpcode.layoutRoot).int(1)
      writer.squareLoopCanvas(id: goneCanvasID, visibilityID: visibilityID, until: goneLoopEnd)
      writer.squareLoopCanvas(id: shownCanvasID, until: shownLoopEnd)
      writer.u8(NativeSwiftWireOpcode.containerEnd)
    }
    let root = try NativeSwiftDocumentSession.open(data: document).snapshot().root
    let gone = try #require(root.component(goneCanvasID))
    let shown = try #require(root.component(shownCanvasID))

    #expect(gone.visibility == NativeSwiftVisibility.gone)
    #expect(gone.commands.count == Documents.Loop.cappedSquarePasses)
    #expect(shown.commands.isEmpty)
  }

  /// After the loop its index holds the last value it took, as the Kotlin player's `setFloat` of
  /// each pass leaves it, a capped loop's included.
  @Test func aCappedLoopLeavesItsIndexAtTheLastPass() throws {
    let capped = Documents.Loop.cappedSquarePasses
    let cases: [(step: Float, lastIndex: Float)] = [(1, Float(capped - 1)), (0, 0)]

    for (step, lastIndex) in cases {
      let document = Documents.Loop.indexedSquaresThenIndex(step: step)

      let draws = try NativeSwiftDocumentSession.open(data: document).snapshot().root.commands

      #expect(draws.count == capped + 1, "step \(step)")
      #expect(draws.last?.values.first == lastIndex, "step \(step)")
    }
  }

  // MARK: - Helpers

  /// The marquee of `Marquee.document()` after a host sets its velocity.
  private static func hostMarquee(velocity: Float) throws -> NativeSwiftMarqueeSnapshot {
    let session = try NativeSwiftDocumentSession.open(
      data: Documents.Marquee.document(), writing: velocity)
    let root = try session.snapshot(timeSeconds: Documents.Marquee.midSweepSeconds).root
    return try #require(root.subtree.compactMap(\.marquee).first)
  }

  private static func midSweepOffset(_ marquee: NativeSwiftMarqueeSnapshot) -> Float {
    typealias Marquee = Documents.Marquee
    return marquee.offset(
      overflowDistance: Marquee.overflow, density: Marquee.density,
      elapsedSeconds: Marquee.midSweepSeconds)
  }

  /// The first text in the session's first frame.
  private static func firstText(
    _ session: NativeSwiftDocumentSession
  ) throws -> NativeSwiftTextSnapshot {
    let root = try session.snapshot(timeSeconds: 0).root
    return try #require(root.subtree.compactMap(\.text).first)
  }

  private static func document(_ build: (Writer) -> Void) -> Data {
    let writer = Writer()
    writer.header(width: Documents.documentSide, height: Documents.documentSide)
    build(writer)
    return writer.data
  }

  /// The draws of a document whose top level `build` writes.
  private static func drawCount(_ build: (Writer) -> Void) throws -> Int {
    try NativeSwiftDocumentSession.open(data: document(build)).snapshot().root.commands.count
  }
}

/// `Documents.Spring.document()` frame by frame, a host retargeting it.
private struct SpringProbe {
  let session: NativeSwiftDocumentSession
  var time = 0.0

  /// Opens the spring and renders its first frame, at rest on the host float's default.
  init() throws {
    session = try NativeSwiftDocumentSession.open(data: HostValueEdgeDocuments.Spring.document())
    _ = try frame()
  }

  /// One frame: the spring's value and whether it still asks for frames.
  mutating func frame() throws -> (value: Float?, isMoving: Bool) {
    let snapshot = try session.snapshot(timeSeconds: time)
    let springID = HostValueEdgeDocuments.Spring.springID
    let springValue = try session.probeValues(timeSeconds: time).floats[springID]
    time += HostValueEdgeDocuments.Spring.frameSeconds
    return (springValue, snapshot.needsContinuousFrames)
  }

  /// Sets the host float, then renders `framesAfter` frames so the spring reads it.
  mutating func retarget(_ target: Float, framesAfter: Int = 1) throws {
    try #require(session.setFloat(target, for: HostValueEdgeFixtures.floatName))
    for _ in 0..<framesAfter { _ = try frame() }
  }
}

extension Writer {
  /// A canvas drawing a unit square a pass of a loop from 0 by 1 to `until`, GONE when the
  /// integer `visibilityID` says so.
  fileprivate func squareLoopCanvas(id: Int, visibilityID: Int? = nil, until: Float) {
    let noAnimation = -1
    u8(NativeSwiftWireOpcode.layoutCanvas).int(id).int(noAnimation)
    if let visibilityID { u8(NativeSwiftWireOpcode.modifierVisibility).int(visibilityID) }
    loop(from: 0, step: 1, until: until, HostValueEdgeDocuments.drawUnitSquare)
    u8(NativeSwiftWireOpcode.containerEnd)
  }
}
