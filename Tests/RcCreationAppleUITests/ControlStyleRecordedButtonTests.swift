import RcCreation
import RcCreationAppleUI
import Testing

@Suite struct ControlStyleRecordedButtonTests {
  @Test(arguments: RecordedButtonScene.all)
  func aButtonInOneStyleWritesTheDocumentItWroteBeforeChains(scene: RecordedButtonScene) throws {
    let digest = try scene.document.encode().digest

    #expect(digest == RecordedButtonScene.recordedDigests[scene.testDescription])
  }
}

/// Buttons in one style, or in none, as they were written before styles could stand in each other.
struct RecordedButtonScene: CustomTestStringConvertible, Sendable {
  enum Style: CaseIterable {
    case none, plain, borderless, bordered, borderedProminent
    case clientsLabel, clientsPadding, clientsBackground, clientsBordered
  }

  /// Every sort of button beside each other, or below each other, or one with an unusual label, or
  /// a button in the label of another.
  enum Content: CaseIterable {
    case row, column, emptyLabelInRow, spacerLabelInRow, buttonInLabel
  }

  let style: Style
  let content: Content

  private static let action = RemoteAction.host("go")

  static let all = Style.allCases.flatMap { style in
    Content.allCases.map { RecordedButtonScene(style: style, content: $0) }
  }

  var testDescription: String { "\(style)-\(content)" }

  var document: RemoteDocument { RemoteDocument.stateTestScreen { styledContent } }

  @RemoteViewBuilder private var styledContent: some RemoteView {
    switch style {
    case .none: buttons
    case .plain: buttons.buttonStyle(.plain)
    case .borderless: buttons.buttonStyle(.borderless)
    case .bordered: buttons.buttonStyle(.bordered)
    case .borderedProminent: buttons.buttonStyle(.borderedProminent)
    case .clientsLabel: buttons.buttonStyle(ClientsLabelStyle())
    case .clientsPadding: buttons.buttonStyle(ClientsPaddingStyle())
    case .clientsBackground: buttons.buttonStyle(ClientsBackgroundStyle())
    case .clientsBordered: buttons.buttonStyle(ClientsBorderedStyle())
    }
  }

  @RemoteViewBuilder private var buttons: some RemoteView {
    switch content {
    case .row: RemoteHStack { everySortOfButton }
    case .column: RemoteVStack { everySortOfButton }
    case .emptyLabelInRow:
      RemoteHStack {
        RemoteText("Before")
        RemoteButton(action: Self.action) {}
        RemoteText("After")
      }
    case .spacerLabelInRow:
      RemoteHStack {
        RemoteText("Before")
        RemoteButton(action: Self.action) { RemoteSpacer() }
        RemoteText("After")
      }
    case .buttonInLabel:
      RemoteButton(action: Self.action) { RemoteButton("Go", action: Self.action) }
    }
  }

  @RemoteViewBuilder private var everySortOfButton: some RemoteView {
    let button = RemoteButton("Go", action: Self.action)
    button
    RemoteButton("Go", role: .destructive, action: Self.action)
    button.disabled()
    button.controlSize(.small)
    button.appleTheme(.iOS27)
    button.tint(.red)
  }
}

private struct ClientsLabelStyle: RemoteButtonStyle {
  func makeBody(configuration: Configuration) -> some RemoteView { configuration.label }
}

private struct ClientsPaddingStyle: RemoteButtonStyle {
  func makeBody(configuration: Configuration) -> some RemoteView { configuration.label.padding(4) }
}

private struct ClientsBackgroundStyle: RemoteButtonStyle {
  func makeBody(configuration: Configuration) -> some RemoteView {
    configuration.label.background(configuration.isEnabled ? .red : .blue)
  }
}

private struct ClientsBorderedStyle: RemoteButtonStyle {
  func makeBody(configuration: Configuration) -> some RemoteView {
    RemoteBorderedButtonStyle().makeBody(configuration: configuration).padding(4)
  }
}

extension RecordedButtonScene {
  /// The digest of each scene's document. This file uses nothing newer than the recording,
  /// so it also runs on the commit before the chains.
  static let recordedDigests: [String: String] = [
    "none-row": "c703da4e70d936b6",
    "none-column": "90c08935e8d558e0",
    "none-emptyLabelInRow": "56b16c5aa4452b5c",
    "none-spacerLabelInRow": "b4549a10fd8ea329",
    "none-buttonInLabel": "31932e9ad1f73e19",
    "plain-row": "c703da4e70d936b6",
    "plain-column": "90c08935e8d558e0",
    "plain-emptyLabelInRow": "56b16c5aa4452b5c",
    "plain-spacerLabelInRow": "b4549a10fd8ea329",
    "plain-buttonInLabel": "31932e9ad1f73e19",
    "borderless-row": "2f62d0470e2d36e2",
    "borderless-column": "ad62e82de587e4b8",
    "borderless-emptyLabelInRow": "2e22a1dc053011aa",
    "borderless-spacerLabelInRow": "3cf1520e4a9c53c0",
    "borderless-buttonInLabel": "c54508601b662c6d",
    "bordered-row": "ae3e7fb082fcb5eb",
    "bordered-column": "19878d041a8aa8e9",
    "bordered-emptyLabelInRow": "d737c0e6dd00fd1",
    "bordered-spacerLabelInRow": "7b1983a2e85b9c39",
    "bordered-buttonInLabel": "4fba07f685cdbc48",
    "borderedProminent-row": "5287621326bb3391",
    "borderedProminent-column": "e7e9cb06516039d9",
    "borderedProminent-emptyLabelInRow": "4c6238a306405811",
    "borderedProminent-spacerLabelInRow": "8dc8d2580362a0f9",
    "borderedProminent-buttonInLabel": "5db88c4f21b2166a",
    "clientsLabel-row": "c703da4e70d936b6",
    "clientsLabel-column": "90c08935e8d558e0",
    "clientsLabel-emptyLabelInRow": "2352941606392472",
    "clientsLabel-spacerLabelInRow": "b4549a10fd8ea329",
    "clientsLabel-buttonInLabel": "31932e9ad1f73e19",
    "clientsPadding-row": "caf9e12583ff2790",
    "clientsPadding-column": "ce5fed7fa8cd7696",
    "clientsPadding-emptyLabelInRow": "2352941606392472",
    "clientsPadding-spacerLabelInRow": "91721b2e29b6f7a5",
    "clientsPadding-buttonInLabel": "d488abc0f1edf80d",
    "clientsBackground-row": "81ccc43b8952cfca",
    "clientsBackground-column": "9cab9379004fd7ce",
    "clientsBackground-emptyLabelInRow": "2352941606392472",
    "clientsBackground-spacerLabelInRow": "f0e4c2f58841d46",
    "clientsBackground-buttonInLabel": "f07f2c7ac8834d45",
    "clientsBordered-row": "d2068cd833bbc29",
    "clientsBordered-column": "be3c3b69b0d000db",
    "clientsBordered-emptyLabelInRow": "5f9ba79bb82bf3f1",
    "clientsBordered-spacerLabelInRow": "f79d2f017da8a7f9",
    "clientsBordered-buttonInLabel": "daea002bb16d6f00",
  ]
}

extension [UInt8] {
  /// FNV-1a in 64 bits, in hexadecimal.
  var digest: String {
    let offsetBasis: UInt64 = 0xCBF2_9CE4_8422_2325
    let prime: UInt64 = 0x100_0000_01B3
    let hash = reduce(offsetBasis) { hash, byte in (hash ^ UInt64(byte)) &* prime }
    return String(hash, radix: 16)
  }
}
