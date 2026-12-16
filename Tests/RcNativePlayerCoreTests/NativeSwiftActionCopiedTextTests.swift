import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// An action's copied text against what the session's frame painted, as `RcActionCopiedTextTest`
/// checks the Kotlin player's.
@Suite struct NativeSwiftActionCopiedTextTests {
  @Test func aTapCopiesTheTextTheFrameJustPaintedForGeneratedDocuments() throws {
    var random = SeededGenerator(seed: Self.generatorSeed)
    for index in 0..<Self.generatedDocuments {
      var generated = GeneratedDocument(random: random)
      let session = try ResolutionTestDocument.session { document in
        Self.document(document) { generated.document(into: $0) }
      }
      random = generated.random

      // Before a snapshot succeeds a tap computes the text again, as on main.
      _ = try session.snapshot(timeSeconds: 0)
      var painted = Self.shownTexts(session)
      var events: [CopiedTextEvent] = []
      // The clock moves between frames, as a document that reads it asks.
      for timeSeconds in Self.eventTimes {
        let event = CopiedTextEvent.allCases.randomElement(using: &random) ?? .frame
        events.append(event)
        switch event {
        case .frame:
          _ = try session.snapshot(timeSeconds: timeSeconds)
          painted = Self.shownTexts(session)
        case .hostWrite:
          let numberID = Self.numberIDs.randomElement(using: &random) ?? Self.firstNumberID
          #expect(session.setFloat(Float(timeSeconds), forID: numberID))
        case .refusedSnapshot:
          #expect(session.setFloat(0, forID: Self.divisorID))
          #expect(throws: NativeSwiftCoreError.self) {
            try session.snapshot(timeSeconds: timeSeconds)
          }
          #expect(session.setFloat(1, forID: Self.divisorID))
        }
      }
      let copied = try Self.copiedTexts(session)

      #expect(
        copied == painted,
        "document \(index), events \(events): \(generated.trace.joined(separator: " "))")
    }
  }

  /// Codex r7 theme-live-wrappedlegacy.rc: after a host write a tap sends the last frame's text,
  /// then the next frame's (AndroidX `ValueStringChangeActionOperation.java:91`).
  @Test func aTapCopiesTheFramesTextUntilTheNextFrameComputesItAgain() throws {
    let (countID, computedID) = (Self.firstNumberID, Self.firstNumberID + 1)
    let (initialCount, writtenCount): (Float, Float) = (3, 7)
    let countName = "count"
    let session = try ResolutionTestDocument.session { document in
      Self.document(document) { block in
        block.floatConstant(countID, initialCount)
        block.namedVariable(id: countID, type: NativeSwiftNamedVariableType.float, name: countName)
        block.box(componentID: Self.boxID) { box in
          box.canvasOperations { operations in
            operations.legacyComponent(componentID: Self.legacyComponentID) { _ in }
            operations.floatExpression(computedID, [.variable(countID), .literal(1), .add])
          }
        }
      }
    }
    _ = try session.snapshot(timeSeconds: 0)

    #expect(session.setFloat(writtenCount, for: countName))
    let beforeFrame = try Self.copiedTexts(session)
    _ = try session.snapshot(timeSeconds: 0)
    let afterFrame = try Self.copiedTexts(session)

    #expect(beforeFrame[1] == Self.twoDecimals(initialCount + 1))
    #expect(afterFrame[1] == Self.twoDecimals(writtenCount + 1))
  }

  /// `RcActionCopiedTextTest.aTapCopiesWhatACanvasTheClockGateSkippedLastDrew`: a canvas that
  /// reads no clock beside text that does. The steps resolve every frame, as no draw gate skips
  /// them, so a tap after the clock moved sends what the latest frame painted.
  @Test func aTapCopiesWhatACanvasThatReadsNoClockShows() throws {
    let (countID, computedID, timedID) = (
      Self.firstNumberID, Self.firstNumberID + 1, Self.firstNumberID + 2
    )
    let count: Float = 3
    let session = try ResolutionTestDocument.session { document in
      Self.document(document) { block in
        block.floatConstant(countID, count)
        block.canvas(componentID: Self.boxID) { canvas in
          canvas.canvasOperations {
            $0.floatExpression(computedID, [.variable(countID), .literal(1), .add])
          }
        }
        block.floatExpression(timedID, [.variable(NativeSwiftSystemVariables.animationTime)])
      }
    }
    for timeSeconds in Self.clockFrameTimes { _ = try session.snapshot(timeSeconds: timeSeconds) }
    let painted = session.texts[Self.textID(of: computedID)]

    let copied = try Self.copiedTexts(session, timeSeconds: Self.clockFrameTimes.last ?? 0)

    #expect(painted == Self.twoDecimals(count + 1))
    #expect(copied[1] == painted)
  }

  /// Codex r9 P2: the host's write made the snapshot fail, so the tap copies the last one shown.
  @Test func aTapAfterARefusedSnapshotCopiesWhatTheLastShownSnapshotComputed() throws {
    let countID = Self.firstNumberID
    let (count, refusedCount): (Float, Float) = (3, 7)
    let session = try ResolutionTestDocument.session { document in
      Self.document(document) { $0.floatConstant(countID, count) }
    }
    _ = try session.snapshot(timeSeconds: 0)
    #expect(session.setFloat(refusedCount, forID: countID))
    #expect(session.setFloat(0, forID: Self.divisorID))

    #expect(throws: NativeSwiftCoreError.self) { try session.snapshot(timeSeconds: 0) }

    #expect(try Self.copiedTexts(session)[0] == Self.twoDecimals(count))
  }

  /// Codex r10 P2 3: a first snapshot refused after its resolution (a text sized 0) leaves the
  /// number it advanced, a separate task; the tap computes the text from it, as on main.
  @Test func aTapAfterARefusedFirstSnapshotComputesTheTextFromTheNumberItLeft() throws {
    let (countID, sizeID) = (Self.firstNumberID, Self.firstNumberID + 1)
    let count: Float = 20
    let session = try ResolutionTestDocument.session { document in
      Self.document(document) { block in
        block.floatConstant(countID, count)
        block.floatExpression(countID, [.variable(countID), .literal(1), .add])
        block.textLayout(
          id: Self.sizedTextID, textID: Self.actionNameID, color: Self.black,
          sizeWord: Writer.nanReference(sizeID))
      }
    }
    #expect(session.setFloat(0, forID: sizeID))
    #expect(throws: NativeSwiftCoreError.self) { try session.snapshot(timeSeconds: 0) }

    let copied = try Self.copiedTexts(session)

    #expect(copied[0] == Self.twoDecimals(count + 1))
  }

  /// Codex r9 P1: a tap before the first snapshot computes the texts from the declared values, as
  /// on main, so an expression no frame has run reads 0. AndroidX copies its load pass's `count + 1`
  /// (`CoreDocument.java:1596-1666`); matching it is tracked separately.
  @Test func aTapBeforeTheFirstSnapshotComputesTheTextsFromTheDeclaredValues() throws {
    let (countID, computedID) = (Self.firstNumberID, Self.firstNumberID + 1)
    let count: Float = 3
    let session = try ResolutionTestDocument.session { document in
      Self.document(document) { block in
        block.floatConstant(countID, count)
        block.floatExpression(computedID, [.variable(countID), .literal(1), .add])
      }
    }

    let copied = try Self.copiedTexts(session)

    #expect(copied[1] == Self.twoDecimals(0))
  }

  /// As on main (`RcActionCopiedTextTest`): a second tap before the first snapshot computes the
  /// text from a write between the taps.
  @Test func aSecondTapBeforeTheFirstSnapshotComputesTheTextFromAWriteBetweenTheTaps() throws {
    let countID = Self.firstNumberID
    let (count, writtenCount): (Float, Float) = (3, 7)
    let session = try ResolutionTestDocument.session { document in
      Self.document(document) { $0.floatConstant(countID, count) }
    }
    _ = try Self.copiedTexts(session)

    #expect(session.setFloat(writtenCount, forID: countID))

    #expect(try Self.copiedTexts(session)[0] == Self.twoDecimals(writtenCount))
  }

  /// A merge onto its own output is no frame-wide producer, so a tap before the first snapshot sends
  /// its declaration, as on main. AndroidX's load pass applies it twice and sends "abb"
  /// (`TextMerge.java:146-148`); matching it is tracked separately.
  @Test func aTapOnAFreshlyOpenedDocumentSendsTheDeclarationOfAMergeOfItsOwnOutput() throws {
    let (suffixID, mergedID) = (3, 5)
    let declared = "a"
    let session = try ResolutionTestDocument.session { document in
      document.text(id: Self.actionNameID, Self.actionName)
      document.text(id: suffixID, "b")
      document.text(id: mergedID, declared)
      document.root { root in
        root.textMerge(into: mergedID, mergedID, suffixID)
        root.clickableBox { $0.sendText(mergedID, asActionNamed: Self.actionNameID) }
      }
    }

    let copies = try (0..<2).map { _ in try Self.sentTexts(session) }

    #expect(copies == [[declared], [declared]])
  }

  /// Codex r10 P2 6: a snapshot refused after its `RUN_ACTION` wrote 7; the tap sends the shown 3.
  /// Once the host writes 5 and restores the size, the retry at that instant runs the action again.
  @Test func aRetryAfterARefusedRunActionFrameRunsTheActionAgain() throws {
    let session = try NativeSwiftDocumentSession.open(
      data: NativeTestFixtures.data("copied-text/runbad.rc"))
    _ = try session.snapshot(timeSeconds: 0)
    #expect(session.setFloat(0, forID: Self.fixtureFontSizeID))
    #expect(session.setFloat(Self.refusedRunCount, forID: Self.fixtureCountID))
    #expect(throws: NativeSwiftCoreError.self) { try session.snapshot(timeSeconds: 1) }
    let afterRefusal = try Self.sentTexts(
      session, componentID: Self.fixtureButtonID, timeSeconds: 1)
    #expect(session.setFloat(Self.retriedRunCount, forID: Self.fixtureCountID))
    #expect(session.setFloat(Self.fixtureFontSize, forID: Self.fixtureFontSizeID))

    _ = try session.snapshot(timeSeconds: 1)
    let afterRetry = try Self.sentTexts(session, componentID: Self.fixtureButtonID, timeSeconds: 1)

    #expect(afterRefusal == ["\(Int(Self.runCount))"])
    #expect(afterRetry == ["\(Int(Self.retriedRunCount))"])
  }

  /// Codex r11 P2 2 (chain.rc): each `RUN_ACTION` sets `previous = current`, then `current` to the
  /// count's text; a refused snapshot's `current = 7` must not reach the next frame's `previous`.
  @Test func aRefusedSnapshotLeavesNoTextItsRunActionWrote() throws {
    let session = try NativeSwiftDocumentSession.open(
      data: NativeTestFixtures.data("copied-text/chain.rc"))
    _ = try session.snapshot(timeSeconds: 0)
    #expect(session.setFloat(0, forID: Self.fixtureFontSizeID))
    #expect(session.setFloat(Self.refusedRunCount, forID: Self.fixtureCountID))
    #expect(throws: NativeSwiftCoreError.self) { try session.snapshot(timeSeconds: 1) }
    #expect(session.setFloat(Self.fixtureFontSize, forID: Self.fixtureFontSizeID))
    #expect(session.setFloat(Self.retriedRunCount, forID: Self.fixtureCountID))

    _ = try session.snapshot(timeSeconds: 2)
    let previous = try Self.sentTexts(session, componentID: Self.fixtureButtonID, timeSeconds: 2)

    #expect(previous == ["\(Int(Self.runCount))"])
  }

  /// Codex r11 P2 2 (runbad.rc): a frame back at the last shown instant after a refusal sends the
  /// shown 3, not the refused 7.
  @Test func aFrameAtTheLastShownInstantAfterARefusalSendsTheShownText() throws {
    let session = try NativeSwiftDocumentSession.open(
      data: NativeTestFixtures.data("copied-text/runbad.rc"))
    _ = try session.snapshot(timeSeconds: 0)
    #expect(session.setFloat(0, forID: Self.fixtureFontSizeID))
    #expect(session.setFloat(Self.refusedRunCount, forID: Self.fixtureCountID))
    #expect(throws: NativeSwiftCoreError.self) { try session.snapshot(timeSeconds: 1) }
    #expect(session.setFloat(Self.runCount, forID: Self.fixtureCountID))
    #expect(session.setFloat(Self.fixtureFontSize, forID: Self.fixtureFontSizeID))

    _ = try session.snapshot(timeSeconds: 0)
    let sent = try Self.sentTexts(session, componentID: Self.fixtureButtonID, timeSeconds: 0)

    #expect(sent == ["\(Int(Self.runCount))"])
  }

  /// Codex r10 P2 7: the first event, with data, before any snapshot reapplies the steps once, as
  /// on main, and sends 20 + 1, as AndroidX does.
  @Test func anEventBeforeTheFirstSnapshotStepsTheAccumulatorOnce() throws {
    let session = try NativeSwiftDocumentSession.open(
      data: NativeTestFixtures.data("copied-text/event.rc"))

    let dispatch = try session.dispatchEvent(
      type: Self.fixtureEventType, metadata: Self.fixtureEventMetadata,
      data: [Self.fixtureEventData],
      timeSeconds: 0)

    #expect(dispatch.events == [.namedAction(name: "evt", value: .text("21"))])
  }

  // MARK: - Document

  private static let actionNameID = 1
  private static let actionName = "ha"
  fileprivate static let firstNumberID = 60
  private static let numberIDs = Array(firstNumberID..<firstNumberID + 5)
  fileprivate static let textIDOffset = 100
  private static let boxID = 200
  private static let legacyComponentID = 202
  /// A divisor of 0 makes the padding of `paddedBoxID` infinite, which a snapshot refuses.
  private static let divisorID = 205
  private static let paddingID = 206
  private static let paddedBoxID = 207
  /// A text whose size a host can write 0, which a snapshot refuses after resolving.
  private static let sizedTextID = 208
  private static let black: UInt32 = 0xFF00_0000
  fileprivate static let listID = 203
  /// Frame times, in seconds: the clock moves while the document stays put.
  private static let clockFrameTimes: [TimeInterval] = [1, 2]
  /// The generated sequences' event times after the first snapshot, at 0.
  private static let eventTimes: [TimeInterval] = [1, 1, 2, 2, 3]
  private static let generatorSeed: UInt64 = 1173
  private static let generatedDocuments = 2000
  /// Codex fixtures runbad.rc, chain.rc and event.rc: the button, the number its `RUN_ACTION`
  /// writes and the text's font size, which a host writes 0 to refuse a snapshot.
  private static let fixtureButtonID = 3
  private static let fixtureCountID = 60
  private static let fixtureFontSizeID = 88
  private static let fixtureFontSize: Float = 12
  private static let runCount: Float = 3
  private static let refusedRunCount: Float = 7
  private static let retriedRunCount: Float = 5
  private static let fixtureEventType = 5
  private static let fixtureEventMetadata = 7
  private static let fixtureEventData: Float = 8

  private static func textID(of numberID: Int) -> Int { numberID + textIDOffset }

  /// A whole number as the texts format it with two decimals and no padding: "7.0".
  private static func twoDecimals(_ wholeNumber: Float) -> String { "\(Int(wholeNumber)).0" }

  /// The texts of the number ids as the session holds them.
  private static func shownTexts(_ session: NativeSwiftDocumentSession) -> [String] {
    numberIDs.map { session.texts[textID(of: $0)] ?? "" }
  }

  /// A document whose root holds what `numbers` writes, then a text of each number id with two
  /// decimals, a box padded by `1 / divisor`, and a box whose click sends the texts.
  private static func document(
    _ document: Writer, numbers: (Writer) -> Void
  ) {
    document.text(id: actionNameID, actionName)
    for numberID in numberIDs { document.floatConstant(numberID, 0) }
    document.floatConstant(divisorID, 1)
    document.root { root in
      numbers(root)
      root.floatExpression(paddingID, [.literal(1), .variable(divisorID), .divide])
      root.box(componentID: paddedBoxID) { box in
        box.u8(NativeSwiftWireOpcode.modifierPadding)
        for _ in 0..<4 { box.int(FloatWord.variable(paddingID).wireWord) }
      }
      for numberID in numberIDs {
        root.textFromFloat(
          textID(of: numberID), .variable(numberID), digits: textDigits(before: 255, after: 2))
      }
      root.clickableBox { actions in
        for numberID in numberIDs {
          actions.sendText(textID(of: numberID), asActionNamed: actionNameID)
        }
      }
    }
  }

  /// The texts one click sends, in number-id order.
  private static func copiedTexts(
    _ session: NativeSwiftDocumentSession, timeSeconds: TimeInterval = 0
  ) throws -> [String] {
    try sentTexts(session, timeSeconds: timeSeconds)
  }

  /// The texts one click on `componentID` sends, in wire order.
  private static func sentTexts(
    _ session: NativeSwiftDocumentSession, componentID: Int = ResolutionTestDocument.clickBoxID,
    timeSeconds: TimeInterval = 0
  ) throws -> [String] {
    let events = try session.click(componentID: componentID, timeSeconds: timeSeconds)
    return (events ?? []).map { event in
      guard case .namedAction(_, .text(let text)) = event else { return "\(event)" }
      return text
    }
  }
}

/// A random block over five number ids: fractions, float and integer expressions (equal writes,
/// self reads), themes, boxes, canvases with operations and legacy components, nested.
private struct GeneratedDocument {
  var random: SeededGenerator
  private static let fractions: [Float] = [1.75, -0.25, 2, -0, 0.5]
  private static let themes = [
    NativeSwiftTheme.unspecified, NativeSwiftTheme.light, NativeSwiftTheme.dark,
  ]
  private static let maximumDepth = 3
  private static let maximumBlockItems = 5
  private static let numberIDCount = 5
  private static let firstComponentID = 300
  private static let firstNumberID = NativeSwiftActionCopiedTextTests.firstNumberID
  private static let textIDOffset = NativeSwiftActionCopiedTextTests.textIDOffset
  private static let listID = NativeSwiftActionCopiedTextTests.listID
  private static let functionID = 204
  private static let parameterID = 70

  private var nextComponentID = firstComponentID
  /// The items written, for a failure to name the document.
  private(set) var trace: [String] = []

  init(random: SeededGenerator) { self.random = random }

  /// A list of the number ids, a function over them that nothing calls (the player refuses
  /// `FloatFunctionCall`), then a random block.
  mutating func document(into writer: Writer) {
    writer.idList(Self.listID, Array(Self.firstNumberID..<Self.firstNumberID + Self.numberIDCount))
    let (outputID, readID) = (numberID(), numberID())
    trace.append("function{f\(outputID)=p+\(readID)}")
    writer.floatFunction(Self.functionID, argumentID: Self.parameterID) { body in
      body.floatExpression(outputID, [.variable(Self.parameterID), .variable(readID), .add])
    }
    block(into: writer, depth: 0)
  }

  mutating func block(into writer: Writer, depth: Int) {
    for _ in 0..<Int.random(in: 1..<Self.maximumBlockItems, using: &random) {
      item(into: writer, depth: depth)
    }
  }

  private mutating func item(into writer: Writer, depth: Int) {
    let canNest = depth < Self.maximumDepth
    switch Int.random(in: 0..<(canNest ? 11 : 8), using: &random) {
    case 0:
      let theme = pick(Self.themes)
      trace.append("theme(\(theme))")
      writer.u8(NativeSwiftWireOpcode.theme).int(theme)
    case 1:
      let (outputID, value) = (numberID(), Int.random(in: 0..<3, using: &random))
      trace.append("int\(outputID)=\(value)")
      writer.integerExpression(outputID, [.literal(value)])
    case 2:
      let (outputID, value) = (numberID(), pick(Self.fractions))
      trace.append("f\(outputID)=\(value)")
      writer.floatExpression(outputID, [.literal(value)])
    case 3, 4:
      let (outputID, left, right) = (numberID(), numberID(), numberID())
      trace.append("f\(outputID)=\(left)+\(right)")
      writer.floatExpression(outputID, [.variable(left), .variable(right), .add])
    case 5:
      let (outputID, textID) = (numberID(), numberID() + Self.textIDOffset)
      trace.append("f\(outputID)=length(\(textID))")
      writer.textLength(outputID, of: textID)
    case 6:
      let (outputID, index) = (numberID(), Int.random(in: 0..<2, using: &random))
      trace.append("int\(outputID)=list[\(index)]")
      writer.idLookup(outputID, list: Self.listID, index: Float(index))
    case 7:
      let (outputID, readID) = (numberID(), numberID())
      trace.append("f\(outputID)=clock+\(readID)")
      writer.floatExpression(
        outputID, [.variable(NativeSwiftSystemVariables.animationTime), .variable(readID), .add])
    case 8: nest("box", depth: depth) { writer.box(componentID: $0, $1) }
    case 9:
      nest("canvasOperations", depth: depth) { componentID, body in
        writer.canvas(componentID: componentID) { $0.canvasOperations(body) }
      }
    default: nest("legacy", depth: depth) { writer.legacyComponent(componentID: $0, $1) }
    }
  }

  /// Writes a container through `open` around a nested block.
  private mutating func nest(
    _ name: String, depth: Int, _ open: (Int, (Writer) -> Void) -> Void
  ) {
    trace.append("\(name){")
    let openedID = componentID()
    var nested = self
    open(openedID) { nested.block(into: $0, depth: depth + 1) }
    self = nested
    trace.append("}")
  }

  private mutating func pick<Element>(_ elements: [Element]) -> Element {
    elements[Int.random(in: 0..<elements.count, using: &random)]
  }

  private mutating func numberID() -> Int {
    Self.firstNumberID + Int.random(in: 0..<Self.numberIDCount, using: &random)
  }

  private mutating func componentID() -> Int {
    defer { nextComponentID += 1 }
    return nextComponentID
  }
}

/// What happens to a session between the first snapshot and the tap, in the generated sequences.
private enum CopiedTextEvent: CaseIterable {
  case frame, hostWrite, refusedSnapshot
}

/// SplitMix64: the same documents on every run.
private struct SeededGenerator: RandomNumberGenerator {
  private var state: UInt64

  init(seed: UInt64) { state = seed }

  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var mixed = state
    mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
    mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
    return mixed ^ (mixed >> 31)
  }
}

extension Writer {
  /// A legacy `ComponentStart` of type 1 with no size.
  fileprivate func legacyComponent(componentID: Int, _ body: (Writer) -> Void) {
    container(body) {
      $0.u8(NativeSwiftWireOpcode.componentStart).int(1).int(componentID).int(0).int(0)
    }
  }
}
