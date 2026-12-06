#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// The macOS input view's editors follow the document's value by code units, as Kotlin's
  /// `String.equals` compares it.
  @MainActor @Suite(.serialized) struct NativeAppKitInputTextTests {
    private func textInput(value: String) -> NativeSwiftCustomSnapshot {
      NativeSwiftCustomSnapshot(
        config: NativeSwiftInput.text,
        properties: [
          NativeSwiftCustomPropertySnapshot(
            id: NativeSwiftInput.value, dataType: NativeSwiftCustomPropertyType.stringProperty,
            floatValue: 0, integerValue: 0, textValue: value)
        ])
    }

    @Test func aValueInAnotherUnicodeFormReplacesTheShownText() throws {
      let decomposed = UnicodeTestStrings.decomposedEAcute
      let view = NativeMacInputView(
        componentID: 1, snapshot: textInput(value: UnicodeTestStrings.composedEAcute))
      view.refresh()
      let fields = view.arrangedSubviews.compactMap { $0 as? NSTextField }
      let textViews = view.arrangedSubviews.compactMap {
        ($0 as? NSScrollView)?.documentView as? NSTextView
      }
      let field = try #require(fields.first { $0.isEditable })
      let multiline = try #require(textViews.first)

      view.update(textInput(value: decomposed))

      #expect(field.stringValue.utf8.elementsEqual(decomposed.utf8))
      #expect(multiline.string.utf8.elementsEqual(decomposed.utf8))
    }

    @Test func wireTextInputShowsAnEditorAndUpdatesBothLabels() throws {
      let expectedAction = 80
      var receivedActions: [Int] = []
      let document = try NativeAppKitWindowController.makeView(
        data: wireTextInput(mirrorAction: expectedAction), inputs: .init(editable: true),
        onEvent: { event in
          if case .action(let actionID) = event { receivedActions.append(actionID) }
        })
      let window = NSWindow(
        contentRect: document.bounds, styleMask: [.titled], backing: .buffered, defer: false)
      defer { window.orderOut(nil) }
      window.contentView = document
      window.makeKeyAndOrderFront(nil)
      document.layoutSubtreeIfNeeded()
      let fieldLabel = try #require(label(in: document, withComponentID: 4))
      let mirroredLabel = try #require(label(in: document, withComponentID: 5))
      #expect(fieldLabel.stringValue == "initial")
      #expect(mirroredLabel.stringValue == "initial")
      click(in: window, on: fieldLabel)
      let field = try #require(activeEditor(in: document))
      let editor = try #require(field.currentEditor() as? NSTextView)
      #expect(fieldLabel.isHidden)
      #expect(window.firstResponder === editor)

      replaceText(in: editor, with: "edited")

      #expect(fieldLabel.stringValue == "edited")
      #expect(mirroredLabel.stringValue == "edited")
      #expect(window.firstResponder === editor)
      click(in: window, on: mirroredLabel)
      #expect(field.superview == nil)
      #expect(!fieldLabel.isHidden)
      #expect(receivedActions == [expectedAction])

      click(in: window, on: fieldLabel)
      let reopened = try #require(activeEditor(in: document))
      #expect(reopened !== field)
      #expect(reopened.stringValue == "edited")
      #expect(window.makeFirstResponder(nil))
      #expect(reopened.superview == nil)
    }

    @Test func stateLayoutRebuildKeepsTheActiveEditorAndItsSelection() throws {
      let document = try NativeAppKitWindowController.makeView(
        data: wireTextInput(stateLayout: true, fixedPlacements: true), inputs: .init(editable: true)
      )
      let window = NSWindow(
        contentRect: document.bounds, styleMask: [.titled], backing: .buffered, defer: false)
      defer { window.orderOut(nil) }
      window.contentView = document
      window.makeKeyAndOrderFront(nil)
      document.layoutSubtreeIfNeeded()
      let firstLabel = try #require(label(in: document, withComponentID: 4))
      click(in: window, on: firstLabel)
      let field = try #require(activeEditor(in: document))
      let editor = try #require(field.currentEditor() as? NSTextView)

      // The sibling StateLayout shows the first branch on empty input, the second otherwise.
      replaceText(in: editor, with: "")
      document.layoutSubtreeIfNeeded()

      let nextLabel = try #require(label(in: document, withComponentID: 4))
      #expect(firstLabel !== nextLabel)
      #expect(nextLabel.isHidden)
      #expect(window.firstResponder === editor)
      #expect(field.currentEditor() === editor)
      #expect(editor.selectedRange() == NSRange(location: 0, length: 0))
      replaceText(in: editor, with: "retyped")
      #expect(window.firstResponder === editor)
      #expect(editor.selectedRange() == NSRange(location: 7, length: 0))
    }

    @Test(arguments: [false, true])
    func rejectedEditDoesNotChangeTheVisibleDocumentOrTheNextAcceptedEdit(limitWork: Bool) throws {
      let textBytesAllowingTwoShortLabels = 20
      let workAllowingTwoShortLabels = 24
      let limits = try RemoteComposeNativeExecutionLimits().copy(
        maximumTextBytes: limitWork ? nil : textBytesAllowingTwoShortLabels,
        maximumFrameWork: limitWork ? workAllowingTwoShortLabels : nil)
      var errors: [String] = []
      let document = try NativeAppKitWindowController.makeView(
        data: wireTextInput(fixedPlacements: true), executionLimits: limits,
        inputs: .init(editable: true),
        onError: { errors.append($0) })
      let window = NSWindow(
        contentRect: document.bounds, styleMask: [.titled], backing: .buffered, defer: false)
      defer { window.orderOut(nil) }
      window.contentView = document
      window.makeKeyAndOrderFront(nil)
      document.layoutSubtreeIfNeeded()
      let fieldLabel = try #require(label(in: document, withComponentID: 4))
      let mirroredLabel = try #require(label(in: document, withComponentID: 5))
      click(in: window, on: fieldLabel)
      let field = try #require(activeEditor(in: document))
      let editor = try #require(field.currentEditor() as? NSTextView)

      let rejected = String(repeating: "abc", count: 4)
      replaceText(in: editor, with: rejected)

      #expect(errors.count == 1)
      #expect(editor.string == "initial")
      #expect(mirroredLabel.stringValue == "initial")
      replaceText(in: editor, with: "edited")
      #expect(mirroredLabel.stringValue == "edited")
    }

    @Test(arguments: [true, false])
    func reflowsOnlyWhenTextCanChangeTheEnclosingGeometry(fixedPlacements: Bool) throws {
      let document = try NativeAppKitWindowController.makeView(
        data: wireTextInput(fixedPlacements: fixedPlacements), inputs: .init(editable: true))
      let window = NSWindow(
        contentRect: document.bounds, styleMask: [.titled], backing: .buffered, defer: false)
      defer { window.orderOut(nil) }
      window.contentView = document
      window.makeKeyAndOrderFront(nil)
      document.layoutSubtreeIfNeeded()
      let primary = try #require(label(in: document, withComponentID: 4))
      let mirror = try #require(label(in: document, withComponentID: 5))
      let sibling = try #require(component(in: document, withID: 90))
      let initialSiblingFrame = sibling.frame
      click(in: window, on: primary)
      let field = try #require(activeEditor(in: document))
      let editor = try #require(field.currentEditor() as? NSTextView)
      #expect(!sibling.needsLayout)

      replaceText(in: editor, with: "")

      #expect(mirror.stringValue == "")
      #expect(window.firstResponder === editor)
      #expect(editor.selectedRange() == NSRange(location: 0, length: 0))
      #expect(sibling.needsLayout == !fixedPlacements)
      document.layoutSubtreeIfNeeded()
      #expect((sibling.frame == initialSiblingFrame) == fixedPlacements)

      let retyped = "retyped"
      replaceText(in: editor, with: retyped)

      #expect(mirror.stringValue == retyped)
      #expect(field.currentEditor() === editor)
      #expect(window.firstResponder === editor)
      #expect(editor.selectedRange() == NSRange(location: retyped.utf16.count, length: 0))
      #expect(sibling.needsLayout == !fixedPlacements)
    }

    @Test func readOnlyHostRendersTheBoundContentWithoutEnteringEditMode() throws {
      let document = try NativeAppKitWindowController.makeView(data: wireTextInput())
      let window = NSWindow(
        contentRect: document.bounds, styleMask: [.titled], backing: .buffered, defer: false)
      defer { window.orderOut(nil) }
      window.contentView = document
      window.makeKeyAndOrderFront(nil)
      document.layoutSubtreeIfNeeded()
      let fieldLabel = try #require(label(in: document, withComponentID: 4))
      click(in: window, on: fieldLabel)
      #expect(activeEditor(in: document) == nil)
      #expect(!fieldLabel.isHidden)
      #expect(fieldLabel.stringValue == "initial")
    }

    private func replaceText(in editor: NSTextView, with value: String) {
      editor.insertText(
        value, replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
    }

    private func activeEditor(in view: NSView) -> NSTextField? {
      if let field = view as? NSTextField, field.isEditable { return field }
      return view.subviews.lazy.compactMap { self.activeEditor(in: $0) }.first
    }

    private func component(in view: NSView, withID id: Int) -> NSView? {
      if view.accessibilityIdentifier() == "rc-native-component-\(id)" { return view }
      return view.subviews.reversed().lazy.compactMap { self.component(in: $0, withID: id) }.first
    }

    private func label(in view: NSView, withComponentID id: Int) -> NSTextField? {
      component(in: view, withID: id)?.subviews.compactMap { $0 as? NSTextField }.first
    }

    private func click(in window: NSWindow, on target: NSView) {
      let center = NSPoint(x: target.bounds.midX, y: target.bounds.midY)
      let point = target.convert(center, to: nil)
      for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        guard
          let event = NSEvent.mouseEvent(
            with: kind, location: point, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        else { return }
        NSApplication.shared.sendEvent(event)
      }
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
    }

    private func wireTextInput(
      stateLayout: Bool = false, mirrorAction: Int? = nil, fixedPlacements: Bool = false
    ) -> Data {
      typealias Op = NativeSwiftWireOpcode
      let textID = 20
      let documentWidth = 160
      let documentHeight = 100
      let fieldWidth: Float = 120
      let fieldHeight: Float = 32
      let labelWidth: Float = 100
      let labelHeight: Float = 20
      let labelFontSize: Float = 16
      let lengthID = 110
      let emptyID = 111
      let nonemptyID = 112
      let wire = NativeTestWire()
      wire.u8(Op.header).int(7).int(0).int(0).int(documentWidth).int(documentHeight).int(0).int(0)
      wire.u8(Op.dataText).int(textID).utf8("initial")
      if stateLayout {
        wire.u8(Op.dataText).int(emptyID).utf8("Empty")
        wire.u8(Op.dataText).int(nonemptyID).utf8("Nonempty")
        wire.u8(Op.textLength).int(lengthID).int(textID)
      }
      wire.u8(Op.layoutRoot).int(1)
      wire.u8(Op.layoutColumn).int(2).int(-1).int(1).int(1).float(8)
      // AndroidX EditableText defaults: a plain text keyboard, default IME action and single line.
      typealias Attribute = NativeSwiftTextInputAttribute
      wire.u8(Op.layoutTextInput).int(3).int(-1).int(textID).u8(0).u8(3)
      wire.u8(Attribute.keyboardType.rawValue).int(Attribute.textKeyboard)
      wire.u8(Attribute.imeAction.rawValue).int(Attribute.defaultIMEAction)
      wire.u8(Attribute.inputFlags.rawValue).int(Attribute.singleLine)
      wire.u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact).float(fieldWidth)
      wire.u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(fieldHeight)
      // CoreText: component id, font size and maximum lines.
      wire.u8(Op.coreText).int(textID).u8(0).u8(3)
        .u8(NativeSwiftTextProperty.componentID).int(4)
        .u8(NativeSwiftTextProperty.fontSize).float(labelFontSize)
        .u8(NativeSwiftTextProperty.maxLines).int(1)
      wire.u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact).float(labelWidth)
      if fixedPlacements {
        wire.u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(labelHeight)
      }
      wire.u8(Op.containerEnd).u8(Op.containerEnd)
      if let mirrorAction {
        wire.u8(Op.layoutBox).int(9).int(-1).int(1).int(1)
        wire.u8(Op.modifierClick).u8(Op.hostAction).int(mirrorAction).u8(Op.containerEnd)
      }
      if fixedPlacements {
        wire.u8(Op.coreText).int(textID).u8(0).u8(3)
          .u8(NativeSwiftTextProperty.componentID).int(5)
          .u8(NativeSwiftTextProperty.fontSize).float(labelFontSize)
          .u8(NativeSwiftTextProperty.maxLines).int(1)
        wire.u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact).float(labelWidth)
        wire.u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(labelHeight)
        wire.u8(Op.containerEnd)
      } else {
        wire.text(id: 5, reading: textID)
      }
      if mirrorAction != nil { wire.u8(Op.containerEnd) }
      if stateLayout {
        wire.u8(Op.layoutState).int(6).int(-1).int(1).int(1).int(lengthID)
        wire.text(id: 7, reading: emptyID)
        wire.text(id: 8, reading: nonemptyID)
        wire.u8(Op.containerEnd)
      }
      wire.box(id: 90, size: 10)
      wire.u8(Op.containerEnd).u8(Op.containerEnd)
      return wire.data
    }
  }
#endif
