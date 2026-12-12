import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// The frame model's invariants (review-kit frame-model design, section 5, 1-8) over seeded
/// sequences of requests, paints, refusals and host calls on each boundary-matrix document.
@Suite struct NativeSwiftFrameModelInvariantTests {
  typealias Matrix = FrameBoundaryMatrix
  typealias Contract = NativeSwiftFrameStateContractTests
  typealias Boundary = NativeSwiftFrameBoundaryTests
  typealias Spec = SizeAnimationPaintSpec
  typealias Invariants = NativeSwiftFrameModelInvariantTests

  /// Sequences per document and steps per sequence.
  static let seedsPerState: UInt64 = 12
  static let stepsPerSequence = 14
  /// How far each new frame moves the animation time.
  static let frameStepSeconds = 0.25

  /// The host calls a sequence draws from: every matrix call its document declares, but the
  /// snapshots the sequence makes itself.
  static let hostCalls: [Matrix.Call] = Matrix.Call.allCases.filter {
    ![.repeatSnapshot, .throwingSnapshot, .newWallClockSnapshot, .releaseScroll].contains($0)
  }
  static let boxWidths = [Spec.laidOutWidth, Spec.shownWidth]

  enum Step: CustomStringConvertible {
    /// A request at a new animation time, the box laid out `boxWidth` wide.
    case newFrame(boxWidth: Float)
    /// A request at the last request's instant, the box laid out `boxWidth` wide.
    case sameInstant(boxWidth: Float)
    case refusedFrame
    case call(Matrix.Call)

    var description: String {
      switch self {
      case .newFrame(let width): "newFrame(\(width))"
      case .sameInstant(let width): "sameInstant(\(width))"
      case .refusedFrame: "refusedFrame"
      case .call(let call): call.rawValue
      }
    }
  }

  static func steps(seed: UInt64) -> [Step] {
    var generator = SplitMix64(seed: seed)
    return (0..<stepsPerSequence).map { _ in
      let width = boxWidths.randomElement(using: &generator) ?? Spec.laidOutWidth
      return switch Int.random(in: 0..<4, using: &generator) {
      case 0: .newFrame(boxWidth: width)
      case 1: .sameInstant(boxWidth: width)
      case 2: .refusedFrame
      default: .call(hostCalls.randomElement(using: &generator) ?? .paintCommands)
      }
    }
  }

  /// What the host saw from each request of a sequence: its canvas and the effects it took.
  struct Shown: Equatable {
    let canvas: String
    let effects: [NativeSwiftEvent]
  }

  /// A sequence's session, its clock, and what each request showed.
  struct Sequence {
    let state: Matrix.State
    let session: NativeSwiftDocumentSession
    var timeSeconds = Matrix.firstSeconds
    var shown: [Shown] = []
    /// The last request's snapshot, which a matrix call may replace, and its box width.
    var lastSnapshot: NativeSwiftDocumentSnapshot?
    var lastBoxWidth = Spec.laidOutWidth

    init(_ state: Matrix.State) throws {
      self.state = state
      session = try NativeSwiftDocumentSession.open(
        data: Matrix.document(state, .hostFloatWrite, refusable: true))
      state.prepare(session)
    }

    var counter: Float? { session.currentValues().floats[Matrix.counterID] }

    /// A request at `timeSeconds` with the box `boxWidth` wide, checked against invariants 1, 2,
    /// 3, 5 and 8.
    mutating func request(boxWidth: Float, _ context: String) throws {
      let counterBefore = counter
      let copy = session.detachedCopy()
      let snapshot = try Matrix.frame(
        session, timeSeconds, Matrix.acceptedWallClock, boxWidth: boxWidth)
      let copySnapshot = try Matrix.frame(
        copy, timeSeconds, Matrix.acceptedWallClock, boxWidth: boxWidth)
      let fields = Contract.frameFields(of: session)
      let canvas = try Matrix.canvasCommands(snapshot)
      let effects = session.takeFrameEffects()

      // 1. Purity: the same request on a copy shows the same and leaves the same state.
      #expect(
        Contract.stableDescription(of: copySnapshot) == Contract.stableDescription(of: snapshot),
        "purity: \(context)")
      let impureFields = Contract.changedFields(fields, Contract.frameFields(of: copy))
      #expect(impureFields.isEmpty, "purity \(impureFields): \(context)")
      // 2. The same request again is a paint of the frame: equal snapshot, no effects, no change.
      let again = try Matrix.frame(
        session, timeSeconds, Matrix.acceptedWallClock, boxWidth: boxWidth)
      #expect(
        Contract.stableDescription(of: again) == Contract.stableDescription(of: snapshot),
        "repeat: \(context)")
      #expect(session.takeFrameEffects().isEmpty, "repeat effects: \(context)")
      let repeatFields = Contract.changedFields(fields, Contract.frameFields(of: session))
      #expect(repeatFields.isEmpty, "repeat \(repeatFields): \(context)")
      // 3. A replay of the accepted frame from its start draws what the frame drew.
      #expect(try Invariants.replayedCanvas(of: session) == canvas, "replay: \(context)")
      // 5. A counter steps at most once a request.
      if let counterBefore, let counterAfter = counter {
        #expect([0, 1].contains(counterAfter - counterBefore), "counter: \(context)")
      }
      // 8. No non-finite float reaches the canvas.
      let nonFinite = Invariants.floats(in: canvas).filter { !$0.isFinite }
      #expect(nonFinite.isEmpty, "non-finite: \(context)")
      shown.append(Shown(canvas: Contract.stableDescription(of: canvas), effects: effects))
      (lastSnapshot, lastBoxWidth) = (snapshot, boxWidth)
    }

    /// Invariant 6: a refused frame leaves the frame state and the accepted frame as they were.
    func refuse(_ context: String) throws {
      #expect(session.setFloat(Boundary.refusingFontSize, forID: Boundary.fontSizeID))
      let (fields, accepted) = (Contract.frameFields(of: session), session.accepted)
      #expect(throws: (any Error).self) {
        try Matrix.frame(session, timeSeconds + Invariants.frameStepSeconds, Matrix.laterWallClock)
      }
      let refusedFields = Contract.changedFields(fields, Contract.frameFields(of: session))
      #expect(refusedFields.isEmpty, "refusal \(refusedFields): \(context)")
      #expect(session.accepted === accepted, "refusal accepted: \(context)")
      #expect(session.setFloat(Boundary.goodFontSize, forID: Boundary.fontSizeID))
    }

    /// `call`, checked against invariants 5 and 7: no call moves the counter, a host write never
    /// shows in a paint of the accepted frame but in the next request, and a write repeated
    /// changes no value (it may still count as a revision, as any write `apply` accepts does).
    mutating func make(_ call: Matrix.Call, _ context: String) throws {
      let counterBefore = counter
      let paintBefore = try paint()
      var run = Matrix.Run(shown: try #require(lastSnapshot))
      try call.make(on: session, into: &run)
      #expect(counter == counterBefore, "counter: \(context)")
      guard call.kind == .hostWrite, call != .clearThenHostTextWrite else { return }

      #expect(try paint() == paintBefore, "write in a paint: \(context)")
      #expect(try hostRectsOfTheNextRequest() == hostFloatAndInteger(), "next request: \(context)")
      let fields = Contract.frameFields(of: session)
      try call.make(on: session, into: &run)
      let rewriteFields = Contract.changedFields(fields, Contract.frameFields(of: session))
        .filter { $0 != "revision" }
      #expect(rewriteFields.isEmpty, "rewrite \(rewriteFields): \(context)")
    }

    /// The widths of the host float's and integer's rects in a request at the last instant, on a
    /// copy.
    func hostRectsOfTheNextRequest() throws -> [Float] {
      let next = try Matrix.frame(
        session.detachedCopy(), timeSeconds, Matrix.acceptedWallClock, boxWidth: lastBoxWidth)
      let hostRects = Spec.rectRightEdges(try Matrix.canvasCommands(next)).suffix(3)
      return Array(hostRects.prefix(2))
    }

    func hostFloatAndInteger() -> [Float] {
      let floats = session.currentValues().floats
      return [Matrix.hostFloatID, Matrix.hostIntegerID].compactMap { floats[$0] }
    }

    func paint() throws -> String {
      Contract.stableDescription(
        of: try session.paintCommands(shownComponents: Spec.box(width: Spec.shownWidth)))
    }
  }

  /// The canvas a replay of `session`'s accepted frame from its start draws at its own sizes.
  static func replayedCanvas(
    of session: NativeSwiftDocumentSession
  ) throws -> [NativeSwiftDrawCommandSnapshot] {
    let accepted = try #require(session.accepted)
    let canvas = try #require(session.document.nodes[Spec.canvasID])
    let shownValues = session.shownComponentValues(accepted.measuredComponents, of: accepted)
    return try session.withPaintPass(of: accepted, showing: shownValues) {
      try session.resolvedPaintCommands(
        of: canvas, values: session.liveState.walk.tables.floats,
        colors: session.liveState.walk.tables.colors, movingFrameDraws: true)
    }
  }

  /// Every float a value holds, found by reflection.
  static func floats(in value: Any) -> [Float] {
    if let float = value as? Float { return [float] }
    return Mirror(reflecting: value).children.flatMap { floats(in: $0.value) }
  }

  /// Plays `steps` on `state`'s document, skipping paints when `paints` is false.
  static func play(
    _ state: Matrix.State, _ steps: [Step], paints: Bool, seed: UInt64
  ) throws -> [Shown] {
    var sequence = try Sequence(state)
    try sequence.request(boxWidth: Spec.laidOutWidth, "\(state) seed \(seed) first")
    for (index, step) in steps.enumerated() {
      let context = "\(state) seed \(seed) step \(index) \(step)"
      switch step {
      case .newFrame(let width):
        sequence.timeSeconds += frameStepSeconds
        try sequence.request(boxWidth: width, context)
      case .sameInstant(let width): try sequence.request(boxWidth: width, context)
      case .refusedFrame: try sequence.refuse(context)
      case .call(.paintCommands) where !paints: continue
      case .call(let call): try sequence.make(call, context)
      }
    }
    return sequence.shown
  }

  @Test(arguments: Matrix.State.allCases)
  func everyInvariantHoldsOverSeededSequences(_ state: Matrix.State) throws {
    for seed in 0..<Self.seedsPerState {
      let steps = Self.steps(seed: seed)

      let shown = try Self.play(state, steps, paints: true, seed: seed)
      let shownWithoutPaints = try Self.play(state, steps, paints: false, seed: seed)

      // 4. Paints commute: removing every paint changes nothing any request shows.
      #expect(shown == shownWithoutPaints, "paints commute: \(state) seed \(seed) \(steps)")
    }
  }
}
