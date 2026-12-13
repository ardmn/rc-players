#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Carbon.HIToolbox
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// A column with a plain single-line `TextInputLayout`, the CoreText inside it, a mirror text
  /// reading the same DATA_TEXT, and a fixed sibling box, as AndroidX `EditableText` writes it.
  enum EditableTextDocument {
    static let initialText = "initial"
    static let fieldID = 3
    static let fieldLabelID = 4
    static let mirrorLabelID = 5
    static let siblingBoxID = 90
    static let secondFieldInitialText = "second"
    static let secondFieldLabelID = 31
    static let fieldCaptionLabelID = 40
    static let fieldDescription = "Name"
    static let fieldLabelDescription = "Email"
    static let overlayBoxID = 50
    static let fieldPaddingButtonID = 52
    static let otherFieldBranchID = 53
    static let copyLabelID = 60
    static let outerFieldID = 70
    static let outerText = "outer"

    enum BoundGeometry {
      case labelWidth, chain, cycle
    }

    enum FieldPaddingAction {
      case hideLabel, switchBranch
    }

    /// The optional parts of the document.
    struct Options {
      /// The first input's DATA_TEXT when the document opens.
      var fieldText = initialText
      /// Seed the input with `TextFromFloat(1)` instead of `fieldText`.
      var hasComputedSeed = false
      var readsMeasuredRootWidth = false
      var ancestorVisibilityFollowsWidth = false
      /// Widths that depend on the geometry measured by AppKit.
      var boundGeometry: BoundGeometry?
      /// A haptic the frame emits while resolving.
      var frameHaptic: Int?
      /// Labels with an exact height, so an edit cannot change any enclosing geometry.
      var labelsHaveFixedSize = false
      /// Whether the CoreText bound to the first input's text is GONE while the input shows.
      var fieldLabelIsGone = false
      /// The action of a button in the first input's padding.
      var fieldPaddingAction: FieldPaddingAction?
      /// Whether the padding button can be pressed through accessibility.
      var paddingButtonIsAccessible = false
      /// Whether widening the window switches the StateLayout away from the first input.
      var resizeSwitchesFieldBranch = false
      /// The host action a click on the mirror sends; `nil` leaves the mirror unclickable.
      var mirrorClickAction: Int?
      /// A sibling StateLayout that switches branch at the text length threshold.
      var hasStateLayoutOnTextLength = false
      var textLengthBranchThreshold = 1
      /// A second input, below the first, editing its own DATA_TEXT.
      var hasSecondField = false
      /// The host action a click on the first input itself sends; `nil` leaves it unclickable.
      var fieldClickAction: Int?
      /// Whether the first input holds a CoreText bound to its text; without one the editor fills it.
      var fieldHasLabel = true
      /// A second CoreText inside the first input, reading a caption of its own.
      var hasFieldCaption = false
      /// The first input's semantics merge mode (`NativeSwiftAccessibilityMode`), described as
      /// `fieldDescription`; `nil` writes no semantics.
      var fieldSemanticsMode: Int?
      /// The column's semantics merge mode, described as `fieldDescription`; `nil` writes none.
      var columnSemanticsMode: Int?
      /// The host action of a box drawn over the first input's top leading corner; `nil` draws none.
      var overlayClickAction: Int?
      /// The host action a click on the column of inputs sends; `nil` leaves it unclickable.
      var columnClickAction: Int?
      /// A RUN_ACTION copying the edited text, every frame, into a text a fixed label shows, and a
      /// binding of the root's measured width, so a layout change re-resolves the frame.
      var copiesTextEachFrameAndBindsGeometry = false
      /// Whether the mirror's click action carries the copied text as its metadata.
      var mirrorClickReportsCopy = false
      /// Whether the first input's semantics say it is disabled.
      var fieldIsDisabled = false
      /// The first input's semantic role (`NativeSwiftAccessibilityRole`); `nil` writes unknown.
      var fieldSemanticsRole: Int?
      /// Whether the first input's semantics carry `fieldDescription`; without it a merging node
      /// takes its label from its content.
      var fieldSemanticsAreDescribed = true
      /// Whether the CoreText bound to the first input's text carries semantics described as
      /// `fieldLabelDescription`.
      var fieldLabelIsDescribed = false
      /// Whether the first input sits inside a larger, label-less input that edits its own text.
      var nestsFieldInOuterInput = false
      /// The host action of a document click area; `nil` writes none.
      var documentClickAreaAction: Int?
      /// Whether the click area tracks the field's text length and sends its text as metadata.
      var clickAreaReportsFieldText = false
    }

    private static let textID = 20
    static let secondFieldID = 30
    private static let secondFieldTextID = 32
    static let fieldCaptionText = "caption"
    private static let fieldCaptionTextID = 41
    private static let copyTextID = 61
    private static let rootWidthID = 62
    private static let fieldLabelWidthID = 64
    private static let siblingWidthID = 65
    private static let measuredSiblingWidthID = 66
    private static let trailingBoxWidthID = 67
    private static let geometryTextLengthID = 68
    private static let trailingBoxID = 92
    private static let fieldLabelVisibilityID = 63
    private static let columnVisibilityID = 73
    private static let fieldBranchID = 69
    private static let outerTextID = 71
    /// How far the outer input reaches past the inner one, so a click can land beside it.
    private static let outerInputMargin: Float = 16
    private static let outerFieldSize = (
      width: fieldWidth + outerInputMargin, height: fieldHeight + outerInputMargin
    )
    private static let fieldDescriptionTextID = 42
    private static let fieldLabelDescriptionTextID = 43
    private static let overlayStackID = 51
    /// Smaller than the label, so the overlay covers only part of the editor's field.
    private static let overlaySize: Float = 10
    /// The StateLayout labels read these on either side of the text length threshold.
    private static let shortStateText = "Short"
    private static let longStateText = "Long"
    private static let textLengthID = 110
    private static let shortStateTextID = 111
    private static let longStateTextID = 112
    private static let textLengthBranchID = 113
    private static let documentVersion = 7
    private static let documentSize = (width: 160, height: 160)
    static let invisibleAncestorWidth = 180
    /// Any exact field size that holds the label below with room around it.
    private static let fieldWidth: Float = 120
    private static let fieldHeight: Float = 32
    /// Wide and tall enough for one 16-point line of `initialText` and the edits.
    private static let labelWidth: Float = 100
    private static let labelHeight: Float = 20
    private static let labelFontSize: Float = 16
    private static let columnSpacing: Float = 8
    private static let columnID = 2
    private static let mirrorClickBoxID = 9
    private static let fieldStateLayoutID = 6
    static let shortTextBranchID = 7
    static let longTextBranchID = 8
    private static let textStateLayoutID = 54
    private static let siblingBoxSize: Float = 10

    static func data(_ options: Options = Options()) -> Data {
      typealias Op = NativeSwiftWireOpcode
      let wire = NativeTestWire()
      let hasFieldBranch =
        options.fieldPaddingAction == .switchBranch || options.resizeSwitchesFieldBranch
      wire.u8(Op.header).int(documentVersion).int(0).int(0)
        .int(documentSize.width).int(documentSize.height).int(0).int(0)
      if options.readsMeasuredRootWidth {
        wire.u8(Op.componentValue).int(NativeSwiftComponentValueType.width)
          .int(NativeTestWire.rootComponentID).int(rootWidthID)
        wire.u8(Op.textFromFloat).int(textID).int(NativeTestWire.reference(rootWidthID)).int(0)
          .int(NativeSwiftTextFormatter.Flag.fullFormat)
      } else if options.hasComputedSeed {
        wire.u8(Op.textFromFloat).int(textID).float(1).int(0)
          .int(NativeSwiftTextFormatter.Flag.fullFormat)
      } else {
        wire.u8(Op.dataText).int(textID).utf8(options.fieldText)
      }
      if let geometry = options.boundGeometry { writeGeometry(geometry, to: wire) }
      if options.fieldLabelIsGone || options.fieldPaddingAction == .hideLabel {
        wire.u8(Op.dataInt).int(fieldLabelVisibilityID)
          .int(
            options.fieldLabelIsGone ? NativeSwiftVisibility.gone : NativeSwiftVisibility.visible)
      }
      if options.ancestorVisibilityFollowsWidth {
        wire.u8(Op.componentValue).int(NativeSwiftComponentValueType.width)
          .int(NativeTestWire.rootComponentID).int(rootWidthID)
        // The normal width selects Visible (1); the wider window selects Invisible (2).
        wire.integerQuotient(
          columnVisibilityID, dividendID: rootWidthID, divisor: invisibleAncestorWidth / 2)
      }
      if options.resizeSwitchesFieldBranch {
        if !options.copiesTextEachFrameAndBindsGeometry {
          wire.u8(Op.componentValue).int(NativeSwiftComponentValueType.width)
            .int(NativeTestWire.rootComponentID).int(rootWidthID)
        }
        let branchSwitchWidth = documentSize.width + 10
        wire.integerQuotient(fieldBranchID, dividendID: rootWidthID, divisor: branchSwitchWidth)
      } else if hasFieldBranch {
        wire.u8(Op.dataInt).int(fieldBranchID).int(0)
      }
      if options.hasSecondField {
        wire.u8(Op.dataText).int(secondFieldTextID).utf8(secondFieldInitialText)
      }
      if options.hasFieldCaption {
        wire.u8(Op.dataText).int(fieldCaptionTextID).utf8(fieldCaptionText)
      }
      if options.fieldSemanticsMode != nil || options.columnSemanticsMode != nil
        || options.fieldIsDisabled || options.documentClickAreaAction != nil
      {
        wire.u8(Op.dataText).int(fieldDescriptionTextID).utf8(fieldDescription)
      }
      if options.nestsFieldInOuterInput {
        wire.u8(Op.dataText).int(outerTextID).utf8(outerText)
      }
      if options.fieldLabelIsDescribed {
        wire.u8(Op.dataText).int(fieldLabelDescriptionTextID).utf8(fieldLabelDescription)
      }
      if let action = options.documentClickAreaAction {
        let noMetadata = -1
        let metadataID = options.clickAreaReportsFieldText ? textID : noMetadata
        wire.u8(Op.clickArea).int(action).int(fieldDescriptionTextID).float(0).float(0)
        if options.clickAreaReportsFieldText {
          wire.int(NativeTestWire.reference(textLengthID))
        } else {
          wire.float(Float(documentSize.width))
        }
        wire.float(Float(documentSize.height)).int(metadataID)
      }
      if options.copiesTextEachFrameAndBindsGeometry {
        wire.u8(Op.dataText).int(copyTextID).utf8("")
        wire.u8(Op.componentValue).int(NativeSwiftComponentValueType.width)
          .int(NativeTestWire.rootComponentID).int(rootWidthID)
      }
      if options.hasStateLayoutOnTextLength {
        wire.u8(Op.dataText).int(shortStateTextID).utf8(shortStateText)
        wire.u8(Op.dataText).int(longStateTextID).utf8(longStateText)
      }
      if options.hasStateLayoutOnTextLength || options.clickAreaReportsFieldText {
        wire.u8(Op.textLength).int(textLengthID).int(textID)
      }
      let textStateIndexID: Int
      if !options.hasStateLayoutOnTextLength || options.textLengthBranchThreshold == 1 {
        textStateIndexID = textLengthID
      } else {
        textStateIndexID = textLengthBranchID
        wire.integerQuotient(
          textStateIndexID, dividendID: textLengthID, divisor: options.textLengthBranchThreshold)
      }
      wire.beginRoot()
      if let haptic = options.frameHaptic { wire.u8(Op.hapticFeedback).int(haptic) }
      wire.u8(Op.layoutColumn).int(columnID).int(NativeTestWire.noAnimationID).int(1).int(1)
        .float(columnSpacing)
      if options.ancestorVisibilityFollowsWidth {
        wire.u8(Op.modifierVisibility).int(columnVisibilityID)
      }
      if let action = options.columnClickAction {
        wire.u8(Op.modifierClick).u8(Op.hostAction).int(action).u8(Op.containerEnd)
      }
      if let mode = options.columnSemanticsMode {
        wire.semantics(describedBy: fieldDescriptionTextID, mode: mode)
      }
      if options.overlayClickAction != nil {
        wire.u8(Op.layoutBox).int(overlayStackID).int(NativeTestWire.noAnimationID).int(1).int(1)
      }
      if options.nestsFieldInOuterInput {
        wire.editableTextInput(id: outerFieldID, textID: outerTextID, size: outerFieldSize)
      }
      if hasFieldBranch {
        wire.beginStateLayout(id: fieldStateLayoutID, indexID: fieldBranchID)
      }
      wire.editableTextInput(
        id: fieldID, textID: textID, size: (width: fieldWidth, height: fieldHeight))
      if let action = options.fieldClickAction {
        wire.u8(Op.modifierClick).u8(Op.hostAction).int(action).u8(Op.containerEnd)
      }
      if options.fieldSemanticsMode != nil || options.fieldIsDisabled
        || options.fieldSemanticsRole != nil
      {
        wire.semantics(
          describedBy: options.fieldSemanticsAreDescribed ? fieldDescriptionTextID : nil,
          mode: options.fieldSemanticsMode ?? NativeSwiftAccessibilityMode.set,
          role: options.fieldSemanticsRole, isEnabled: !options.fieldIsDisabled)
      }
      if options.fieldHasLabel {
        wire.label(
          id: fieldLabelID, textID: textID, fontSize: labelFontSize,
          width: options.boundGeometry == nil ? labelWidth : nil,
          height: options.labelsHaveFixedSize ? labelHeight : nil)
        if options.fieldLabelIsGone || options.fieldPaddingAction == .hideLabel {
          wire.u8(Op.modifierVisibility).int(fieldLabelVisibilityID)
        }
        if options.fieldLabelIsDescribed {
          wire.semantics(
            describedBy: fieldLabelDescriptionTextID, mode: NativeSwiftAccessibilityMode.set)
        }
        wire.end()
      }
      if options.hasFieldCaption {
        wire.label(
          id: fieldCaptionLabelID, textID: fieldCaptionTextID, fontSize: labelFontSize,
          width: labelWidth, height: nil)
        wire.end()
      }
      if let action = options.fieldPaddingAction {
        wire.u8(Op.layoutBox).int(fieldPaddingButtonID).int(NativeTestWire.noAnimationID).int(1)
          .int(1)
          .u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact).float(10)
          .u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(10)
          .u8(Op.modifierOffset).float(labelWidth + 6).float(labelHeight + 1)
        if options.paddingButtonIsAccessible {
          wire.semantics(
            describedBy: nil, mode: NativeSwiftAccessibilityMode.set,
            role: NativeSwiftAccessibilityRole.button)
        }
        wire.u8(Op.modifierClick).u8(Op.valueIntegerChangeAction)
        switch action {
        case .hideLabel: wire.int(fieldLabelVisibilityID).int(NativeSwiftVisibility.gone)
        case .switchBranch: wire.int(fieldBranchID).int(1)
        }
        wire.end(2)
      }
      wire.end()
      if hasFieldBranch {
        wire.box(id: otherFieldBranchID, size: 20)
        wire.end()
      }
      if options.nestsFieldInOuterInput { wire.end() }
      if let action = options.overlayClickAction {
        wire.u8(Op.layoutBox).int(overlayBoxID).int(NativeTestWire.noAnimationID).int(1).int(1)
        wire.u8(Op.modifierClick).u8(Op.hostAction).int(action).u8(Op.containerEnd)
        for opcode in [Op.modifierWidth, Op.modifierHeight] {
          wire.u8(opcode).int(NativeSwiftDimensionType.exact).float(overlaySize)
        }
        wire.end(2)
      }
      if options.hasSecondField {
        wire.editableTextInput(
          id: secondFieldID, textID: secondFieldTextID,
          size: (width: fieldWidth, height: fieldHeight))
        wire.label(
          id: secondFieldLabelID, textID: secondFieldTextID, fontSize: labelFontSize,
          width: labelWidth, height: nil)
        wire.end(2)
      }
      if let action = options.mirrorClickAction {
        wire.u8(Op.layoutBox).int(mirrorClickBoxID).int(NativeTestWire.noAnimationID).int(1).int(1)
        wire.u8(Op.modifierClick)
        if options.mirrorClickReportsCopy {
          wire.u8(Op.hostMetadataAction).int(action).int(copyTextID)
        } else {
          wire.u8(Op.hostAction).int(action)
        }
        wire.u8(Op.containerEnd)
      }
      if options.labelsHaveFixedSize {
        wire.label(
          id: mirrorLabelID, textID: textID, fontSize: labelFontSize, width: labelWidth,
          height: labelHeight)
        wire.end()
      } else {
        wire.text(id: mirrorLabelID, reading: textID)
      }
      if options.mirrorClickAction != nil { wire.end() }
      if options.hasStateLayoutOnTextLength {
        wire.beginStateLayout(id: textStateLayoutID, indexID: textStateIndexID)
        wire.text(id: shortTextBranchID, reading: shortStateTextID)
        wire.text(id: longTextBranchID, reading: longStateTextID)
        wire.end()
      }
      if options.copiesTextEachFrameAndBindsGeometry {
        wire.u8(Op.runAction).u8(Op.valueStringChangeAction).int(copyTextID).int(textID)
          .u8(Op.containerEnd)
        wire.label(
          id: copyLabelID, textID: copyTextID, fontSize: labelFontSize, width: labelWidth,
          height: labelHeight)
        wire.end()
      }
      if let geometry = options.boundGeometry {
        wire.boundBox(siblingBoxID, widthID: siblingWidthID, height: siblingBoxSize)
        if geometry == .chain {
          wire.boundBox(trailingBoxID, widthID: trailingBoxWidthID, height: siblingBoxSize)
        }
      } else {
        wire.box(id: siblingBoxID, size: siblingBoxSize)
      }
      wire.end(2)
      return wire.data
    }

    private static func writeGeometry(_ geometry: BoundGeometry, to wire: NativeTestWire) {
      typealias Op = NativeSwiftWireOpcode
      typealias Math = NativeSwiftFloatOperator
      let reference = NativeTestWire.reference
      let operatorBase = 0x0031_0000
      func math(_ opcode: Int) -> Int { reference(operatorBase + opcode) }
      func literal(_ number: Float) -> Int { Int(Int32(bitPattern: number.bitPattern)) }
      func expression(_ result: Int, _ words: [Int]) {
        wire.u8(Op.animatedFloat).int(result).int(words.count)
        for operand in words { wire.int(operand) }
      }
      if geometry != .cycle {
        wire.u8(Op.componentValue).int(NativeSwiftComponentValueType.width)
          .int(fieldLabelID).int(fieldLabelWidthID)
      }
      if geometry != .labelWidth {
        wire.u8(Op.textLength).int(geometryTextLengthID).int(textID)
        wire.u8(Op.componentValue).int(NativeSwiftComponentValueType.width)
          .int(siblingBoxID).int(measuredSiblingWidthID)
      }
      let label = reference(fieldLabelWidthID)
      let sibling = reference(measuredSiblingWidthID)
      let lengthDelta = [
        reference(geometryTextLengthID), literal(Float(initialText.utf16.count)), math(Math.sub),
      ]
      switch geometry {
      case .labelWidth:
        // A narrower label makes its sibling wider, approaching the coordinate budget.
        let unmeasuredWidth: Float = 250
        expression(
          siblingWidthID,
          [literal(unmeasuredWidth), label, literal(2), math(Math.mul), math(Math.sub)])
      case .chain:
        // B = 110 + delta × A / 10. C = B + delta × 10.
        let initialSiblingWidth: Float = 110
        let widthScale: Float = 10
        expression(
          siblingWidthID,
          [literal(initialSiblingWidth)] + lengthDelta + [
            label, literal(widthScale), math(Math.div), math(Math.mul), math(Math.add),
          ])
        expression(
          trailingBoxWidthID,
          [sibling] + lengthDelta + [literal(widthScale), math(Math.mul), math(Math.add)])
      case .cycle:
        // For delta = 1, width oscillates between the initial 80 and 140.
        let initialWidth: Float = 80
        let alternateWidth: Float = 140
        expression(
          siblingWidthID,
          [literal(initialWidth)] + lengthDelta + [
            literal(alternateWidth), sibling, math(Math.sub), math(Math.mul), math(Math.add),
          ])
      }
    }
  }

  extension NativeTestWire {
    fileprivate func beginStateLayout(id: Int, indexID: Int) {
      u8(Op.layoutState).int(id).int(Self.noAnimationID).int(1).int(1).int(indexID)
    }

    fileprivate func integerQuotient(_ outputID: Int, dividendID: Int, divisor: Int) {
      let divide = NativeSwiftIntegerOperator.offset + NativeSwiftIntegerOperator.div
      // The first (variable) and third (operator) words carry the expression mask.
      u8(Op.integerExpression).int(outputID).int(0b101).int(3).int(dividendID).int(divisor).int(divide)
    }

    fileprivate func boundBox(_ componentID: Int, widthID: Int, height: Float) {
      u8(Op.layoutBox).int(componentID).int(Self.noAnimationID).int(1).int(1)
        .u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact).int(Self.reference(widthID))
        .u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(height)
      end()
    }

    /// Opens a `TextInputLayout` of `size` with AndroidX `EditableText`'s defaults: a text
    /// keyboard, the default IME action and a single line.
    fileprivate func editableTextInput(
      id: Int, textID: Int, size: (width: Float, height: Float)
    ) {
      typealias Attribute = NativeSwiftTextInputAttribute
      let defaults: [(Attribute, Int)] = [
        (.keyboardType, Attribute.Keyboard.text),
        (.imeAction, Attribute.IMEAction.default),
        (.inputFlags, Attribute.Flag.singleLine),
      ]
      u8(Op.layoutTextInput).int(id).int(Self.noAnimationID).int(textID)
        .u16(defaults.count)
      for (attribute, value) in defaults { u8(attribute.rawValue).int(value) }
      u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact).float(size.width)
      u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(size.height)
    }

    /// Writes non-clickable semantics with no state, described by the DATA_TEXT `descriptionID`
    /// when given, with `role` (unknown when `nil`), merged by `mode` and enabled unless
    /// `isEnabled` is false.
    fileprivate func semantics(
      describedBy descriptionID: Int?, mode: Int, role: Int? = nil, isEnabled: Bool = true
    ) {
      let noText = -1
      u8(Op.accessibilitySemantics).int(descriptionID ?? noText)
        .u8(role ?? NativeSwiftAccessibilityRole.unknown)
        .int(noText).int(noText).u8(mode).u8(isEnabled ? 1 : 0).u8(0)
    }

    /// Opens a one-line CoreText `id` reading `textID` with optional exact dimensions.
    fileprivate func label(id: Int, textID: Int, fontSize: Float, width: Float?, height: Float?) {
      let properties: [(Int, (NativeTestWire) -> Void)] = [
        (NativeSwiftTextProperty.componentID, { $0.int(id) }),
        (NativeSwiftTextProperty.fontSize, { $0.float(fontSize) }),
        (NativeSwiftTextProperty.maxLines, { $0.int(1) }),
      ]
      u8(Op.coreText).int(textID).u16(properties.count)
      for (property, write) in properties { write(u8(property)) }
      if let width { u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact).float(width) }
      if let height { u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(height) }
    }
  }

  /// An AppKit document view in an offscreen window, or the active key window, with the clicks and
  /// edits a user makes.
  @MainActor final class AppKitTextInputHost {
    /// Where the host's window is.
    enum Placement {
      /// Borderless, far off screen and never key: no test takes the user's focus.
      case offscreen
      /// Titled, on screen and key in the active app, as a user's window is.
      case activeKeyWindow
    }

    let window: NSWindow
    let document: NSView
    /// The errors the player reported, in order.
    var errors: [String] { events.errors }
    /// The host action ids the document sent, in order, click areas' included.
    var actions: [Int] { events.actions }
    /// The metadata of the host actions that carry one, in order.
    var actionMetadata: [String] { events.actionMetadata }
    var haptics: [Int] { events.haptics }
    private let events: EventLog
    private let placement: Placement
    private let offscreenOrigin = NSPoint(x: -10_000, y: -10_000)

    private final class EventLog {
      var errors: [String] = []
      var actions: [Int] = []
      var actionMetadata: [String] = []
      var haptics: [Int] = []
    }

    init(
      _ data: Data, editable: Bool = true,
      executionLimits: RemoteComposeNativeExecutionLimits = .init(),
      placement: Placement = .offscreen,
      sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
      let events = EventLog()
      self.events = events
      self.placement = placement
      document = try NativeAppKitWindowController.makeView(
        data: data, executionLimits: executionLimits,
        hapticHandler: { events.haptics.append($0) },
        inputs: editable ? .init(editable: true) : nil,
        onEvent: { event in
          switch event {
          case .action(let actionID):
            events.actions.append(actionID)
          case .actionWithMetadata(let actionID, let metadata):
            events.actions.append(actionID)
            events.actionMetadata.append(metadata)
          default: break
          }
        },
        onError: { events.errors.append($0) })
      window = NSWindow(
        contentRect: document.bounds,
        styleMask: placement == .offscreen ? .borderless : .titled, backing: .buffered,
        defer: false)
      window.isReleasedWhenClosed = false
      window.contentView = document
      switch placement {
      case .offscreen:
        // AppKit routes mouse events only to an ordered window. A borderless one far off screen
        // stays there unseen and never activates the test process.
        window.setFrameOrigin(offscreenOrigin)
        window.orderFrontRegardless()
      case .activeKeyWindow:
        try becomeTheActiveKeyWindow(sourceLocation: sourceLocation)
      }
      document.layoutSubtreeIfNeeded()
      // AppKit builds the default key-view loop from view geometry; build it once views have it.
      window.recalculateKeyViewLoop()
    }

    /// How long the user's app may keep activation before the host gives up.
    private static let activationDeadline: TimeInterval = 10
    /// How often the host asks again: macOS may refuse a request while the user is typing.
    private static let activationRetryInterval: TimeInterval = 0.25

    private func becomeTheActiveKeyWindow(sourceLocation: SourceLocation) throws {
      // Left regular on teardown: switching back makes HIToolbox queue a run-loop stop after the
      // host's last drain, which ends the test process before its summary.
      NSApplication.shared.setActivationPolicy(.regular)
      let deadline = Date().addingTimeInterval(Self.activationDeadline)
      while !window.isKeyWindow, Date() < deadline {
        NSApplication.shared.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        dispatchEvents(until: Date().addingTimeInterval(Self.activationRetryInterval))
      }
      Self.runBlocksQueuedOnTheMainRunLoop()
      try #require(
        window.isKeyWindow, "activation refused: another app kept the key window",
        sourceLocation: sourceLocation)
    }

    /// Runs the blocks queued on the main run loop so far. HIToolbox's event wait queues one that
    /// stops the run loop; left queued, it stops the test runner's own loop, which then exits 0.
    private static func runBlocksQueuedOnTheMainRunLoop() {
      final class Sentinel: @unchecked Sendable { var hasRun = false }
      let sentinel = Sentinel()
      let mainRunLoop = CFRunLoopGetMain()
      CFRunLoopPerformBlock(mainRunLoop, CFRunLoopMode.defaultMode.rawValue) {
        sentinel.hasRun = true
      }
      while !sentinel.hasRun {
        _ = CFRunLoopRunInMode(.defaultMode, activationRetryInterval, true)
      }
    }

    /// Hands queued events, activation's included, to NSApplication until `date`.
    private func dispatchEvents(until date: Date) {
      while let event = NSApplication.shared.nextEvent(
        matching: .any, until: date, inMode: .default, dequeue: true)
      {
        NSApplication.shared.sendEvent(event)
      }
    }

    deinit {
      // Hosts live only as locals of `@MainActor` tests, so the last release is on the main thread.
      MainActor.assumeIsolated {
        window.orderOut(nil)
        guard placement == .activeKeyWindow else { return }
        Self.runBlocksQueuedOnTheMainRunLoop()
      }
    }

    /// The label AppKit shows for the CoreText or TextLayout component `componentID`.
    func label(_ componentID: Int, sourceLocation: SourceLocation = #_sourceLocation) throws
      -> NSTextField
    {
      let label = try component(componentID, sourceLocation: sourceLocation).subviews
        .lazy.compactMap { $0 as? NSTextField }.first
      return try #require(label, sourceLocation: sourceLocation)
    }

    /// The view of document component `componentID`.
    func component(_ componentID: Int, sourceLocation: SourceLocation = #_sourceLocation) throws
      -> NSView
    {
      try #require(view(withComponentID: componentID, in: document), sourceLocation: sourceLocation)
    }

    /// The field the player overlays while editing, or `nil` when no edit is active.
    var activeField: NSTextField? { editableField(in: document) }

    /// Clicks the field's label and returns the window's field editor that took focus.
    func beginEditing(sourceLocation: SourceLocation = #_sourceLocation) throws -> NSTextView {
      try click(
        label(EditableTextDocument.fieldLabelID, sourceLocation: sourceLocation),
        sourceLocation: sourceLocation)
      let field = try #require(activeField, sourceLocation: sourceLocation)
      return try #require(field.currentEditor() as? NSTextView, sourceLocation: sourceLocation)
    }

    /// The text field element VoiceOver reaches for the first input while no editor is open.
    func idleTextFieldElement(sourceLocation: SourceLocation = #_sourceLocation) throws
      -> NSAccessibilityElement
    {
      let element = accessibilityElements.lazy
        .compactMap { $0 as? NSAccessibilityElement }
        .first { $0.accessibilityRole() == .textField }
      return try #require(element, sourceLocation: sourceLocation)
    }

    /// The semantic element the document publishes for the component `componentID`.
    func semanticElement(
      ofComponent componentID: Int, sourceLocation: SourceLocation = #_sourceLocation
    ) throws -> NSAccessibilityElement {
      let element = accessibilityElements.lazy.compactMap { $0 as? NSAccessibilityElement }
        .first { $0.accessibilityIdentifier()?.hasSuffix("-\(componentID)") == true }
      return try #require(element, sourceLocation: sourceLocation)
    }

    /// The elements VoiceOver reaches in the document, in order.
    var accessibilityElements: [AnyObject] {
      (document.accessibilityChildren() ?? []).map { $0 as AnyObject }
    }

    /// Sends a left mouse down and up at the centre of `target`, as a user's click arrives.
    func click(_ target: NSView, sourceLocation: SourceLocation = #_sourceLocation) throws {
      try click(
        target, at: NSPoint(x: target.bounds.midX, y: target.bounds.midY),
        sourceLocation: sourceLocation)
    }

    /// Sends a left mouse down and up at `point` in `target`'s coordinates.
    func click(
      _ target: NSView, at point: NSPoint, sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
      let location = target.convert(point, to: nil)
      for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = NSEvent.mouseEvent(
          with: type, location: location, modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
          context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        NSApplication.shared.sendEvent(try #require(event, sourceLocation: sourceLocation))
      }
    }

    /// Makes the window wider and lays it out, which changes the root's measured width.
    func widenWindow() {
      let widening: CGFloat = 20
      let size = window.frame.size
      window.setContentSize(NSSize(width: size.width + widening, height: size.height))
      document.layoutSubtreeIfNeeded()
    }

    /// Unlinks every view's next key view, as for views a window gained after building its loop.
    func removeKeyViewLoop() {
      func unlink(_ view: NSView) {
        view.nextKeyView = nil
        view.subviews.forEach(unlink)
      }
      unlink(document)
    }

    /// Presses Tab, as the keyboard delivers it to the focused view.
    func pressTab(sourceLocation: SourceLocation = #_sourceLocation) throws {
      try pressKey(Self.tab, modifiers: [], sourceLocation: sourceLocation)
    }

    /// Presses Shift-Tab, which AppKit reports as the back-tab character.
    func pressShiftTab(sourceLocation: SourceLocation = #_sourceLocation) throws {
      try pressKey(Self.backTab, modifiers: .shift, sourceLocation: sourceLocation)
    }

    /// The Tab key's characters and virtual key code.
    private static let tab = (characters: "\t", keyCode: UInt16(kVK_Tab))
    private static let backTab = (characters: "\u{19}", keyCode: tab.keyCode)

    private func pressKey(
      _ key: (characters: String, keyCode: UInt16), modifiers: NSEvent.ModifierFlags,
      sourceLocation: SourceLocation
    ) throws {
      let event = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: modifiers,
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
        context: nil, characters: key.characters, charactersIgnoringModifiers: key.characters,
        isARepeat: false, keyCode: key.keyCode)
      // NSApplication routes key events to the key window; this window never becomes key.
      window.sendEvent(try #require(event, sourceLocation: sourceLocation))
    }

    /// Presses `keyCode` through NSApplication, as the keyboard does: it reaches the key window's
    /// first responder, so it needs the `.activeKeyWindow` placement.
    func pressOnKeyboard(
      keyCode: Int, characters: String, modifiers: NSEvent.ModifierFlags = [],
      sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
      for type in [NSEvent.EventType.keyDown, .keyUp] {
        let event = NSEvent.keyEvent(
          with: type, location: .zero, modifierFlags: modifiers,
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
          context: nil, characters: characters, charactersIgnoringModifiers: characters,
          isARepeat: false, keyCode: UInt16(keyCode))
        NSApplication.shared.sendEvent(try #require(event, sourceLocation: sourceLocation))
      }
    }

    /// Types `text` one key press per character. The field editor inserts the characters, so every
    /// press can use one letter key's code.
    func typeOnKeyboard(_ text: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
      for character in text {
        try pressOnKeyboard(
          keyCode: kVK_ANSI_A, characters: String(character), sourceLocation: sourceLocation)
      }
    }

    /// Sends the Edit menu's Undo action (Cmd-Z) up the responder chain from the focused view.
    func undo(sourceLocation: SourceLocation = #_sourceLocation) {
      sendEditAction(Self.undoAction, sourceLocation: sourceLocation)
    }

    /// Sends the Edit menu's Redo action (Shift-Cmd-Z) up the responder chain from the focused view.
    func redo(sourceLocation: SourceLocation = #_sourceLocation) {
      sendEditAction(Self.redoAction, sourceLocation: sourceLocation)
    }

    /// Ends the current pass of the main run loop, where AppKit closes the event's undo group.
    func finishEvent() { RunLoop.main.run(mode: .default, before: Date()) }

    private static let undoAction = Selector(("undo:"))
    private static let redoAction = Selector(("redo:"))

    private func sendEditAction(_ action: Selector, sourceLocation: SourceLocation) {
      let handled = window.firstResponder?.tryToPerform(action, with: nil) ?? false
      #expect(handled, "No responder handled \(action)", sourceLocation: sourceLocation)
    }

    private func editableField(in view: NSView) -> NSTextField? {
      if let field = view as? NSTextField, field.isEditable { return field }
      return view.subviews.lazy.compactMap { self.editableField(in: $0) }.first
    }

    private func view(withComponentID componentID: Int, in view: NSView) -> NSView? {
      if view.accessibilityIdentifier() == "rc-native-component-\(componentID)" { return view }
      return view.subviews.reversed().lazy
        .compactMap { self.view(withComponentID: componentID, in: $0) }.first
    }
  }

  extension NSTextView {
    /// Types `text` over the whole current string, as one edit through the input system.
    func replaceAllText(with text: String) {
      insertText(text, replacementRange: NSRange(location: 0, length: string.utf16.count))
    }

    /// Puts `text` over the whole current string as an input method's uncommitted composition.
    func composeOverAllText(_ text: String) {
      setMarkedText(
        text, selectedRange: NSRange(location: text.utf16.count, length: 0),
        replacementRange: NSRange(location: 0, length: string.utf16.count))
    }
  }
#endif
