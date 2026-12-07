#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Carbon.HIToolbox
  import Foundation
  import Testing

  @testable import RcNativePlayerUIKit

  /// A user's keyboard session in the active key window. It takes the user's focus, so it runs only
  /// with `RC_APPKIT_KEYBOARD_JOURNEY=1`, which `scripts/run-appkit-keyboard-journey.py` sets.
  @MainActor @Suite(
    .serialized,
    .enabled(if: ProcessInfo.processInfo.environment["RC_APPKIT_KEYBOARD_JOURNEY"] == "1"))
  struct NativeAppKitKeyboardJourneyTests {
    private static let selectAll = (keyCode: kVK_ANSI_A, characters: "a")
    private static let tab = (keyCode: kVK_Tab, characters: "\t")
    private static let backTab = (keyCode: kVK_Tab, characters: "\u{19}")
    private static let rightArrow = (
      keyCode: kVK_RightArrow,
      characters: String(utf16CodeUnits: [UInt16(NSRightArrowFunctionKey)], count: 1)
    )
    private static let returnKey = (keyCode: kVK_Return, characters: "\r")
    private static let escape = (keyCode: kVK_Escape, characters: "\u{1b}")

    @Test func typingTabbingAndReturnEditTheDocumentText() throws {
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(.init(hasSecondField: true)), placement: .activeKeyWindow)
      let fieldLabel = try host.label(EditableTextDocument.fieldLabelID)
      let mirror = try host.label(EditableTextDocument.mirrorLabelID)

      try host.click(fieldLabel)
      try press(Self.selectAll, modifiers: .command, on: host)
      try host.typeOnKeyboard("hello")
      #expect(mirror.stringValue == "hello")

      try press(Self.tab, on: host)
      #expect(host.activeField?.stringValue == EditableTextDocument.secondFieldInitialText)
      #expect(fieldLabel.stringValue == "hello")

      try press(Self.backTab, modifiers: .shift, on: host)
      try press(Self.rightArrow, on: host)
      try host.typeOnKeyboard("!")
      try press(Self.returnKey, on: host)
      #expect(host.activeField == nil)
      #expect(fieldLabel.stringValue == "hello!")
      #expect(mirror.stringValue == "hello!")

      try host.click(fieldLabel)
      try press(Self.escape, on: host)
      #expect(mirror.stringValue == "hello!")
      #expect(host.errors.isEmpty)
    }

    @Test func aRefusedKeystrokeKeepsTheAdmittedText() throws {
      let limit = NativeAppKitInputTextTests.LimitBelowALongEdit.textBytes
      let host = try AppKitTextInputHost(
        NativeAppKitInputTextTests.LimitBelowALongEdit.document,
        executionLimits: limit.executionLimits(), placement: .activeKeyWindow)
      let fieldLabel = try host.label(EditableTextDocument.fieldLabelID)
      let mirror = try host.label(EditableTextDocument.mirrorLabelID)
      try host.click(fieldLabel)
      try press(Self.selectAll, modifiers: .command, on: host)

      try host.typeOnKeyboard(NativeAppKitInputTextTests.LimitBelowALongEdit.longEdit)

      #expect(!host.errors.isEmpty)
      let admitted = mirror.stringValue
      #expect(admitted.count < NativeAppKitInputTextTests.LimitBelowALongEdit.longEdit.count)
      #expect(host.activeField?.currentEditor()?.string == admitted)
      try press(Self.returnKey, on: host)
      #expect(fieldLabel.stringValue == admitted)
    }

    private func press(
      _ key: (keyCode: Int, characters: String), modifiers: NSEvent.ModifierFlags = [],
      on host: AppKitTextInputHost, sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
      try host.pressOnKeyboard(
        keyCode: key.keyCode, characters: key.characters, modifiers: modifiers,
        sourceLocation: sourceLocation)
    }
  }
#endif
