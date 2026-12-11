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
  static let hostColorAtLoad: UInt32 = 0xFF00_0000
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
    /// A host caption written decomposed (`e` + U+0301) before the frame, drawn by its length.
    case hostTextUnicodeForm
    /// `x := x + 1` as an integer run action, drawn before and after it.
    case integerActionExpression
    /// `x := x + 1` as a float run action, drawn before and after it.
    case floatActionExpression

    var testDescription: String { rawValue }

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
      case .particle, .measuredSize, .impulsePhase: break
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
      guard self == .counter else { return }
      root.runAction { $0.setFloat(counterID, toExpression: counterPlusOneID) }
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
    var effects: [NativeSwiftEvent]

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
      if refusable {
        document.floatConstant(Boundary.fontSizeID, Boundary.goodFontSize)
        document.text(id: Boundary.labelTextID, "label")
      }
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
        if refusable {
          root.textLayout(
            id: Boundary.labelID, textID: Boundary.labelTextID, color: Boundary.labelColor,
            sizeWord: Writer.nanReference(Boundary.fontSizeID))
        }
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
    document.colorConstant(hostColorID, hostColorAtLoad)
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

  /// Plays a first frame, the accepted frame, `call` (none when nil), then `observation`.
  static func play(
    _ state: State, _ call: Call?, _ observation: Observation, document: Data
  ) throws -> Observed {
    let session = try NativeSwiftDocumentSession.open(data: document)
    state.prepare(session)
    _ = try frame(session, firstSeconds, firstWallClock)
    var run = Run(shown: try frame(session, acceptedSeconds, acceptedWallClock))
    _ = session.takeFrameEffects()

    try call?.make(on: session, into: &run)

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

  /// A frame at `timeSeconds` and `wallClock` with the box laid out `Spec.laidOutWidth` wide.
  static func frame(
    _ session: NativeSwiftDocumentSession, _ timeSeconds: TimeInterval,
    _ wallClock: NativeSwiftWallClock
  ) throws -> NativeSwiftDocumentSnapshot {
    try session.snapshot(
      timeSeconds: timeSeconds, wallClock: wallClock,
      measuredComponents: Spec.box(width: Spec.laidOutWidth))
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
