#if canImport(UIKit)
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerUIKit

  /// Hardware-keyboard focus: Tab and Shift-Tab reach an idle input as they reach a `UITextField`.
  extension NativeUIKitTextInputTests {
    @Test func anIdleInputTakesKeyboardFocusExceptWhileItsFieldIsOpen() async throws {
      let (_, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let label = try label(in: document)
      let input = try input(around: label)
      #expect(input.canBecomeFocused)

      let editor = try await startEditing(document, on: label)

      #expect(!input.canBecomeFocused)

      _ = editor.resignFirstResponder()

      #expect(input.canBecomeFocused)
    }

    @Test func turningEditingOffTakesTheInputOutOfKeyboardFocus() async throws {
      let (view, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let input = try input(around: label(in: document))

      view.allowsDocumentTextEditing = false

      #expect(!input.canBecomeFocused)
    }

    @Test func anInputWithItsOwnClickTakesNoKeyboardFocus() async throws {
      let (_, window, document) = try await openEditable(data: Document.inputWithItsOwnClick())
      defer { window.isHidden = true }

      let input = try input(around: label(in: document))

      #expect(input.handlesTap)
      #expect(!input.canBecomeFocused)
    }

    /// The focus system raises when its focused item leaves the window during a focus update, and
    /// each of these closes the editor from inside a UIKit callback or a host call.
    @Test(arguments: EditorClosing.allCases)
    func aClosedFieldStaysInItsInputUntilTheMainQueueTurnEnds(_ closing: EditorClosing) async throws
    {
      let (view, window, document) = try await openEditable(data: Document.twoInputs())
      defer { window.isHidden = true }
      let label = try label(in: document)
      let input = try input(around: label)
      let editor = try await startEditing(document, on: label)

      try close(editor, by: closing, in: view, document: document)

      #expect(editor.superview === input)
      #expect(editor.window === window)
      #expect(editor.alpha == 0)
      #expect(!editor.isFirstResponder)
      #expect(input.activeTextField == nil)
      #expect(!label.isHidden)
      #expect(!readingOrder(of: document).contains { $0 === editor })
      try await waitUntil("the closed field leaves its input") { editor.superview == nil }
      if closing == .anotherInputOpens {
        // Its open must not land in a later test's window.
        try await waitUntil("the other input's editor opens") {
          view.textEditor.activeField != nil
        }
      }
    }

    @Test func aFieldUIKitEndsQueuesItsDraft() async throws {
      let (view, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let mirror = try mirror(in: document)
      let editor = try await startEditing(document, on: label(in: document))
      type("typed", into: editor)
      try await waitUntil("the typed draft is answered") { !view.hasOutstandingInput }

      editor.insertText(" more")
      _ = editor.resignFirstResponder()

      try await waitUntil("the closing draft reaches the document") { mirror.text == "typed more" }
    }

    @Test(arguments: [UIFocusHeading.next, .previous])
    func tabOrShiftTabOntoAnIdleInputOpensItsEditor(heading: UIFocusHeading) async throws {
      let (_, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let label = try label(in: document)
      let input = try input(around: label)

      input.focusDidArrive(heading: heading)

      try await waitUntil("the editor opens over the input") {
        input.activeTextField?.isFirstResponder == true
      }
      #expect(label.isHidden)
    }

    @Test func focusLandingOnAnInputWithoutTabLeavesItIdle() async throws {
      let (view, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let input = try input(around: label(in: document))

      input.focusDidArrive(heading: [])

      #expect(!view.textEditor.isEditingOrOpening)
    }

    @Test func focusMovingOnBeforeTheEditorShowsOpensNoField() async throws {
      let (view, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let loadEditorText = try #require(view.textEditor.loadEditorText)
      var stateLoads = 0
      view.textEditor.loadEditorText = { componentID in
        defer { stateLoads += 1 }
        return await loadEditorText(componentID)
      }
      let input = try input(around: label(in: document))
      input.focusDidArrive(heading: .next)

      input.focusDidLeave()

      #expect(!view.textEditor.isEditingOrOpening)
      try await waitUntil("the cancelled open has read the editor state") { stateLoads == 1 }
      #expect(input.activeTextField == nil)
      #expect(!descendants(of: document).contains { $0 is UITextField })
    }

    @Test func eachInputIsAFocusGroupOfItsOwnThatItsOpenFieldJoins() async throws {
      guard #available(iOS 14.0, *) else { return }
      let (_, window, document) = try await openEditable(data: Document.twoInputs())
      defer { window.isHidden = true }
      let firstLabel = try label(in: document)
      let first = try input(around: firstLabel)
      let second = try input(
        around: try #require(textLabel(in: document, componentID: Document.secondLabelComponentID)))
      #expect(first.focusGroupIdentifier != nil)
      #expect(first.focusGroupIdentifier != second.focusGroupIdentifier)

      let editor = try await startEditing(document, on: firstLabel)

      #expect(editor.focusGroupIdentifier == first.focusGroupIdentifier)
    }

    @Test func aFieldCarriedToARemountedInputJoinsThatInputsFocusGroup() async throws {
      guard #available(iOS 14.0, *) else { return }
      let (view, window, document) = try await openEditable(
        data: Document.named(siblingDrawTime: siblingDrawTime))
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))

      view.renderFrame(at: TimeInterval(siblingDrawTime))

      try await waitUntil("the frame with newly present sibling drawing replaces the root") {
        document.superview == nil
      }
      let remounted = try input(around: label(in: mountedDocument(in: view)))
      #expect(editor.superview === remounted)
      #expect(editor.focusGroupIdentifier == remounted.focusGroupIdentifier)
    }

    /// The sample app's keyboard check screen, which a simulator check drives with real keys.
    @Test func theKeyboardCheckScreenPlaysTheTwoInputsDocument() throws {
      let sample = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("samples/apple-player/RemoteComposePlayer/two-text-inputs.rc")

      #expect(try Data(contentsOf: sample) == Document.twoInputs())
    }

    /// The simulator check finds the idle input and its open field by the player's identifiers.
    @Test func theKeyboardCheckFindsInputsByThePlayersIdentifiers() throws {
      let script = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("scripts/check-native-uikit-text-input-keyboard-simulator.py")

      let source = try String(contentsOf: script, encoding: .utf8)

      #expect(
        source.contains(#"IDLE_INPUT_PREFIX = "\#(NativeTextInputElement.identifierPrefix)""#))
      #expect(source.contains(#"EDITOR_PREFIX = "\#(NativeTextInputField.identifierPrefix)""#))
      #expect(source.contains(#"LABEL_PREFIX = "\#(NativeTextLabel.identifierPrefix)""#))
    }

    /// Every way the open editor closes while its field is first responder and stays in the window.
    /// (The host taking the player out of its window, and a field that never became first
    /// responder, close through the same `end()`.)
    enum EditorClosing: CaseIterable, CustomTestStringConvertible {
      /// Tab or Shift-Tab: UIKit resigns the field inside a focus update.
      case uikitEndsEditing
      case returnKey
      case tapOutsideTheInput
      /// VoiceOver activates the other input's label while the first field is open.
      case anotherInputOpens
      case hostTurnsEditingOff
      /// A frame hides the input; the layout pass closes its editor.
      case inputIsHidden
      /// A frame brings host text the single-line field cannot hold.
      case hostTextTheFieldCannotHold
      case hostLoadsAnotherDocument
      case sceneEntersBackground

      var testDescription: String { "\(self)" }
    }

    private func close(
      _ editor: UITextField, by closing: EditorClosing, in view: RemoteComposeNativePlayerView,
      document: NativeDocumentView
    ) throws {
      switch closing {
      case .uikitEndsEditing:
        _ = editor.resignFirstResponder()
      case .returnKey:
        _ = editor.delegate?.textFieldShouldReturn?(editor)
      case .tapOutsideTheInput:
        document.handleTap(at: pointOutsideEveryComponent)
      case .anotherInputOpens:
        #expect(
          try idleElement(in: document, inputID: Document.secondInputComponentID)
            .accessibilityActivate())
      case .hostTurnsEditingOff:
        view.allowsDocumentTextEditing = false
      case .inputIsHidden:
        try input(around: label(in: document)).isHidden = true
        document.setNeedsLayout()
        document.layoutIfNeeded()
      case .hostTextTheFieldCannotHold:
        try label(in: document).text = textTheFieldCannotHold
        view.textEditor.documentDidUpdate()
      case .hostLoadsAnotherDocument:
        view.load(Document.named())
      case .sceneEntersBackground:
        view.perform(NSSelectorFromString("sceneDidEnterBackground"))
      }
    }

    /// The text input component that encloses `label`.
    private func input(around label: UIView) throws -> NativeComponentView {
      try #require(enclosingComponents(of: label).first { $0.isTextInput })
    }
  }
#endif
