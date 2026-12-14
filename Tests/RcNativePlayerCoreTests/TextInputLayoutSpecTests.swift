import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// AndroidX `TextInputLayout` at eea249910d72: `TextInputLayout.java`, `BoxLayout.java` and
/// `CommandParameters.java` under `compose/remote/remote-core/.../core/operations/`.
private enum TextInputSpec {
  /// `Operations.LAYOUT_TEXT_INPUT` (`Operations.java:400`).
  static let opcode = 60
  /// `Operations.LAYOUT_BOX` (`Operations.java:395`).
  static let boxOpcode = 202
  /// `BoxLayout.START` and `BoxLayout.TOP` (`BoxLayout.java:43,46`): the positioning
  /// `TextInputLayout`'s constructor passes to `BoxLayout` (`TextInputLayout.java:191`).
  static let boxStart = 1
  static let boxTop = 4
  /// `TextInputLayout.name()` (`TextInputLayout.java:566-568`) and `BoxLayout.name()` (:202-204).
  static let className = "TextInputLayout"
  static let boxClassName = "BoxLayout"
  /// The refusal the in-scope change gives every variant other than plain single line (PR body).
  static let refusalReason = "Only plain single-line text input is supported"

  /// `P_*` attribute ids (`TextInputLayout.java:143-149`).
  enum AttributeID {
    static let keyboardType = 1
    static let imeAction = 2
    static let inputFlags = 3
    static let maxLength = 4
    static let filter = 5
    static let hintID = 6
    static let contentType = 7
  }

  /// `KEYBOARD_*` (:73-82), `IME_ACTION_*` (:85-92), `FLAG_*` (:96-114), `FILTER_*` (:117-121),
  /// `CONTENT_TYPE_*` (:125-139).
  static let keyboardUnspecified = 0
  static let keyboardText = 1
  static let otherKeyboards = Array(2...9)
  static let imeActionNone = 0
  static let imeActionDefault = 1
  static let otherImeActions = Array(2...7)
  static let flagSingleLine = 1
  static let otherFlags = [1 << 1, 1 << 2, 1 << 3, 1 << 4, 1 << 5]
  /// The bit above `FLAG_CAPITALIZE_SENTENCES` (:114), the highest flag AndroidX defines.
  static let bitAboveEveryFlag = 1 << 6
  static let filters = Array(1...4)
  static let contentTypes = Array(1...14)
}

/// One sparse attribute as `CommandParameters.write` puts it: a u8 id, then an int value.
private struct TextInputAttribute: CustomStringConvertible {
  let attributeID: Int
  let attributeValue: Int

  static func keyboard(_ value: Int) -> Self {
    Self(attributeID: TextInputSpec.AttributeID.keyboardType, attributeValue: value)
  }
  static func imeAction(_ value: Int) -> Self {
    Self(attributeID: TextInputSpec.AttributeID.imeAction, attributeValue: value)
  }
  static func flags(_ value: Int) -> Self {
    Self(attributeID: TextInputSpec.AttributeID.inputFlags, attributeValue: value)
  }
  static func maxLength(_ value: Int) -> Self {
    Self(attributeID: TextInputSpec.AttributeID.maxLength, attributeValue: value)
  }
  static func filter(_ value: Int) -> Self {
    Self(attributeID: TextInputSpec.AttributeID.filter, attributeValue: value)
  }
  static func hint(_ value: Int) -> Self {
    Self(attributeID: TextInputSpec.AttributeID.hintID, attributeValue: value)
  }
  static func contentType(_ value: Int) -> Self {
    Self(attributeID: TextInputSpec.AttributeID.contentType, attributeValue: value)
  }
  static let singleLine = flags(TextInputSpec.flagSingleLine)

  var description: String { "(\(attributeID): \(attributeValue))" }
}

/// Which container a fixture opens: the input under test, or the START/TOP box it must match.
private enum InputOrBox { case input, box }

/// Documents with one input (or its START/TOP box twin) under the root.
private enum TextInputDocument {
  static let inputID = 3
  static let childID = 4
  static let textID = 10
  static let textLayoutID = 20
  static let shownText = "hello"
  static let textColor: UInt32 = 0xFF00_0000
  static let textSize: Float = 14
  /// An animation id the input must keep (`TextInputLayout.java:633,191`).
  static let animationID = -1

  /// The input's opening: component, animation and text ids, the u16 attribute count, the
  /// attributes (`TextInputLayout.apply`, :603-622). `count` overrides the written count.
  static func openInput(
    _ writer: Writer, attributes: [TextInputAttribute], count: Int? = nil,
    componentID: Int = inputID, textID: Int = textID
  ) {
    writer.u8(TextInputSpec.opcode).int(componentID).int(animationID).int(textID)
      .u16(count ?? attributes.count)
    for attribute in attributes { writer.u8(attribute.attributeID).int(attribute.attributeValue) }
  }

  /// `BoxLayout.apply` (:224-235) at START/TOP.
  static func openBox(_ writer: Writer, componentID: Int = inputID) {
    writer.u8(TextInputSpec.boxOpcode).int(componentID).int(animationID)
      .int(TextInputSpec.boxStart).int(TextInputSpec.boxTop)
  }

  /// The container `kind` names, then `modifiers`, a content holding `content`, and its end.
  static func container(
    _ writer: Writer, _ kind: InputOrBox, attributes: [TextInputAttribute] = [.singleLine],
    modifiers: (Writer) -> Void = { _ in }, content: (Writer) -> Void
  ) {
    writer.container(
      { body in
        modifiers(body)
        body.content(componentID: -1, content)
      },
      opening: { opening in
        switch kind {
        case .input: openInput(opening, attributes: attributes)
        case .box: openBox(opening)
        }
      })
  }

  /// A document whose root holds the container of `kind` around a text bound to `textID`.
  static func withText(
    _ kind: InputOrBox, attributes: [TextInputAttribute] = [.singleLine],
    modifiers: (Writer) -> Void = { _ in }
  ) -> Data {
    ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) { document in
      document.text(id: textID, shownText)
      document.root { root in
        container(root, kind, attributes: attributes, modifiers: modifiers) { content in
          content.textLayout(
            id: textLayoutID, textID: textID, color: textColor, size: textSize)
        }
      }
    }
  }

  /// A document with only the input's opening bytes (no content, no end) cut to `length`.
  static func truncatedInput(attributes: [TextInputAttribute], cutBy droppedBytes: Int) -> Data {
    let whole = ResolutionTestDocument.data { document in
      document.text(id: textID, shownText)
      document.u8(NativeSwiftWireOpcode.layoutRoot).int(ResolutionTestDocument.rootComponentID)
      openInput(document, attributes: attributes)
    }
    return whole.dropLast(droppedBytes)
  }
}

/// How a document open ended; an error outside the decoder's contract stays `failed`, so no
/// refusal check accepts it.
private enum OpenOutcome {
  case opened(NativeSwiftDocumentSession)
  case refused(NativeSwiftCoreError)
  case failed(any Error)

  init(_ documentBytes: Data) {
    do {
      self = .opened(try NativeSwiftDocumentSession.open(data: documentBytes))
    } catch let error as NativeSwiftCoreError {
      self = .refused(error)
    } catch {
      self = .failed(error)
    }
  }

  var isTextInputRefusal: Bool {
    guard case .refused(let error) = self, case .unsupported(let opcode, _, _) = error else {
      return false
    }
    return opcode == TextInputSpec.opcode && error.description.contains(TextInputSpec.refusalReason)
  }

  var isMalformed: Bool {
    guard case .refused(let error) = self, case .malformed = error else { return false }
    return true
  }
}

extension NativeSwiftNodeSnapshot {
  /// Every stored property as `dump` prints it, by label, except the component kind (the only
  /// field AndroidX lets differ) and text-input-only state an editor would read.
  fileprivate var layoutProperties: [String: String] {
    Dictionary(
      uniqueKeysWithValues: Mirror(reflecting: self).children.compactMap { child in
        guard let label = child.label, label != "componentKind",
          !label.localizedCaseInsensitiveContains("input")
        else { return nil }
        var printed = ""
        dump(child.value, to: &printed)
        return (label, printed)
      })
  }
}

@Suite struct TextInputLayoutSpecTests {
  /// Attribute sets a plain single-line input takes: every allowed keyboard and IME action, the
  /// defaults written explicitly (`PARAMETERS`, :151-159), and either order.
  fileprivate static let plainAttributeSets: [[TextInputAttribute]] = [
    [.singleLine],
    [.keyboard(TextInputSpec.keyboardUnspecified), .singleLine],
    [.keyboard(TextInputSpec.keyboardText), .singleLine],
    [.imeAction(TextInputSpec.imeActionNone), .singleLine],
    [.imeAction(TextInputSpec.imeActionDefault), .singleLine],
    [
      .singleLine, .keyboard(TextInputSpec.keyboardText),
      .imeAction(TextInputSpec.imeActionDefault),
    ],
    [
      .keyboard(0), .imeAction(0), .singleLine, .maxLength(0), .filter(0), .hint(0),
      .contentType(0),
    ],
    // AndroidX reads each FLAG_* bit alone (`isFlagSet`, :228): a bit it defines no flag for is ignored.
    [.flags(TextInputSpec.flagSingleLine | TextInputSpec.bitAboveEveryFlag)],
  ]

  /// Every value outside the plain variant, one attribute each, on top of single line.
  fileprivate static let refusedAttributeSets: [[TextInputAttribute]] =
    TextInputSpec.otherKeyboards.map { [.keyboard($0), .singleLine] }
    + [[.keyboard(-1), .singleLine]]
    + TextInputSpec.otherImeActions.map { [.imeAction($0), .singleLine] }
    + TextInputSpec.otherFlags.map { [.flags(TextInputSpec.flagSingleLine | $0)] }
    + TextInputSpec.otherFlags.map { [.flags($0)] }
    + [[.flags(0)]]
    + [[.maxLength(1), .singleLine], [.maxLength(-1), .singleLine]]
    + TextInputSpec.filters.map { [.filter($0), .singleLine] }
    + [[.hint(TextInputDocument.textID), .singleLine]]
    + TextInputSpec.contentTypes.map { [.contentType($0), .singleLine] }
    + [[]]

  /// `TextInputLayout extends BoxLayout` at START/TOP (:70,191) and overrides no measure or
  /// layout pass, so it decodes to the node a START/TOP box does, under its own class name.
  @Test(arguments: plainAttributeSets)
  fileprivate func aPlainInputDecodesAsAStartTopBox(_ attributes: [TextInputAttribute]) throws {
    let input = try NativeSwiftDocumentSession.open(
      data: TextInputDocument.withText(.input, attributes: attributes)
    ).snapshot()
    let box = try NativeSwiftDocumentSession.open(data: TextInputDocument.withText(.box)).snapshot()

    let inputNode = try #require(input.root.node(withComponentID: TextInputDocument.inputID))
    let boxNode = try #require(box.root.node(withComponentID: TextInputDocument.inputID))
    #expect(inputNode.componentKind == TextInputSpec.className)
    #expect(boxNode.componentKind == TextInputSpec.boxClassName)
    let differing = inputNode.layoutProperties.filter {
      boxNode.layoutProperties[$0.key] != $0.value
    }
    #expect(differing.isEmpty, "differs from the box: \(differing.keys.sorted())")
    #expect(input.drawnTexts == box.drawnTexts, "\(input.drawnTexts) vs \(box.drawnTexts)")
  }

  /// Modifiers on the input (size, padding) measure it as they measure the box
  /// (`BoxLayout.java:137-194`).
  @Test func aPlainInputMeasuresAsTheBoxWithItsModifiers() throws {
    let inputWidth: Float = 120
    let padding: Float = 8
    let widthValueID = 90
    func measuredWidths(_ kind: InputOrBox) throws -> [Float] {
      let documentBytes = ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) {
        document in
        document.text(id: TextInputDocument.textID, TextInputDocument.shownText)
        document.componentWidth(of: TextInputDocument.inputID, into: widthValueID)
        document.root { root in
          TextInputDocument.container(root, kind) { modifiers in
            modifiers.width(.literal(inputWidth))
            modifiers.u8(NativeSwiftWireOpcode.modifierPadding)
              .float(padding).float(padding).float(padding).float(padding)
          } content: { content in
            content.box(componentID: TextInputDocument.childID)
          }
          root.drawRect(widthFrom: widthValueID)
        }
      }
      return try NativeSwiftDocumentSession.open(data: documentBytes).snapshot(timeSeconds: 0)
        .drawnWidths
    }

    let inputWidths = try measuredWidths(.input)

    #expect(inputWidths == [inputWidth], "\(inputWidths)")
    #expect(inputWidths == (try measuredWidths(.box)))
  }

  /// A child's `LayoutComputeOperation` runs under the input as under a box: measure at
  /// `BoxLayout.java:126,150`, position at :191.
  @Test func aChildsLayoutComputeRunsUnderTheInputAsUnderABox() throws {
    typealias Op = NativeSwiftWireOpcode
    let arrayOffsetPastOtherIDs = 42
    let measureBounds = NativeSwiftIDRegion.array + arrayOffsetPastOtherIDs
    let halfWidthID = 50
    let boundsWidthIndex: Float = 2
    let parentWidthIndex: Float = 4
    func computes(_ kind: InputOrBox) throws -> [NativeSwiftLayoutComputeSnapshot] {
      let documentBytes = ResolutionTestDocument.data { document in
        document.text(id: TextInputDocument.textID, TextInputDocument.shownText)
        document.root { root in
          TextInputDocument.container(root, kind) { content in
            content.box(componentID: TextInputDocument.childID) { child in
              child.container({ body in
                body.u8(Op.dynamicFloatList).int(measureBounds).float(6)
                body.floatExpression(
                  halfWidthID,
                  [
                    .variable(measureBounds),
                    .literal(parentWidthIndex),
                    .operation(NativeSwiftFloatOperator.arrayDeref), .literal(2), .divide,
                  ])
                body.u8(Op.updateDynamicFloatList).int(measureBounds).float(boundsWidthIndex)
                  .int(Writer.nanReference(halfWidthID))
              }) {
                $0.u8(Op.layoutCompute).int(NativeSwiftLayoutComputeType.measure)
                  .int(measureBounds).u8(0)
              }
            }
          }
        }
      }
      let root = try NativeSwiftDocumentSession.open(data: documentBytes).snapshot().root
      return try #require(root.node(withComponentID: TextInputDocument.childID)).layoutComputes
    }
    let x: Float = 4
    let y: Float = 5
    let width: Float = 20
    let height: Float = 10
    let parentWidth: Float = 100
    let parentHeight: Float = 80

    let underInput = try computes(.input)
    let underBox = try computes(.box)

    try #require(underInput.count == 1 && underBox.count == 1)
    let inputResult = underInput[0].evaluate(
      x: x, y: y, width: width, height: height, parentWidth: parentWidth,
      parentHeight: parentHeight)
    #expect(inputResult == [x, y, parentWidth / 2, height, parentWidth, parentHeight])
    #expect(
      inputResult
        == underBox[0].evaluate(
          x: x, y: y, width: width, height: height, parentWidth: parentWidth,
          parentHeight: parentHeight))
  }

  /// Anything but plain single line is refused at open (PR scope); AndroidX reads all of these
  /// (`TextInputLayout.read`, :631-691).
  @Test(arguments: refusedAttributeSets)
  fileprivate func aNonPlainInputIsRefused(_ attributes: [TextInputAttribute]) {
    let outcome = OpenOutcome(TextInputDocument.withText(.input, attributes: attributes))

    #expect(outcome.isTextInputRefusal, "\(attributes): \(outcome)")
  }

  /// Each attribute read overwrites its slot (:639-677), so a repeated attribute keeps its last
  /// value.
  @Test func aRepeatedAttributeKeepsItsLastValue() {
    let plainLast: [[TextInputAttribute]] = [
      [.flags(0), .singleLine],
      [
        .keyboard(TextInputSpec.otherKeyboards[0]), .keyboard(TextInputSpec.keyboardText),
        .singleLine,
      ],
      [.singleLine, .filter(TextInputSpec.filters[0]), .filter(0)],
    ]
    let refusedLast: [[TextInputAttribute]] = [
      [.singleLine, .flags(0)],
      [
        .keyboard(TextInputSpec.keyboardText), .keyboard(TextInputSpec.otherKeyboards[0]),
        .singleLine,
      ],
      [.singleLine, .filter(0), .filter(TextInputSpec.filters[0])],
    ]

    for attributes in plainLast {
      let outcome = OpenOutcome(TextInputDocument.withText(.input, attributes: attributes))
      guard case .opened = outcome else {
        Issue.record("\(attributes) refused: \(outcome)")
        continue
      }
    }
    for attributes in refusedLast {
      let outcome = OpenOutcome(TextInputDocument.withText(.input, attributes: attributes))
      #expect(outcome.isTextInputRefusal, "\(attributes): \(outcome)")
    }
  }

  /// An id `PARAMETERS` does not declare has no `Param` (`CommandParameters.java:37,46-51`), so
  /// `read` fails on it (:467-469): the document does not load.
  @Test(arguments: [0, 8, 255])
  func anUnknownAttributeIDIsMalformed(_ unknownID: Int) {
    let attributes = [.singleLine, TextInputAttribute(attributeID: unknownID, attributeValue: 0)]

    let outcome = OpenOutcome(TextInputDocument.withText(.input, attributes: attributes))

    #expect(outcome.isMalformed, "\(outcome)")
  }

  /// The count is an unsigned u16 (`WireBuffer.readShort`, `WireBuffer.java:289-292`): a count
  /// past the attributes present reads past them instead of counting as negative or zero.
  @Test(arguments: [2, 0x8000, 0xFFFF])
  func aCountPastTheAttributesIsMalformed(_ count: Int) {
    let documentBytes = ResolutionTestDocument.data { document in
      document.u8(NativeSwiftWireOpcode.layoutRoot).int(ResolutionTestDocument.rootComponentID)
      TextInputDocument.openInput(document, attributes: [.singleLine], count: count)
    }

    #expect(OpenOutcome(documentBytes).isMalformed)
  }

  /// Cut anywhere inside the operation (ids, count, attribute id, attribute value), the input is
  /// malformed.
  @Test(arguments: [1, 3, 4, 5, 6, 9, 10, 14])
  func aTruncatedInputIsMalformed(_ droppedBytes: Int) {
    let documentBytes = TextInputDocument.truncatedInput(
      attributes: [.keyboard(TextInputSpec.keyboardText), .singleLine], cutBy: droppedBytes)

    #expect(OpenOutcome(documentBytes).isMalformed, "dropped \(droppedBytes) bytes")
  }

  /// The text id is read but not resolved at read (`buffer.readId()`, :634): an input whose
  /// text the document never declares still plays, like its box.
  @Test func aPlainInputOverAnUndeclaredTextStillPlays() throws {
    let undeclaredTextID = 77
    let documentBytes = ResolutionTestDocument.data { document in
      document.root { root in
        root.container({ $0.content(componentID: -1) { _ in } }) {
          TextInputDocument.openInput($0, attributes: [.singleLine], textID: undeclaredTextID)
        }
      }
    }

    let root = try NativeSwiftDocumentSession.open(data: documentBytes).snapshot().root

    #expect(
      root.node(withComponentID: TextInputDocument.inputID)?.componentKind
        == TextInputSpec.className)
  }

  /// An input nested in a box, and a box nested in an input, keep their places in the tree.
  @Test func nestedInputsKeepTheTreeShape() throws {
    let (outerID, outerContentID) = (2, 6)
    let documentBytes = ResolutionTestDocument.data { document in
      document.text(id: TextInputDocument.textID, TextInputDocument.shownText)
      document.root { root in
        root.box(componentID: outerID) { outer in
          outer.content(componentID: outerContentID) { content in
            TextInputDocument.container(content, .input) { inner in
              inner.box(componentID: TextInputDocument.childID)
            }
          }
        }
      }
    }

    let root = try NativeSwiftDocumentSession.open(data: documentBytes).snapshot().root

    let outer = try #require(root.node(withComponentID: outerID))
    let input = try #require(outer.node(withComponentID: TextInputDocument.inputID))
    #expect(input.componentKind == TextInputSpec.className)
    #expect(input.node(withComponentID: TextInputDocument.childID) != nil)
  }

  /// The operation is on the wire once, so the census holds opcode 60 once.
  @Test func theCensusCountsTheInputOnce() throws {
    let session = try NativeSwiftDocumentSession.open(data: TextInputDocument.withText(.input))

    #expect(session.operationCensus.filter { $0 == TextInputSpec.opcode }.count == 1)
  }
}
