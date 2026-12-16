import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// An action's copied text against the session's own frame (`document.resolutionSteps`), as
/// `RcActionReplayFrameTest` checks the Kotlin player's.
@Suite struct NativeSwiftActionReplayFrameTests {
  @Test func aTapCopiesTheTextTheFrameJustPaintedForGeneratedDocuments() throws {
    var random = SeededGenerator(seed: Self.generatorSeed)
    for index in 0..<Self.generatedDocuments {
      var generated = GeneratedDocument(random: random)
      let session = try ResolutionTestDocument.session { document in
        Self.document(document) { generated.document(into: $0) }
      }
      random = generated.random

      // The clock moves for the frames after settling, as a document that reads it asks.
      let frameTimes = (0..<Self.framesToSettle).map { _ in 0 } + Self.clockFrameTimes
      for timeSeconds in frameTimes { _ = try session.snapshot(timeSeconds: timeSeconds) }
      let painted = Self.numberIDs.map { session.texts[Self.textID(of: $0)] ?? "" }
      let copied = try Self.copiedTexts(session, timeSeconds: frameTimes.last ?? 0)

      #expect(copied == painted, "document \(index): \(generated.trace.joined(separator: " "))")
    }
  }

  /// Codex r7 equal-frac.rc: an integer 1 over 1.75 changes neither view, so `y = x * 4` is 7.
  @Test func anEqualIntegerWriteKeepsTheFractionTheFrameKept() throws {
    let (xID, yID) = (Self.firstNumberID, Self.firstNumberID + 1)
    let (fraction, multiplier): (Float, Float) = (1.75, 4)
    let session = try ResolutionTestDocument.session { document in
      Self.document(document) { block in
        block.floatConstant(xID, fraction)
        block.integerExpression(xID, [.literal(Int(fraction))])
        block.floatExpression(yID, [.variable(xID), .literal(multiplier), .multiply])
      }
    }
    _ = try session.snapshot(timeSeconds: 0)
    let painted = session.texts[Self.textID(of: yID)]

    let copied = try Self.copiedTexts(session)

    #expect(painted == Self.twoDecimals(fraction * multiplier))
    #expect(copied[1] == painted)
  }

  /// Codex r7 theme-live-wrappedlegacy.rc: an empty legacy component inside a box's
  /// `CanvasOperations`, then `x = count + 1`. The frame runs `x` every frame, so a tap after the
  /// host writes `count` sends what the next frame paints.
  @Test func anExpressionAfterALegacyComponentInCanvasOperationsReadsTheHostsWrite() throws {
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

    let copied = try Self.copiedTexts(session)

    #expect(copied[1] == Self.twoDecimals(writtenCount + 1))
  }

  /// `RcActionReplayFrameTest.aTapKeepsAValueTheFrameComputedBeforeItsInputWasWritten`.
  @Test func aTapKeepsAValueTheFrameComputedBeforeItsInputWasWritten() throws {
    let (countID, readerID, writtenID) = (
      Self.firstNumberID, Self.firstNumberID + 1, Self.firstNumberID + 2
    )
    let session = try ResolutionTestDocument.session { document in
      Self.document(document) { block in
        block.floatConstant(countID, 3)
        block.floatExpression(readerID, [.variable(writtenID), .literal(1), .add])
        block.floatExpression(writtenID, [.variable(countID), .literal(1), .add])
      }
    }
    _ = try session.snapshot(timeSeconds: 0)
    let painted = session.texts[Self.textID(of: readerID)]

    let copied = try Self.copiedTexts(session)

    #expect(copied[1] == painted)
  }

  /// `RcActionReplayFrameTest.aTapKeepsATextTheFrameFormattedBeforeItsNumberWasWritten`.
  @Test func aTapKeepsATextTheFrameFormattedBeforeItsNumberWasWritten() throws {
    let (countID, writtenID) = (Self.firstNumberID, Self.firstNumberID + 1)
    let session = try ResolutionTestDocument.session { document in
      Self.document(
        document,
        afterTexts: { $0.floatExpression(writtenID, [.variable(countID), .literal(1), .add]) }
      ) { $0.floatConstant(countID, 3) }
    }
    _ = try session.snapshot(timeSeconds: 0)
    let painted = session.texts[Self.textID(of: writtenID)]

    let copied = try Self.copiedTexts(session)

    #expect(copied[1] == painted)
  }

  /// `RcActionReplayFrameTest.aTapCopiesWhatACanvasTheClockGateSkippedLastDrew`: a canvas that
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

  /// `RcActionReplayFrameTest.aLookupThatWritesANumberAfterItsReaderKeepsTheReadersValue`.
  @Test func aLookupThatWritesANumberAfterItsReaderKeepsTheReadersValue() throws {
    let (writtenID, readerID) = (Self.firstNumberID, Self.firstNumberID + 1)
    let session = try ResolutionTestDocument.session { document in
      Self.document(document) { block in
        block.idList(Self.listID, [Self.firstNumberID + 4])
        block.floatExpression(readerID, [.variable(writtenID), .literal(1), .add])
        block.idLookup(writtenID, list: Self.listID, index: 0)
      }
    }
    _ = try session.snapshot(timeSeconds: 0)
    let painted = session.texts[Self.textID(of: readerID)]

    let copied = try Self.copiedTexts(session)

    #expect(copied[1] == painted)
  }

  /// `RcActionReplayFrameTest.aTextLengthWrittenOverAnExpressionIsNotComputedAgain`.
  @Test func aTextLengthWrittenOverAnExpressionIsNotComputedAgain() throws {
    let (writtenID, expressionValue) = (Self.firstNumberID, Float(20))
    let session = try ResolutionTestDocument.session { document in
      Self.document(document) { block in
        block.floatExpression(writtenID, [.literal(expressionValue)])
        block.textLength(writtenID, of: Self.actionNameID)
      }
    }
    _ = try session.snapshot(timeSeconds: 0)

    let copied = try Self.copiedTexts(session)

    #expect(copied[0] == Self.twoDecimals(Float(Self.actionName.count)))
  }

  // MARK: - Document

  private static let actionNameID = 1
  private static let actionName = "ha"
  fileprivate static let firstNumberID = 60
  private static let numberIDs = Array(firstNumberID..<firstNumberID + 5)
  fileprivate static let textIDOffset = 100
  private static let boxID = 200
  private static let legacyComponentID = 202
  fileprivate static let listID = 203
  /// Frame times after settling, in seconds: the clock moves while the document stays put.
  private static let clockFrameTimes: [TimeInterval] = [1, 2]
  private static let generatorSeed: UInt64 = 1173
  private static let generatedDocuments = 2000
  /// Enough frames for a chain of forward reads over every number id to settle.
  private static let framesToSettle = numberIDs.count + 1

  private static func textID(of numberID: Int) -> Int { numberID + textIDOffset }

  /// A whole number as the texts format it with two decimals and no padding: "7.0".
  private static func twoDecimals(_ wholeNumber: Float) -> String { "\(Int(wholeNumber)).0" }

  /// A document whose root holds what `numbers` writes, then a text of each number id with two
  /// decimals and a box whose click sends them all.
  private static func document(
    _ document: Writer, afterTexts: (Writer) -> Void = { _ in }, numbers: (Writer) -> Void
  ) {
    document.text(id: actionNameID, actionName)
    for numberID in numberIDs { document.floatConstant(numberID, 0) }
    document.root { root in
      numbers(root)
      for numberID in numberIDs {
        root.textFromFloat(
          textID(of: numberID), .variable(numberID), digits: textDigits(before: 255, after: 2))
      }
      afterTexts(root)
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
    let events = try session.click(
      componentID: ResolutionTestDocument.clickBoxID, timeSeconds: timeSeconds)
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
  private static let firstNumberID = NativeSwiftActionReplayFrameTests.firstNumberID
  private static let textIDOffset = NativeSwiftActionReplayFrameTests.textIDOffset
  private static let listID = NativeSwiftActionReplayFrameTests.listID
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
