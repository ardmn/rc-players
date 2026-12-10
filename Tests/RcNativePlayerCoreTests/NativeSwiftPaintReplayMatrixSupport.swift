import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// The input space of `NativeSwiftPaintReplayMatrixTests`: document features, host calls between a
/// frame and its paint, and passes; the documents and calls that play each cell, and what the
/// approved paint replay rules expect it to draw.
enum PaintReplayMatrix {
  typealias Matrix = CanvasWireOrderMatrix
  typealias Spec = SizeAnimationPaintSpec
  typealias RunActionSpec = NativeSwiftRunActionSpecTests
  typealias Differential = NativeSwiftCanvasAndroidXDifferentialTests

  // MARK: Ids and values

  /// The host's float (`Matrix.hostVariableName`) and text, drawn by every document.
  static let hostValueID = 700
  static let hostTextID = 701
  static let hostTextName = "USER:s"
  static let hostValueAtLoad: Float = 5
  static let hostValueWritten: Float = 25
  static let hostTextAtLoad = "h"
  static let hostTextWritten = "w"

  static let runActionSumID = 702
  static let runActionValueID = 703
  static let appendedTextID = 704
  static let appendedWithHostTextID = 705
  static let appendedTextAtLoad = "a"
  static let cycleID = 706
  static let chainFirstID = 707
  static let chainSecondID = 708
  static let chainWidthCopyID = 709
  /// Each link of a forward-read chain adds this to the width it copies.
  static let chainLinkOffset: Float = 1
  static let tweenID = 710
  static let tweenCopyID = 711
  static let scrollSumID = 712
  static let counterID = 713
  static let counterStepID = 714
  static let counterStep: Float = 1
  static let canvasConstantID = 715
  static let canvasProductID = 716
  static let canvasConstantValue: Float = 2
  static let soundID = 717
  static let soundBytes = Data([1, 2, 3])
  /// The text whose font size the host sets to zero to make a snapshot throw.
  static let fontSizeID = 718
  static let throwingTextID = 719
  static let throwingTextComponentID = 721
  static let goodFontSize: Float = 12
  static let failingFontSize: Float = 0
  static let anyText = "t"
  static let opaqueBlack: UInt32 = 0xFF00_0000
  /// The scroll box's position at rest: nothing drags it.
  static let scrollPositionAtRest: Float = 0

  // MARK: Timeline

  /// The frames every cell plays: a first frame at `startWidth`, the frame under test laid out at
  /// `Spec.laidOutWidth` (its paint shown at `Spec.shownWidth`), then the next frame.
  static let startWidth: Float = 20
  static let startSeconds = 0.0
  static let frameSeconds = 0.1
  /// The instant a throwing snapshot fails and is retried, between the frame and the next.
  static let retrySeconds = 0.15
  static let nextFrameSeconds = 0.2
  /// Frames are numbered from one, as the golden probe numbers its paints.
  static let frameUnderTestNumber = 2

  // MARK: Features

  /// A document feature whose values the replayed passes must keep.
  enum Feature: String, CaseIterable, CustomTestStringConvertible, Sendable {
    /// A run action writes `width + host value` to a value the canvas draws.
    case runActionValueWrite
    /// A run action appends the host text to the text the canvas draws.
    case runActionTextAppend
    /// `x := x + 1` before the canvas, which draws it; the box's width is not bound.
    case cycle
    /// `first := copy + 1` before the canvas; the canvas copies the width, then draws `first`.
    case forwardReadChainOfOne
    /// `first := second + 1; second := copy + 1` before the canvas, which copies the width.
    case forwardReadChainOfTwo
    /// A tween towards the width, drawn and copied by a run action.
    case tween
    /// The width plus the position of a scroll box laid out after the canvas.
    case scroll
    /// The canvas draws only the component value bound to the box's width (and the host's).
    case componentValueRead
    /// `counter := counter + step` beside a bound width nothing reads; the canvas rewrites `step`.
    case componentValueUnread
    /// The canvas declares a constant and draws `width * (constant + host value)`.
    case canvasConstant
    /// A run action plays a sound.
    case soundInRunAction

    var testDescription: String { rawValue }

    /// Whether the box's content binds its width to `Matrix.widthID`.
    var bindsTheWidth: Bool { self != .cycle }

    /// Whether the canvas also draws the width, so a paint at another width replays its steps.
    var drawsTheWidth: Bool { self != .cycle && self != .componentValueUnread }

    /// Whether AndroidX can play the feature in the golden probe: it refuses DATA_SOUND and sends
    /// no scroll gesture.
    var hasAGolden: Bool { self != .soundInRunAction && self != .scroll }

    /// The feature's document with only what `calls` target: the scroll box (which the scroll
    /// feature always has), the particle system, or the text whose font size throws. Any other
    /// target changes how a frame settles and hides defects the bare document shows.
    func document(targetOf calls: [HostCall]) -> Data {
      let scrollBox = self == .scroll || calls.contains(.releaseScroll)
      let particles = calls.contains(.particleSnapshot)
      let throwingText = calls.contains(.throwingSnapshotThenRetry)
      return Matrix.layoutDocument(
        prelude: { document in
          PaintReplayMatrix.declareHostValues(document)
          prelude(document)
          if particles { RunActionSpec.steppableParticles(document) }
          if throwingText {
            document.floatConstant(fontSizeID, goodFontSize)
            document.text(id: throwingTextID, anyText)
          }
        },
        boxContent: bindsTheWidth ? Matrix.bindBoxWidth : { _ in },
        canvas: { canvas in
          draw(canvas)
          if drawsTheWidth { canvas.drawRect(widthFrom: Matrix.widthID) }
          canvas.drawRect(widthFrom: hostValueID)
          canvas.drawText(hostTextID)
        },
        afterCanvas: { root in
          if scrollBox {
            root.box(componentID: RunActionSpec.scrollBoxID) { $0.scrollSettlingOnEvenNotches() }
          }
          if throwingText {
            root.textLayout(
              id: throwingTextComponentID, textID: throwingTextID, color: opaqueBlack,
              sizeWord: Writer.nanReference(fontSizeID))
          }
        })
    }

    private func prelude(_ document: Writer) {
      let width = FloatWord.variable(Matrix.widthID)
      switch self {
      case .runActionValueWrite:
        document.floatConstant(runActionValueID, 0)
        document.floatExpression(runActionSumID, [width, .variable(hostValueID), .add])
      case .runActionTextAppend:
        document.text(id: appendedTextID, appendedTextAtLoad)
        document.textMerge(into: appendedWithHostTextID, appendedTextID, hostTextID)
      case .cycle:
        document.floatConstant(cycleID, 0)
        document.floatExpression(cycleID, [.variable(cycleID), .literal(counterStep), .add])
      case .forwardReadChainOfOne:
        document.floatExpression(
          chainFirstID, [.variable(chainWidthCopyID), .literal(chainLinkOffset), .add])
      case .forwardReadChainOfTwo:
        document.floatExpression(
          chainFirstID, [.variable(chainSecondID), .literal(chainLinkOffset), .add])
        document.floatExpression(
          chainSecondID, [.variable(chainWidthCopyID), .literal(chainLinkOffset), .add])
      case .tween:
        document.animatedFloat(
          tweenID, width, animation: NativeSwiftPaintReplayTests.linearTween)
        document.floatConstant(tweenCopyID, 0)
      case .scroll:
        document.floatExpression(
          scrollSumID, [width, .variable(Writer.notchedScrollPositionID), .add])
      case .componentValueRead, .canvasConstant: break
      case .componentValueUnread:
        document.floatConstant(counterStepID, counterStep)
        document.floatConstant(counterID, 0)
        document.floatExpression(counterID, [.variable(counterID), .variable(counterStepID), .add])
      case .soundInRunAction:
        document.u8(NativeSwiftWireOpcode.dataSound).int(soundID).int(soundBytes.count)
          .raw(soundBytes)
      }
    }

    private func draw(_ canvas: Writer) {
      switch self {
      case .runActionValueWrite:
        canvas.runAction { $0.setFloat(runActionValueID, toExpression: runActionSumID) }
        canvas.drawRect(widthFrom: runActionValueID)
      case .runActionTextAppend:
        canvas.runAction { $0.setText(into: appendedTextID, fromTextAt: appendedWithHostTextID) }
        canvas.drawText(appendedTextID)
      case .cycle: canvas.drawRect(widthFrom: cycleID)
      case .forwardReadChainOfOne, .forwardReadChainOfTwo:
        canvas.floatExpression(chainWidthCopyID, [.variable(Matrix.widthID)])
        canvas.drawRect(widthFrom: chainFirstID)
      case .tween:
        canvas.runAction { $0.setFloat(tweenCopyID, toExpression: tweenID) }
        canvas.drawRect(widthFrom: tweenCopyID)
        canvas.drawRect(widthFrom: tweenID)
      case .scroll: canvas.drawRect(widthFrom: scrollSumID)
      case .componentValueRead: break
      case .componentValueUnread:
        canvas.floatExpression(counterStepID, [.literal(counterStep)])
        canvas.drawRect(widthFrom: counterID)
      case .canvasConstant:
        canvas.floatConstant(canvasConstantID, canvasConstantValue)
        canvas.floatExpression(
          canvasProductID,
          [
            .variable(Matrix.widthID), .variable(canvasConstantID), .variable(hostValueID), .add,
            .multiply,
          ])
        canvas.drawRect(widthFrom: canvasProductID)
      case .soundInRunAction:
        canvas.runAction { $0.u8(NativeSwiftWireOpcode.playSound).int(soundID) }
      }
    }

    /// The effects each frame delivers.
    var effectsPerFrame: [NativeSwiftEvent] {
      self == .soundInRunAction ? [.playSound(id: soundID, data: soundBytes)] : []
    }

    /// The spec's draws for `frame`; nil for the tween, whose run action AndroidX copies untweened
    /// (golden ...-tween-none).
    func expected(_ frame: FrameInputs) -> DrawnValues? {
      let width = frame.width
      let featureRects: [Float]
      var featureTexts: [String] = []
      switch self {
      case .runActionValueWrite: featureRects = [width + frame.hostValue]
      case .runActionTextAppend:
        featureRects = []
        featureTexts = [appendedTextAtLoad + frame.hostTexts.joined()]
      case .cycle, .componentValueUnread: featureRects = [counterValue(atFrame: frame.number)]
      case .forwardReadChainOfOne: featureRects = [width + chainLinkOffset]
      case .forwardReadChainOfTwo: featureRects = [width + 2 * chainLinkOffset]
      case .tween: return nil
      case .scroll: featureRects = [width + scrollPositionAtRest]
      case .componentValueRead: featureRects = []
      case .canvasConstant: featureRects = [width * (canvasConstantValue + frame.hostValue)]
      case .soundInRunAction: featureRects = []
      }
      return DrawnValues(
        rects: featureRects + (drawsTheWidth ? [width] : []) + [frame.hostValue],
        texts: featureTexts + [frame.hostTexts.last ?? ""])
    }

    /// A counter at frame `number`: one step a frame from zero (rule A). AndroidX steps it once
    /// per pass, two a frame (R40, `CanvasAndroidXDifferentialTests.r40Reason`).
    func counterValue(atFrame number: Int) -> Float { Float(number) * counterStep }
  }

  static func declareHostValues(_ document: Writer) {
    document.floatConstant(hostValueID, hostValueAtLoad)
    document.namedVariable(
      id: hostValueID, type: NativeSwiftNamedVariableType.float, name: Matrix.hostVariableName)
    document.text(id: hostTextID, hostTextAtLoad)
    document.namedVariable(
      id: hostTextID, type: NativeSwiftNamedVariableType.string, name: hostTextName)
  }

  // MARK: Host calls and passes

  /// A host call between the frame under test and its paint.
  enum HostCall: String, CaseIterable, CustomTestStringConvertible, Sendable {
    case none
    case hostValueWrite
    case hostTextWrite
    case repeatSnapshot
    case releaseScroll
    case particleSnapshot
    case dispatchEvent
    /// A snapshot at `retrySeconds` that throws on a zero font size, then the same instant again.
    case throwingSnapshotThenRetry

    var testDescription: String { rawValue }

    /// The host value and text the next frame reads.
    var hostValueAfter: Float { self == .hostValueWrite ? hostValueWritten : hostValueAtLoad }
    var hostTextAfter: String { self == .hostTextWrite ? hostTextWritten : hostTextAtLoad }

    /// The frames played before the paint: the retry is a frame of its own.
    var framesBeforeThePaint: Int {
      self == .throwingSnapshotThenRetry ? frameUnderTestNumber + 1 : frameUnderTestNumber
    }

    /// The time of the frame the paint shows.
    var paintedFrameSeconds: TimeInterval {
      self == .throwingSnapshotThenRetry ? retrySeconds : frameSeconds
    }
  }

  /// A pass of the frame: its snapshot at the laid-out width, its paint at the shown width after
  /// the host call, and the next frame's snapshot.
  enum Pass: String, CaseIterable, CustomTestStringConvertible, Sendable {
    case laidOut
    case shown
    case nextFrame

    var testDescription: String { rawValue }
  }

  struct Cell: Hashable, Sendable, CustomTestStringConvertible {
    let feature: Feature
    let call: HostCall
    let pass: Pass

    var testDescription: String { "\(feature.rawValue)-\(call.rawValue)-\(pass.rawValue)" }
  }

  static let allCells = Feature.allCases.flatMap { feature in
    HostCall.allCases.flatMap { call in
      Pass.allCases.map { Cell(feature: feature, call: call, pass: $0) }
    }
  }

  /// Why no rule applies to `cell`, or nil when the tests check it.
  static func untestedReason(_ cell: Cell) -> String? {
    switch (cell.pass, cell.call) {
    case (.laidOut, .hostValueWrite), (.laidOut, .hostTextWrite), (.laidOut, .releaseScroll),
      (.laidOut, .particleSnapshot), (.laidOut, .dispatchEvent):
      "the call comes after the laid-out pass; what it changes is checked at the next frame"
    default: nil
    }
  }

  static let testedCells = allCells.filter { untestedReason($0) == nil }

  /// A host write, then another call, between the frame and its paint.
  struct WriteThenCall: Hashable, Sendable, CustomTestStringConvertible {
    let feature: Feature
    let write: HostCall
    let call: HostCall

    var testDescription: String { "\(feature.rawValue)-\(write.rawValue)-\(call.rawValue)" }
  }

  /// The calls after a write that make no frame: a repeated or retried snapshot is a frame, which
  /// shows the write.
  static let callsThatMakeNoFrame: [HostCall] = [.releaseScroll, .particleSnapshot, .dispatchEvent]

  static let writesThenCalls = Feature.allCases.flatMap { feature in
    [HostCall.hostValueWrite, .hostTextWrite].flatMap { write in
      callsThatMakeNoFrame.map { WriteThenCall(feature: feature, write: write, call: $0) }
    }
  }

  // MARK: Playing a cell

  /// The inputs of a frame the spec computes: the box's width, the frame's number and time, the
  /// host value it reads, and the host text each frame so far read.
  struct FrameInputs {
    let width: Float
    let number: Int
    let timeSeconds: TimeInterval
    let hostValue: Float
    let hostTexts: [String]
  }

  /// The right edges of the rects a canvas draws, and its texts.
  struct DrawnValues: Equatable, CustomStringConvertible {
    let rects: [Float]
    let texts: [String]

    init(rects: [Float], texts: [String]) {
      self.rects = rects
      self.texts = texts
    }

    init(_ commands: [NativeSwiftDrawCommandSnapshot]) {
      rects = Spec.rectRightEdges(commands)
      texts = commands.filter { $0.kind == NativeSwiftDrawKind.text }.compactMap(\.text)
    }

    var description: String { "rects \(rects) texts \(texts)" }

    /// Whether these equal `expected`, rects within `Differential.tolerance`; any draws match no
    /// spec value.
    func matches(_ expected: DrawnValues?) -> Bool {
      guard let expected else { return true }
      return texts == expected.texts && rects.count == expected.rects.count
        && zip(rects, expected.rects).allSatisfy { abs($0 - $1) <= Differential.tolerance }
    }
  }

  /// The ids the documents declare; the system's time values are inputs each call sets.
  static let documentValueIDs = Set(hostValueID...throwingTextID).union([
    Matrix.widthID, RunActionSpec.particleVariableID, Writer.notchedScrollPositionID,
  ])

  /// A session's document floats, by bit pattern so NaNs compare, and texts.
  struct Values: Equatable {
    let floats: [Int: UInt32]
    let texts: [Int: String]

    init(_ session: NativeSwiftDocumentSession) {
      let values = session.currentValues()
      self.init(
        floats: values.floats.filter { documentValueIDs.contains($0.key) }.mapValues(\.bitPattern),
        texts: values.texts.filter { documentValueIDs.contains($0.key) })
    }

    private init(floats: [Int: UInt32], texts: [Int: String]) {
      self.floats = floats
      self.texts = texts
    }

    /// These values without the float `valueID`.
    func without(_ valueID: Int) -> Values {
      Values(floats: floats.filter { $0.key != valueID }, texts: texts)
    }
  }

  /// What a cell's session drew and delivered at each step.
  struct Run {
    var laidOut = DrawnValues(rects: [], texts: [])
    var frameEffects: [NativeSwiftEvent] = []
    var valuesAfterTheFrame: Values?
    /// The repeated or retried snapshot's draws.
    var callLaidOut: DrawnValues?
    var callEffects: [NativeSwiftEvent] = []
    var valuesAfterTheCall: Values?
    /// The values and effects right after the snapshot that threw.
    var valuesAfterTheFailure: Values?
    var failureEffects: [NativeSwiftEvent] = []
    var shown: DrawnValues?
    var paintEffects: [NativeSwiftEvent] = []
    var next = DrawnValues(rects: [], texts: [])
    var nextEffects: [NativeSwiftEvent] = []
    var valuesAfterTheNextFrame: Values?
  }

  /// Plays `feature`'s document: the first frame, the frame under test, `calls` in order, the
  /// paint at the shown width when `painting`, and the next frame. `failing: false` plays the
  /// throwing call's retry without the failure before it.
  static func play(
    _ feature: Feature, _ calls: [HostCall], painting: Bool, failing: Bool = true
  ) throws -> Run {
    let session = try NativeSwiftDocumentSession.open(data: feature.document(targetOf: calls))
    var run = Run()
    _ = try session.snapshot(
      timeSeconds: startSeconds, measuredComponents: Spec.box(width: startWidth))
    _ = session.takeFrameEffects()
    run.laidOut = try canvasDraws(frame(session, at: frameSeconds))
    run.frameEffects = session.takeFrameEffects()
    run.valuesAfterTheFrame = Values(session)

    for call in calls { try make(call, on: session, failing: failing, into: &run) }
    run.callEffects = session.takeFrameEffects()
    run.valuesAfterTheCall = Values(session)

    if painting {
      let paint = try session.paintCommands(shownComponents: Spec.box(width: Spec.shownWidth))
      run.shown =
        paint[Matrix.canvasID].map(DrawnValues.init)
        ?? paint[Matrix.canvasContentID].map(DrawnValues.init) ?? run.callLaidOut ?? run.laidOut
      run.paintEffects = session.takeFrameEffects()
    }

    run.next = try canvasDraws(frame(session, at: nextFrameSeconds))
    run.nextEffects = session.takeFrameEffects()
    run.valuesAfterTheNextFrame = Values(session)
    return run
  }

  /// `play` with the one call `call`.
  static func play(
    _ feature: Feature, _ call: HostCall, painting: Bool, failing: Bool = true
  ) throws -> Run {
    try play(feature, [call], painting: painting, failing: failing)
  }

  private static func make(
    _ call: HostCall, on session: NativeSwiftDocumentSession, failing: Bool, into run: inout Run
  ) throws {
    let laidOut = Spec.box(width: Spec.laidOutWidth)
    switch call {
    case .none: break
    case .hostValueWrite: _ = session.setFloat(hostValueWritten, for: Matrix.hostVariableName)
    case .hostTextWrite: _ = session.setString(hostTextWritten, for: hostTextName)
    case .repeatSnapshot: run.callLaidOut = try canvasDraws(frame(session, at: frameSeconds))
    case .releaseScroll:
      try RunActionSpec.HostCall.releaseScroll.call(
        on: session, timeSeconds: frameSeconds, measuredComponents: laidOut)
    case .particleSnapshot:
      try RunActionSpec.HostCall.particleSnapshot.call(
        on: session, timeSeconds: frameSeconds, measuredComponents: laidOut)
    case .dispatchEvent:
      try RunActionSpec.HostCall.hostEvent.call(
        on: session, timeSeconds: frameSeconds, measuredComponents: laidOut)
    case .throwingSnapshotThenRetry:
      if failing {
        _ = session.setFloat(failingFontSize, forID: fontSizeID)
        #expect(throws: (any Error).self) { try frame(session, at: retrySeconds) }
        run.valuesAfterTheFailure = Values(session)
        run.failureEffects = session.takeFrameEffects()
        _ = session.setFloat(goodFontSize, forID: fontSizeID)
      }
      run.callLaidOut = try canvasDraws(frame(session, at: retrySeconds))
    }
  }

  /// A frame at `timeSeconds` with the box laid out `Spec.laidOutWidth` wide.
  static func frame(
    _ session: NativeSwiftDocumentSession, at timeSeconds: TimeInterval
  ) throws -> NativeSwiftDocumentSnapshot {
    try session.snapshot(
      timeSeconds: timeSeconds, measuredComponents: Spec.box(width: Spec.laidOutWidth))
  }

  /// What the canvas and its content draw in `frame`.
  static func canvasDraws(_ frame: NativeSwiftDocumentSnapshot) throws -> DrawnValues {
    let canvas = try #require(Spec.node(Matrix.canvasID, in: frame.root))
    return DrawnValues(Differential.subtreeCommands(canvas))
  }

  // MARK: Goldens

  /// The host calls AndroidX's golden probe can make: none, a write to `Matrix.hostVariableName`
  /// and an event, each before the matrix's event frames.
  enum GoldenHostCall: String, CaseIterable, Sendable {
    case none
    case hostValueWrite
    case dispatchEvent
  }

  /// A feature played by AndroidX with a host call, compared at rest or mid-motion.
  struct GoldenCell: Hashable, Sendable, CustomTestStringConvertible {
    let feature: Feature
    let call: GoldenHostCall
    let shown: RunActionSpec.FrameShown

    var testDescription: String { "\(feature.rawValue)-\(call.rawValue)-\(shown.rawValue)" }

    /// The prefix of every golden shape of the matrix.
    static let shapePrefix = "shape-paintReplayMatrix-"

    static func shapeName(_ feature: Feature, _ call: GoldenHostCall) -> String {
      "\(shapePrefix)\(feature.rawValue)-\(call.rawValue)"
    }

    var shapeName: String { Self.shapeName(feature, call) }

    /// What Swift draws where AndroidX drew `androidX` at paint `frame` (R40): a counter steps
    /// once a frame, not once per pass; a run action copies the tween's drawn value, where AndroidX
    /// copies its untweened target.
    func expected(_ androidX: RunActionSpec.DrawnFrame, frame: Int) -> RunActionSpec.DrawnFrame {
      switch feature {
      case .cycle, .componentValueUnread:
        androidX.replacingFirstRightEdge(with: feature.counterValue(atFrame: frame))
      case .tween: androidX.replacingFirstRightEdge(with: androidX.rightEdges[Self.tweenRectIndex])
      default: androidX
      }
    }

    /// The tween's own rect, after its run action's copy.
    private static let tweenRectIndex = 1

    /// Why the cell is not compared with AndroidX, or nil.
    var untestedReason: String? {
      if !feature.hasAGolden { return "AndroidX's probe cannot play the feature" }
      if feature == .forwardReadChainOfTwo && shown == .midMotion {
        return "mid-motion AndroidX lags a two-link chain a frame; we keep it settled (R40)"
      }
      return nil
    }

    /// The golden's frames this cell compares: those shown `shown`; for a two-link chain only
    /// the settled ones, as AndroidX draws its first paint at a new width before the chain
    /// settles (R40).
    func comparedFrames(_ golden: Differential.GoldenDocument) -> [Int] {
      feature == .forwardReadChainOfTwo
        ? PaintReplayMatrix.settledFrames(golden)
        : NativeSwiftPaintReplayTests.frames(golden, shown)
    }
  }

  /// The golden's frames at rest at the width the previous frame showed.
  static func settledFrames(_ golden: Differential.GoldenDocument) -> [Int] {
    NativeSwiftPaintReplayTests.frames(golden, .atRest).filter { index in
      index > 0 && golden.paints[index - 1].shownWidth == golden.paints[index].shownWidth
    }
  }

  static let goldenCells = Feature.allCases.flatMap { feature in
    GoldenHostCall.allCases.flatMap { call in
      RunActionSpec.FrameShown.allCases.map { GoldenCell(feature: feature, call: call, shown: $0) }
    }
  }

  /// Each golden shape's document, without the host call targets the probe never plays.
  static var goldenShapes: [String: Data] {
    Dictionary(
      uniqueKeysWithValues: Feature.allCases.filter(\.hasAGolden).flatMap { feature in
        GoldenHostCall.allCases.map {
          (GoldenCell.shapeName(feature, $0), feature.document(targetOf: []))
        }
      })
  }

  /// The host events the probe sends before `frame` of the golden shape `name`.
  static func goldenHostEvents(_ name: String, beforeFrame frame: Int) -> [Matrix.HostEvent] {
    guard name.hasPrefix(GoldenCell.shapePrefix),
      let index = Matrix.eventFrames.firstIndex(of: frame)
    else { return [] }

    if name.hasSuffix("-\(GoldenHostCall.hostValueWrite.rawValue)") {
      return [.write(Matrix.hostWrites[index])]
    }
    if name.hasSuffix("-\(GoldenHostCall.dispatchEvent.rawValue)") {
      return [RunActionSpec.hostEvent]
    }
    return []
  }
}

extension NativeSwiftRunActionSpecTests.DrawnFrame {
  /// This frame with its first rect's right edge `rightEdge`.
  func replacingFirstRightEdge(with rightEdge: Float?) -> Self {
    Self(rightEdges: [rightEdge] + rightEdges.dropFirst(), texts: texts, hostSaw: hostSaw)
  }

  init(rightEdges: [Float?], texts: [String], hostSaw: [[String]]) {
    self.rightEdges = rightEdges
    self.texts = texts
    self.hostSaw = hostSaw
  }
}
