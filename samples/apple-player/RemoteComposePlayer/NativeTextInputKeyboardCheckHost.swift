import SwiftUI
import UIKit

/// Two document text inputs between two platform text fields, the screen
/// `scripts/check-native-uikit-text-input-keyboard-simulator.py` drives with a hardware keyboard
/// (Tab, Shift-Tab, Return, Escape, typing) to check that focus moves through all four in order.
struct NativeTextInputKeyboardCheckHost: View {
  /// The launch argument that opens the app on this screen.
  static let launchArgument = "--native-text-input-keyboard-check"

  var body: some View {
    if let url = Bundle.main.url(forResource: "two-text-inputs", withExtension: "rc"),
      let document = try? Data(contentsOf: url)
    {
      TextInputsBetweenPlatformFields(document: document)
        .ignoresSafeArea(.keyboard)
    } else {
      Text("Native text input fixture unavailable")
        .accessibilityIdentifier("native-text-input-fixture-error")
    }
  }
}

private struct TextInputsBetweenPlatformFields: UIViewRepresentable {
  /// The document's own size, 160×100, shown at twice that so its inputs are easy to tap.
  private static let playerSize = CGSize(width: 320, height: 200)
  /// Above the player, the first stop of the keyboard check.
  private static let firstFieldID = "keyboard-check-field-a"
  /// Below the player, the stop after the document's inputs.
  private static let lastFieldID = "keyboard-check-field-b"
  /// Room between the fields and the player, and above the first field, so each is easy to tap.
  private static let spacing: CGFloat = 12
  private static let topMargin: CGFloat = 40

  /// The bytes of `TextInputTestDocument.twoInputs()` from the UIKit package tests.
  let document: Data

  func makeUIView(context: Context) -> UIStackView {
    let stack = UIStackView(arrangedSubviews: [
      platformField(text: "field A", identifier: Self.firstFieldID),
      editablePlayer(),
      platformField(text: "field B", identifier: Self.lastFieldID),
      UIView(),
    ])
    stack.axis = .vertical
    stack.alignment = .center
    stack.spacing = Self.spacing
    stack.isLayoutMarginsRelativeArrangement = true
    stack.directionalLayoutMargins.top = Self.topMargin
    // The trailing empty view takes the height left over, so the fields keep their own.
    stack.arrangedSubviews.last?.setContentHuggingPriority(.defaultLow - 1, for: .vertical)
    return stack
  }

  func updateUIView(_ view: UIStackView, context: Context) {}

  private func editablePlayer() -> RemoteComposeNativePlayerView {
    let player = RemoteComposeNativePlayerView(data: document)
    player.allowsDocumentTextEditing = true
    NSLayoutConstraint.activate([
      player.widthAnchor.constraint(equalToConstant: Self.playerSize.width),
      player.heightAnchor.constraint(equalToConstant: Self.playerSize.height),
    ])
    return player
  }

  private func platformField(text: String, identifier: String) -> UITextField {
    let field = UITextField()
    field.text = text
    field.accessibilityIdentifier = identifier
    field.borderStyle = .roundedRect
    field.autocorrectionType = .no
    field.autocapitalizationType = .none
    field.widthAnchor.constraint(equalToConstant: Self.playerSize.width).isActive = true
    return field
  }
}
