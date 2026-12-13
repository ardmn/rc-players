#if canImport(UIKit)
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  extension NativeUIKitTextInputTests {
    @Test func aTapOnANestedInputMovesAnOpenOuterEditor() async throws {
      let wire = NativeTestWire()
      wire.header(width: 160, height: 100)
      wire.string(id: 20, "outer")
      wire.string(id: 21, "inner")
      wire.beginRoot()
      wire.beginSingleLineTextInput(id: 3, editing: 20, width: 120, height: 60)
      wire.singleLineCoreText(id: 4, reading: 20, fontSize: 16, width: 30, height: 20)
      wire.beginSingleLineTextInput(id: 11, editing: 21, width: 100, height: 50)
      wire.singleLineCoreText(id: 12, reading: 21, fontSize: 16, width: 100, height: 50)
      wire.end(3)
      let (view, window, document) = try await openEditable(data: wire.data)
      defer { window.isHidden = true }
      let outer = try #require(document.componentView.textInputTarget(withID: 3))
      let inner = try #require(document.componentView.textInputTarget(withID: 11))
      document.handleTap(at: try pointInRoot(CGPoint(x: 110, y: 55), of: outer, in: document))
      try await waitUntil("the outer editor opens") { view.textEditor.editingComponentID == 3 }

      let insideInner = try pointInRoot(CGPoint(x: 75, y: 35), of: inner, in: document)
      let outerEditor = try #require(view.textEditor.activeField)
      #expect(!outerEditor.frame.contains(outer.convert(insideInner, from: document.componentView)))
      type("edited outer", into: outerEditor)
      document.handleTap(at: insideInner)
      try #require(
        view.textEditor.editingComponentID != 3, "The outer editor kept the nested input's tap")
      try await waitUntil("the inner editor opens") { view.textEditor.editingComponentID == 11 }
      #expect(view.textEditor.activeField?.isFirstResponder == true)
      #expect(view.textEditor.activeField?.text == "inner")
      try await waitUntil("the outer editor's draft was admitted") {
        document.textInputState(componentID: 3)?.text == "edited outer"
      }
    }

    @Test func hidingTheBoundLabelExpandsTheOpenEditor() async throws {
      let wire = NativeTestWire()
      wire.header(width: 160, height: 100)
      wire.string(id: 20, "start")
      wire.integer(id: 21, NativeSwiftVisibility.visible)
      wire.named(21, NativeTestWire.NamedType.int, "label_visibility")
      wire.beginRoot()
      wire.beginSingleLineTextInput(id: 3, editing: 20, width: 120, height: 60)
      wire.singleLineCoreText(
        id: 4, reading: 20, fontSize: 16, width: 30, height: 20, visibilityID: 21)
      wire.end(2)
      let (view, window, document) = try await openEditable(data: wire.data)
      defer { window.isHidden = true }
      let input = try #require(document.componentView.textInputTarget(withID: 3))
      let boundLabel = try #require(input.boundLabel)
      let field = try await startEditing(document, on: boundLabel)
      #expect(field.frame != input.bounds)

      #expect(await view.setInteger(NativeSwiftVisibility.gone, for: "label_visibility"))
      view.layoutIfNeeded()
      document.layoutIfNeeded()
      #expect(boundLabel.superview?.isHidden == true)
      #expect(field.isFirstResponder)
      #expect(field.frame == input.bounds)
    }

    @Test func resizeRespectsTheEditorOnlyTextBudget() async throws {
      let wire = NativeTestWire()
      wire.header(width: 100, height: 100)
      wire.u8(NativeSwiftWireOpcode.componentValue).int(NativeSwiftComponentValueType.width)
        .int(NativeTestWire.rootComponentID).int(21)
      wire.u8(NativeSwiftWireOpcode.textFromFloat).int(20).int(NativeTestWire.reference(21))
        .int(0).int(NativeSwiftTextFormatter.Flag.fullFormat)
      wire.beginRoot()
      wire.beginSingleLineTextInput(id: 3, editing: 20, width: 90, height: 60)
      wire.end(2)
      let limits = try RemoteComposeNativeExecutionLimits().copy(maximumTextBytes: 5)
      var raisedErrors: [RemoteComposeNativePlayerError] = []
      let (view, window, document) = try await openEditable(
        data: wire.data, limits: limits, onError: { raisedErrors.append($0) })
      defer { window.isHidden = true }
      view.contentSizing = .wrapContent
      view.bounds.size.width = 100
      view.setNeedsLayout()
      view.layoutIfNeeded()
      document.layoutIfNeeded()
      let input = try #require(document.componentView.textInputTarget(withID: 3))
      view.textEditor.beginEditing(on: input)
      try await waitUntil("the editor shows text no longer than five bytes") {
        view.textEditor.activeField?.isFirstResponder == true
      }
      let field = try #require(view.textEditor.activeField)
      let before = try #require(field.text)
      #expect(before.utf8.count <= 5)

      view.bounds.size.width = 1000
      view.setNeedsLayout()
      view.layoutIfNeeded()
      document.setNeedsLayout()
      document.layoutIfNeeded()
      #expect(field.isFirstResponder)
      #expect(field.text == before)
      #expect(raisedErrors.count == 1)
      document.setNeedsLayout()
      document.layoutIfNeeded()
      #expect(raisedErrors.count == 1)

      for time in [1.0, 2.0] {
        let frameCount = view.installedFrameCount
        view.renderFrame(at: time)
        try await waitUntil("the next estimated frame finished installing") {
          view.installedFrameCount > frameCount && !view.isBusy
        }
        document.layoutIfNeeded()
        #expect(field.text == before)
        #expect(raisedErrors.count == 1)
      }

      view.textEditor.end()
      document.layoutIfNeeded()
      #expect(document.textInputState(componentID: 3)?.text == "1000.0")
    }

    @Test func remountingRespectsTheEditorOnlyTextBudget() async throws {
      let wire = NativeTestWire()
      let inputID = 3
      wire.header(width: 100, height: 100)
      wire.u8(NativeSwiftWireOpcode.componentValue).int(NativeSwiftComponentValueType.width)
        .int(NativeTestWire.rootComponentID).int(21)
      wire.u8(NativeSwiftWireOpcode.textFromFloat).int(20).int(NativeTestWire.reference(21))
        .int(0).int(NativeSwiftTextFormatter.Flag.fullFormat)
      wire.beginRoot()
      wire.beginSingleLineTextInput(id: inputID, editing: 20, width: 90, height: 60)
      wire.end()
      wire.canvasDrawingASquare(id: 7, side: 10, from: siblingDrawTime)
      wire.end()

      let limits = try RemoteComposeNativeExecutionLimits().copy(maximumTextBytes: 5)
      var errors: [RemoteComposeNativePlayerError] = []
      let (view, window, original) = try await openEditable(
        data: wire.data, limits: limits, onError: { errors.append($0) })
      defer { window.isHidden = true }
      view.contentSizing = .wrapContent
      view.bounds.size.width = 100
      view.setNeedsLayout()
      view.layoutIfNeeded()
      original.layoutIfNeeded()
      let input = try #require(original.componentView.textInputTarget(withID: inputID))
      view.textEditor.beginEditing(on: input)
      try await waitUntil("the editor is focused") {
        view.textEditor.activeField?.isFirstResponder == true
      }
      let field = try #require(view.textEditor.activeField)
      let before = try #require(field.text)
      try #require(before.utf8.count <= 5)

      // Resize after the frame resolves, so only the replacement tree sees the larger width.
      view.onDiagnostics = { _ in view.bounds.size.width = 1000 }
      view.renderFrame(at: TimeInterval(siblingDrawTime))
      try await waitUntil("the sibling drawing remounts the tree") { original.superview == nil }
      view.onDiagnostics = { _ in }

      let replacement = try mountedDocument(in: view)
      #expect(field.text == before)
      replacement.layoutIfNeeded()
      #expect(field.isFirstResponder)
      #expect(field.isDescendant(of: replacement))
      #expect(field.text == before)
      #expect(errors.count == 1)

      view.textEditor.end()
      replacement.layoutIfNeeded()
      #expect(replacement.textInputState(componentID: inputID)?.text == "1000.0")
    }

    @Test func aRefusedRefinementKeepsTheNewlyAdmittedEstimateEditable() async throws {
      let initialWidth = 90
      let widthWithOverBudgetText: CGFloat = 1_000
      let offsetName = "width_offset"
      let widthID = 21
      let offsetID = 22
      let sumID = 23
      let estimate = "91.0"
      let typed = estimate + "!"
      let wire = NativeTestWire()
      wire.header(width: initialWidth, height: Document.documentHeight)
      wire.named(offsetID, NativeTestWire.NamedType.float, offsetName)
      wire.u8(NativeSwiftWireOpcode.dataFloat).int(offsetID).float(0)
      wire.u8(NativeSwiftWireOpcode.componentValue).int(NativeSwiftComponentValueType.width)
        .int(NativeTestWire.rootComponentID).int(widthID)
      let add = NativeSwiftFloatExpression.operatorWord(NativeSwiftFloatOperator.add)
      let operands = [
        NativeTestWire.reference(widthID), NativeTestWire.reference(offsetID),
        Int(Int32(bitPattern: add)),
      ]
      wire.u8(NativeSwiftWireOpcode.animatedFloat).int(sumID).int(operands.count)
      for operand in operands { wire.int(operand) }
      wire.u8(NativeSwiftWireOpcode.textFromFloat).int(Document.inputTextID)
        .int(NativeTestWire.reference(sumID)).int(0).int(NativeSwiftTextFormatter.Flag.fullFormat)
      wire.beginRoot()
      wire.beginSingleLineTextInput(
        id: Document.inputComponentID, editing: Document.inputTextID,
        width: Float(initialWidth), height: Document.inputHeight)
      wire.end(2)

      // There is room for one character after "91.0", but the wider layout produces "1001.0".
      let limits = try RemoteComposeNativeExecutionLimits().copy(maximumTextBytes: typed.utf8.count)
      var errors: [RemoteComposeNativePlayerError] = []
      let (view, window, document) = try await openEditable(
        data: wire.data, limits: limits, onError: { errors.append($0) })
      defer { window.isHidden = true }
      view.contentSizing = .wrapContent
      view.bounds.size.width = CGFloat(initialWidth)
      view.setNeedsLayout()
      view.layoutIfNeeded()
      document.layoutIfNeeded()
      #expect(try idleElement(in: document).accessibilityActivate())
      try await waitUntil("the editor is focused") {
        view.textEditor.activeField?.isFirstResponder == true
      }
      let field = try #require(view.textEditor.activeField)
      #expect(field.text == "90.0")
      #expect(errors.isEmpty)

      // Widen only after the named write resolves its frame at the original width.
      var resized = false
      view.onDiagnostics = { _ in
        resized = true
        view.bounds.size.width = widthWithOverBudgetText
      }
      #expect(await view.setFloat(1, for: offsetName))
      view.onDiagnostics = { _ in }
      try #require(resized)
      view.setNeedsLayout()
      view.layoutIfNeeded()
      let mounted = try mountedDocument(in: view)
      mounted.setNeedsLayout()
      mounted.layoutIfNeeded()
      #expect(errors.count == 1)
      #expect(errors.first?.localizedDescription.contains("UTF-8 bytes") == true)
      #expect(field.isFirstResponder)
      try #require(field.text == estimate)

      // A draft is checked at the actual viewport. Return to the viewport where the host
      // write was admitted before checking that the next keystroke starts from that estimate.
      window.frame.size.width = CGFloat(initialWidth)
      view.bounds.size.width = CGFloat(initialWidth)
      view.setNeedsLayout()
      view.layoutIfNeeded()
      mounted.setNeedsLayout()
      mounted.layoutIfNeeded()
      try #require(field.text == estimate)

      let end = field.endOfDocument
      field.selectedTextRange = field.textRange(from: end, to: end)
      field.insertText("!")
      deliverEditingChanged(of: field)

      try await waitUntil("the first typed character is admitted") { !view.hasOutstandingInput }
      #expect(field.text == typed)
      let edited = try mountedDocument(in: view)
      #expect(edited.textInputState(componentID: Document.inputComponentID)?.text == typed)
    }

    @Test func reopeningKeepsAnAdmittedNamedComputedInput() async throws {
      let wire = NativeTestWire()
      wire.header(width: 160, height: 100)
      wire.named(20, NativeTestWire.NamedType.string, "message")
      wire.named(21, NativeTestWire.NamedType.float, "source")
      wire.u8(NativeSwiftWireOpcode.dataFloat).int(21).float(1)
      wire.u8(NativeSwiftWireOpcode.textFromFloat).int(20).int(NativeTestWire.reference(21)).int(0)
        .int(NativeSwiftTextFormatter.Flag.fullFormat)
      wire.beginRoot()
      wire.beginSingleLineTextInput(id: 3, editing: 20, width: 90, height: 60)
      wire.singleLineCoreText(id: 4, reading: 20, fontSize: 16, width: 85, height: 20)
      wire.end(2)
      let (view, window, document) = try await openEditable(data: wire.data)
      defer { window.isHidden = true }
      let target = try #require(document.componentView.textInputTarget(withID: 3))
      let field = try await startEditing(document, on: try #require(target.boundLabel))
      #expect(field.text == "1.0")
      type("admitted", into: field)
      try await waitUntil("the accepted edit reaches the frame") {
        document.textInputState(componentID: 3)?.text == "admitted" && !view.isBusy
      }
      let frames = view.installedFrameCount
      view.configureExecutionLimits(
        try RemoteComposeNativeExecutionLimits().copy(maximumTextBytes: 1024))
      try await waitUntil("the same bytes reopen") {
        view.installedFrameCount > frames && !view.isBusy
      }
      let reopened = try mountedDocument(in: view)
      #expect(reopened.textInputState(componentID: 3)?.text == "admitted")

      #expect(await view.setFloat(3, for: "source"))
      #expect(reopened.textInputState(componentID: 3)?.text == "3.0")
    }
  }
#endif
