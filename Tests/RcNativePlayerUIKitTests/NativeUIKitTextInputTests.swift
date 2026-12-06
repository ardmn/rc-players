#if os(iOS)
  import Foundation
  @testable import RcNativePlayerCore
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerUIKit

  @MainActor @Suite(.serialized) struct NativeUIKitTextInputTests {
    // Produced by AndroidX RemoteComposeWriter with the EditableText defaults and two bindings.
    private let documentWidth = 160
    private let documentHeight = 100
    private let inputQueueCapacity = 256
    private var documentBounds: CGRect {
      CGRect(x: 0, y: 0, width: CGFloat(documentWidth), height: CGFloat(documentHeight))
    }

    private func androidXDocument() throws -> Data {
      let fixture = [
        "AASMAAEAAAABAAAAAAAAAAMABQAEAAAAoAAGAAQAAABkAA4ABAAAAgFmAAAAKgAAAAdpbml0aWFs",
        "yP////7MAAAAAv////8AAAABAAAAAQAAAADJ/////TwAAAAD/////wAAACoAAwEAAAABAgAAAAED",
        "AAAAARAAAAAAQvAAAEMAAAAAQgAAAMn////87wAAACoABwEAAAAEBUGAAAAZAAAAABoAAAAACQAA",
        "AAAKAAAAAAsAAAABEAAAAABCyAAAyf////vW1tbW7wAAACoABwEAAAAFBUGAAAAZAAAAABoAAAAA",
        "CQAAAAAKAAAAAAsAAAABEAAAAABCyAAAyf////rW1tbW1g==",
      ].joined()
      return try #require(Data(base64Encoded: fixture))
    }

    @Test func androidXDocumentPlaysBothBindingsInAReadOnlyHost() async throws {
      let view = RemoteComposeNativePlayerView(data: try androidXDocument(), resourceResolver: nil)
      view.frame = documentBounds
      try await waitUntil("AndroidX-authored TextInputLayout opens") {
        view.installedFrameCount > 0
      }
      view.layoutIfNeeded()
      let texts = descendants(of: view).compactMap { $0 as? UILabel }
        .filter { $0.accessibilityIdentifier?.hasPrefix("rc-native-text-") == true }
      #expect(texts.map(\.text) == ["initial", "initial"])
      #expect(descendants(of: view).allSatisfy { !($0 is UITextField) })
    }

    @Test func textInputUsesUIKitFieldAndPublishesConfirmedText() async throws {
      let (_, window, document) = try await openEditable()
      defer { window.isHidden = true }
      let labels = textLabels(in: document)
      let first = try #require(labels.first)
      let second = try #require(labels.last)
      let editor = try await startEditing(document, on: first)
      #expect(editor.isFirstResponder)
      #expect(first.isHidden)
      #expect(editor.text == "initial")

      editor.text = "intermediate"
      document.textInputChanged()
      editor.text = "edited"
      document.textInputChanged()
      try await waitUntil("second binding updates") { second.text == "edited" }
      #expect(editor.isFirstResponder)
      #expect(first.isHidden)

      document.handleTap(at: CGPoint(x: 130, y: 90))
      #expect(!editor.isFirstResponder)
      #expect(editor.superview == nil)
      #expect(!first.isHidden)
      #expect(first.text == "edited")
    }

    @Test(arguments: [false, true])
    func aBudgetRejectedEditLeavesTheFrameAndSessionIntact(limitWork: Bool) async throws {
      let textCapacityForInitialLabels = 20
      let workCapacityForInitialLabels = 30
      let limits = try RemoteComposeNativeExecutionLimits().copy(
        maximumTextBytes: limitWork ? nil : textCapacityForInitialLabels,
        maximumFrameWork: limitWork ? workCapacityForInitialLabels : nil)
      var errors: [RemoteComposeNativePlayerError] = []
      let (view, window, document) = try await openEditable(
        limits: limits, onError: { errors.append($0) })
      defer { window.isHidden = true }
      let labels = textLabels(in: document)
      let editor = try await startEditing(document, on: #require(labels.first))
      let installed = view.installedFrameCount

      editor.text = "over the text budget"
      document.textInputChanged()
      try await waitUntil("budget rejection is reported") { !errors.isEmpty }
      try await waitUntil("rejected draft is restored") { editor.text == "initial" }
      #expect(view.installedFrameCount == installed)
      #expect(labels.map(\.text) == ["initial", "initial"])
      #expect(editor.isFirstResponder)

      editor.text = "valid"
      document.textInputChanged()
      let mirror = try #require(labels.last)
      try await waitUntil("next valid draft is admitted") { mirror.text == "valid" }
      #expect(errors.count == 1)
    }

    @Test func aMarkedDraftStaysInTheNativeIMEUntilCommitted() async throws {
      let (view, window, document) = try await openEditable(data: namedTextInput())
      defer { window.isHidden = true }
      let labels = textLabels(in: document)
      let editor = try await startEditing(document, on: #require(labels.first))
      let mirror = try #require(labels.last)
      editor.selectedTextRange = editor.textRange(
        from: editor.beginningOfDocument, to: editor.endOfDocument)
      editor.setMarkedText("漢", selectedRange: NSRange(location: 1, length: 0))
      #expect(editor.markedTextRange != nil)
      document.textInputChanged()
      #expect(view.queuedInputCount == 0)
      #expect(mirror.text == "initial")
      #expect(await view.setString("host update", for: "message"))
      #expect(mirror.text == "host update")
      #expect(editor.text == "漢")
      #expect(editor.markedTextRange != nil)

      editor.unmarkText()
      try await waitUntil("committed IME draft reaches the document") { mirror.text == "漢" }
      #expect(editor.isFirstResponder)
    }

    @Test func aHostWriteRefreshesTheEditorAndItsRejectedEditBaseline() async throws {
      let limits = try RemoteComposeNativeExecutionLimits(maximumTextBytes: 40)
      var errors: [RemoteComposeNativePlayerError] = []
      let (view, window, document) = try await openEditable(
        data: namedTextInput(), limits: limits, onError: { errors.append($0) })
      defer { window.isHidden = true }
      let labels = textLabels(in: document)
      let editor = try await startEditing(document, on: #require(labels.first))
      let caret = try #require(editor.position(from: editor.beginningOfDocument, offset: 5))
      editor.selectedTextRange = editor.textRange(from: caret, to: caret)

      #expect(await view.setString("from host", for: "message"))
      view.layoutIfNeeded()
      try await waitUntil("an admitted host write appears in the editor") {
        editor.text == "from host"
      }
      #expect(editor.isFirstResponder)
      let selection = try #require(editor.selectedTextRange)
      #expect(editor.offset(from: editor.beginningOfDocument, to: selection.start) == 5)

      editor.text = String(repeating: "x", count: 64)
      document.textInputChanged()
      try await waitUntil("budget failure rolls back to the newest admitted host value") {
        !errors.isEmpty && editor.text == "from host"
      }
      #expect(labels.last?.text == "from host")
    }

    @Test func switchingAnUnrelatedStateBranchPreservesAnOpenComposition() async throws {
      let (view, window, document) = try await openEditable(data: namedTextInput(stateLayout: true))
      defer { window.isHidden = true }
      let anchor = try #require(textLabel(in: document, componentID: 4))
      let editor = try await startEditing(document, on: anchor)
      markText(in: editor)

      #expect(await view.setInteger(1, for: "branch"))
      view.layoutIfNeeded()
      #expect(textLabel(in: document, componentID: 4) === anchor)
      #expect(textLabel(in: document, componentID: 8)?.superview?.isHidden == false)
      try checkComposition(in: document, editor: editor)

      view.allowsDocumentTextEditing = false
      #expect(!editor.isFirstResponder)
      #expect(editor.superview == nil)
      #expect(!anchor.isHidden)
    }

    @Test func aFrameThatRemountsTheRootKeepsTheEditorAndItsPendingText() async throws {
      let siblingDrawTime: Float = 10_000
      let inputDocument = namedTextInput(siblingDrawTime: siblingDrawTime)
      let (view, window, document) = try await openEditable(data: inputDocument)
      defer { window.isHidden = true }
      let editor = try await startEditing(
        document, on: #require(textLabel(in: document, componentID: 4)))
      let send = try #require(document.returnTextInput)
      var complete: (() -> Void)?
      document.returnTextInput = { value, id, closing, reply in
        send(value, id, closing) { accepted in
          complete = { reply(accepted) }
        }
      }
      editor.text = "sent"
      document.textInputChanged()
      try await waitUntil("the first edit is admitted with its reply held") { complete != nil }
      markText(in: editor)

      view.renderFrame(at: TimeInterval(siblingDrawTime))
      try await waitUntil("the frame with newly present sibling drawing replaces the root") {
        document.superview == nil
      }
      let next = try #require(view.subviews.compactMap { $0 as? NativeDocumentView }.first)
      #expect(textLabel(in: next, componentID: 4)?.isHidden == true)
      try checkComposition(in: next, editor: editor)

      editor.unmarkText()
      let completeFirstWrite = try #require(complete)
      completeFirstWrite()
      try await waitUntil("the real session and its new root receive the carried draft") {
        textLabel(in: next, componentID: 5)?.text == "漢字"
      }
      #expect(editor.isFirstResponder)

      view.load(try androidXDocument())
      #expect(editor.superview == nil)
      #expect(!editor.isFirstResponder)
      try await waitUntil("the replacement document opens") { !view.isOpeningDocument }
      #expect(descendants(of: view).allSatisfy { !($0 is UITextField) })
    }

    @Test func switchingAwayFromTheInputBranchClosesItsEditor() async throws {
      let inputDocument = namedTextInput(stateLayout: true, inputInState: true)
      let (view, window, document) = try await openEditable(data: inputDocument)
      defer { window.isHidden = true }
      let editor = try await startEditing(
        document, on: #require(textLabel(in: document, componentID: 4)))
      markText(in: editor)

      #expect(await view.setInteger(1, for: "branch"))
      view.layoutIfNeeded()
      #expect(!editor.isFirstResponder)
      #expect(editor.superview == nil)
      #expect(textLabel(in: document, componentID: 5)?.text == "initial")
    }

    @Test(arguments: [false, true])
    func reopeningWaitsForThePreviousEditorWrite(alreadyOffered: Bool) async throws {
      let (view, window, document) = try await openEditable(data: namedTextInput(stateLayout: true))
      defer { window.isHidden = true }
      let anchor = try #require(textLabel(in: document, componentID: 4))
      let mirror = try #require(textLabel(in: document, componentID: 5))
      let editor = try await startEditing(document, on: anchor)
      let request = try #require(document.requestTextInput)
      var valueAtOpen: String?
      var mirrorAtOpen: String?
      document.requestTextInput = { id in
        let result = await request(id)
        valueAtOpen = result?.value
        mirrorAtOpen = mirror.text
        return result
      }

      // Keep the final edit behind outstanding work, while leaving room for immediate enqueue.
      let pendingRequests = 32
      let writes = (0..<pendingRequests).map { index in
        Task { @MainActor in await view.setInteger(index % 2, for: "branch") }
      }
      let queuedAtDismissal = await Task { @MainActor in
        let queued = view.queuedInputCount
        editor.text = "final draft"
        if alreadyOffered { document.textInputChanged() }
        document.handleTap(at: CGPoint(x: 150, y: 96))
        if let root = document.subviews.first {
          let center = CGPoint(x: anchor.bounds.midX, y: anchor.bounds.midY)
          document.handleTap(at: anchor.convert(center, to: root))
        }
        return queued
      }.value
      #expect(queuedAtDismissal > 0 && queuedAtDismissal < inputQueueCapacity)
      #expect(!editor.isFirstResponder)
      for write in writes { #expect(await write.value) }
      try await waitUntil("the second editor opens") { valueAtOpen != nil }
      #expect(valueAtOpen == "final draft")
      #expect(mirrorAtOpen == "final draft")
      #expect(descendants(of: document).contains { $0 is UITextField && $0.isFirstResponder })
    }

    @Test func closingWithAFullQueueRetainsTheFinalDraftUntilItIsAdmitted() async throws {
      let (view, window, document) = try await openEditable(data: namedTextInput(stateLayout: true))
      defer { window.isHidden = true }
      let editor = try await startEditing(
        document, on: #require(textLabel(in: document, componentID: 4)))
      let mirror = try #require(textLabel(in: document, componentID: 5))
      let requestsBeyondCapacity = 44
      let writes = (0..<(inputQueueCapacity + requestsBeyondCapacity)).map { index in
        Task { @MainActor in await view.setInteger(index % 2, for: "branch") }
      }
      let queuedAtDismissal = await Task { @MainActor in
        let queued = view.queuedInputCount
        editor.text = "last draft"
        document.handleTap(at: CGPoint(x: 150, y: 96))
        return queued
      }.value
      #expect(queuedAtDismissal == inputQueueCapacity)
      #expect(!editor.isFirstResponder)
      #expect(editor.superview == nil)
      for write in writes { _ = await write.value }
      try await waitUntil("the closing draft reaches the document as the queue drains") {
        mirror.text == "last draft"
      }
    }

    private func markText(in editor: UITextField) {
      editor.selectedTextRange = editor.textRange(
        from: editor.beginningOfDocument, to: editor.endOfDocument)
      editor.setMarkedText("漢字", selectedRange: NSRange(location: 1, length: 0))
    }

    private func checkComposition(in document: NativeDocumentView, editor: UITextField) throws {
      #expect(editor.isDescendant(of: document))
      #expect(editor.isFirstResponder)
      #expect(editor.text == "漢字")
      #expect(editor.markedTextRange != nil)
      let selection = try #require(editor.selectedTextRange)
      #expect(editor.offset(from: editor.beginningOfDocument, to: selection.start) == 1)
    }

    private func namedTextInput(
      stateLayout: Bool = false, inputInState: Bool = false, siblingDrawTime: Float? = nil
    ) -> Data {
      typealias Op = NativeSwiftWireOpcode
      typealias InputAttribute = NativeSwiftTextInputAttribute
      let wire = NativeTestWire()
      let inputTextID = 20
      let inputWidth: Float = 120
      let inputHeight: Float = 32
      let labelWidth: Float = 100
      let labelFontSize: Float = 16
      let siblingDrawSize: Float = 10
      let branchIndexID = 21
      let firstBranchTextID = 22
      let secondBranchTextID = 23
      wire.u8(Op.header).int(7).int(0).int(0).int(documentWidth).int(documentHeight).int(0).int(0)
      wire.u8(Op.dataText).int(inputTextID).utf8("initial")
      wire.named(inputTextID, NativeTestWire.NamedType.string, "message")
      if stateLayout {
        wire.u8(Op.dataInt).int(branchIndexID).int(0)
        wire.named(branchIndexID, NativeTestWire.NamedType.int, "branch")
        wire.u8(Op.dataText).int(firstBranchTextID).utf8("First branch")
        wire.u8(Op.dataText).int(secondBranchTextID).utf8("Second branch")
      }
      wire.u8(Op.layoutRoot).int(1)
      wire.u8(Op.layoutColumn).int(2).int(-1).int(1).int(1).float(8)
      if inputInState { wire.u8(Op.layoutState).int(6).int(-1).int(1).int(1).int(branchIndexID) }
      wire.u8(Op.layoutTextInput).int(3).int(-1).int(inputTextID).u8(0).u8(1)
      wire.u8(InputAttribute.inputFlags.rawValue).int(InputAttribute.singleLine)
      wire.u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact).float(inputWidth)
      wire.u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(inputHeight)
      wire.u8(Op.coreText).int(inputTextID).u8(0).u8(3)
      wire.u8(NativeSwiftTextProperty.componentID).int(4)
      wire.u8(NativeSwiftTextProperty.fontSize).float(labelFontSize)
      wire.u8(NativeSwiftTextProperty.maxLines).int(1)
      wire.u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact).float(labelWidth)
      wire.u8(Op.containerEnd).u8(Op.containerEnd)
      if inputInState {
        wire.text(id: 8, reading: secondBranchTextID)
        wire.u8(Op.containerEnd)
      }
      wire.text(id: 5, reading: inputTextID)
      if stateLayout, !inputInState {
        wire.u8(Op.layoutState).int(6).int(-1).int(1).int(1).int(branchIndexID)
        wire.text(id: 7, reading: firstBranchTextID)
        wire.text(id: 8, reading: secondBranchTextID)
        wire.u8(Op.containerEnd)
      }
      if let siblingDrawTime {
        // The canvas view appears when this impulse contributes its first draw command, which
        // forces a fresh UIKit root in the same document session.
        wire.u8(Op.layoutCanvas).int(9).int(-1)
        wire.u8(Op.impulseStart).float(1).float(siblingDrawTime)
        wire.u8(Op.drawRect).float(0).float(0).float(siblingDrawSize).float(siblingDrawSize)
        wire.u8(Op.containerEnd).u8(Op.containerEnd)
      }
      wire.u8(Op.containerEnd).u8(Op.containerEnd)
      return wire.data
    }

    private func openEditable(
      data: Data? = nil, limits: RemoteComposeNativeExecutionLimits = .init(),
      onError: @escaping (RemoteComposeNativePlayerError) -> Void = { _ in }
    ) async throws -> (RemoteComposeNativePlayerView, UIWindow, NativeDocumentView) {
      let view = RemoteComposeNativePlayerView(
        data: try data ?? androidXDocument(), executionLimits: limits, resourceResolver: nil,
        onError: onError)
      view.allowsDocumentTextEditing = true
      let window = UIWindow(frame: documentBounds)
      let controller = UIViewController()
      controller.view = view
      window.rootViewController = controller
      window.makeKeyAndVisible()
      try await waitUntil("editable document opens") { view.installedFrameCount > 0 }
      view.layoutIfNeeded()
      let document = try #require(view.subviews.compactMap { $0 as? NativeDocumentView }.first)
      document.layoutIfNeeded()
      return (view, window, document)
    }

    private func startEditing(_ document: NativeDocumentView, on label: UILabel) async throws
      -> UITextField
    {
      let root = try #require(document.subviews.first)
      let center = CGPoint(x: label.bounds.midX, y: label.bounds.midY)
      document.handleTap(at: label.convert(center, to: root))
      try await waitUntil("UIKit text field becomes first responder") {
        descendants(of: document).contains { $0 is UITextField && $0.isFirstResponder }
      }
      return try #require(descendants(of: document).compactMap { $0 as? UITextField }.first)
    }

    private func textLabel(in view: UIView, componentID: Int) -> UILabel? {
      textLabels(in: view).first {
        $0.accessibilityIdentifier?.hasPrefix("rc-native-text-\(componentID)-") == true
      }
    }

    private func textLabels(in view: UIView) -> [UILabel] {
      descendants(of: view).compactMap { $0 as? UILabel }
        .filter { $0.accessibilityIdentifier?.hasPrefix("rc-native-text-") == true }
    }

    private func waitUntil(_ message: String, when ready: () -> Bool) async throws {
      let deadline = ProcessInfo.processInfo.systemUptime + 3
      while !ready(), ProcessInfo.processInfo.systemUptime < deadline {
        try await Task.sleep(nanoseconds: 5_000_000)
      }
      try #require(ready(), "\(message)")
    }

    private func descendants(of view: UIView) -> [UIView] {
      view.subviews.flatMap { [$0] + descendants(of: $0) }
    }
  }
#endif
