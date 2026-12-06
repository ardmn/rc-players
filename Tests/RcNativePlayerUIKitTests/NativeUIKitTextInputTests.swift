#if os(iOS)
  import Foundation
  import Testing
  import UIKit

  @testable import RcNativePlayerUIKit

  @MainActor @Suite(.serialized) struct NativeUIKitTextInputTests {
    // Produced by AndroidX RemoteComposeWriter with the EditableText defaults and two bindings.
    private let androidXDocument = Data(
      base64Encoded: [
        "AASMAAEAAAABAAAAAAAAAAMABQAEAAAAoAAGAAQAAABkAA4ABAAAAgFmAAAAKgAAAAdpbml0aWFs",
        "yP////7MAAAAAv////8AAAABAAAAAQAAAADJ/////TwAAAAD/////wAAACoAAwEAAAABAgAAAAED",
        "AAAAARAAAAAAQvAAAEMAAAAAQgAAAMn////87wAAACoABwEAAAAEBUGAAAAZAAAAABoAAAAACQAA",
        "AAAKAAAAAAsAAAABEAAAAABCyAAAyf////vW1tbW7wAAACoABwEAAAAFBUGAAAAZAAAAABoAAAAA",
        "CQAAAAAKAAAAAAsAAAABEAAAAABCyAAAyf////rW1tbW1g==",
      ].joined())!

    @Test func androidXDocumentPlaysBothBindingsInAReadOnlyHost() async throws {
      let view = RemoteComposeNativePlayerView(data: androidXDocument, resourceResolver: nil)
      view.frame = CGRect(x: 0, y: 0, width: 160, height: 100)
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
      let limits = try RemoteComposeNativeExecutionLimits().copy(
        maximumTextBytes: limitWork ? nil : 20, maximumFrameWork: limitWork ? 30 : nil)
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
      let (view, window, document) = try await openEditable()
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

      editor.unmarkText()
      document.textInputChanged()
      try await waitUntil("committed IME draft reaches the document") { mirror.text == "漢" }
      #expect(editor.isFirstResponder)
    }

    private func openEditable(
      limits: RemoteComposeNativeExecutionLimits = .init(),
      onError: @escaping (RemoteComposeNativePlayerError) -> Void = { _ in }
    ) async throws -> (RemoteComposeNativePlayerView, UIWindow, NativeDocumentView) {
      let view = RemoteComposeNativePlayerView(
        data: androidXDocument, executionLimits: limits, resourceResolver: nil, onError: onError)
      view.allowsDocumentTextEditing = true
      let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 160, height: 100))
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
