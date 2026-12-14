import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) @_spi(RemoteComposeController) import RcNativePlayerCore

/// Where a frame starts and ends: only a frame whose snapshot succeeds is accepted, a refused frame
/// changes nothing, a probe is no frame, and a paint draws its accepted frame's inputs. Where
/// AndroidX has no such scenario, the expected values follow the rules decided on 2026-12-11.
@Suite struct NativeSwiftFrameBoundaryTests {
  typealias Spec = SizeAnimationPaintSpec
  typealias Shapes = CanvasAndroidXShapes
  typealias Matrix = CanvasWireOrderMatrix
  typealias RunActionSpec = NativeSwiftRunActionSpecTests

  /// The instant of the accepted frame, and of the frame after it.
  static let acceptedSeconds = 1.0
  static let laterSeconds = 2.0

  /// Writes `refusing` to `valueID`, expects `frame` to be refused, then writes `restoring` back.
  static func refuse(
    _ session: NativeSwiftDocumentSession, writing refusing: Float, to valueID: Int,
    restoring: Float, _ frame: () throws -> Void
  ) {
    #expect(session.setFloat(refusing, forID: valueID))
    #expect(throws: (any Error).self) { try frame() }
    #expect(session.setFloat(restoring, forID: valueID))
  }

  // MARK: A counter whose frame can be refused

  static let counterID = 740
  static let counterPlusStepID = 741
  static let counterSoundID = 744
  static let counterSoundBytes = Data([1])
  static let counterStart: Float = 0
  static let counterStep: Float = 1
  /// A root running `counter := counter + step` and a sound, then laying out the refusable label.
  static let refusableCounterDocument = ResolutionTestDocument.data { document in
    document.floatConstant(counterID, counterStart)
    declareRefusableLabel(document)
    document.sound(counterSoundID, counterSoundBytes)
    document.floatExpression(
      counterPlusStepID, [.variable(counterID), .literal(counterStep), .add])
    document.root { root in
      root.runAction { actions in
        actions.setFloat(counterID, toExpression: counterPlusStepID)
        actions.playSound(counterSoundID)
      }
      refusableLabel(root)
    }
  }

  static let counterSound: [NativeSwiftEvent] = [
    .playSound(id: counterSoundID, data: counterSoundBytes)
  ]

  /// A refused frame steps nothing: the request at the accepted instant after it, a new frame as
  /// the host's font-size writes changed the session, steps the counter and plays its sound once.
  @Test func aRefusedFrameStepsNothingBeforeTheNextRequest() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.refusableCounterDocument)
    _ = try session.snapshot(timeSeconds: Self.acceptedSeconds)
    _ = session.takeFrameEffects()
    Self.refuse(
      session, writing: Self.refusingFontSize, to: Self.fontSizeID, restoring: Self.goodFontSize
    ) {
      _ = try session.snapshot(timeSeconds: Self.laterSeconds)
    }

    _ = try session.snapshot(timeSeconds: Self.acceptedSeconds)

    let twoFramesSteps = Self.counterStart + 2 * Self.counterStep
    #expect(session.currentValues().floats[Self.counterID] == twoFramesSteps)
    #expect(session.takeFrameEffects() == Self.counterSound)
  }

  /// A probe is no frame: a probe, then the snapshot of the same instant, step the counter once
  /// and play its sound once.
  @Test func aProbeThenASnapshotOfOneInstantStepOnceAndPlayOnce() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.refusableCounterDocument)

    _ = try session.probeValues(timeSeconds: Self.acceptedSeconds)
    _ = try session.snapshot(timeSeconds: Self.acceptedSeconds)

    #expect(session.currentValues().floats[Self.counterID] == Self.counterStart + Self.counterStep)
    #expect(session.takeFrameEffects() == Self.counterSound)
  }

  // MARK: A host write before a repeat of the accepted instant

  /// A host write to the counter of a value no frame produced.
  static let counterWrite: Float = 5
  /// A value the host writes first in the comparison session.
  static let counterDetourWrite: Float = 3

  /// The counter after the accepted frame, the host's `writes`, then a repeat of the frame.
  static func counterAfterARepeat(writing writes: [Float]) throws -> Float? {
    let session = try NativeSwiftDocumentSession.open(data: refusableCounterDocument)
    _ = try session.snapshot(timeSeconds: acceptedSeconds)
    for hostWrite in writes { #expect(session.setFloat(hostWrite, forID: counterID)) }

    _ = try session.snapshot(timeSeconds: acceptedSeconds)

    return session.currentValues().floats[counterID]
  }

  /// A repeat of the accepted instant replays the frame from its start with the host's write
  /// applied, as after a write of another value first.
  @Test
  func aRepeatReplaysTheFrameFromTheHostsWrite() throws {
    let direct = try Self.counterAfterARepeat(writing: [Self.counterWrite])
    let afterADetour = try Self.counterAfterARepeat(writing: [
      Self.counterDetourWrite, Self.counterWrite,
    ])

    #expect(direct == Self.counterWrite + Self.counterStep)
    #expect(afterADetour == Self.counterWrite + Self.counterStep)
  }

  /// A write back to the accepted frame's end value, directly or after another value, leaves
  /// the state unchanged: a repeat of the accepted instant runs no action.
  @Test
  func aWriteBackToTheFramesEndValueLeavesTheRepeatAPaint() throws {
    let frameEnd = Self.counterStart + Self.counterStep
    let direct = try Self.counterAfterARepeat(writing: [frameEnd])
    let afterADetour = try Self.counterAfterARepeat(writing: [Self.counterDetourWrite, frameEnd])

    #expect(direct == frameEnd)
    #expect(afterADetour == frameEnd)
  }

  // MARK: A scroll release before a repeat of the accepted instant

  static let settlingScrollBoxID = 9
  static let settlingScrollPositionID = 195
  static let settlingScrollMaximumID = 196
  static let settlingScrollNotchMaximumID = 197
  static let settlingScrollBoxWidth: Float = 100
  /// Three box heights that differ, so no frame reuses the one before it.
  static let firstScrollBoxHeight: Float = 100
  static let acceptedScrollBoxHeight: Float = 99
  static let repeatedScrollBoxHeight: Float = 101
  /// The host's scroll layout: a 100-unit viewport over 300 units of content.
  static let settlingScrollMeasurement = NativeSwiftScrollMeasurement(
    hostDimension: 100, contentDimension: 300, maxScrollPosition: nil)
  static let firstScrollFrameSeconds = 0.5
  /// The instant of a control frame accepted before the release, unlike `acceptedSeconds`.
  static let earlierAcceptedScrollSeconds = 0.9
  static let scrollReleaseSeconds = 0.98
  /// A fling fast enough to move the scroll before the next frame, in either direction.
  static let flingVelocities: [Float] = [2000, -2000]

  /// A root holding only a vertical scroll box that follows the touch and settles on even notches.
  static let settlingScrollDocument = ResolutionTestDocument.data(
    side: ResolutionTestDocument.largeSide
  ) { document in
    document.root { root in
      root.box(componentID: settlingScrollBoxID) { box in
        box.scrollFollowingTouchOnEvenNotches(
          positionID: settlingScrollPositionID, maximumID: settlingScrollMaximumID,
          notchMaximumID: settlingScrollNotchMaximumID)
      }
    }
  }

  static func scrollBox(height: Float) -> [Int: NativeSwiftMeasuredSize] {
    [
      settlingScrollBoxID: NativeSwiftMeasuredSize(
        width: settlingScrollBoxWidth, height: height)
    ]
  }

  /// The layout of the settling scroll's box at every height.
  static let settlingScrollLayout = [settlingScrollBoxID: settlingScrollMeasurement]

  /// The scroll position at `acceptedSeconds` after a frame accepted at `acceptedAt`, a release
  /// flung at `velocityY`, then a frame at `acceptedSeconds` with a new box height.
  static func scrollPositionAfterARelease(
    acceptedAt: TimeInterval, velocityY: Float
  ) throws -> Float? {
    let session = try NativeSwiftDocumentSession.open(data: settlingScrollDocument)
    _ = try session.snapshot(
      timeSeconds: firstScrollFrameSeconds,
      measuredComponents: scrollBox(height: firstScrollBoxHeight),
      scrollLayout: settlingScrollLayout)
    _ = try session.snapshot(
      timeSeconds: acceptedAt, measuredComponents: scrollBox(height: acceptedScrollBoxHeight),
      scrollLayout: settlingScrollLayout)
    _ = try session.releaseScroll(
      componentID: settlingScrollBoxID,
      sample: NativeSwiftPointerSample(x: 0, y: 0, velocityX: 0, velocityY: velocityY),
      measurement: settlingScrollMeasurement, timeSeconds: scrollReleaseSeconds)

    _ = try session.snapshot(
      timeSeconds: acceptedSeconds,
      measuredComponents: scrollBox(height: repeatedScrollBoxHeight),
      scrollLayout: settlingScrollLayout)

    return session.currentValues().floats[settlingScrollPositionID]
  }

  /// A repeat of the accepted instant replays the frame with every scroll change since it: the
  /// release settles as when the frame before it was accepted earlier.
  @Test(arguments: flingVelocities)
  func aRepeatAfterAScrollReleaseSettlesTheScroll(velocityY: Float) throws {
    let control = try Self.scrollPositionAfterARelease(
      acceptedAt: Self.earlierAcceptedScrollSeconds, velocityY: velocityY)

    let repeated = try Self.scrollPositionAfterARelease(
      acceptedAt: Self.acceptedSeconds, velocityY: velocityY)

    #expect(control != nil)
    #expect(repeated == control)
  }

  /// A refused frame long after the release, when the settle has ended.
  static let refusedAfterTheSettleSeconds = 30.0

  /// `settlingScrollDocument` with the refusable label after the scroll box.
  static let refusableSettlingScrollDocument = ResolutionTestDocument.data(
    side: ResolutionTestDocument.largeSide
  ) { document in
    declareRefusableLabel(document)
    document.root { root in
      root.box(componentID: settlingScrollBoxID) { box in
        box.scrollFollowingTouchOnEvenNotches(
          positionID: settlingScrollPositionID, maximumID: settlingScrollMaximumID,
          notchMaximumID: settlingScrollNotchMaximumID)
      }
      refusableLabel(root)
    }
  }

  /// The scroll position after a release flung at `velocityY`, a frame accepted at
  /// `acceptedSeconds`, a refused frame when `refusingInBetween`, then a repeat of
  /// `acceptedSeconds` with a new box height.
  static func scrollPositionAfterARepeat(
    velocityY: Float, refusingInBetween: Bool
  ) throws -> Float? {
    let session = try NativeSwiftDocumentSession.open(data: refusableSettlingScrollDocument)
    _ = try session.snapshot(
      timeSeconds: firstScrollFrameSeconds,
      measuredComponents: scrollBox(height: firstScrollBoxHeight),
      scrollLayout: settlingScrollLayout)
    _ = try session.releaseScroll(
      componentID: settlingScrollBoxID,
      sample: NativeSwiftPointerSample(x: 0, y: 0, velocityX: 0, velocityY: velocityY),
      measurement: settlingScrollMeasurement, timeSeconds: earlierAcceptedScrollSeconds)
    _ = try session.snapshot(
      timeSeconds: acceptedSeconds, measuredComponents: scrollBox(height: acceptedScrollBoxHeight),
      scrollLayout: settlingScrollLayout)
    if refusingInBetween {
      refuse(session, writing: refusingFontSize, to: fontSizeID, restoring: goodFontSize) {
        _ = try session.snapshot(
          timeSeconds: refusedAfterTheSettleSeconds,
          measuredComponents: scrollBox(height: acceptedScrollBoxHeight),
          scrollLayout: settlingScrollLayout)
      }
    } else {
      #expect(session.setFloat(goodFontSize, forID: fontSizeID))
    }

    _ = try session.snapshot(
      timeSeconds: acceptedSeconds, measuredComponents: scrollBox(height: repeatedScrollBoxHeight),
      scrollLayout: settlingScrollLayout)

    return session.currentValues().floats[settlingScrollPositionID]
  }

  /// A refused frame changes nothing, an ongoing scroll settle included: a repeat of the accepted
  /// instant after it lands where it lands with the same host writes and no refused frame.
  @Test(arguments: flingVelocities)
  func aRefusedFrameLeavesAScrollSettleAlone(velocityY: Float) throws {
    let control = try Self.scrollPositionAfterARepeat(
      velocityY: velocityY, refusingInBetween: false)

    let afterARefusal = try Self.scrollPositionAfterARepeat(
      velocityY: velocityY, refusingInBetween: true)

    #expect(control != nil)
    #expect(afterARefusal == control)
  }

  /// A layout a UIKit host publishes after the accepted frame, longer than the one that frame
  /// loaded.
  static let publishedAfterTheFrameLayout = [
    settlingScrollBoxID: NativeSwiftScrollMeasurement(
      hostDimension: settlingScrollMeasurement.hostDimension,
      contentDimension: 2 * settlingScrollMeasurement.contentDimension, maxScrollPosition: nil)
  ]

  /// The values after the UIKit route: a layout published and resolved at `acceptedSeconds`, a
  /// second layout published, a refused frame when `refusingInBetween`, then a repeat of
  /// `acceptedSeconds`.
  static func valuesAfterAPublishedLayout(
    refusingInBetween: Bool
  ) throws -> [Int: Float] {
    let session = try NativeSwiftDocumentSession.open(data: refusableSettlingScrollDocument)
    session.publishScrollLayout(settlingScrollLayout)
    _ = try session.snapshot(timeSeconds: acceptedSeconds)
    session.publishScrollLayout(publishedAfterTheFrameLayout)
    if refusingInBetween {
      refuse(session, writing: refusingFontSize, to: fontSizeID, restoring: goodFontSize) {
        _ = try session.snapshot(timeSeconds: laterSeconds)
      }
    } else {
      #expect(session.setFloat(goodFontSize, forID: fontSizeID))
    }

    _ = try session.snapshot(timeSeconds: acceptedSeconds)

    return session.currentValues().floats
  }

  /// A refused frame on the UIKit route leaves the published set: the repeat after it refines from
  /// the layout published before the refusal, as with no refused frame (frame-model invariant 6).
  @Test func aRefusedFrameLeavesThePublishedScrollLayout() throws {
    let control = try Self.valuesAfterAPublishedLayout(refusingInBetween: false)

    let afterARefusal = try Self.valuesAfterAPublishedLayout(refusingInBetween: true)

    let published = try #require(Self.publishedAfterTheFrameLayout[Self.settlingScrollBoxID])
    #expect(
      control[Self.settlingScrollMaximumID]
        == published.contentDimension - published.hostDimension)
    #expect(afterARefusal == control)
  }

  // MARK: A host setting a frame reads

  typealias Visibility = NativeSwiftVisibilityTransitionTests
  static let exitFunctionID = 9
  static let exitFunctionArgumentID = 500
  static let shownName = "shown"
  /// The instants of the first frame, the frame the box goes gone in, and the accepted frame
  /// mid-exit.
  static let beforeTheExitSeconds = 0.0
  static let exitStartSeconds = 1.0
  static let midExitSeconds = 1.1

  /// A box whose exit plays a custom visibility animation.
  static let customExitDocument = Visibility.document(
    specs: {
      Visibility.spec(
        $0, enter: NativeSwiftLayoutAnimation.custom, exit: NativeSwiftLayoutAnimation.custom,
        enterFunction: exitFunctionID, exitFunction: exitFunctionID)
    },
    functions: {
      Visibility.boundsFunction($0, id: exitFunctionID, arguments: [exitFunctionArgumentID])
    })

  /// Turning visibility animations off before a repeat of the accepted instant ends the exit in
  /// that repeat.
  @Test func aRepeatAfterVisibilityAnimationsAreTurnedOffEndsTheTransition() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.customExitDocument)
    _ = try session.snapshot(timeSeconds: Self.beforeTheExitSeconds)
    #expect(session.setInteger(NativeSwiftVisibility.gone, for: Self.shownName))
    _ = try session.snapshot(timeSeconds: Self.exitStartSeconds)
    let midExit = try session.snapshot(timeSeconds: Self.midExitSeconds)
    try #require(try Visibility.box(midExit).visibilityTransition != nil)
    session.setVisibilityAnimationsEnabled(false)

    let repeated = try session.snapshot(timeSeconds: Self.midExitSeconds)

    #expect(try Visibility.box(repeated).visibilityTransition == nil)
    #expect(!repeated.needsContinuousFrames)
  }

  /// The marquee's instant, and the first paint time the host pins after its first frame.
  static let marqueeSeconds = 10.0
  static let pinnedFirstPaintSeconds = 9.0

  /// Pinning the first paint time before a repeat of the accepted instant moves the marquee's
  /// clock in that repeat.
  @Test func aRepeatAfterTheFirstPaintTimeIsPinnedReadsThePinnedClock() throws {
    let session = try NativeSwiftDocumentSession.open(data: MarqueeTickerDocument.encodedBytes)
    _ = try session.snapshot(timeSeconds: Self.marqueeSeconds)
    session.setFirstPaintTime(Self.pinnedFirstPaintSeconds)

    let repeated = try session.snapshot(timeSeconds: Self.marqueeSeconds)

    #expect(repeated.marqueeElapsedSeconds == Self.marqueeSeconds - Self.pinnedFirstPaintSeconds)
  }

  // MARK: Run action effects after a forward read

  static let forwardReadValueID = 745
  static let firstSoundID = 746
  static let secondSoundID = 747
  static let firstSoundBytes = Data([1])
  static let secondSoundBytes = Data([2])
  static let secondActionWrite: Float = 20

  /// A canvas reading a value, then a run action playing the first sound, then one writing the
  /// value and playing the second sound, then reading the value again.
  static let forwardReadBeforeTwoSoundsDocument = ResolutionTestDocument.data { document in
    document.floatConstant(forwardReadValueID, 0)
    document.sound(firstSoundID, firstSoundBytes)
    document.sound(secondSoundID, secondSoundBytes)
    document.root { root in
      root.canvas(componentID: Spec.canvasID) { canvas in
        canvas.drawRect(widthFrom: forwardReadValueID)
        canvas.runAction { $0.playSound(firstSoundID) }
        canvas.runAction { actions in
          actions.setFloat(forwardReadValueID, to: secondActionWrite)
          actions.playSound(secondSoundID)
        }
        canvas.drawRect(widthFrom: forwardReadValueID)
      }
    }
  }

  /// A read ahead of a run action's write leaves the run actions' sounds in document order.
  @Test func runActionEffectsComeInDocumentOrderAfterAForwardRead() throws {
    let session = try NativeSwiftDocumentSession.open(
      data: Self.forwardReadBeforeTwoSoundsDocument)

    _ = try session.snapshot(timeSeconds: Self.acceptedSeconds)

    #expect(
      session.takeFrameEffects() == [
        .playSound(id: Self.firstSoundID, data: Self.firstSoundBytes),
        .playSound(id: Self.secondSoundID, data: Self.secondSoundBytes),
      ])
  }

  // MARK: A host text in another Unicode form

  static let captionID = 748
  static let captionLengthID = 749
  static let captionName = "caption"
  /// One text in two Unicode forms: equal to Swift's `==`, not by UTF-16 code units.
  static let composedEAcute = "\u{E9}"
  static let decomposedEAcute = "e\u{301}"

  /// A named text the host writes, and a rect as wide as its UTF-16 length (`TextLength`).
  static let captionLengthDocument = ResolutionTestDocument.data { document in
    document.text(id: captionID, composedEAcute)
    document.namedVariable(
      id: captionID, type: NativeSwiftNamedVariableType.string, name: captionName)
    document.textLength(captionLengthID, of: captionID)
    document.root { $0.drawRect(widthFrom: captionLengthID) }
  }

  /// Checks that the session holds and the frame draws the decomposed caption, code unit for code
  /// unit (`NativeSwiftKotlinEquality.sameCodeUnits`, the project's text equality).
  static func expectTheDecomposedCaption(
    _ session: NativeSwiftDocumentSession, _ frame: NativeSwiftDocumentSnapshot
  ) throws {
    let held = try #require(session.currentValues().texts[captionID])
    #expect(NativeSwiftKotlinEquality.sameCodeUnits(held, decomposedEAcute), "\(Array(held.utf16))")
    #expect(frame.drawnWidths == [Float(decomposedEAcute.utf16.count)])
  }

  /// A host text write after a frame keeps its code units through a repeat of that frame.
  @Test func aRepeatedFrameKeepsAHostTextWrittenInAnotherUnicodeForm() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.captionLengthDocument)
    #expect(session.setString(Self.composedEAcute, for: Self.captionName))
    _ = try session.snapshot(timeSeconds: Self.acceptedSeconds)
    #expect(session.setString(Self.decomposedEAcute, for: Self.captionName))

    _ = try session.snapshot(timeSeconds: Self.acceptedSeconds)
    let next = try session.snapshot(timeSeconds: Self.laterSeconds)

    try Self.expectTheDecomposedCaption(session, next)
  }

  /// A clear, then a write of the same text in another Unicode form, keep the written code units
  /// through a repeat of the frame (the SwiftUI controller's clear-then-write turn).
  @Test func aClearThenAWriteInAnotherUnicodeFormSurviveARepeatedFrame() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.captionLengthDocument)
    #expect(session.setString(Self.composedEAcute, for: Self.captionName))
    _ = try session.snapshot(timeSeconds: Self.acceptedSeconds)
    #expect(session.clearNamedValue(Self.captionName))
    #expect(session.setString(Self.decomposedEAcute, for: Self.captionName))

    _ = try session.snapshot(timeSeconds: Self.acceptedSeconds)
    let next = try session.snapshot(timeSeconds: Self.laterSeconds)

    try Self.expectTheDecomposedCaption(session, next)
  }

  // MARK: A paint draws its frame's inputs

  static let particleSystemID = 760
  static let particlePositionID = 761
  static let secondsSinceLoadID = 762
  static let wallClockSecondsID = 763
  static let scrollBoxID = 764
  /// The time attributes' instant: an id nothing declares, as the review's probe wrote it.
  static let undeclaredInstantID = 0
  /// The wall clocks of the accepted frame and of a later host call, in milliseconds.
  static let acceptedWallClockMillis: Int64 = 11_000
  static let laterWallClockMillis: Int64 = 22_000
  /// What the host writes to the particle's register after the frame.
  static let hostParticleWrite: Float = 99

  /// The measured box's width, a particle moving one unit a frame, the seconds since load and the
  /// wall clock's seconds, each drawn by the canvas; a scroll box beside it.
  static let frameInputsDocument = Spec.document(
    values: { values in
      values.particles(particleSystemID, variableID: particlePositionID, initially: [.literal(0)])
      values.particleLoop(
        particleSystemID, restart: [.literal(0)],
        update: [.variable(particlePositionID), .literal(1), .add])
      values.timeAttribute(
        secondsSinceLoadID, NativeSwiftTimeAttributeType.fromLoadSeconds, of: undeclaredInstantID)
      values.timeAttribute(
        wallClockSecondsID, NativeSwiftTimeAttributeType.second, of: undeclaredInstantID)
    },
    canvas: { canvas in
      for drawnID in [Spec.widthID, particlePositionID, secondsSinceLoadID, wallClockSecondsID] {
        canvas.drawRect(widthFrom: drawnID)
      }
    },
    besideTheCanvas: { $0.box(componentID: scrollBoxID) { $0.scrollSettlingOnEvenNotches() } })

  /// A host call after a frame's snapshot, before its paint.
  enum HostCallAfterTheFrame: String, CaseIterable, CustomTestStringConvertible, Sendable {
    case particleSnapshot
    case particleRegisterWrite
    case particleSnapshots
    case scrollRelease
    case widthRegisterWrite

    var testDescription: String { rawValue }

    /// Makes this call at `laterSeconds` and `laterWallClockMillis`.
    func call(on session: NativeSwiftDocumentSession) throws {
      let spec = NativeSwiftFrameBoundaryTests.self
      switch self {
      case .particleSnapshot:
        _ = try session.particleSnapshot(id: spec.particleSystemID, timeSeconds: spec.laterSeconds)
      case .particleRegisterWrite:
        _ = session.setFloat(spec.hostParticleWrite, forID: spec.particlePositionID)
      case .particleSnapshots:
        _ = try session.particleSnapshots(timeSeconds: spec.laterSeconds)
      case .scrollRelease:
        _ = try session.releaseScroll(
          componentID: spec.scrollBoxID,
          sample: NativeSwiftPointerSample(x: 0, y: 0, velocityX: 0, velocityY: 0),
          measurement: nil, timeSeconds: spec.laterSeconds,
          wallClock: NativeSwiftWallClock(epochMillis: spec.laterWallClockMillis))
      case .widthRegisterWrite:
        _ = session.setFloat(Spec.shownWidth, forID: Spec.widthID)
      }
    }
  }

  /// A paint of the accepted frame draws that frame's width, particle and clocks, whatever the
  /// host called after the frame: host calls show from the next frame.
  @Test(arguments: HostCallAfterTheFrame.allCases)
  func aPaintDrawsItsFramesInputs(after hostCall: HostCallAfterTheFrame) throws {
    let frames = try Spec.HostFrames(
      session: NativeSwiftDocumentSession.open(data: Self.frameInputsDocument))
    try frames.layOut(
      timeSeconds: Self.acceptedSeconds,
      wallClock: NativeSwiftWallClock(epochMillis: Self.acceptedWallClockMillis))
    let beforeTheCall = Spec.rectRightEdges(try frames.paint(boxWidth: Spec.shownWidth))

    try hostCall.call(on: frames.session)

    let afterTheCall = Spec.rectRightEdges(try frames.paint(boxWidth: Spec.shownWidth))
    #expect(afterTheCall == beforeTheCall)
  }

  /// The width a canvas's `RUN_ACTION` writes over the measured one.
  static let runActionWidth: Float = 7

  /// A paint at the sizes its frame laid out repaints no canvas, on the first frame as on later
  /// ones, even when a `RUN_ACTION` overwrote a measured value.
  @Test func aPaintAtTheFramesOwnSizesRepaintsNothing() throws {
    let frames = try Spec.laidOutSession(
      values: { _ in },
      canvas: { canvas in
        canvas.runAction { $0.setFloat(Spec.widthID, to: Self.runActionWidth) }
        canvas.drawRect(widthFrom: Spec.widthID)
      })
    let firstFramePaint = try frames.session.paintCommands(
      shownComponents: Spec.box(width: Spec.laidOutWidth))
    try frames.layOut(timeSeconds: Self.acceptedSeconds)

    let laterFramePaint = try frames.session.paintCommands(
      shownComponents: Spec.box(width: Spec.laidOutWidth))

    #expect(firstFramePaint.isEmpty)
    #expect(laterFramePaint.isEmpty)
  }

  // MARK: A refused frame keeps the accepted frame's measurements and impulse phase

  static let secondBoxID = 765
  static let secondBoxWidthID = 766
  static let fontSizeID = 767
  static let labelTextID = 768
  static let labelID = 769
  /// The label's font size, and the size 0 that refuses a frame.
  static let goodFontSize: Float = 12
  static let refusingFontSize: Float = 0
  /// The second box's accepted width, and the widths of the refused frame's measurements.
  static let secondBoxLaidOutWidth: Float = 20
  static let refusedFirstBoxWidth: Float = 80
  static let refusedSecondBoxWidth: Float = 90

  /// Declares the font size `goodFontSize` and the text `refusableLabel` lays out.
  static func declareRefusableLabel(_ document: Writer) {
    document.floatConstant(fontSizeID, goodFontSize)
    document.text(id: labelTextID, "label")
  }

  /// A label whose font size `fontSizeID` holds: a host write of `refusingFontSize` refuses the
  /// frame.
  static func refusableLabel(_ root: Writer) {
    root.textLayout(
      id: labelID, textID: labelTextID, color: ResolutionTestDocument.opaqueBlack,
      sizeWord: Writer.nanReference(fontSizeID))
  }

  /// A label whose font size `fontSizeID` holds, after what `build` writes into the root.
  static func refusableByFontSize(_ build: @escaping (Writer) -> Void) -> Data {
    ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) { document in
      document.componentWidth(of: Spec.boxID, into: Spec.widthID)
      document.componentWidth(of: secondBoxID, into: secondBoxWidthID)
      declareRefusableLabel(document)
      document.root { root in
        build(root)
        refusableLabel(root)
      }
    }
  }

  /// Two measured boxes and a canvas drawing both widths.
  static let twoMeasuredBoxesDocument = refusableByFontSize { root in
    root.box(componentID: Spec.boxID)
    root.box(componentID: secondBoxID)
    root.canvas(componentID: Spec.canvasID) { canvas in
      canvas.drawRect(widthFrom: Spec.widthID)
      canvas.drawRect(widthFrom: secondBoxWidthID)
    }
  }

  static func measurements(first: Float, second: Float) -> [Int: NativeSwiftMeasuredSize] {
    [
      Spec.boxID: NativeSwiftMeasuredSize(width: first, height: Spec.boxHeight),
      secondBoxID: NativeSwiftMeasuredSize(width: second, height: Spec.boxHeight),
    ]
  }

  /// A refused frame's measurements do not reach the paint of the accepted frame.
  @Test func aRefusedFrameLeavesItsMeasurementsOutOfThePaint() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.twoMeasuredBoxesDocument)
    _ = try session.snapshot(
      timeSeconds: Self.acceptedSeconds,
      measuredComponents: Self.measurements(
        first: Spec.laidOutWidth, second: Self.secondBoxLaidOutWidth))
    Self.refuse(
      session, writing: Self.refusingFontSize, to: Self.fontSizeID, restoring: Self.goodFontSize
    ) {
      _ = try session.snapshot(
        timeSeconds: Self.laterSeconds,
        measuredComponents: Self.measurements(
          first: Self.refusedFirstBoxWidth, second: Self.refusedSecondBoxWidth))
    }

    let paint = try session.paintCommands(shownComponents: Spec.box(width: Spec.shownWidth))

    let canvas = try #require(paint[Spec.canvasID])
    #expect(Spec.rectRightEdges(canvas) == [Spec.shownWidth, Self.secondBoxLaidOutWidth])
  }

  /// A read-only host call between a frame and its paint: none of them is a frame.
  enum ReadOnlyCallAfterTheFrame: String, CaseIterable, CustomTestStringConvertible, Sendable {
    case probeValues
    case particleSnapshot
    case particleSnapshots
    case releaseScroll

    var testDescription: String { rawValue }

    /// Makes this call at `laterSeconds`.
    func call(on session: NativeSwiftDocumentSession) throws {
      let spec = NativeSwiftFrameBoundaryTests.self
      switch self {
      case .probeValues: _ = try session.probeValues(timeSeconds: spec.laterSeconds)
      case .particleSnapshot:
        _ = try session.particleSnapshot(id: spec.particleSystemID, timeSeconds: spec.laterSeconds)
      case .particleSnapshots: _ = try session.particleSnapshots(timeSeconds: spec.laterSeconds)
      case .releaseScroll:
        _ = try session.releaseScroll(
          componentID: spec.scrollBoxID,
          sample: NativeSwiftPointerSample(x: 0, y: 0, velocityX: 0, velocityY: 0),
          measurement: nil, timeSeconds: spec.laterSeconds,
          wallClock: NativeSwiftWallClock(epochMillis: spec.laterWallClockMillis))
      }
    }
  }

  /// Two measured boxes drawn by a canvas, a moving particle, a scroll box and a refusable label.
  static let twoMeasuredBoxesAndHostCallTargetsDocument = ResolutionTestDocument.data(
    side: ResolutionTestDocument.largeSide
  ) { document in
    document.componentWidth(of: Spec.boxID, into: Spec.widthID)
    document.componentWidth(of: secondBoxID, into: secondBoxWidthID)
    document.floatConstant(fontSizeID, goodFontSize)
    document.text(id: labelTextID, "label")
    FrameBoundaryMatrix.declareMovingParticle(document)
    document.root { root in
      root.box(componentID: Spec.boxID)
      root.box(componentID: secondBoxID)
      root.canvas(componentID: Spec.canvasID) { canvas in
        canvas.drawRect(widthFrom: Spec.widthID)
        canvas.drawRect(widthFrom: secondBoxWidthID)
      }
      root.box(componentID: scrollBoxID) { $0.scrollSettlingOnEvenNotches() }
      root.textLayout(
        id: labelID, textID: labelTextID, color: ResolutionTestDocument.opaqueBlack,
        sizeWord: Writer.nanReference(fontSizeID))
    }
  }

  /// The canvas's rect right edges in a paint of the frame measured with the second box
  /// `secondBoxLaidOutWidth` wide, after a refused frame when `afterARefusal`, then `hostCall`.
  static func paintedWidths(
    after hostCall: ReadOnlyCallAfterTheFrame?, afterARefusal: Bool
  ) throws -> [Float] {
    let session = try NativeSwiftDocumentSession.open(
      data: twoMeasuredBoxesAndHostCallTargetsDocument)
    _ = try session.snapshot(
      timeSeconds: acceptedSeconds,
      measuredComponents: measurements(first: Spec.laidOutWidth, second: secondBoxLaidOutWidth))
    if afterARefusal {
      refuse(session, writing: refusingFontSize, to: fontSizeID, restoring: goodFontSize) {
        _ = try session.snapshot(
          timeSeconds: laterSeconds,
          measuredComponents: measurements(
            first: refusedFirstBoxWidth, second: refusedSecondBoxWidth))
      }
    }
    try hostCall?.call(on: session)

    let paint = try session.paintCommands(shownComponents: Spec.box(width: Spec.shownWidth))
    return Spec.rectRightEdges(try #require(paint[Spec.canvasID]))
  }

  /// A paint of the accepted frame draws that frame's measured sizes whatever the host called
  /// after it: the shown box at its shown width, the other at its accepted width.
  @Test(arguments: ReadOnlyCallAfterTheFrame.allCases, [false, true])
  func aPaintDrawsItsFramesMeasuredSizes(
    after hostCall: ReadOnlyCallAfterTheFrame, afterARefusal: Bool
  ) throws {
    let withoutTheCall = try Self.paintedWidths(after: nil, afterARefusal: afterARefusal)

    let withTheCall = try Self.paintedWidths(after: hostCall, afterARefusal: afterARefusal)

    #expect(withTheCall == withoutTheCall)
    #expect(withTheCall == [Spec.shownWidth, Self.secondBoxLaidOutWidth])
  }

  /// `IMPULSE_START` and `IMPULSE_PROCESS` (Operations.java:329-330@eea249910d72).
  static let impulseStartOpcode = 164
  static let impulseProcessOpcode = 165
  /// The impulse's window opens at `impulseStartSeconds` and lasts `impulseDurationSeconds`.
  static let impulseDurationSeconds: Float = 1
  static let impulseStartSeconds: Float = 0.5
  /// Two instants inside the window, and one before it.
  static let beforeTheImpulseSeconds = 0.0
  static let refusedInsideTheImpulseSeconds = 0.6
  static let acceptedInsideTheImpulseSeconds = 0.7
  /// The right edges of the rects the impulse's setup and its process body draw.
  static let impulseSetupRightEdge: Float = 10
  static let impulseProcessRightEdge: Float = 20

  /// A canvas holding an impulse: its setup draws once, on the first frame inside its window, its
  /// process body on every later frame inside it.
  static let impulseDocument = refusableByFontSize { root in
    root.canvas(componentID: Spec.canvasID) { canvas in
      canvas.container({ impulse in
        impulse.drawRect(
          left: .literal(0), top: .literal(0), right: .literal(impulseSetupRightEdge))
        impulse.container({ process in
          process.drawRect(
            left: .literal(0), top: .literal(0), right: .literal(impulseProcessRightEdge))
        }) { $0.u8(impulseProcessOpcode) }
      }) {
        $0.u8(impulseStartOpcode).float(impulseDurationSeconds).float(impulseStartSeconds)
      }
    }
  }

  /// A refused frame inside an impulse's window uses no phase: the next accepted frame is the
  /// first inside it and draws the setup.
  @Test func aRefusedFrameInsideAnImpulseLeavesTheSetupToTheNextFrame() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.impulseDocument)
    _ = try session.snapshot(timeSeconds: Self.beforeTheImpulseSeconds)
    Self.refuse(
      session, writing: Self.refusingFontSize, to: Self.fontSizeID, restoring: Self.goodFontSize
    ) {
      _ = try session.snapshot(timeSeconds: Self.refusedInsideTheImpulseSeconds)
    }

    let frame = try session.snapshot(timeSeconds: Self.acceptedInsideTheImpulseSeconds)

    #expect(frame.drawnWidths == [Self.impulseSetupRightEdge])
  }

  // MARK: An impulse's first-frame effect

  static let impulseHapticType = 3
  static let impulseHaptic: [NativeSwiftEvent] = [.haptic(type: impulseHapticType)]
  /// The first frame inside the impulse's window, and a later frame inside it.
  static let firstFrameInsideTheImpulseSeconds = 0.6
  static let laterFrameInsideTheImpulseSeconds = 0.7
  /// The wall clock of the first frame, a new one at the same instant, and the later frame's.
  static let firstImpulseFrameWallClock = NativeSwiftWallClock(epochMillis: 1_000)
  static let newWallClockAtTheFirstFrame = NativeSwiftWallClock(epochMillis: 2_000)
  static let laterImpulseFrameWallClock = NativeSwiftWallClock(epochMillis: 2_100)
  /// A host register the click and the host write change.
  static let impulseHostValueID = 777
  static let impulseHostWrite: Float = 4
  static let impulseClickWrite: Float = 5

  /// An impulse at `root` whose first-frame segment holds a haptic and whose process body is empty.
  static func impulseWithAFirstFrameHaptic(_ root: Writer) {
    root.container(
      { impulse in
        impulse.u8(NativeSwiftWireOpcode.hapticFeedback).int(impulseHapticType)
        impulse.container({ _ in }, opening: { $0.u8(impulseProcessOpcode) })
      },
      opening: {
        $0.u8(impulseStartOpcode).float(impulseDurationSeconds).float(impulseStartSeconds)
      })
  }

  /// A clickable box writing `impulseClickWrite`, then the impulse with a first-frame haptic.
  static let impulseHapticDocument = ResolutionTestDocument.data { document in
    document.floatConstant(impulseHostValueID, 0)
    document.root { root in
      root.clickableBox { $0.setFloat(impulseHostValueID, to: impulseClickWrite) }
      impulseWithAFirstFrameHaptic(root)
    }
  }

  /// A host call at the instant of the impulse's first frame, before a frame with a new wall clock.
  enum HostCallAtTheImpulsesFirstFrame: String, CaseIterable, CustomTestStringConvertible,
    Sendable
  {
    case nothing
    case hostWrite
    case click
    case dispatchEvent

    var testDescription: String { rawValue }

    /// Makes this call at `firstFrameInsideTheImpulseSeconds`.
    func call(on session: NativeSwiftDocumentSession) throws {
      let spec = NativeSwiftFrameBoundaryTests.self
      let matrix = FrameBoundaryMatrix.self
      switch self {
      case .nothing: break
      case .hostWrite:
        #expect(session.setFloat(spec.impulseHostWrite, forID: spec.impulseHostValueID))
      case .click:
        _ = try session.click(
          componentID: ResolutionTestDocument.clickBoxID,
          timeSeconds: spec.firstFrameInsideTheImpulseSeconds)
      case .dispatchEvent:
        _ = try session.dispatchEvent(
          type: matrix.unhandledEventType, metadata: matrix.unhandledEventMetadata,
          data: matrix.unhandledEventData, timeSeconds: spec.firstFrameInsideTheImpulseSeconds)
      }
    }
  }

  /// An impulse's first-frame effect fires once per window, whatever the host calls at that
  /// instant: AndroidX applies the first-frame list on the first paint inside the window only
  /// (`mInitialPass`, ImpulseOperation.java:164-178@eea249910d72).
  @Test(arguments: HostCallAtTheImpulsesFirstFrame.allCases)
  func anImpulsesFirstFrameEffectFiresOncePerWindow(
    _ hostCall: HostCallAtTheImpulsesFirstFrame
  ) throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.impulseHapticDocument)
    _ = try session.snapshot(
      timeSeconds: Self.firstFrameInsideTheImpulseSeconds,
      wallClock: Self.firstImpulseFrameWallClock)
    let firstFrameEffects = session.takeFrameEffects()
    try hostCall.call(on: session)

    _ = try session.snapshot(
      timeSeconds: Self.firstFrameInsideTheImpulseSeconds,
      wallClock: Self.newWallClockAtTheFirstFrame)
    let newWallClockEffects = session.takeFrameEffects()
    _ = try session.snapshot(
      timeSeconds: Self.laterFrameInsideTheImpulseSeconds,
      wallClock: Self.laterImpulseFrameWallClock)
    let laterFrameEffects = session.takeFrameEffects()

    #expect(firstFrameEffects == Self.impulseHaptic)
    #expect(newWallClockEffects.isEmpty)
    #expect(laterFrameEffects.isEmpty)
  }

  // MARK: Run actions against AndroidX

  /// `x`, which the canvas reads before and after a run action writes it, the integer `y` and the
  /// expression `y` the run action copies into `x`.
  static let actionTargetID = 770
  static let operandID = 771
  static let operandCopyID = 772
  /// `y` as declared, and as the canvas rewrites it before the run action.
  static let declaredOperand = 5
  static let canvasOperand = 10

  /// `x := y` as an integer run action in a canvas that first rewrites `y` and reads `x`.
  static let integerRunActionAfterAForwardReadDocument = Matrix.layoutDocument(
    prelude: { document in
      document.integerConstant(actionTargetID, 0)
      document.integerExpression(operandID, [.literal(declaredOperand)])
      document.integerExpression(operandCopyID, [.variable(operandID)])
    },
    canvas: { canvas in
      canvas.drawRect(widthFrom: Matrix.widthID)
      canvas.integerExpression(operandID, [.literal(canvasOperand)])
      canvas.drawRect(widthFrom: actionTargetID)
      canvas.runAction { $0.setInteger(actionTargetID, toExpression: operandCopyID) }
      canvas.drawRect(widthFrom: actionTargetID)
    })

  /// An integer run action copies its expression's operand as it is where the action runs, as
  /// AndroidX draws once settled; the read ahead of it settles without lag
  /// (golden shape-integerRunActionAfterAForwardReadInLayout).
  @Test func anIntegerRunActionReadsItsOperandWhereItRuns() throws {
    let shape = Shapes.integerRunActionAfterAForwardReadInLayout
    let golden = try Shapes.golden(shape)
    let copies = { (frame: RunActionSpec.DrawnFrame) in Array(frame.rightEdges.dropFirst()) }

    let (swift, androidX) = try RunActionSpec.replay(shape, golden)

    let settled = copies(try #require(androidX.last))
    try #require(androidX.dropFirst().allSatisfy { copies($0) == settled })
    #expect(swift.map(copies) == Array(repeating: settled, count: swift.count))
  }

  /// The two values the cycle's run actions write, and each plus one.
  static let cycleFirstID = 773
  static let cycleSecondID = 774
  static let cycleFirstPlusOneID = 775
  static let cycleSecondPlusOneID = 776

  /// Both values at 0, and each plus one.
  static func cycleValues(_ document: Writer) {
    document.floatConstant(cycleFirstID, 0)
    document.floatConstant(cycleSecondID, 0)
    document.floatExpression(cycleFirstPlusOneID, [.variable(cycleFirstID), .literal(1), .add])
    document.floatExpression(cycleSecondPlusOneID, [.variable(cycleSecondID), .literal(1), .add])
  }

  /// `a := b + 1`, draw `a`, `b := a + 1`, draw `b`.
  static let cycleOfTwoRunActionsDocument = Matrix.layoutDocument(
    prelude: cycleValues,
    canvas: { canvas in
      canvas.drawRect(widthFrom: Matrix.widthID)
      canvas.runAction { $0.setFloat(cycleFirstID, toExpression: cycleSecondPlusOneID) }
      canvas.drawRect(widthFrom: cycleFirstID)
      canvas.runAction { $0.setFloat(cycleSecondID, toExpression: cycleFirstPlusOneID) }
      canvas.drawRect(widthFrom: cycleSecondID)
    })

  /// `a := a + 1`, draw `a`, `a := a + 1`, draw `a`.
  static let twoRunActionsSteppingOneCounterDocument = Matrix.layoutDocument(
    prelude: cycleValues,
    canvas: { canvas in
      canvas.drawRect(widthFrom: Matrix.widthID)
      for _ in 0..<2 {
        canvas.runAction { $0.setFloat(cycleFirstID, toExpression: cycleFirstPlusOneID) }
        canvas.drawRect(widthFrom: cycleFirstID)
      }
    })

  /// Two run actions reading each other's value run in document order, as AndroidX draws them
  /// (golden shape-cycleOfTwoRunActionsInLayout).
  @Test func aCycleOfTwoRunActionsRunsInDocumentOrder() throws {
    let shape = Shapes.cycleOfTwoRunActionsInLayout
    let golden = try Shapes.golden(shape)

    let (swift, androidX) = try RunActionSpec.replay(shape, golden)

    #expect(swift == androidX)
  }

  /// Two run actions stepping one counter step it twice a frame, as AndroidX draws them
  /// (golden shape-twoRunActionsSteppingOneCounterInLayout).
  @Test func twoRunActionsSteppingOneCounterRunInDocumentOrder() throws {
    let shape = Shapes.twoRunActionsSteppingOneCounterInLayout
    let golden = try Shapes.golden(shape)

    let (swift, androidX) = try RunActionSpec.replay(shape, golden)

    #expect(swift == androidX)
  }
}

extension Writer {
  /// A sound resource of `bytes` at `soundID`.
  func sound(_ soundID: Int, _ bytes: Data) {
    u8(NativeSwiftWireOpcode.dataSound).int(soundID).int(bytes.count).raw(bytes)
  }

  /// The action that plays the sound at `soundID`.
  func playSound(_ soundID: Int) {
    u8(NativeSwiftWireOpcode.playSound).int(soundID)
  }

  /// A vertical scroll of `positionID` up to `maximumID` whose touch expression follows the
  /// finger's y and settles on two even notches (`NativeSwiftTouchStopMode.notchesEven`).
  func scrollFollowingTouchOnEvenNotches(positionID: Int, maximumID: Int, notchMaximumID: Int) {
    let (noVelocityID, noEffects, notchCount): (Float, Int, Float) = (0, 0, 2)
    let stopModeShift = 16
    let oneExpressionWord = 1
    u8(NativeSwiftWireOpcode.modifierScroll).int(NativeSwiftScrollDirection.vertical.rawValue)
      .int(Writer.nanReference(positionID)).int(Writer.nanReference(maximumID))
      .int(Writer.nanReference(notchMaximumID))
    u8(NativeSwiftWireOpcode.touchExpression).int(positionID).float(0).float(0)
      .int(Writer.nanReference(maximumID)).float(noVelocityID).int(noEffects)
      .int(oneExpressionWord).int(Writer.nanReference(NativeSwiftSystemVariables.touchY))
      .int(NativeSwiftTouchStopMode.notchesEven << stopModeShift | 1).float(notchCount)
      .int(0)
    closeContainer()
  }
}
