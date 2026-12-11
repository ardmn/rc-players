#if canImport(UIKit)
  @_spi(RemoteComposeController) @testable import RcNativePlayerCore
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @_spi(RemoteComposeController) @testable import RcNativePlayerUIKit

  /// The field and the idle element show the document's admitted text, whatever draws it.
  extension NativeUIKitTextInputTests {
    /// A string a host writes while the field is open.
    static let hostText = "from host"

    @Test func aHostWriteReachesTheOpenFieldOfAnInputWithoutALabel() async throws {
      let (view, window, document) = try await openEditable(data: Document.inputWithoutLabel())
      defer { window.isHidden = true }
      #expect(try idleElement(in: document).accessibilityActivate())
      try await waitUntil("the field opens") {
        view.textEditor.activeField?.isFirstResponder == true
      }
      let editor = try #require(view.textEditor.activeField)

      #expect(await view.setString(Self.hostText, for: Document.messageName))

      try await waitUntil("the mirror shows the host's text") {
        (try? mirror(in: mountedDocument(in: view)).text) == Self.hostText
      }
      #expect(editor.text == Self.hostText)
    }

    @Test func aRefusedDraftOfAnInputWithoutALabelShowsAHostWriteMadeMeanwhile() async throws {
      // The mirror and the field may both count against the text budget.
      let stringsShowingTheText = 2
      let textBytesForTheHostsText = stringsShowingTheText * Self.hostText.utf8.count
      let draftPastTheLimit = String(repeating: "a", count: textBytesForTheHostsText + 1)
      let limits = try RemoteComposeNativeExecutionLimits().copy(
        maximumTextBytes: textBytesForTheHostsText)
      var errors: [RemoteComposeNativePlayerError] = []
      let (view, window, document) = try await openEditable(
        data: Document.inputWithoutLabel(), limits: limits, onError: { errors.append($0) })
      defer { window.isHidden = true }
      #expect(try idleElement(in: document).accessibilityActivate())
      try await waitUntil("the field opens") {
        view.textEditor.activeField?.isFirstResponder == true
      }
      let editor = try #require(view.textEditor.activeField)
      let heldReplies = try holdReplies(of: view)
      type(draftPastTheLimit, into: editor)
      try await waitUntil("the draft is refused with its reply held") {
        !errors.isEmpty && heldReplies.count == 1
      }
      #expect(await view.setString(Self.hostText, for: Document.messageName))

      heldReplies.release()

      #expect(editor.text == Self.hostText)
    }

    /// A host write is the document's text even when the single-line field cannot hold it, so the
    /// field closes rather than show other text.
    @Test func aHostWriteTheFieldCannotHoldClosesIt() async throws {
      let (view, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let label = try label(in: document)
      let editor = try await startEditing(document, on: label)

      #expect(await view.setString(textTheFieldCannotHold, for: Document.messageName))

      try await waitUntil("the field closes and leaves its input") {
        !editor.isFirstResponder && editor.superview == nil
      }
      #expect(!label.isHidden)
    }

    @Test func theIdleElementOfAnInputWithoutALabelReadsItsText() async throws {
      let (_, window, document) = try await openEditable(data: Document.inputWithoutLabel())
      defer { window.isHidden = true }

      #expect(try idleElement(in: document).accessibilityValue == Document.initialText)
    }

    /// AndroidX starts editing from the input's own click (`TextInputLayout.onClick`) whatever its
    /// text component shows, so a GONE bound CoreText does not stop the visible input.
    @Test func anInputWhoseBoundLabelIsGoneStillEdits() async throws {
      let (view, window, document) = try await openEditable(data: Document.inputWithAGoneLabel())
      defer { window.isHidden = true }
      let mirror = try mirror(in: document)
      #expect(try idleElement(in: document).accessibilityActivate())
      try await waitUntil("the field opens") {
        view.textEditor.activeField?.isFirstResponder == true
      }
      let editor = try #require(view.textEditor.activeField)

      type("edited", into: editor)

      try await waitUntil("the mirror shows the edit") { mirror.text == "edited" }
      #expect(editor.isFirstResponder)
      #expect(editor.frame == (try #require(editor.superview)).bounds)
    }

    @Test func aRemountKeepsEditingAnInputWhoseBoundLabelIsGone() async throws {
      let (view, window, document) = try await openEditable(
        data: Document.inputWithAGoneLabel(siblingDrawTime: siblingDrawTime))
      defer { window.isHidden = true }
      #expect(try idleElement(in: document).accessibilityActivate())
      try await waitUntil("the field opens") {
        view.textEditor.activeField?.isFirstResponder == true
      }
      let editor = try #require(view.textEditor.activeField)

      view.renderFrame(at: TimeInterval(siblingDrawTime))

      try await waitUntil("the frame with newly present sibling drawing replaces the root") {
        document.superview == nil
      }
      let remounted = try mountedDocument(in: view)
      #expect(editor.isFirstResponder)
      #expect(editor.isDescendant(of: remounted))
    }

    /// A refused frame leaves no trace: a document action that copied the refused text before the
    /// limit check must not hand it to the host on the next click.
    @Test func aClickAfterARefusedDraftReportsTheAdmittedText() async throws {
      let draftPastTheLimit = String(repeating: "abc", count: 4)
      let labelsShowingTheText = 2
      let limits = try RemoteComposeNativeExecutionLimits().copy(
        maximumTextBytes: labelsShowingTheText * draftPastTheLimit.utf8.count - 1)
      var errors: [RemoteComposeNativePlayerError] = []
      var metadata: [String] = []
      let (view, window, document) = try await openEditable(
        data: Document.reportButton(), limits: limits, onError: { errors.append($0) })
      defer { window.isHidden = true }
      view.onEvent = { event in
        if case .actionWithMetadata(_, let text) = event { metadata.append(text) }
      }
      let editor = try await startEditing(document, on: label(in: document))
      type(draftPastTheLimit, into: editor)
      try await waitUntil("the draft is refused") { !errors.isEmpty && !view.hasOutstandingInput }
      let button = try #require(
        accessibilityElement(in: document, forComponentID: Document.reportButtonID))

      #expect(button.accessibilityActivate())

      try await waitUntil("the click reports the copy") { !metadata.isEmpty }
      #expect(metadata == [Document.initialText])
    }

    /// AndroidX commits the editor's text when the field loses focus
    /// (`AndroidTextInputSupport.dismiss(true)`), so a composition in progress is kept.
    @Test func resigningDuringACompositionCommitsIt() async throws {
      let (_, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let mirror = try mirror(in: document)
      let editor = try await startEditing(document, on: label(in: document))
      markText(compositionText, in: editor)

      #expect(editor.resignFirstResponder())

      try await waitUntil("the composition is committed as the closing draft") {
        mirror.text == compositionText
      }
    }
  }
#endif
