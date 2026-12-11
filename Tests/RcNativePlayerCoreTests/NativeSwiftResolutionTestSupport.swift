import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// The documents, operands and observations the single-pass resolution suites share, so a test
/// body shows the rule it checks rather than the wire bytes that set it up.
enum ResolutionTestDocument {
  /// The side, in pixels, of the square document most resolution tests draw into.
  static let side = 100
  /// The side of the documents that lay out a 100-pixel box, so the box fits inside.
  static let largeSide = 400
  /// The root layout's component id.
  static let rootComponentID = 1
  /// A layout's animation id that no `AnimationSpec` declares, so the layout does not animate.
  static let noLayoutAnimation = -1
  /// The box `Writer.clickableBox` writes when a test names no other.
  static let clickBoxID = 3

  /// The bytes of a document: a `side` x `side` header, then what `build` writes.
  static func data(side: Int = side, _ build: (Writer) -> Void) -> Data {
    data(width: side, height: side, build)
  }

  /// The bytes of a document: a `width` x `height` header, then what `build` writes.
  static func data(width: Int, height: Int, _ build: (Writer) -> Void) -> Data {
    let document = Writer()
    document.header(width: width, height: height)
    build(document)
    return document.data
  }

  /// A session over `data(side:_:)`.
  static func session(side: Int = side, _ build: (Writer) -> Void) throws
    -> NativeSwiftDocumentSession
  {
    try NativeSwiftDocumentSession.open(data: data(side: side, build))
  }

  /// A data-only session (no root layout) over the operations `build` writes.
  static func dataOnlySession(_ build: (Writer) -> Void) throws -> NativeSwiftDocumentSession {
    try NativeSwiftDocumentSession.open(data: data(build), toleratingRootlessData: true)
  }

  /// A session over the operations `build` writes, followed by an empty root layout.
  static func sessionWithEmptyRoot(_ build: (Writer) -> Void) throws -> NativeSwiftDocumentSession {
    try session { document in
      build(document)
      document.root { _ in }
    }
  }

  /// A known issue that is the session refusing the document with `reason`, not any other error.
  static func isRefusal(_ issue: Issue, _ reason: String) -> Bool {
    "\(issue)".contains(reason)
  }
}

/// One word of a float expression or float operand: a literal, a value by id, or an operator.
enum FloatWord {
  case literal(Float)
  case variable(Int)
  /// A `NativeSwiftFloatOperator`.
  case operation(Int)

  static let add = FloatWord.operation(NativeSwiftFloatOperator.add)
  static let subtract = FloatWord.operation(NativeSwiftFloatOperator.sub)
  static let multiply = FloatWord.operation(NativeSwiftFloatOperator.mul)
  static let divide = FloatWord.operation(NativeSwiftFloatOperator.div)
  static let maximum = FloatWord.operation(NativeSwiftFloatOperator.max)

  /// The 32-bit word as `Writer.int` writes it: NaN-boxed for a variable or an operator.
  var wireWord: Int {
    switch self {
    case .literal(let number): Writer.literal(number)
    case .variable(let valueID): Writer.nanReference(valueID)
    case .operation(let operation): Writer.floatOperator(operation)
    }
  }
}

/// One token of an `RcIntegerExpression`: a literal, a value by id, or an operator.
enum IntegerWord {
  case literal(Int)
  case variable(Int)
  /// A `NativeSwiftIntegerOperator`.
  case operation(Int)

  static let add = IntegerWord.operation(NativeSwiftIntegerOperator.add)

  var wireWord: Int {
    switch self {
    case .literal(let number), .variable(let number): number
    case .operation(let operation): Writer.integerOperator(operation)
    }
  }

  /// Whether the expression's mask marks this token: bit n is set for a variable or operator.
  var isMarked: Bool {
    switch self {
    case .literal: false
    case .variable, .operation: true
    }
  }
}

/// `TextFromFloat`'s digits word: digits before the point in the high half, after it in the low.
func textDigits(before: Int, after: Int) -> Int {
  let halfWordBits = 16
  return (before << halfWordBits) | after
}

/// Kotlin's `RcTextFromFloat(4, [2], 255, 0, 517)` digits and flags: 50 is written as "50".
enum PlainTextDigits {
  static let digits = textDigits(before: 255, after: 0)
  static let flags = 517
}

/// The value an ARGB colour constant stores: its 32 bits as a signed wire int.
func argbWord(_ color: UInt32) -> Int { Int(Int32(bitPattern: color)) }

extension Writer {
  /// A float expression at `valueID` over RPN `words`.
  func floatExpression(_ valueID: Int, _ words: [FloatWord]) {
    u8(NativeSwiftWireOpcode.animatedFloat).int(valueID).int(words.count)
    for expressionToken in words { int(expressionToken.wireWord) }
  }

  /// An integer expression at `valueID` over RPN `words`, its mask derived from them.
  func integerExpression(_ valueID: Int, _ words: [IntegerWord]) {
    let mask = words.enumerated().reduce(0) { mask, token in
      token.element.isMarked ? mask | (1 << token.offset) : mask
    }
    u8(NativeSwiftWireOpcode.integerExpression).int(valueID).int(mask).int(words.count)
    for expressionToken in words { int(expressionToken.wireWord) }
  }

  func floatConstant(_ valueID: Int, _ number: Float) {
    u8(NativeSwiftWireOpcode.dataFloat).int(valueID).float(number)
  }

  func integerConstant(_ valueID: Int, _ number: Int) {
    u8(NativeSwiftWireOpcode.dataInt).int(valueID).int(number)
  }

  func colorConstant(_ valueID: Int, _ color: UInt32) {
    u8(NativeSwiftWireOpcode.colorConstant).int(valueID).int(argbWord(color))
  }

  /// `TextFromFloat`: `textID` is `number` formatted with `digits` and `flags`.
  func textFromFloat(
    _ textID: Int, _ number: FloatWord, digits: Int = PlainTextDigits.digits,
    flags: Int = PlainTextDigits.flags
  ) {
    u8(NativeSwiftWireOpcode.textFromFloat).int(textID).int(number.wireWord).int(digits).int(flags)
  }

  /// A component value: `valueID` holds the measured width of `componentID`.
  func componentWidth(of componentID: Int, into valueID: Int) {
    u8(NativeSwiftWireOpcode.componentValue).int(NativeSwiftComponentValueType.width)
      .int(componentID).int(valueID)
  }

  /// A component value: `valueID` holds the measured height of `componentID`.
  func componentHeight(of componentID: Int, into valueID: Int) {
    u8(NativeSwiftWireOpcode.componentValue).int(NativeSwiftComponentValueType.height)
      .int(componentID).int(valueID)
  }

  // MARK: Containers: each writes its opening operation, `body`, then `CONTAINER_END`.

  func root(componentID: Int = ResolutionTestDocument.rootComponentID, _ body: (Writer) -> Void) {
    container(body) { $0.u8(NativeSwiftWireOpcode.layoutRoot).int(componentID) }
  }

  func content(componentID: Int, _ body: (Writer) -> Void) {
    container(body) { $0.u8(NativeSwiftWireOpcode.layoutContent).int(componentID) }
  }

  /// A box with no layout animation at the top start.
  func box(componentID: Int, _ body: (Writer) -> Void = { _ in }) {
    container(body) {
      $0.u8(NativeSwiftWireOpcode.layoutBox).int(componentID)
        .int(ResolutionTestDocument.noLayoutAnimation)
        .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top)
    }
  }

  /// A box at the top start whose click runs the actions `actions` writes.
  func clickableBox(
    componentID: Int = ResolutionTestDocument.clickBoxID, _ actions: (Writer) -> Void
  ) {
    box(componentID: componentID) { box in
      box.container(actions) { $0.u8(NativeSwiftWireOpcode.modifierClick) }
    }
  }

  /// A row with no layout animation at the top start, no spacing between its children.
  func row(componentID: Int, _ body: (Writer) -> Void) {
    let spacing: Float = 0
    container(body) {
      $0.u8(NativeSwiftWireOpcode.layoutRow).int(componentID)
        .int(ResolutionTestDocument.noLayoutAnimation)
        .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top).float(spacing)
    }
  }

  /// A state layout at the top start showing the child that `[indexID]` names.
  func stateLayout(componentID: Int, indexID: Int, _ body: (Writer) -> Void) {
    container(body) {
      $0.u8(NativeSwiftWireOpcode.layoutState).int(componentID)
        .int(ResolutionTestDocument.noLayoutAnimation)
        .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top).int(indexID)
    }
  }

  /// A canvas with no layout animation.
  func canvas(componentID: Int, _ body: (Writer) -> Void) {
    container(body) {
      $0.u8(NativeSwiftWireOpcode.layoutCanvas).int(componentID)
        .int(ResolutionTestDocument.noLayoutAnimation)
    }
  }

  /// A `CanvasOperations` block.
  func canvasOperations(_ body: (Writer) -> Void) {
    container(body) { $0.u8(NativeSwiftWireOpcode.canvasOperations) }
  }

  /// A conditional: `body` is laid out when `left` compares to `right` as `type` says.
  func conditional(
    _ type: Int, _ left: FloatWord, _ right: FloatWord, _ body: (Writer) -> Void
  ) {
    container(body) {
      $0.u8(NativeSwiftWireOpcode.conditionalOperations).u8(type).int(left.wireWord)
        .int(right.wireWord)
    }
  }

  /// An ascending loop over `indexID` from `from` while below `until`, stepping by `step`.
  func loop(
    indexID: Int, from: Float, step: Float = 1, until: Float, _ body: (Writer) -> Void
  ) {
    loop(indexID: indexID, from: .literal(from), step: .literal(step), until: .literal(until), body)
  }

  /// A loop whose bounds and step are float words, so they can name values.
  func loop(
    indexID: Int, from: FloatWord, step: FloatWord, until: FloatWord,
    _ body: (Writer) -> Void
  ) {
    container(body) {
      $0.u8(NativeSwiftWireOpcode.loopStart).int(indexID).int(from.wireWord).int(step.wireWord)
        .int(until.wireWord)
    }
  }

  /// A `RUN_ACTION` block: its actions run on every paint.
  func runAction(_ actions: (Writer) -> Void) {
    container(actions) { $0.u8(NativeSwiftWireOpcode.runAction) }
  }

  func closeContainer() { u8(NativeSwiftWireOpcode.containerEnd) }

  /// Writes `opening`, then `body`, then the `CONTAINER_END` that closes them.
  func container(_ body: (Writer) -> Void, opening: (Writer) -> Void) {
    opening(self)
    body(self)
    closeContainer()
  }

  // MARK: Modifiers

  /// A width modifier of `size`, in `type` units (`NativeSwiftDimensionType`).
  func width(_ size: FloatWord, type: Int = NativeSwiftDimensionType.exact) {
    u8(NativeSwiftWireOpcode.modifierWidth).int(type).int(size.wireWord)
  }

  /// A height modifier of `size`, in `type` units (`NativeSwiftDimensionType`).
  func height(_ size: FloatWord, type: Int = NativeSwiftDimensionType.exact) {
    u8(NativeSwiftWireOpcode.modifierHeight).int(type).int(size.wireWord)
  }

  /// A padding modifier: AndroidX `PaddingModifierOperation`, left, top, right, bottom.
  func padding(
    left: FloatWord = .literal(0), top: FloatWord = .literal(0),
    right: FloatWord = .literal(0), bottom: FloatWord = .literal(0)
  ) {
    u8(NativeSwiftWireOpcode.modifierPadding).int(left.wireWord).int(top.wireWord)
      .int(right.wireWord).int(bottom.wireWord)
  }

  /// A background's or border's flags, color id and two reserved words: all 0 for a literal color.
  private static let literalColorHeader = [0, 0, 0, 0]

  /// A red rectangular background: AndroidX `BackgroundModifierOperation` with a literal color.
  func redBackground() {
    u8(NativeSwiftWireOpcode.modifierBackground)
    for headerWord in Self.literalColorHeader { int(headerWord) }
    float(1).float(0).float(0).float(1).int(NativeSwiftShapeType.rectangle)
  }

  /// A red border `width` wide in `shape` (`NativeSwiftShapeType`) with `corner`, which only
  /// a rounded rectangle reads: AndroidX `BorderModifierOperation`.
  func redBorder(
    width: Float, shape: Int = NativeSwiftShapeType.rectangle, corner: FloatWord = .literal(0)
  ) {
    u8(NativeSwiftWireOpcode.modifierBorder)
    for headerWord in Self.literalColorHeader { int(headerWord) }
    float(width).int(corner.wireWord)
    float(1).float(0).float(0).float(1).int(shape)
  }

  /// A clip to the component's own bounds: AndroidX `ClipRectModifierOperation`.
  func clip() { u8(NativeSwiftWireOpcode.modifierClipRect) }

  /// A clip with `radius` on every corner: AndroidX `RoundedClipRectModifierOperation`.
  func roundedClip(radius: Float) {
    u8(NativeSwiftWireOpcode.modifierRoundedClipRect).float(radius).float(radius).float(radius)
      .float(radius)
  }

  // MARK: Actions

  func setInteger(_ valueID: Int, to number: Int) {
    u8(NativeSwiftWireOpcode.valueIntegerChangeAction).int(valueID).int(number)
  }

  func setFloat(_ valueID: Int, to number: Float) {
    u8(NativeSwiftWireOpcode.valueFloatChangeAction).int(valueID).float(number)
  }

  /// Writes the float expression at `expressionID`, evaluated now, to `valueID`.
  func setFloat(_ valueID: Int, toExpression expressionID: Int) {
    u8(NativeSwiftWireOpcode.valueFloatExpressionChangeAction).int(valueID).int(expressionID)
  }

  /// Writes the integer expression at `expressionID`, evaluated now, to `valueID`.
  func setInteger(_ valueID: Int, toExpression expressionID: Int) {
    u8(NativeSwiftWireOpcode.valueIntegerExpressionChangeAction).long(valueID).long(expressionID)
  }

  /// `ValueStringChangeAction`: writes the text at `textID` to `targetID`.
  func setText(into targetID: Int, fromTextAt textID: Int) {
    u8(NativeSwiftWireOpcode.valueStringChangeAction).int(targetID).int(textID)
  }

  /// A host named action called by the text at `nameTextID`, sending the text at `textID`.
  func sendText(_ textID: Int, asActionNamed nameTextID: Int) {
    u8(NativeSwiftWireOpcode.hostNamedAction).int(nameTextID)
      .int(NativeSwiftHostActionValueType.string).int(textID)
  }

  // MARK: Draws

  /// A `DrawTextRun` of the whole text at `textID`, at the origin.
  func drawText(_ textID: Int) {
    let toTheEnd = -1
    u8(NativeSwiftWireOpcode.drawText).int(textID).int(0).int(toTheEnd).int(0).int(0)
      .float(0).float(0).u8(0)
  }

  /// A rect from the origin whose width is `[valueID]`, so a snapshot shows what the frame
  /// resolved there (`NativeSwiftDocumentSnapshot.drawnWidths`).
  func drawRect(widthFrom valueID: Int) {
    drawRect(left: .literal(0), top: .literal(0), right: .variable(valueID))
  }

  /// A rect whose left edge is `[valueID]` (`NativeSwiftDocumentSnapshot.drawnLeftEdges`).
  func drawRect(leftFrom valueID: Int) {
    let anyRightEdge: Float = 10
    drawRect(left: .variable(valueID), top: .literal(0), right: .literal(anyRightEdge))
  }

  /// A rect of the given edges; its height is never read.
  func drawRect(left: FloatWord, top: FloatWord, right: FloatWord) {
    let anyHeight: Float = 10
    drawRect(left: left, top: top, right: right, bottom: .literal(anyHeight))
  }

  /// A rect of the given edges.
  func drawRect(left: FloatWord, top: FloatWord, right: FloatWord, bottom: FloatWord) {
    u8(NativeSwiftWireOpcode.drawRect).int(left.wireWord).int(top.wireWord).int(right.wireWord)
      .int(bottom.wireWord)
  }

  // MARK: Texts, maps and colours

  /// `TextMerge`: `outputID` is `firstID` followed by `secondID`.
  func textMerge(into outputID: Int, _ firstID: Int, _ secondID: Int) {
    u8(NativeSwiftWireOpcode.textMerge).int(outputID).int(firstID).int(secondID)
  }

  /// A data map of one float entry, `key` to `[valueID]`.
  func floatMap(into mapID: Int, key: String, valueID: Int) {
    let keyBytes = Array(key.utf8)
    let entryCount = 1
    u8(NativeSwiftWireOpcode.idMap).int(mapID).int(entryCount).int(keyBytes.count)
      .raw(Data(keyBytes)).u8(NativeSwiftDataMapType.float).int(valueID)
  }

  /// `DataMapLookup`: the map's entry under the text at `keyTextID`.
  func dataMapLookup(into outputID: Int, map mapID: Int, keyTextID: Int) {
    u8(NativeSwiftWireOpcode.dataMapLookup).int(outputID).int(mapID).int(keyTextID)
  }

  /// `ColorExpression` `idIDInterpolate`: the colours at two ids blended `at` a fraction.
  func colorInterpolation(into outputID: Int, from: Int, to: Int, at fraction: Float) {
    u8(NativeSwiftWireOpcode.colorExpressions).int(outputID)
      .int(NativeSwiftColorExpressionMode.idIDInterpolate).int(from).int(to).float(fraction)
  }

  /// A static float list of `entries`.
  func floatList(_ listID: Int, _ entries: [FloatWord]) {
    u8(NativeSwiftWireOpcode.floatList).int(listID).int(entries.count)
    for entry in entries { int(entry.wireWord) }
  }
}

extension NativeSwiftDocumentSnapshot {
  /// Every draw command, depth first.
  var allDrawCommands: [NativeSwiftDrawCommandSnapshot] {
    func commands(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftDrawCommandSnapshot] {
      node.commands + node.children.flatMap(commands)
    }
    return commands(root)
  }

  /// The texts drawn, in draw order.
  var drawnTexts: [String?] {
    allDrawCommands.filter { $0.kind == NativeSwiftDrawKind.text }.map(\.text)
  }

  /// The right edges of the rects drawn, in draw order: their widths, as each starts at x 0.
  var drawnWidths: [Float] {
    let rightEdge = 2
    return allDrawCommands.filter { $0.kind == NativeSwiftDrawKind.rect }.map {
      $0.values[rightEdge]
    }
  }

  /// The left edges of the rects drawn, in draw order.
  var drawnLeftEdges: [Float] {
    allDrawCommands.filter { $0.kind == NativeSwiftDrawKind.rect }.map { $0.values[0] }
  }
}
