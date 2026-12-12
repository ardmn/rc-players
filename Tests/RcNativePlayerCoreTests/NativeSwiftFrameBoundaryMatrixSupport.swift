import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// The input space of `NativeSwiftFrameBoundaryMatrixTests`: the state a frame reads, the public
/// session call made between frames, and how the frame is observed afterwards.
enum FrameBoundaryMatrix {
  typealias Spec = SizeAnimationPaintSpec
  typealias Boundary = NativeSwiftFrameBoundaryTests

  // MARK: Timeline

  /// The frame before the accepted one, the accepted frame, and the instant of every call and of
  /// the next frame: inside the impulse's window (0.5 s to 1.5 s), after its first frame.
  static let firstSeconds = 0.0
  static let acceptedSeconds = 1.0
  static let laterSeconds = 1.25
  static let firstWallClock = NativeSwiftWallClock(epochMillis: 5_000)
  static let acceptedWallClock = NativeSwiftWallClock(epochMillis: 11_000)
  static let laterWallClock = NativeSwiftWallClock(epochMillis: 22_000)
  /// The instant of the frame that stands in for a new frame at the accepted instant: between
  /// the accepted frame and `laterSeconds`, inside the impulse's window after its first frame.
  static let standInSeconds = 1.125

  // MARK: Ids and values

  static let counterID = 800
  static let counterPlusOneID = 801
  static let integerTargetID = 802
  static let integerTargetPlusOneID = 803
  static let floatTargetID = 804
  static let floatTargetPlusOneID = 805
  static let hostFloatID = 806
  static let hostIntegerID = 807
  static let hostTextID = 808
  static let hostTextLengthID = 809
  static let hostColorID = 810
  static let hostFloatName = "USER:boundaryFloat"
  static let hostIntegerName = "USER:boundaryInteger"
  static let hostTextName = "USER:boundaryText"
  static let hostColorName = "USER:boundaryColor"
  static let hostFloatAtLoad: Float = 3
  static let hostFloatWritten: Float = 7
  static let hostIntegerAtLoad = 3
  static let hostIntegerWritten = 7
  static let hostColorWritten: UInt32 = 0xFF00_FF00
  /// `dispatchEvent`'s type, metadata and payload: an event no document here handles.
  static let unhandledEventType = 5
  static let unhandledEventMetadata = 7
  static let unhandledEventData: [Float] = [1]

  // MARK: States

  /// What a frame reads that a call between frames could disturb.
  enum State: String, CaseIterable, CustomTestStringConvertible, Sendable {
    /// A root run action steps `counter += 1` before the canvas draws it.
    case counter
    /// Two run actions play two sounds around a forward read (their order is the state).
    case effectsOrder
    /// Seconds since load and the wall clock's seconds (`TimeAttribute`).
    case clocks
    /// A particle moving one unit a frame.
    case particle
    /// The measured box's width, bound by `ComponentValue`.
    case measuredSize
    /// An impulse: its setup draws on its first frame inside the window, its process body after.
    case impulsePhase
    /// An impulse at the root whose first-frame segment holds a haptic, fired on its first frame.
    case impulseFirstFrameEffect
    /// A host caption written decomposed (`e` + U+0301) before the frame, drawn by its length.
    case hostTextUnicodeForm
    /// `x := x + 1` as an integer run action, drawn before and after it.
    case integerActionExpression
    /// `x := x + 1` as a float run action, drawn before and after it.
    case floatActionExpression

    var testDescription: String { rawValue }

    /// Whether a frame of this state reads its wall clock, so a new wall clock is a new instant.
    var readsTheWallClock: Bool { self == .clocks }

    /// Whether what a frame of this state draws moves with its instant.
    var drawsItsInstant: Bool {
      [.clocks, .particle, .impulsePhase, .impulseFirstFrameEffect].contains(self)
    }

    func declare(_ document: Writer) {
      switch self {
      case .counter:
        document.floatConstant(counterID, 0)
        document.floatExpression(counterPlusOneID, [.variable(counterID), .literal(1), .add])
      case .effectsOrder:
        document.floatConstant(Boundary.forwardReadValueID, 0)
        document.sound(Boundary.firstSoundID, Boundary.firstSoundBytes)
        document.sound(Boundary.secondSoundID, Boundary.secondSoundBytes)
      case .clocks:
        document.timeAttribute(
          Boundary.secondsSinceLoadID, NativeSwiftTimeAttributeType.fromLoadSeconds,
          of: Boundary.undeclaredInstantID)
        document.timeAttribute(
          Boundary.wallClockSecondsID, NativeSwiftTimeAttributeType.second,
          of: Boundary.undeclaredInstantID)
      case .particle, .measuredSize, .impulsePhase, .impulseFirstFrameEffect: break
      case .hostTextUnicodeForm:
        document.text(id: Boundary.captionID, Boundary.composedEAcute)
        document.namedVariable(
          id: Boundary.captionID, type: NativeSwiftNamedVariableType.string,
          name: Boundary.captionName)
        document.textLength(Boundary.captionLengthID, of: Boundary.captionID)
      case .integerActionExpression:
        document.integerConstant(integerTargetID, 0)
        document.integerExpression(
          integerTargetPlusOneID, [.variable(integerTargetID), .literal(1), .add])
      case .floatActionExpression:
        document.floatConstant(floatTargetID, 0)
        document.floatExpression(
          floatTargetPlusOneID, [.variable(floatTargetID), .literal(1), .add])
      }
    }

    func beforeTheCanvas(_ root: Writer) {
      switch self {
      case .counter: root.runAction { $0.setFloat(counterID, toExpression: counterPlusOneID) }
      case .impulseFirstFrameEffect: Boundary.impulseWithAFirstFrameHaptic(root)
      case .effectsOrder, .clocks, .particle, .measuredSize, .impulsePhase, .hostTextUnicodeForm,
        .integerActionExpression, .floatActionExpression:
        break
      }
    }

    func draw(_ canvas: Writer) {
      switch self {
      case .counter: canvas.drawRect(widthFrom: counterID)
      case .effectsOrder:
        canvas.drawRect(widthFrom: Boundary.forwardReadValueID)
        canvas.runAction { $0.playSound(Boundary.firstSoundID) }
        canvas.runAction { actions in
          actions.setFloat(Boundary.forwardReadValueID, to: Boundary.secondActionWrite)
          actions.playSound(Boundary.secondSoundID)
        }
        canvas.drawRect(widthFrom: Boundary.forwardReadValueID)
      case .clocks:
        canvas.drawRect(widthFrom: Boundary.secondsSinceLoadID)
        canvas.drawRect(widthFrom: Boundary.wallClockSecondsID)
      case .particle: canvas.drawRect(widthFrom: Boundary.particlePositionID)
      case .measuredSize: canvas.drawRect(widthFrom: Spec.widthID)
      case .impulsePhase: Self.impulse(canvas)
      case .impulseFirstFrameEffect: break
      case .hostTextUnicodeForm: canvas.drawRect(widthFrom: Boundary.captionLengthID)
      case .integerActionExpression:
        canvas.drawRect(widthFrom: integerTargetID)
        canvas.runAction { $0.setInteger(integerTargetID, toExpression: integerTargetPlusOneID) }
        canvas.drawRect(widthFrom: integerTargetID)
      case .floatActionExpression:
        canvas.drawRect(widthFrom: floatTargetID)
        canvas.runAction { $0.setFloat(floatTargetID, toExpression: floatTargetPlusOneID) }
        canvas.drawRect(widthFrom: floatTargetID)
      }
    }

    /// Host writes the state makes before its first frame.
    func prepare(_ session: NativeSwiftDocumentSession) {
      guard self == .hostTextUnicodeForm else { return }
      #expect(session.setString(Boundary.decomposedEAcute, for: Boundary.captionName))
    }

    /// The impulse of `NativeSwiftFrameBoundaryTests.impulseDocument`.
    private static func impulse(_ canvas: Writer) {
      canvas.container(
        { impulse in
          impulse.drawRect(
            left: .literal(0), top: .literal(0), right: .literal(Boundary.impulseSetupRightEdge))
          impulse.container(
            { process in
              process.drawRect(
                left: .literal(0), top: .literal(0),
                right: .literal(Boundary.impulseProcessRightEdge))
            }, opening: { $0.u8(Boundary.impulseProcessOpcode) })
        },
        opening: {
          $0.u8(Boundary.impulseStartOpcode).float(Boundary.impulseDurationSeconds)
            .float(Boundary.impulseStartSeconds)
        })
    }
  }

  // MARK: Calls

  /// What a call does to the session, which decides the rule its cells follow.
  enum CallKind: Sendable {
    /// A snapshot: a repeat of the accepted instant, or one that throws and changes nothing.
    case frameAtTheSameState
    /// Reads or host gestures that are no frame (a probe, a paint, a copy, a released scroll).
    case noFrame
    /// A write to a host register the canvas draws: it shows from the next frame on.
    case hostWrite
    /// A write to a register the document itself writes every frame.
    case documentOwnedRegisterWrite
    /// A snapshot with a new wall clock: a new frame at the accepted instant when the document
    /// reads the wall clock, else a repeat of it.
    case newFrameAtTheAcceptedInstant
  }

  /// A public session call between the accepted frame and the observation.
  enum Call: String, CaseIterable, CustomTestStringConvertible, Sendable {
    case repeatSnapshot
    case throwingSnapshot
    case refinementOnACopy
    case paintCommands
    case probeValues
    case particleSnapshot
    case particleSnapshots
    case releaseScroll
    case dispatchEvent
    case click
    case takeFrameEffects
    case hostFloatWrite
    case hostIntegerWrite
    /// The host text written in its decomposed form.
    case hostTextWrite
    case clearThenHostTextWrite
    case hostColorWrite
    case clearHostFloat
    case particleRegisterWrite
    case bindingRegisterWrite
    /// A snapshot at the accepted instant with `laterWallClock`.
    case newWallClockSnapshot

    var testDescription: String { rawValue }

    var kind: CallKind {
      switch self {
      case .repeatSnapshot, .throwingSnapshot: .frameAtTheSameState
      case .refinementOnACopy, .paintCommands, .probeValues, .particleSnapshot, .particleSnapshots,
        .releaseScroll, .dispatchEvent, .click, .takeFrameEffects:
        .noFrame
      case .hostFloatWrite, .hostIntegerWrite, .hostTextWrite, .clearThenHostTextWrite,
        .hostColorWrite, .clearHostFloat:
        .hostWrite
      case .particleRegisterWrite, .bindingRegisterWrite: .documentOwnedRegisterWrite
      case .newWallClockSnapshot: .newFrameAtTheAcceptedInstant
      }
    }

    /// Whether the call is a new frame at the accepted instant in a document of `state`.
    func isANewFrame(in state: State) -> Bool {
      kind == .newFrameAtTheAcceptedInstant && state.readsTheWallClock
    }

    /// Whether the call changes what a frame reads, so the next request is a new frame even at
    /// the accepted instant (Clarification of (f)): a write that leaves a register other than the
    /// frame did, or a query that keeps its values. Clearing the never-written host float leaves
    /// it as the frame did: no change (frame-model design, change = content over touched ids).
    var changesWhatAFrameReads: Bool {
      switch kind {
      case .hostWrite: self != .clearHostFloat
      case .documentOwnedRegisterWrite: true
      case .frameAtTheSameState, .noFrame, .newFrameAtTheAcceptedInstant:
        [.throwingSnapshot, .probeValues, .particleSnapshot, .particleSnapshots, .releaseScroll]
          .contains(self)
      }
    }

    var targetsParticles: Bool {
      [.particleSnapshot, .particleSnapshots, .particleRegisterWrite].contains(self)
    }

    /// The host float, integer and text length the canvas draws from the next frame on.
    var hostRectsAfterTheCall: [Float] {
      let integer = self == .hostIntegerWrite ? hostIntegerWritten : hostIntegerAtLoad
      let decomposed = self == .hostTextWrite || self == .clearThenHostTextWrite
      let text = decomposed ? Boundary.decomposedEAcute : Boundary.composedEAcute
      return [
        self == .hostFloatWrite ? hostFloatWritten : hostFloatAtLoad, Float(integer),
        Float(text.utf16.count),
      ]
    }

    func make(on session: NativeSwiftDocumentSession, into run: inout Run) throws {
      switch self {
      case .repeatSnapshot: run.shown = try frame(session, acceptedSeconds, acceptedWallClock)
      case .throwingSnapshot: try refuse(session)
      case .refinementOnACopy:
        _ = try frame(session.detachedCopy(), laterSeconds, laterWallClock)
      case .paintCommands:
        _ = try session.paintCommands(shownComponents: Spec.box(width: Spec.shownWidth))
      case .probeValues: _ = try session.probeValues(timeSeconds: laterSeconds)
      case .particleSnapshot:
        _ = try session.particleSnapshot(id: Boundary.particleSystemID, timeSeconds: laterSeconds)
      case .particleSnapshots: _ = try session.particleSnapshots(timeSeconds: laterSeconds)
      case .releaseScroll:
        _ = try session.releaseScroll(
          componentID: Boundary.scrollBoxID,
          sample: NativeSwiftPointerSample(x: 0, y: 0, velocityX: 0, velocityY: 0),
          measurement: nil, timeSeconds: laterSeconds, wallClock: laterWallClock)
      case .dispatchEvent:
        _ = try session.dispatchEvent(
          type: unhandledEventType, metadata: unhandledEventMetadata, data: unhandledEventData,
          timeSeconds: laterSeconds)
      case .click: _ = try session.click(componentID: Spec.boxID, timeSeconds: laterSeconds)
      case .takeFrameEffects: _ = session.takeFrameEffects()
      case .hostFloatWrite: #expect(session.setFloat(hostFloatWritten, for: hostFloatName))
      case .hostIntegerWrite: #expect(session.setInteger(hostIntegerWritten, for: hostIntegerName))
      case .hostTextWrite:
        #expect(session.setString(Boundary.decomposedEAcute, for: hostTextName))
      case .clearThenHostTextWrite:
        #expect(session.clearNamedValue(hostTextName))
        #expect(session.setString(Boundary.decomposedEAcute, for: hostTextName))
      case .hostColorWrite: #expect(session.setColor(hostColorWritten, for: hostColorName))
      case .clearHostFloat: #expect(session.clearNamedValue(hostFloatName))
      case .particleRegisterWrite:
        _ = session.setFloat(Boundary.hostParticleWrite, forID: Boundary.particlePositionID)
      case .bindingRegisterWrite: _ = session.setFloat(Spec.shownWidth, forID: Spec.widthID)
      case .newWallClockSnapshot:
        run.shown = try frame(session, acceptedSeconds, laterWallClock)
      }
    }
  }

  // MARK: Observations and cells

  /// How the frame is observed after the call.
  enum Observation: String, CaseIterable, CustomTestStringConvertible, Sendable {
    /// A paint of the accepted frame at the shown width.
    case paint
    case nextFrame
    /// A snapshot of the accepted instant again.
    case repeatOfTheAcceptedInstant
    /// A snapshot of the next instant that throws, then the same instant again.
    case retryAfterAThrow

    var testDescription: String { rawValue }
  }

  struct Cell: Hashable, Sendable, CustomTestStringConvertible {
    let state: State
    let call: Call
    let observation: Observation

    var testDescription: String { "\(state.rawValue)-\(call.rawValue)-\(observation.rawValue)" }
  }

  static let allCells = State.allCases.flatMap { state in
    Call.allCases.flatMap { call in
      Observation.allCases.map { Cell(state: state, call: call, observation: $0) }
    }
  }

  /// Why no approved rule gives `cell`'s expected value, or nil when the tests check it.
  static func untestedReason(_ cell: Cell) -> String? {
    guard cell.call.kind == .documentOwnedRegisterWrite, cell.observation != .paint else {
      return nil
    }
    return "no approved rule for a later frame after a host write to a register the document "
      + "rewrites each frame (particle loop, ComponentValue); only the paint has one (Revision 4)"
  }

  static let testedCells = allCells.filter { untestedReason($0) == nil }

  // MARK: Playing a cell

  /// The canvas's rect right edges and the effects the observation leaves.
  struct Observed: Equatable, CustomStringConvertible {
    var rightEdges: [Float]
    let effects: [NativeSwiftEvent]

    var description: String { "rects \(rightEdges), effects \(effects)" }
  }

  /// The snapshot the host shows, which a paint that replays nothing falls back to.
  struct Run {
    var shown: NativeSwiftDocumentSnapshot
  }

  /// The document of `state` with only what `call` and `refusable` need beside it.
  static func document(_ state: State, _ call: Call?, refusable: Bool) -> Data {
    let hostWrite = call?.kind == .hostWrite
    let particles = state == .particle || call?.targetsParticles == true
    return ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) { document in
      document.componentWidth(of: Spec.boxID, into: Spec.widthID)
      state.declare(document)
      if hostWrite { declareHostRegisters(document) }
      if particles { declareMovingParticle(document) }
      if refusable { Boundary.declareRefusableLabel(document) }
      document.root { root in
        state.beforeTheCanvas(root)
        root.box(componentID: Spec.boxID)
        root.canvas(componentID: Spec.canvasID) { canvas in
          state.draw(canvas)
          if hostWrite {
            for drawnID in [hostFloatID, hostIntegerID, hostTextLengthID] {
              canvas.drawRect(widthFrom: drawnID)
            }
          }
        }
        if call == .releaseScroll {
          root.box(componentID: Boundary.scrollBoxID) { $0.scrollSettlingOnEvenNotches() }
        }
        if refusable { Boundary.refusableLabel(root) }
      }
    }
  }

  static func declareHostRegisters(_ document: Writer) {
    document.floatConstant(hostFloatID, hostFloatAtLoad)
    document.namedVariable(
      id: hostFloatID, type: NativeSwiftNamedVariableType.float, name: hostFloatName)
    document.integerConstant(hostIntegerID, hostIntegerAtLoad)
    document.namedVariable(
      id: hostIntegerID, type: NativeSwiftNamedVariableType.int, name: hostIntegerName)
    document.text(id: hostTextID, Boundary.composedEAcute)
    document.namedVariable(
      id: hostTextID, type: NativeSwiftNamedVariableType.string, name: hostTextName)
    document.textLength(hostTextLengthID, of: hostTextID)
    document.colorConstant(hostColorID, ResolutionTestDocument.opaqueBlack)
    document.namedVariable(
      id: hostColorID, type: NativeSwiftNamedVariableType.color, name: hostColorName)
  }

  /// The particle of `NativeSwiftFrameBoundaryTests.frameInputsDocument`, one unit a frame.
  static func declareMovingParticle(_ document: Writer) {
    document.particles(
      Boundary.particleSystemID, variableID: Boundary.particlePositionID, initially: [.literal(0)])
    document.particleLoop(
      Boundary.particleSystemID, restart: [.literal(0)],
      update: [.variable(Boundary.particlePositionID), .literal(1), .add])
  }

  /// Plays a first frame, the accepted frame, `call` (none when nil), then `observation`; with
  /// `aLaterFrameInsteadOfTheCall`, a frame at `standInSeconds` and `laterWallClock` replaces the call.
  static func play(
    _ state: State, _ call: Call?, _ observation: Observation, document: Data,
    aLaterFrameInsteadOfTheCall: Bool = false
  ) throws -> Observed {
    let session = try NativeSwiftDocumentSession.open(data: document)
    state.prepare(session)
    _ = try frame(session, firstSeconds, firstWallClock)
    var run = Run(shown: try frame(session, acceptedSeconds, acceptedWallClock))
    _ = session.takeFrameEffects()

    if aLaterFrameInsteadOfTheCall {
      run.shown = try frame(session, standInSeconds, laterWallClock)
    } else {
      try call?.make(on: session, into: &run)
    }

    let commands: [NativeSwiftDrawCommandSnapshot]
    switch observation {
    case .paint:
      let painted = try session.paintCommands(shownComponents: Spec.box(width: Spec.shownWidth))
      commands = try painted[Spec.canvasID] ?? canvasCommands(run.shown)
    case .nextFrame:
      commands = try canvasCommands(frame(session, laterSeconds, laterWallClock))
    case .repeatOfTheAcceptedInstant:
      commands = try canvasCommands(frame(session, acceptedSeconds, acceptedWallClock))
    case .retryAfterAThrow:
      try refuse(session)
      commands = try canvasCommands(frame(session, laterSeconds, laterWallClock))
    }
    return Observed(
      rightEdges: Spec.rectRightEdges(commands), effects: session.takeFrameEffects())
  }

  /// A frame at `timeSeconds` and `wallClock` with the box laid out `boxWidth` wide.
  static func frame(
    _ session: NativeSwiftDocumentSession, _ timeSeconds: TimeInterval,
    _ wallClock: NativeSwiftWallClock, boxWidth: Float = Spec.laidOutWidth
  ) throws -> NativeSwiftDocumentSnapshot {
    try session.snapshot(
      timeSeconds: timeSeconds, wallClock: wallClock,
      measuredComponents: Spec.box(width: boxWidth))
  }

  /// A snapshot at `laterSeconds` refused by a zero font size, then the good size restored.
  static func refuse(_ session: NativeSwiftDocumentSession) throws {
    Boundary.refuse(
      session, writing: Boundary.refusingFontSize, to: Boundary.fontSizeID,
      restoring: Boundary.goodFontSize
    ) {
      _ = try frame(session, laterSeconds, laterWallClock)
    }
  }

  static func canvasCommands(
    _ frame: NativeSwiftDocumentSnapshot
  ) throws -> [NativeSwiftDrawCommandSnapshot] {
    try #require(Spec.node(Spec.canvasID, in: frame.root)).commands
  }
}

// MARK: - Host writes equal to a value the frame produced

/// The input space of `aHostWriteCountsByTheStateItLeaves`: a frame moves a
/// register from `frameStartValue` to `frameEndValue`, then the host writes a value the frame
/// itself produced, then the frame is observed.
extension FrameBoundaryMatrix {
  /// The register's value before and after the accepted frame: a float, an integer, or the
  /// length of a text.
  static let frameStartValue = 10
  static let frameEndValue = 20
  /// Values no frame produces: the reference session's first write, and the detour of a host
  /// that writes the register back.
  static let referenceDetourValue = 7
  static let writeBackDetourValue = 9
  static let equalWriteFloatID = 820
  static let equalWriteFloatPlusStepID = 821
  static let equalWriteIntegerID = 822
  static let equalWriteIntegerPlusStepID = 823
  static let equalWriteTextID = 824
  static let equalWriteFrameEndTextID = 825
  static let equalWriteTextLengthID = 826
  static let equalWriteIntegerName = "USER:equalWriteInteger"
  static let equalWriteTextName = "USER:equalWriteText"

  /// The text a register of text holds when its value is `value`: drawn by its length.
  static func text(ofLength value: Int) -> String { String(repeating: "x", count: value) }

  /// How the accepted frame moves the register from `frameStartValue` to `frameEndValue`.
  enum Producer: String, CaseIterable, CustomTestStringConvertible, Sendable {
    /// A float run action `x := x + 10` (`ValueFloatExpressionChange`).
    case floatActionExpression
    /// A float run action `x := 20` (`ValueFloatChange`).
    case floatActionLiteral
    /// An integer run action `x := x + 10` (`ValueIntegerExpressionChange`).
    case integerActionExpression
    /// An integer run action `x := 20` (`ValueIntegerChange`).
    case integerActionLiteral
    /// A run action writing a 20-character text over a 10-character one (`ValueStringChange`).
    case textActionLiteral
    /// The box's width bound by `ComponentValue`, measured 10 wide and then 20 wide.
    case componentWidth

    var testDescription: String { rawValue }

    /// The register the canvas draws, before and after the frame's own write.
    var drawnID: Int {
      switch self {
      case .floatActionExpression, .floatActionLiteral: equalWriteFloatID
      case .integerActionExpression, .integerActionLiteral: equalWriteIntegerID
      case .textActionLiteral: equalWriteTextLengthID
      case .componentWidth: Spec.widthID
      }
    }

    /// The box widths of the frames up to and including the accepted one.
    var boxWidthsUpToTheAcceptedFrame: [Float] {
      self == .componentWidth
        ? [Float(frameStartValue), Float(frameEndValue)] : [Spec.laidOutWidth]
    }

    func declare(_ document: Writer) {
      let step = frameEndValue - frameStartValue
      switch self {
      case .floatActionExpression, .floatActionLiteral:
        document.floatConstant(equalWriteFloatID, Float(frameStartValue))
        document.floatExpression(
          equalWriteFloatPlusStepID, [.variable(equalWriteFloatID), .literal(Float(step)), .add])
      case .integerActionExpression, .integerActionLiteral:
        document.integerConstant(equalWriteIntegerID, frameStartValue)
        document.namedVariable(
          id: equalWriteIntegerID, type: NativeSwiftNamedVariableType.int,
          name: equalWriteIntegerName)
        document.integerExpression(
          equalWriteIntegerPlusStepID, [.variable(equalWriteIntegerID), .literal(step), .add])
      case .textActionLiteral:
        document.text(id: equalWriteTextID, text(ofLength: frameStartValue))
        document.namedVariable(
          id: equalWriteTextID, type: NativeSwiftNamedVariableType.string,
          name: equalWriteTextName)
        document.text(id: equalWriteFrameEndTextID, text(ofLength: frameEndValue))
        document.textLength(equalWriteTextLengthID, of: equalWriteTextID)
      case .componentWidth: break
      }
    }

    /// The frame's own write, between the two draws.
    func act(_ canvas: Writer) {
      switch self {
      case .floatActionExpression:
        canvas.runAction { $0.setFloat(equalWriteFloatID, toExpression: equalWriteFloatPlusStepID) }
      case .floatActionLiteral:
        canvas.runAction { $0.setFloat(equalWriteFloatID, to: Float(frameEndValue)) }
      case .integerActionExpression:
        canvas.runAction {
          $0.setInteger(equalWriteIntegerID, toExpression: equalWriteIntegerPlusStepID)
        }
      case .integerActionLiteral:
        canvas.runAction { $0.setInteger(equalWriteIntegerID, to: frameEndValue) }
      case .textActionLiteral:
        canvas.runAction {
          $0.setText(into: equalWriteTextID, fromTextAt: equalWriteFrameEndTextID)
        }
      case .componentWidth: break
      }
    }

    /// The register after the frame's own action ran on `value`; nil when the measured width
    /// replaces it (no approved rule for that later frame).
    func afterTheAction(from value: Int) -> Int? {
      switch self {
      case .floatActionExpression, .integerActionExpression:
        value + frameEndValue - frameStartValue
      case .floatActionLiteral, .integerActionLiteral, .textActionLiteral: frameEndValue
      case .componentWidth: nil
      }
    }

    /// The host's write of `value` to the register through its public setter.
    func write(_ value: Int, on session: NativeSwiftDocumentSession) -> Bool {
      switch self {
      case .floatActionExpression, .floatActionLiteral:
        session.setFloat(Float(value), forID: equalWriteFloatID)
      case .integerActionExpression, .integerActionLiteral:
        session.setInteger(value, for: equalWriteIntegerName)
      case .textActionLiteral: session.setString(text(ofLength: value), for: equalWriteTextName)
      case .componentWidth: session.setFloat(Float(value), forID: Spec.widthID)
      }
    }
  }

  /// What the host writes after the accepted frame.
  enum EqualWrite: String, CaseIterable, CustomTestStringConvertible, Sendable {
    /// The value the frame ended with.
    case frameEndValue
    /// The value the frame started from.
    case frameStartValue
    /// Another value, then the frame-end value back.
    case writeBackAfterADetour

    var testDescription: String { rawValue }

    /// The values written, in order.
    var values: [Int] {
      switch self {
      case .frameEndValue: [FrameBoundaryMatrix.frameEndValue]
      case .frameStartValue: [FrameBoundaryMatrix.frameStartValue]
      case .writeBackAfterADetour: [writeBackDetourValue, FrameBoundaryMatrix.frameEndValue]
      }
    }

    /// Whether the writes leave the register at the frame's end value: a host call that leaves
    /// the state unchanged is no change.
    var endsOnTheFramesValue: Bool { values.last == FrameBoundaryMatrix.frameEndValue }

    /// A session that reaches the same last value through a value no frame produced.
    var viaADifferentValueFirst: [Int] { [referenceDetourValue] + values.suffix(1) }
  }

  /// How the frame is seen after the host write.
  enum EqualWriteObservation: String, CaseIterable, CustomTestStringConvertible, Sendable {
    case repeatOfTheAcceptedInstant
    /// The accepted instant again with the box measured `Spec.shownWidth` wide.
    case repeatWithChangedMeasuredSizes
    /// A paint of the accepted frame at the shown width.
    case paint
    case nextFrame

    var testDescription: String { rawValue }
  }

  struct EqualWriteCell: Hashable, Sendable, CustomTestStringConvertible {
    let producer: Producer
    let write: EqualWrite
    let observation: EqualWriteObservation

    var testDescription: String {
      "\(producer.rawValue)-\(write.rawValue)-\(observation.rawValue)"
    }
  }

  static let equalWriteCells = Producer.allCases.flatMap { producer in
    EqualWrite.allCases.flatMap { write in
      EqualWriteObservation.allCases.map {
        EqualWriteCell(producer: producer, write: write, observation: $0)
      }
    }
  }

  static func equalWriteDocument(_ producer: Producer) -> Data {
    ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) { document in
      document.componentWidth(of: Spec.boxID, into: Spec.widthID)
      producer.declare(document)
      document.root { root in
        root.box(componentID: Spec.boxID)
        root.canvas(componentID: Spec.canvasID) { canvas in
          canvas.drawRect(widthFrom: producer.drawnID)
          producer.act(canvas)
          canvas.drawRect(widthFrom: producer.drawnID)
        }
      }
    }
  }

  /// Plays the frames up to the accepted one, the host's `writes`, then `observation`.
  static func play(
    _ producer: Producer, writes: [Int], _ observation: EqualWriteObservation, document: Data
  ) throws -> Observed {
    let session = try NativeSwiftDocumentSession.open(data: document)
    let widths = producer.boxWidthsUpToTheAcceptedFrame
    let acceptedWidth = try #require(widths.last)
    for width in widths.dropLast() {
      _ = try frame(session, firstSeconds, firstWallClock, boxWidth: width)
    }
    let shown = try frame(session, acceptedSeconds, acceptedWallClock, boxWidth: acceptedWidth)
    _ = session.takeFrameEffects()

    for hostWrite in writes { _ = producer.write(hostWrite, on: session) }

    let commands: [NativeSwiftDrawCommandSnapshot]
    switch observation {
    case .repeatOfTheAcceptedInstant:
      commands = try canvasCommands(
        frame(session, acceptedSeconds, acceptedWallClock, boxWidth: acceptedWidth))
    case .repeatWithChangedMeasuredSizes:
      commands = try canvasCommands(
        frame(session, acceptedSeconds, acceptedWallClock, boxWidth: Spec.shownWidth))
    case .paint:
      let painted = try session.paintCommands(shownComponents: Spec.box(width: Spec.shownWidth))
      commands = try painted[Spec.canvasID] ?? canvasCommands(shown)
    case .nextFrame:
      commands = try canvasCommands(
        frame(session, laterSeconds, laterWallClock, boxWidth: acceptedWidth))
    }
    return Observed(
      rightEdges: Spec.rectRightEdges(commands), effects: session.takeFrameEffects())
  }
}

// MARK: - Host calls that retarget an animation in flight

/// The input space of `aCallThatRetargetsAnAnimationShowsFromTheNextFrame`: an animated float is
/// in flight at the accepted frame, a call writes the value its target reads, the accepted frame
/// is painted, then the next frame is drawn.
extension FrameBoundaryMatrix {
  static let animatedTargetFloatID = 830
  static let animatedTargetIntegerID = 831
  static let animatedValueID = 832
  static let animatedTargetFloatName = "USER:animatedTargetFloat"
  static let animatedTargetIntegerName = "USER:animatedTargetInteger"
  /// The target at load, the target written before the motion starts, and the call's target.
  static let targetAtLoad = 0
  static let targetBeforeTheMotion = 50
  static let targetWrittenByTheCall = 100
  /// 60 fps frames: the first, the one that starts the motion, the accepted one, and the next
  /// one, which is also the instant of the call. A spring integrates a longer gap unstably
  /// (`NativeSwiftAnimationResolutionTests`), so the frames stay this close.
  static let retargetFrameSeconds = (first: 0.0, motionStart: 0.016, accepted: 0.032, next: 0.048)
  /// A tween slower than the frames, so every frame here is mid-motion.
  static let tweenSeconds: Float = 2
  /// The retargeting event's type, metadata and handler flag: any values the handler names.
  static let retargetEventType = 9
  static let retargetEventMetadata = 11
  static let retargetHandlerFlag = 1
  static let retargetClickBoxID = 834

  /// How the animated float moves towards its target.
  enum Motion: String, CaseIterable, CustomTestStringConvertible, Sendable {
    /// A linear tween of `tweenSeconds`.
    case tween
    /// `NativeSwiftAnimationResolutionTests.spring`.
    case spring

    var testDescription: String { rawValue }

    var animationWords: [Int] {
      switch self {
      case .tween:
        [Writer.literal(tweenSeconds), Int(NativeSwiftFloatEasingType.cubicLinear.rawValue)]
      case .spring: NativeSwiftAnimationResolutionTests.spring
      }
    }
  }

  /// The call between the accepted frame and its paint that writes the target.
  enum RetargetCall: String, CaseIterable, CustomTestStringConvertible, Sendable {
    /// A click on a box whose action writes the float target.
    case click
    /// An event whose handler writes its data into the float target.
    case dispatchEvent
    /// `setFloat` on the float target's name.
    case hostFloatWrite
    /// `setInteger` on the integer target's name.
    case hostIntegerWrite

    var testDescription: String { rawValue }

    /// The register the animated float follows.
    var targetID: Int {
      self == .hostIntegerWrite ? animatedTargetIntegerID : animatedTargetFloatID
    }

    /// Moves the target from `targetAtLoad` to `value` without the call itself.
    func writeTarget(_ value: Int, on session: NativeSwiftDocumentSession) -> Bool {
      self == .hostIntegerWrite
        ? session.setInteger(value, for: animatedTargetIntegerName)
        : session.setFloat(Float(value), for: animatedTargetFloatName)
    }

    func make(on session: NativeSwiftDocumentSession) throws {
      switch self {
      case .click:
        _ = try session.click(
          componentID: retargetClickBoxID, timeSeconds: retargetFrameSeconds.next)
      case .dispatchEvent:
        let dispatch = try session.dispatchEvent(
          type: retargetEventType, metadata: retargetEventMetadata,
          data: [Float(targetWrittenByTheCall)], timeSeconds: retargetFrameSeconds.next)
        #expect(dispatch.handledFlags == [retargetHandlerFlag], "\(dispatch.handledFlags)")
      case .hostFloatWrite, .hostIntegerWrite:
        #expect(writeTarget(targetWrittenByTheCall, on: session))
      }
    }
  }

  struct RetargetCell: Hashable, Sendable, CustomTestStringConvertible {
    let motion: Motion
    let call: RetargetCall

    var testDescription: String { "\(motion.rawValue)-\(call.rawValue)" }
  }

  static let retargetCells = Motion.allCases.flatMap { motion in
    RetargetCall.allCases.map { RetargetCell(motion: motion, call: $0) }
  }

  /// A canvas drawing the box's width, then the animated float over `call`'s target.
  static func retargetDocument(_ cell: RetargetCell) -> Data {
    ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) { document in
      document.componentWidth(of: Spec.boxID, into: Spec.widthID)
      document.floatConstant(animatedTargetFloatID, Float(targetAtLoad))
      document.namedVariable(
        id: animatedTargetFloatID, type: NativeSwiftNamedVariableType.float,
        name: animatedTargetFloatName)
      document.integerConstant(animatedTargetIntegerID, targetAtLoad)
      document.namedVariable(
        id: animatedTargetIntegerID, type: NativeSwiftNamedVariableType.int,
        name: animatedTargetIntegerName)
      document.animatedFloat(
        animatedValueID, .variable(cell.call.targetID), animation: cell.motion.animationWords)
      document.eventHandler(
        type: retargetEventType, filter: retargetEventMetadata, flags: retargetHandlerFlag,
        dataIDs: [animatedTargetFloatID], condition: [.literal(1)]
      ) { _ in }
      document.root { root in
        root.box(componentID: Spec.boxID)
        root.clickableBox(componentID: retargetClickBoxID) {
          $0.setFloat(animatedTargetFloatID, to: Float(targetWrittenByTheCall))
        }
        root.canvas(componentID: Spec.canvasID) { canvas in
          canvas.drawRect(widthFrom: Spec.widthID)
          canvas.drawRect(widthFrom: animatedValueID)
        }
      }
    }
  }

  /// What the host sees after the accepted frame: the paint at the shown width, then the next
  /// frame.
  struct RetargetObserved: Equatable, CustomStringConvertible {
    let acceptedFrame: [Float]
    let paint: [Float]?
    let nextFrame: [Float]

    var description: String {
      "accepted \(acceptedFrame), paint \(paint as Any), next \(nextFrame)"
    }
  }

  /// Plays the motion up to the accepted frame, then `call` (none when nil), a paint when
  /// `paints`, and the next frame.
  static func play(
    _ cell: RetargetCell, call: RetargetCall?, paints: Bool, document: Data
  ) throws -> RetargetObserved {
    let session = try NativeSwiftDocumentSession.open(data: document)
    let seconds = retargetFrameSeconds
    _ = try frame(session, seconds.first, firstWallClock)
    #expect(cell.call.writeTarget(targetBeforeTheMotion, on: session))
    _ = try frame(session, seconds.motionStart, firstWallClock)
    let accepted = try frame(session, seconds.accepted, acceptedWallClock)

    try call?.make(on: session)

    var paint: [Float]?
    if paints {
      let painted = try session.paintCommands(shownComponents: Spec.box(width: Spec.shownWidth))
      paint = try Spec.rectRightEdges(painted[Spec.canvasID] ?? canvasCommands(accepted))
    }
    let next = try frame(session, seconds.next, laterWallClock)
    return try RetargetObserved(
      acceptedFrame: Spec.rectRightEdges(canvasCommands(accepted)), paint: paint,
      nextFrame: Spec.rectRightEdges(canvasCommands(next)))
  }
}
