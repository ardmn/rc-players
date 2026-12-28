#if canImport(UIKit)
  import Foundation
  import Testing
  import UIKit

  @_spi(RemoteComposeController) @testable import RcNativePlayerCore
  @_spi(RemoteComposeController) @testable import RcNativePlayerUIKit

  extension UIView {
    var selfAndDescendants: [UIView] {
      [self] + subviews.flatMap(\.selfAndDescendants)
    }

    func label(showing text: String) throws -> UILabel {
      try #require(
        selfAndDescendants.lazy.compactMap { $0 as? UILabel }.first { $0.text == text },
        "no label shows \(text)")
    }

    /// The frame, in this view, of the label that shows `text`.
    func labelFrame(showing text: String) throws -> CGRect {
      let label = try label(showing: text)
      return label.convert(label.bounds, to: self)
    }
  }

  /// A document in the UIKit component views; the test sets its values, theme and time.
  @MainActor final class TextAlphaPlayer {
    private static let openingTime: TimeInterval = 1

    let view: NativeComponentView
    private let session: NativeSwiftDocumentSession

    init(_ document: TextAlphaDocument) throws {
      session = try NativeSwiftDocumentSession.open(data: document.encoded)
      if document.source == .lightThemeID { session.setRequestedTheme(NativeSwiftTheme.light) }
      if document.source == .darkThemeID { session.setRequestedTheme(NativeSwiftTheme.dark) }
      let snapshot = try session.snapshot(timeSeconds: Self.openingTime)
      view = NativeComponentView(
        node: NativeNode(swiftSnapshot: snapshot.root, densityBehavior: snapshot.densityBehavior),
        images: [:], fontNames: [:], offscreenTargets: NativeOffscreenTargets(),
        customComponents: RemoteComposeNativeCustomComponentRegistry(),
        onGesture: { _, _, _ in }, onCustomReturn: { _, _, _ in })
      view.frame = CGRect(origin: .zero, size: TextAlphaDocument.size)
      view.layoutIfNeeded()
      if case .offscreenTargetWhileLeaving = document.surroundings { try leaveHalfway() }
    }

    /// Changes the colour through the value `source` lets the host write.
    func setColor(_ color: WireColor, through source: AlphaColorSource) throws {
      if source == .expressionID {
        let alpha = Float(color.channels[3])
        try #require(session.setFloat(alpha, for: TextAlphaDocument.hostAlphaName))
      } else {
        try #require(session.setColor(color.argb, for: TextAlphaDocument.hostColorName))
      }
      try showFrame()
    }

    /// Changes the text and its colour in one frame.
    func show(_ state: ShownText) throws {
      try #require(session.setString(state.content.text, for: TextAlphaDocument.hostTextName))
      try setColor(state.color, through: .hostNamedID)
    }

    func setTheme(_ theme: Int) throws {
      session.setRequestedTheme(theme)
      try showFrame()
    }

    /// Hides the text and stops halfway through its exit.
    private func leaveHalfway() throws {
      try #require(
        session.setInteger(
          NativeSwiftVisibility.gone, for: TextAlphaDocument.hostVisibilityName))
      try showFrame()
      try showFrame(after: TextAlphaDocument.leavingDuration / 2)
    }

    private func showFrame(after elapsed: TimeInterval = 0) throws {
      let snapshot = try session.snapshot(timeSeconds: Self.openingTime + elapsed)
      let node = NativeNode(
        swiftSnapshot: snapshot.root, densityBehavior: snapshot.densityBehavior)
      try #require(view.update(node: node, images: [:], fontNames: [:]))
      view.layoutIfNeeded()
    }

    /// The part of the view inside `frame`, by default the text's, on white.
    func picture(in frame: CGRect = TextAlphaDocument.textFrame) throws -> DrawnPicture {
      try DrawnPicture(of: view, in: frame)
    }
  }
#endif
