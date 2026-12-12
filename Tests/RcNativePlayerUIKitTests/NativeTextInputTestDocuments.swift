import Foundation
import RcNativePlayerTestDocuments

@testable import RcNativePlayerCore

/// Bytes AndroidX `RcScope.EditableText` wrote (remote-creation-core 1.0.0-alpha25; the pinned
/// alpha24 has no TextInputLayout writer), kept raw for the real header and default attributes.
enum AndroidXTextInputDocument {
  static let fileName = "androidx-text-input-two-labels.rc"
  /// The document size; the modern header is version 1.1.0 with profiles 0x201.
  static let width = 160
  static let height = 100
  /// The TextInputLayout inside Column 2: exactly 120×32, text keyboard, IME_ACTION_DEFAULT,
  /// single line.
  static let inputComponentID = 3
  /// The input's CoreText (16 sp, one line, 100 wide) reading string 42.
  static let labelComponentID = 4
  /// A second CoreText after the input, reading string 42 too.
  static let mirrorComponentID = 5
  /// String 42's value.
  static let initialText = "initial"

  static var bytes: Data {
    get throws { try NativeTestFixtures.data(fileName) }
  }
}

/// Text input documents the UIKit editor suite builds: a single-line TextInputLayout whose label
/// and a second "mirror" text both read the edited string, in a 160×100 document.
enum TextInputTestDocument {
  /// The string the field edits.
  static let inputTextID = 20
  static let columnID = 2
  static let inputComponentID = 3
  /// The CoreText inside the input, which the open field covers.
  static let labelComponentID = 4
  /// A text outside the input that reads the same string.
  static let mirrorComponentID = 5
  /// The StateLayout in ``Branches/besideInput`` and ``Branches/aroundInput``.
  static let stateLayoutID = 6
  /// The box ``fixedText(mirror:)`` places after the mirror; no text binds it.
  static let unrelatedBoxID = 6
  static let firstBranchTextID = 7
  static let secondBranchTextID = 8
  static let canvasID = 9
  /// The float ``named(bindsRootWidth:)`` binds the root's measured width to.
  static let rootWidthFloatID = 41
  /// The second input ``twoInputs()`` adds after the mirror, its label and its string.
  static let secondInputComponentID = 11
  static let secondLabelComponentID = 12
  static let secondInputTextID = 24
  static let secondInitialText = "second"
  static let initialText = "initial"
  /// The name ``named(branches:siblingDrawTime:actionComponentID:clickAreaOverInput:inputText:bindsRootWidth:)`` declares
  /// the input's string under.
  static let messageName = "message"
  /// The name of the integer that picks the StateLayout's branch.
  static let branchName = "branch"

  static let documentWidth = 160
  static let documentHeight = 100
  static let inputWidth: Float = 120
  static let inputHeight: Float = 32
  static let labelWidth: Float = 100
  static let labelHeight: Float = 20
  static let labelFontSize: Float = 16
  static let columnSpacing: Float = 8

  /// Where ``named(branches:siblingDrawTime:actionComponentID:clickAreaOverInput:inputText:bindsRootWidth:)`` puts a
  /// StateLayout whose branch the integer ``branchName`` selects.
  enum Branches {
    case none
    /// After the mirror, two texts unrelated to the input; the input stays when the branch
    /// switches.
    case besideInput
    /// Around the input: branch 0 is the input, branch 1 a text, so switching hides the input.
    case aroundInput
  }

  /// The input's string declared as ``messageName``, so a host can write it while it is edited.
  /// The label is 100 wide and as high as its text.
  /// - Parameters:
  ///   - siblingDrawTime: when given, a canvas after the mirror that draws nothing until this
  ///     time; its first drawing forces a fresh UIKit root in the same session.
  ///   - actionComponentID: when given, a clickable box with that id after the mirror.
  ///   - clickAreaOverInput: a document click area covering the input.
  ///   - inputText: the input's string when the document opens.
  ///   - bindsRootWidth: binds the root's measured width to a float, so a layout pass whose sizes
  ///     changed refines the shown frame.
  static func named(
    branches: Branches = .none, siblingDrawTime: Float? = nil, actionComponentID: Int? = nil,
    clickAreaOverInput: Bool = false, inputText: String = initialText, bindsRootWidth: Bool = false
  ) -> Data {
    let stringIDs = (input: inputTextID, firstBranch: 22, secondBranch: 23)
    let branchIndexID = 21
    let wire = NativeTestWire()
    wire.header(width: documentWidth, height: documentHeight)
    wire.string(id: stringIDs.input, inputText)
    wire.named(stringIDs.input, NativeTestWire.NamedType.string, messageName)
    if branches != .none {
      wire.integer(id: branchIndexID, 0)
      wire.named(branchIndexID, NativeTestWire.NamedType.int, branchName)
      wire.string(id: stringIDs.firstBranch, "First branch")
      wire.string(id: stringIDs.secondBranch, "Second branch")
    }
    if clickAreaOverInput {
      wire.clickArea(id: clickAreaID, width: inputWidth, height: inputHeight)
    }
    if bindsRootWidth {
      wire.u8(NativeSwiftWireOpcode.componentValue).int(NativeSwiftComponentValueType.width)
        .int(NativeTestWire.rootComponentID).int(rootWidthFloatID)
    }
    wire.beginRoot()
    wire.beginColumn(id: columnID, spacing: columnSpacing)
    if branches == .aroundInput {
      wire.beginStateLayout(id: stateLayoutID, showingIndexOf: branchIndexID)
    }
    wire.beginSingleLineTextInput(
      id: inputComponentID, editing: inputTextID, width: inputWidth, height: inputHeight)
    wire.singleLineCoreText(
      id: labelComponentID, reading: inputTextID, fontSize: labelFontSize, width: labelWidth)
    wire.end()
    if branches == .aroundInput {
      wire.text(id: secondBranchTextID, reading: stringIDs.secondBranch)
      wire.end()
    }
    wire.text(id: mirrorComponentID, reading: inputTextID)
    if branches == .besideInput {
      wire.beginStateLayout(id: stateLayoutID, showingIndexOf: branchIndexID)
      wire.text(id: firstBranchTextID, reading: stringIDs.firstBranch)
      wire.text(id: secondBranchTextID, reading: stringIDs.secondBranch)
      wire.end()
    }
    if let actionComponentID {
      wire.clickableBox(id: actionComponentID, side: labelHeight, hostActionID: clickHostActionID)
    }
    if let siblingDrawTime {
      wire.canvasDrawingASquare(id: canvasID, side: 10, from: siblingDrawTime)
    }
    wire.end(2)
    return wire.data
  }

  /// The float variable holding the input's text length in ``mirrorSizedByTextLength()``.
  static let textLengthID = 35

  /// The input and its label, then a mirror whose font size is the input text's length, so an
  /// empty text resolves a zero font size, which the core refuses.
  static func mirrorSizedByTextLength() -> Data {
    let wire = NativeTestWire()
    wire.header(width: documentWidth, height: documentHeight)
    wire.string(id: inputTextID, initialText)
    wire.textLength(id: textLengthID, of: inputTextID)
    wire.beginRoot()
    wire.beginColumn(id: columnID, spacing: columnSpacing)
    wire.beginSingleLineTextInput(
      id: inputComponentID, editing: inputTextID, width: inputWidth, height: inputHeight)
    wire.singleLineCoreText(
      id: labelComponentID, reading: inputTextID, fontSize: labelFontSize, width: labelWidth)
    wire.end()
    wire.coreText(id: mirrorComponentID, reading: inputTextID, fontSizeVariable: textLengthID)
    wire.end(2)
    return wire.data
  }

  /// The input, its label and the mirror, then a second input with its own string and label.
  static func twoInputs() -> Data {
    let wire = NativeTestWire()
    wire.header(width: documentWidth, height: documentHeight)
    wire.string(id: inputTextID, initialText)
    wire.string(id: secondInputTextID, secondInitialText)
    wire.beginRoot()
    wire.beginColumn(id: columnID, spacing: columnSpacing)
    wire.beginSingleLineTextInput(
      id: inputComponentID, editing: inputTextID, width: inputWidth, height: inputHeight)
    wire.singleLineCoreText(
      id: labelComponentID, reading: inputTextID, fontSize: labelFontSize, width: labelWidth)
    wire.end()
    wire.text(id: mirrorComponentID, reading: inputTextID)
    wire.beginSingleLineTextInput(
      id: secondInputComponentID, editing: secondInputTextID, width: inputWidth,
      height: inputHeight)
    wire.singleLineCoreText(
      id: secondLabelComponentID, reading: secondInputTextID, fontSize: labelFontSize,
      width: labelWidth)
    wire.end(3)
    return wire.data
  }

  /// The description ``describedInput(mode:)`` gives the input.
  static let inputDescription = "Name"
  /// The string holding ``inputDescription``.
  static let inputDescriptionTextID = 25
  /// The clickable box ``labelInsideClickableBox()`` puts between the input and its label.
  static let clickableBoxID = 13
  /// The click area ``named(branches:siblingDrawTime:actionComponentID:clickAreaOverInput:inputText:bindsRootWidth:)``
  /// places over the input.
  static let clickAreaID = 31
  /// The host action every clickable box in these documents runs.
  static let clickHostActionID = 30

  /// The name a host writes ``inputDescription`` under.
  static let inputDescriptionName = "description"

  /// The input described as ``inputDescription`` (declared as ``inputDescriptionName``) by
  /// semantics merged by `mode` (`NativeSwiftAccessibilityMode`) and enabled unless `isEnabled`
  /// is false; its label inside it and the mirror after it.
  static func describedInput(mode: Int, role: Int? = nil, isEnabled: Bool = true) -> Data {
    let wire = NativeTestWire()
    wire.header(width: documentWidth, height: documentHeight)
    wire.string(id: inputTextID, initialText)
    wire.string(id: inputDescriptionTextID, inputDescription)
    wire.named(inputDescriptionTextID, NativeTestWire.NamedType.string, inputDescriptionName)
    wire.beginRoot()
    wire.beginColumn(id: columnID, spacing: columnSpacing)
    wire.beginSingleLineTextInput(
      id: inputComponentID, editing: inputTextID, width: inputWidth, height: inputHeight)
    wire.semantics(
      describedBy: inputDescriptionTextID, mode: mode, role: role, isEnabled: isEnabled)
    wire.singleLineCoreText(
      id: labelComponentID, reading: inputTextID, fontSize: labelFontSize, width: labelWidth)
    wire.end()
    wire.text(id: mirrorComponentID, reading: inputTextID)
    wire.end(2)
    return wire.data
  }

  /// The input with a click of its own, which a tap or an activation runs instead of opening the
  /// editor; its label inside it and the mirror after it.
  static func inputWithItsOwnClick() -> Data {
    let wire = NativeTestWire()
    wire.header(width: documentWidth, height: documentHeight)
    wire.string(id: inputTextID, initialText)
    wire.beginRoot()
    wire.beginColumn(id: columnID, spacing: columnSpacing)
    wire.beginSingleLineTextInput(
      id: inputComponentID, editing: inputTextID, width: inputWidth, height: inputHeight)
    wire.clickRunning(hostActionID: clickHostActionID)
    wire.singleLineCoreText(
      id: labelComponentID, reading: inputTextID, fontSize: labelFontSize, width: labelWidth)
    wire.end()
    wire.text(id: mirrorComponentID, reading: inputTextID)
    wire.end(2)
    return wire.data
  }

  /// The input whose label sits inside a box with its own click, so the box takes the tap.
  static func labelInsideClickableBox() -> Data {
    let wire = NativeTestWire()
    wire.header(width: documentWidth, height: documentHeight)
    wire.string(id: inputTextID, initialText)
    wire.beginRoot()
    wire.beginColumn(id: columnID, spacing: columnSpacing)
    wire.beginSingleLineTextInput(
      id: inputComponentID, editing: inputTextID, width: inputWidth, height: inputHeight)
    wire.beginClickableBox(id: clickableBoxID, hostActionID: clickHostActionID)
    wire.singleLineCoreText(
      id: labelComponentID, reading: inputTextID, fontSize: labelFontSize, width: labelWidth)
    wire.end(2)
    wire.text(id: mirrorComponentID, reading: inputTextID)
    wire.end(2)
    return wire.data
  }

  /// The input and its label inside a box with its own click, then the mirror.
  static func inputInsideClickableBox() -> Data {
    let wire = NativeTestWire()
    wire.header(width: documentWidth, height: documentHeight)
    wire.string(id: inputTextID, initialText)
    wire.beginRoot()
    wire.beginColumn(id: columnID, spacing: columnSpacing)
    wire.beginClickableBox(id: clickableBoxID, hostActionID: clickHostActionID)
    wire.beginSingleLineTextInput(
      id: inputComponentID, editing: inputTextID, width: inputWidth, height: inputHeight)
    wire.singleLineCoreText(
      id: labelComponentID, reading: inputTextID, fontSize: labelFontSize, width: labelWidth)
    wire.end(2)
    wire.text(id: mirrorComponentID, reading: inputTextID)
    wire.end(2)
    return wire.data
  }

  /// A box stacking a ``labelHeight``-sided box with a click of its own over the start of the
  /// input and its label.
  static func inputUnderATappableBox() -> Data {
    let wire = NativeTestWire()
    wire.header(width: documentWidth, height: documentHeight)
    wire.string(id: inputTextID, initialText)
    wire.beginRoot()
    wire.beginBox(id: stackingBoxID)
    wire.beginSingleLineTextInput(
      id: inputComponentID, editing: inputTextID, width: inputWidth, height: inputHeight)
    wire.singleLineCoreText(
      id: labelComponentID, reading: inputTextID, fontSize: labelFontSize, width: labelWidth)
    wire.end()
    wire.clickableBox(id: clickableBoxID, side: labelHeight, hostActionID: clickHostActionID)
    wire.end(2)
    return wire.data
  }

  /// The clickable box before the input in ``BoxAroundInput/mergingBetweenTwoClickableBoxes``.
  static let firstClickableBoxID = 34
  /// The box ``inputUnderATappableBox()`` stacks its children in.
  private static let stackingBoxID = 33

  /// A static document whose label is exactly 100×20 and one line, followed by the mirror.
  static func fixedText() -> Data {
    let wire = NativeTestWire()
    wire.header(width: documentWidth, height: documentHeight)
    wire.string(id: inputTextID, initialText)
    wire.beginRoot()
    wire.beginColumn(id: columnID, spacing: columnSpacing)
    wire.beginSingleLineTextInput(
      id: inputComponentID, editing: inputTextID, width: inputWidth, height: inputHeight)
    wire.singleLineCoreText(
      id: labelComponentID, reading: inputTextID, fontSize: labelFontSize, width: labelWidth,
      height: labelHeight)
    wire.end()
    wire.text(id: mirrorComponentID, reading: inputTextID)
    wire.end(2)
    return wire.data
  }

  /// The input with no CoreText bound to its string, then the mirror. The string is named
  /// ``messageName``, so a host can write it.
  static func inputWithoutLabel() -> Data {
    let wire = NativeTestWire()
    wire.header(width: documentWidth, height: documentHeight)
    wire.string(id: inputTextID, initialText)
    wire.named(inputTextID, NativeTestWire.NamedType.string, messageName)
    wire.beginRoot()
    wire.beginColumn(id: columnID, spacing: columnSpacing)
    wire.beginSingleLineTextInput(
      id: inputComponentID, editing: inputTextID, width: inputWidth, height: inputHeight)
    wire.end()
    wire.text(id: mirrorComponentID, reading: inputTextID)
    wire.end(2)
    return wire.data
  }

  /// An input whose text is drawn only by the platform editor.
  static func inputWithoutTextPlacement(_ text: String = initialText) -> Data {
    let wire = NativeTestWire()
    wire.header(width: documentWidth, height: documentHeight)
    wire.string(id: inputTextID, text)
    wire.beginRoot()
    wire.beginSingleLineTextInput(
      id: inputComponentID, editing: inputTextID, width: inputWidth, height: inputHeight)
    wire.end(2)
    return wire.data
  }

  static let boxBoundToLabelID = 55
  static let measuredCustomConfig = "test:MeasuredTextInputSibling"

  enum MeasuredCustomSizing {
    case window
    case readsDraft
  }

  /// A narrow label widens a sibling box: a short edit exceeds the coordinate limit only after
  /// UIKit measures the label. A report button can still read the live edit state.
  static func inputWithMeasuredLabelWidth(customSizing: MeasuredCustomSizing? = nil) -> Data {
    let measuredWidthID = 56
    let computedWidthID = 57
    let fontSizeID = 58
    let customComponentID = 59
    let customConfigID = 60
    let measuredCustomWidthID = 61
    let totalWidth: Float = customSizing == nil ? 250 : 310
    let labelWidthFactor: Float = 2
    let boxHeight: Float = 10
    let wire = NativeTestWire()
    wire.header(width: documentWidth, height: documentHeight)
    wire.string(id: inputTextID, initialText)
    wire.u8(NativeSwiftWireOpcode.dataFloat).int(fontSizeID).float(labelFontSize)
    wire.u8(NativeSwiftWireOpcode.componentValue).int(NativeSwiftComponentValueType.width)
      .int(labelComponentID).int(measuredWidthID)
    let multiply = NativeSwiftFloatExpression.operatorWord(NativeSwiftFloatOperator.mul)
    let subtract = NativeSwiftFloatExpression.operatorWord(NativeSwiftFloatOperator.sub)
    var width = [
      totalWidth.bitPattern, UInt32(truncatingIfNeeded: NativeTestWire.reference(measuredWidthID)),
      labelWidthFactor.bitPattern, multiply, subtract,
    ]
    if customSizing != nil {
      wire.named(inputTextID, NativeTestWire.NamedType.string, messageName)
      wire.string(id: customConfigID, measuredCustomConfig)
      wire.u8(NativeSwiftWireOpcode.componentValue).int(NativeSwiftComponentValueType.width)
        .int(customComponentID).int(measuredCustomWidthID)
      let maximum = NativeSwiftFloatExpression.operatorWord(NativeSwiftFloatOperator.max)
      width += [
        UInt32(truncatingIfNeeded: NativeTestWire.reference(measuredCustomWidthID)), subtract,
        Float.zero.bitPattern, maximum,
      ]
    }
    wire.u8(NativeSwiftWireOpcode.animatedFloat).int(computedWidthID).int(width.count)
    for operand in width { wire.int(Int(Int32(bitPattern: operand))) }
    wire.beginRoot()
    wire.beginColumn(id: columnID, spacing: columnSpacing)
    wire.beginSingleLineTextInput(
      id: inputComponentID, editing: inputTextID, width: inputWidth, height: inputHeight)
    wire.coreText(id: labelComponentID, reading: inputTextID, fontSizeVariable: fontSizeID)
    wire.end()
    wire.text(id: mirrorComponentID, reading: inputTextID)
    if let customSizing {
      let propertyCount = customSizing == .readsDraft ? 1 : 0
      wire.u8(NativeSwiftWireOpcode.layoutCustom).int(customComponentID).int(0)
        .int(customConfigID).int(propertyCount)
      if propertyCount == 1 {
        wire.u16(1).u16(NativeSwiftCustomPropertyType.stringProperty).int(inputTextID)
      }
      wire.u8(NativeSwiftWireOpcode.modifierWidth).int(NativeSwiftDimensionType.wrap).float(0)
      wire.u8(NativeSwiftWireOpcode.modifierHeight).int(NativeSwiftDimensionType.exact)
        .float(boxHeight)
      wire.end()
    }
    wire.beginBox(id: boxBoundToLabelID)
    wire.u8(NativeSwiftWireOpcode.modifierWidth).int(NativeSwiftDimensionType.exact)
      .int(NativeTestWire.reference(computedWidthID))
    wire.u8(NativeSwiftWireOpcode.modifierHeight).int(NativeSwiftDimensionType.exact)
      .float(boxHeight)
    wire.end()
    wire.beginBox(id: reportButtonID)
    wire.exactSize(width: labelHeight, height: labelHeight)
    wire.clickReporting(hostActionID: clickHostActionID, metadataTextID: inputTextID)
    wire.end(3)
    return wire.data
  }

  /// The integer ``inputWithAGoneLabel()``'s label reads its visibility from.
  private static let labelVisibilityID = 38

  /// The input around its label, which is GONE, then the mirror. With `siblingDrawTime`, a canvas
  /// after the mirror starts drawing at that time, which remounts the root.
  static func inputWithAGoneLabel(siblingDrawTime: Float? = nil) -> Data {
    let wire = NativeTestWire()
    wire.header(width: documentWidth, height: documentHeight)
    wire.string(id: inputTextID, initialText)
    wire.integer(id: labelVisibilityID, NativeSwiftVisibility.gone)
    wire.beginRoot()
    wire.beginColumn(id: columnID, spacing: columnSpacing)
    wire.beginSingleLineTextInput(
      id: inputComponentID, editing: inputTextID, width: inputWidth, height: inputHeight)
    wire.singleLineCoreText(
      id: labelComponentID, reading: inputTextID, fontSize: labelFontSize, width: labelWidth,
      visibilityID: labelVisibilityID)
    wire.end()
    wire.text(id: mirrorComponentID, reading: inputTextID)
    if let siblingDrawTime {
      wire.canvasDrawingASquare(id: canvasID, side: 10, from: siblingDrawTime)
    }
    wire.end(2)
    return wire.data
  }

  /// The string a RUN_ACTION in ``reportButton()`` copies the input's text into on every frame.
  private static let copiedInputTextID = 36
  /// The button in ``reportButton()``, whose click sends host action ``clickHostActionID`` with
  /// the copied text as its metadata.
  static let reportButtonID = 37

  /// The input and the mirror, a RUN_ACTION copying the input's text every frame, and a 20-point
  /// button that reports the copy to the host.
  static func reportButton() -> Data {
    let wire = NativeTestWire()
    wire.header(width: documentWidth, height: documentHeight)
    wire.string(id: inputTextID, initialText)
    wire.string(id: copiedInputTextID, "")
    wire.beginRoot()
    wire.beginColumn(id: columnID, spacing: columnSpacing)
    wire.copyEachFrame(textID: inputTextID, into: copiedInputTextID)
    wire.beginSingleLineTextInput(
      id: inputComponentID, editing: inputTextID, width: inputWidth, height: inputHeight)
    wire.singleLineCoreText(
      id: labelComponentID, reading: inputTextID, fontSize: labelFontSize, width: labelWidth)
    wire.end()
    wire.text(id: mirrorComponentID, reading: inputTextID)
    wire.beginBox(id: reportButtonID)
    wire.exactSize(width: labelHeight, height: labelHeight)
    wire.clickReporting(hostActionID: clickHostActionID, metadataTextID: copiedInputTextID)
    wire.end(3)
    return wire.data
  }

  /// The box ``inputInBox(_:)`` puts the input in.
  static let mergedBoxID = 16
  static let captionComponentID = 17
  static let captionTextID = 28
  static let caption = "Message"

  /// What ``inputInBox(_:)`` puts in its box beside the input, and how its semantics treat them.
  enum BoxAroundInput {
    /// Semantics merge a ``caption`` text and the input into one element.
    case mergingACaption
    /// Semantics merge the input alone, holding no text, so the merged element has no label.
    case mergingAnEmptyInput
    /// Semantics merge the input, then a box made gone that holds the second input.
    case mergingAGoneInputLast
    /// Semantics merge the second input, then the input, which AndroidX offers a click first.
    case mergingAnotherInputFirst
    /// Semantics merge a ``caption`` and the input into a box with a click of its own.
    case mergingIntoAClickableBox
    /// Semantics merge a box with a click, the input, then ``clickableBoxID`` with a click.
    case mergingBetweenTwoClickableBoxes
    /// Semantics describe the box by the ``caption`` without merging what it holds.
    case describedWithoutMerging
  }

  /// A box holding the input (with its label) as `arrangement` says, then the mirror.
  static func inputInBox(_ arrangement: BoxAroundInput) -> Data {
    let wire = NativeTestWire()
    wire.header(width: documentWidth, height: documentHeight)
    wire.string(id: inputTextID, arrangement == .mergingAnEmptyInput ? "" : initialText)
    wire.string(id: captionTextID, caption)
    wire.string(id: secondInputTextID, secondInitialText)
    wire.integer(id: goneVisibilityID, NativeSwiftVisibility.gone)
    wire.beginRoot()
    wire.beginColumn(id: columnID, spacing: columnSpacing)
    wire.beginBox(id: mergedBoxID)
    if arrangement == .describedWithoutMerging {
      wire.semantics(describedBy: captionTextID, mode: NativeSwiftAccessibilityMode.set)
    } else {
      wire.semantics(describedBy: nil, mode: NativeSwiftAccessibilityMode.merge)
    }
    if arrangement == .mergingIntoAClickableBox {
      wire.clickRunning(hostActionID: clickHostActionID)
    }
    wire.beginColumn(id: mergedColumnID, spacing: 0)
    switch arrangement {
    case .mergingACaption, .describedWithoutMerging, .mergingIntoAClickableBox:
      wire.text(id: captionComponentID, reading: captionTextID)
    case .mergingAnotherInputFirst:
      wire.secondInput()
    case .mergingBetweenTwoClickableBoxes:
      wire.clickableBox(id: firstClickableBoxID, side: labelHeight, hostActionID: clickHostActionID)
    case .mergingAGoneInputLast, .mergingAnEmptyInput:
      break
    }
    wire.beginSingleLineTextInput(
      id: inputComponentID, editing: inputTextID, width: inputWidth, height: inputHeight)
    wire.singleLineCoreText(
      id: labelComponentID, reading: inputTextID, fontSize: labelFontSize, width: labelWidth)
    wire.end()
    if arrangement == .mergingBetweenTwoClickableBoxes {
      wire.clickableBox(id: clickableBoxID, side: labelHeight, hostActionID: clickHostActionID)
    }
    if arrangement == .mergingAGoneInputLast {
      wire.beginBox(id: goneBoxID)
      wire.visibility(readingInteger: goneVisibilityID)
      wire.secondInput()
      wire.end()
    }
    wire.end(2)
    wire.text(id: mirrorComponentID, reading: inputTextID)
    wire.end(2)
    return wire.data
  }

  /// The column inside ``inputInBox(_:)``'s box.
  private static let mergedColumnID = 18
  /// The gone box of ``BoxAroundInput/mergingAGoneInputLast``, and the integer its visibility
  /// reads.
  private static let goneBoxID = 19
  private static let goneVisibilityID = 29

  /// The text ``statusButton()`` shows after the input, and its string.
  static let statusComponentID = 14
  static let statusTextID = 26
  static let initialStatus = "not tapped"
  /// The button whose click writes ``tappedStatus`` (string ``tappedStatusTextID``) into
  /// ``statusTextID``.
  static let statusButtonID = 15
  static let tappedStatusTextID = 27
  static let tappedStatus = "tapped"

  /// The input, then a status text and a 20-point button whose click changes the status: to
  /// ``tappedStatus``, a change a draft of the input does not show, or when `copiesInput` to the
  /// input's text, as a "Send" button reads it.
  static func statusButton(copiesInput: Bool = false) -> Data {
    let wire = NativeTestWire()
    wire.header(width: documentWidth, height: documentHeight)
    wire.string(id: inputTextID, initialText)
    wire.string(id: statusTextID, initialStatus)
    wire.string(id: tappedStatusTextID, tappedStatus)
    wire.beginRoot()
    wire.beginColumn(id: columnID, spacing: columnSpacing)
    wire.beginSingleLineTextInput(
      id: inputComponentID, editing: inputTextID, width: inputWidth, height: inputHeight)
    wire.singleLineCoreText(
      id: labelComponentID, reading: inputTextID, fontSize: labelFontSize, width: labelWidth)
    wire.end()
    wire.text(id: statusComponentID, reading: statusTextID)
    wire.beginBox(id: statusButtonID)
    wire.exactSize(width: labelHeight, height: labelHeight)
    wire.clickWriting(textID: copiesInput ? inputTextID : tappedStatusTextID, into: statusTextID)
    wire.end(3)
    return wire.data
  }
}

// MARK: - Wire operations

/// The AndroidX operations the text input documents are written from, one builder per operation.
extension NativeTestWire {
  /// `TextData`: string `id` holding `value`.
  func string(id: Int, _ value: String) { u8(Op.dataText).int(id).utf8(value) }

  /// `IntegerConstant`: integer `id` holding `value`.
  func integer(id: Int, _ value: Int) { u8(Op.dataInt).int(id).int(value) }

  /// A `ColumnLayout` `id` at the start of both axes with `spacing` between its children; closed
  /// by `end()`.
  func beginColumn(id: Int, spacing: Float) {
    u8(Op.layoutColumn).int(id).int(Self.noAnimationID)
    int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.start).float(spacing)
  }

  /// A `StateLayout` `id` showing the child the integer `indexID` selects; closed by `end()`.
  func beginStateLayout(id: Int, showingIndexOf indexID: Int) {
    u8(Op.layoutState).int(id).int(Self.noAnimationID)
    int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.start).int(indexID)
  }

  /// A `TextInputLayout` `id` editing string `textID`, exactly `width`×`height`, whose one
  /// attribute makes it single-line; closed by `end()`.
  func beginSingleLineTextInput(id: Int, editing textID: Int, width: Float, height: Float) {
    typealias Attribute = NativeSwiftTextInputAttribute
    u8(Op.layoutTextInput).int(id).int(Self.noAnimationID).int(textID)
    u16(1).u8(Attribute.inputFlags.rawValue).int(Attribute.Flag.singleLine)
    exactSize(width: width, height: height)
  }

  /// A `CoreText` `id` showing string `textID` in one line at `fontSize`, `width` wide and, when
  /// given, `height` high; then its container end.
  func singleLineCoreText(
    id: Int, reading textID: Int, fontSize: Float, width: Float, height: Float? = nil,
    visibilityID: Int? = nil
  ) {
    typealias Property = NativeSwiftTextProperty
    let propertyCount = 3
    u8(Op.coreText).int(textID).u16(propertyCount)
    u8(Property.componentID).int(id)
    u8(Property.fontSize).float(fontSize)
    u8(Property.maxLines).int(1)
    exactSize(width: width, height: height)
    if let visibilityID { visibility(readingInteger: visibilityID) }
    end()
  }

  /// The float variable `id` holding the length of string `textID`.
  func textLength(id: Int, of textID: Int) { u8(Op.textLength).int(id).int(textID) }

  /// A `CoreText` `id` showing string `textID` at the font size held by float variable
  /// `fontSizeVariable`; then its container end.
  func coreText(id: Int, reading textID: Int, fontSizeVariable: Int) {
    typealias Property = NativeSwiftTextProperty
    let propertyCount = 2
    u8(Op.coreText).int(textID).u16(propertyCount)
    u8(Property.componentID).int(id)
    u8(Property.fontSize).int(Self.reference(fontSizeVariable))
    end()
  }

  /// A box `id` of exactly `side`×`side` whose click runs host action `hostActionID`.
  func clickableBox(id: Int, side: Float, hostActionID: Int) {
    beginBox(id: id)
    exactSize(width: side, height: side)
    clickRunning(hostActionID: hostActionID)
    end()
  }

  /// A box `id` sized by its content whose click runs host action `hostActionID`; closed by
  /// `end()`.
  func beginClickableBox(id: Int, hostActionID: Int) {
    beginBox(id: id)
    clickRunning(hostActionID: hostActionID)
  }

  /// The second input around its label, reading the second input's string.
  func secondInput() {
    typealias Document = TextInputTestDocument
    beginSingleLineTextInput(
      id: Document.secondInputComponentID, editing: Document.secondInputTextID,
      width: Document.inputWidth, height: Document.inputHeight)
    singleLineCoreText(
      id: Document.secondLabelComponentID, reading: Document.secondInputTextID,
      fontSize: Document.labelFontSize, width: Document.labelWidth)
    end()
  }

  /// A visibility modifier reading integer `id` (`NativeSwiftVisibility`).
  func visibility(readingInteger id: Int) { u8(Op.modifierVisibility).int(id) }

  /// A `BoxLayout` `id` at the start of both axes; closed by `end()`.
  func beginBox(id: Int) {
    u8(Op.layoutBox).int(id).int(Self.noAnimationID)
    int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.start)
  }

  /// `CLICK_AREA` `id` from the document's origin, `width`×`height`, with no description or
  /// metadata.
  func clickArea(id: Int, width: Float, height: Float) {
    let noText = -1
    u8(Op.clickArea).int(id).int(noText).float(0).float(0).float(width).float(height).int(noText)
  }

  /// A click modifier that runs host action `hostActionID`.
  func clickRunning(hostActionID: Int) {
    u8(Op.modifierClick).u8(Op.hostAction).int(hostActionID).u8(Op.containerEnd)
  }

  /// A click modifier that runs host action `hostActionID` with string `metadataTextID`'s value
  /// as its metadata (`HOST_METADATA_ACTION`).
  func clickReporting(hostActionID: Int, metadataTextID: Int) {
    u8(Op.modifierClick).u8(Op.hostMetadataAction).int(hostActionID).int(metadataTextID)
      .u8(Op.containerEnd)
  }

  /// A `RUN_ACTION` writing string `textID`'s value into string `targetID` on every frame.
  func copyEachFrame(textID: Int, into targetID: Int) {
    u8(Op.runAction).u8(Op.valueStringChangeAction).int(targetID).int(textID).u8(Op.containerEnd)
  }

  /// A click modifier that writes string `textID`'s value into string `targetID`
  /// (`VALUE_STRING_CHANGE_ACTION`).
  func clickWriting(textID: Int, into targetID: Int) {
    u8(Op.modifierClick).u8(Op.valueStringChangeAction).int(targetID).int(textID)
      .u8(Op.containerEnd)
  }

  /// `ACCESSIBILITY_SEMANTICS`: non-clickable, no state, described by the DATA_TEXT
  /// `descriptionID` when given, with `role` (unknown when `nil`), merged by `mode`
  /// (`NativeSwiftAccessibilityMode`) and enabled unless `isEnabled` is false.
  func semantics(
    describedBy descriptionID: Int?, mode: Int, role: Int? = nil, isEnabled: Bool = true
  ) {
    let noText = -1
    let notClickable = 0
    u8(Op.accessibilitySemantics).int(descriptionID ?? noText)
      .u8(role ?? NativeSwiftAccessibilityRole.unknown)
      .int(noText).int(noText).u8(mode).u8(isEnabled ? 1 : 0).u8(notClickable)
  }

  /// A `CanvasLayout` `id` that draws a `side`×`side` square for one second from `startTime` on
  /// the animation clock, and nothing before.
  func canvasDrawingASquare(id: Int, side: Float, from startTime: Float) {
    let impulseDuration: Float = 1
    u8(Op.layoutCanvas).int(id).int(Self.noAnimationID)
    u8(Op.impulseStart).float(impulseDuration).float(startTime)
    u8(Op.drawRect).float(0).float(0).float(side).float(side)
    // Closes the impulse and the canvas.
    end(2)
  }

  /// Width and height modifiers of exact sizes; no height modifier when `height` is nil.
  func exactSize(width: Float, height: Float?) {
    u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact).float(width)
    if let height { u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(height) }
  }

  /// A big-endian 16-bit count.
  @discardableResult
  func u16(_ value: Int) -> Self { u8(value >> 8).u8(value) }
}
