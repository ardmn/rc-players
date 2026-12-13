#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerUIKit

  extension NativeAppKitInputTextTests {
    @Test func hidingAnInputThroughAnInvisibleAncestorEndsItsEdit() throws {
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(
          .init(ancestorVisibilityFollowsWidth: true, labelsHaveFixedSize: true)))
      let originalSize = host.document.bounds.size
      let accessibleField = try host.idleTextFieldElement()
      let editor = try host.beginEditing()
      editor.composeOverAllText(Self.composedText)
      try #require(editor.hasMarkedText())

      host.window.setContentSize(
        CGSize(
          width: CGFloat(EditableTextDocument.invisibleAncestorWidth), height: originalSize.height))
      host.document.layoutSubtreeIfNeeded()

      let input = try host.component(EditableTextDocument.fieldID)
      try #require(input.alphaValue > 0)
      try #require(input.selfAndSuperviews.dropFirst().contains { $0.alphaValue == 0 })
      #expect(host.activeField == nil)
      #expect(host.window.firstResponder !== editor)
      #expect(try host.label(EditableTextDocument.mirrorLabelID).stringValue == Self.composedText)
      #expect(!accessibleField.accessibilityPerformPress())
      #expect(host.activeField == nil)

      host.window.setContentSize(originalSize)
      host.document.layoutSubtreeIfNeeded()
      let reopened = try host.beginEditing()
      #expect(reopened.string == Self.composedText)
    }
  }
#endif
