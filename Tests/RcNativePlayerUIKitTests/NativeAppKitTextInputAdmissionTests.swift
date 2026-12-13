#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  @MainActor @Suite(.serialized) struct NativeAppKitTextInputAdmissionTests {
    private static let composedText = "日本"

    enum InputSwitch: CaseIterable {
      case tab, shiftTab, accessibilityPress
    }

    @Test(arguments: InputSwitch.allCases)
    func switchingInputsCommitsTheCompositionAcrossARebuild(_ transition: InputSwitch) throws {
      let mirrorClickAction = 80
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(
          .init(
            fieldText: "", labelsHaveFixedSize: true, mirrorClickAction: mirrorClickAction,
            hasStateLayoutOnTextLength: true, hasSecondField: true,
            copiesTextEachFrameAndBindsGeometry: true, mirrorClickReportsCopy: true)))
      let editor = try host.beginEditing()
      let originalInput = try host.component(EditableTextDocument.fieldID)
      editor.composeOverAllText(Self.composedText)
      try #require(editor.hasMarkedText())

      switch transition {
      case .tab: try host.pressTab()
      case .shiftTab: try host.pressShiftTab()
      case .accessibilityPress:
        let elements = host.accessibilityElements.compactMap { $0 as? NSAccessibilityElement }
        let next = try #require(
          elements.first {
            ($0.accessibilityValue() as? String) == EditableTextDocument.secondFieldInitialText
          })
        #expect(next.accessibilityPerformPress())
      }

      host.finishEvent()
      let mirror = try host.label(EditableTextDocument.mirrorLabelID)
      #expect(try host.component(EditableTextDocument.fieldID) !== originalInput)
      #expect(host.activeField?.stringValue == EditableTextDocument.secondFieldInitialText)
      #expect(mirror.stringValue == Self.composedText)
      try host.click(mirror)
      #expect(host.actionMetadata == [Self.composedText])
    }

    @Test(arguments: [false, true])
    func aMergedAccessibilityPressOpensTheTopmostInputBeforeTheAncestorTap(
      hasSecondField: Bool
    ) throws {
      let ancestorTap = 65
      let document = EditableTextDocument.data(
        .init(
          hasSecondField: hasSecondField,
          columnSemanticsMode: NativeSwiftAccessibilityMode.merge, columnClickAction: ancestorTap))
      let host = try AppKitTextInputHost(document)
      let elements = host.accessibilityElements.compactMap { $0 as? NSAccessibilityElement }
      let merged = try #require(
        elements.first {
          $0.accessibilityLabel()?.contains(EditableTextDocument.fieldDescription) == true
        })
      #expect(!elements.contains { $0.accessibilityRole() == .textField })
      try #require(merged.accessibilityPerformPress())
      host.finishEvent()

      let field = try #require(host.activeField)
      let expected =
        hasSecondField
        ? EditableTextDocument.secondFieldInitialText : EditableTextDocument.initialText
      #expect(field.stringValue == expected)
      #expect(host.accessibilityElements.contains { $0 as AnyObject === field })
      #expect(merged.accessibilityPerformPress())
      #expect(host.activeField === field)
      #expect(host.actions.isEmpty)
    }

    @Test func refusedResizeKeepsTheMountedEditorText() throws {
      let admittedText = "160.0"
      let numberOfLabels = 2
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(.init(readsMeasuredRootWidth: true, labelsHaveFixedSize: true)),
        executionLimits: RemoteComposeNativeExecutionLimits().copy(
          maximumTextBytes: numberOfLabels * admittedText.utf8.count))
      let editor = try host.beginEditing()
      let mirror = try host.label(EditableTextDocument.mirrorLabelID)
      try #require(mirror.stringValue == admittedText)
      try #require(editor.string == admittedText)
      try #require(host.errors.isEmpty)

      host.window.setContentSize(NSSize(width: 1_000, height: 160))
      host.document.layoutSubtreeIfNeeded()

      try #require(host.errors.count == 1)
      #expect(mirror.stringValue == admittedText)
      #expect(editor.string == admittedText)
    }

    @Test func anEditOfAComputedSeedStaysInTheLiveField() throws {
      let host = try AppKitTextInputHost(EditableTextDocument.data(.init(hasComputedSeed: true)))
      let editor = try host.beginEditing()
      try #require(editor.string == "1.0")

      editor.replaceAllText(with: "typed")
      host.document.layoutSubtreeIfNeeded()

      #expect(host.errors.isEmpty)
      #expect(try host.label(EditableTextDocument.mirrorLabelID).stringValue == "typed")
      #expect(editor.string == "typed")
    }

    @Test func aRefinementRefusalKeepsTheLiveFrameAndItsEffects() throws {
      let haptic = 3
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(.init(boundGeometry: .labelWidth, frameHaptic: haptic)),
        executionLimits: RemoteComposeNativeExecutionLimits().copy(maximumCoordinateMagnitude: 200))
      let editor = try host.beginEditing()
      let admittedText = "initial!"
      editor.replaceAllText(with: admittedText)
      host.document.layoutSubtreeIfNeeded()
      let field = try #require(host.activeField)
      let mirror = try host.label(EditableTextDocument.mirrorLabelID)
      let box = try host.component(EditableTextDocument.siblingBoxID)
      let admittedBox = box.frame
      try #require(admittedBox.width > 0)
      let effects = host.haptics
      try #require(host.errors.isEmpty)
      try #require(mirror.stringValue == admittedText)

      // A shorter CoreText makes the sibling wider, over budget only after native measurement.
      editor.replaceAllText(with: "i")
      host.document.layoutSubtreeIfNeeded()
      host.finishEvent()

      #expect(host.errors.count == 1)
      #expect(host.errors.first?.contains("the magnitude limit is 200") == true)
      #expect(host.activeField === field)
      #expect(editor.string == admittedText)
      #expect(mirror.stringValue == admittedText)
      #expect(box.frame == admittedBox)
      #expect(host.haptics == effects)

      editor.replaceAllText(with: "longer text")
      host.document.layoutSubtreeIfNeeded()
      #expect(host.errors.count == 1)
      #expect(mirror.stringValue == "longer text")
      #expect(box.frame.width < admittedBox.width)
      #expect(host.haptics == effects + [haptic])
    }

    @Test(arguments: [EditableTextDocument.BoundGeometry.chain, .cycle])
    func anEditKeepsTheLiveFrameWhenDependentGeometryCannotBeAdmitted(
      geometry: EditableTextDocument.BoundGeometry
    ) throws {
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(.init(boundGeometry: geometry)),
        executionLimits: RemoteComposeNativeExecutionLimits().copy(maximumCoordinateMagnitude: 200))
      let editor = try host.beginEditing()
      try #require(host.errors.isEmpty)
      let textToReject = geometry == .chain ? "another text" : "initial!"
      let error = geometry == .chain ? "the magnitude limit is 200" : "geometry does not settle"

      editor.replaceAllText(with: textToReject)
      host.document.layoutSubtreeIfNeeded()

      #expect(host.errors.count == 1)
      #expect(host.errors.first?.contains(error) == true)
      let admitted = EditableTextDocument.initialText
      #expect(editor.string == admitted)
      #expect(try host.label(EditableTextDocument.mirrorLabelID).stringValue == admitted)
    }
  }
#endif
