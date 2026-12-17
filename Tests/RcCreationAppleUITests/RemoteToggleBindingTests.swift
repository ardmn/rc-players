import CryptoKit
import Foundation
import RcCreation
import RcCreationAppleUI
import Testing

/// A child that shows a titled switch for a value its owner passes.
private struct WifiRow: RemoteView {
  @RemoteBinding var isOn: RemoteBool

  var body: some RemoteView { RemoteToggle("Wi-Fi", isOn: $isOn) }
}

/// A child that passes its binding on to ``WifiRow``.
private struct WifiSection: RemoteView {
  @RemoteBinding var isOn: RemoteBool

  var body: some RemoteView { WifiRow(isOn: $isOn) }
}

/// A client's protocol over the title toggle, whose `isOn` type is an associated type.
private protocol TitledToggle {
  associatedtype IsOn
  init(_ title: RemoteString, isOn: IsOn)
}

// Known limitation: with two `init(_:isOn:)`, Swift no longer infers `IsOn`, so the client names it.
extension RemoteToggle: TitledToggle {
  typealias IsOn = RemoteVariable<Bool>
}

/// `RemoteToggle(_:isOn:)` with a binding writes the document main's title toggle writes for the
/// binding's host variable, and code written against main's init still resolves to it. Expected
/// digests are of the documents main (6a7899ba0) writes with `RemoteToggle(title, isOn: variable)`.
@Suite struct RemoteToggleBindingTests {
  /// An iPhone's width in points: a row of controls.
  private static let phoneWidth = 390.0
  /// Tall enough for one control row.
  private static let controlRowHeight = 100.0

  private static let flag = RemoteVariable("flag", default: false)
  private static let count = RemoteVariable("count", default: 3)
  private static let ssid = RemoteVariable("ssid", default: "Home")

  /// SHA-256 of main's 1133-byte document for `RemoteToggle("Wi-Fi", isOn: flag)`.
  private static let mainWifiToggleSHA256 =
    "f7059ad7472392a4788e4b9d1c1bfb6fa20242e3242e1151e185f02c46af1088"

  /// A matrix cell: a document built with a binding, and the digest of main's document built with
  /// the binding's variable in its place.
  enum Cell: String, CaseIterable, Sendable {
    case initiallyOn, emptyTitle, interpolatedTitle, hostStringTitle, twoTogglesOnOneBinding
    case bindingThroughChildViews, disabled

    @RemoteViewBuilder var content: some RemoteView {
      let isOn = RemoteBinding(RemoteToggleBindingTests.flag)
      switch self {
      case .initiallyOn: RemoteToggle("Wi-Fi", isOn: RemoteBinding(.init("flag", default: true)))
      case .emptyTitle: RemoteToggle("", isOn: isOn)
      case .interpolatedTitle: RemoteToggle("Wi-Fi \(RemoteToggleBindingTests.count)", isOn: isOn)
      case .hostStringTitle: RemoteToggle(RemoteString(RemoteToggleBindingTests.ssid), isOn: isOn)
      case .twoTogglesOnOneBinding:
        RemoteVStack {
          RemoteToggle("Wi-Fi", isOn: isOn)
          RemoteToggle("Wireless", isOn: isOn)
        }
      case .bindingThroughChildViews: WifiSection(isOn: isOn)
      case .disabled: RemoteToggle("Wi-Fi", isOn: isOn).disabled()
      }
    }

    var mainSHA256: String {
      switch self {
      case .initiallyOn: "3dc7764e2cd2f2385ceaeb680d45ff7b7b29ac567c0cc2ce79a8d65a59738b1f"
      case .emptyTitle: "df10a7158fbaee4378b8b7bebaa2bef06e3d9b08e4bc23250e4cc14625ce1f74"
      case .interpolatedTitle: "4dc3922cf495260c3c7a1cb72ed056d6d5ee6d700401148a30aaabc009e675ae"
      case .hostStringTitle: "8e553957915708585d50dbafbb54f555ec0dd20bb7bf95e70ea6a0531b9d5c7f"
      case .twoTogglesOnOneBinding:
        "7a00dfcd96d2b53d72232d90c8d4886031efb2d73edb48b0a92013e12a1698c8"
      case .bindingThroughChildViews: RemoteToggleBindingTests.mainWifiToggleSHA256
      case .disabled: "8425982c5690ae2ab4de7f7df6f0f4a0bdd602f5de2d3ddba02ac95c83feccce"
      }
    }
  }

  /// The hex SHA-256 of the document `content` writes on a control row.
  private static func documentSHA256(@RemoteViewBuilder _ content: () -> some RemoteView) throws
    -> String
  {
    let document = try RemoteDocument(
      width: phoneWidth, height: controlRowHeight, content: content
    ).encodedData()
    return SHA256.hash(data: document).map { String(format: "%02x", $0) }.joined()
  }

  @Test(arguments: Cell.allCases)
  func aBindingToggleWritesMainsDocument(cell: Cell) throws {
    #expect(try Self.documentSHA256 { cell.content } == cell.mainSHA256)
  }

  /// Each reference to `RemoteToggle.init` that compiles on main still names main's init: each
  /// is called with a `RemoteVariable<Bool>`, which only main's init takes.
  @Test func existingInitReferencesKeepMainsInit() throws {
    func make<Toggle: RemoteView>(
      _ makeToggle: (RemoteString, RemoteVariable<Bool>) -> Toggle
    ) -> Toggle {
      makeToggle("Wi-Fi", Self.flag)
    }
    let labelled = RemoteToggle.init(_:isOn:)
    let bare = RemoteToggle.init
    let typed: (RemoteString, RemoteVariable<Bool>) -> RemoteToggle = RemoteToggle.init
    let shorthand: RemoteToggle = .init("Wi-Fi", isOn: Self.flag)

    let toggles = [
      labelled("Wi-Fi", Self.flag),
      bare("Wi-Fi", Self.flag),
      typed("Wi-Fi", Self.flag),
      make(RemoteToggle.init),
      shorthand,
      RemoteToggle("Wi-Fi", isOn: .init("flag", default: false)),
    ]

    for toggle in toggles {
      #expect(try Self.documentSHA256 { toggle } == Self.mainWifiToggleSHA256)
    }
  }

  @Test func aClientProtocolThatNamesItsIsOnTypeBuildsMainsToggle() throws {
    func make<Toggle: TitledToggle & RemoteView>(_: Toggle.Type, isOn: Toggle.IsOn) -> Toggle {
      Toggle("Wi-Fi", isOn: isOn)
    }

    let toggle = make(RemoteToggle.self, isOn: Self.flag)

    #expect(try Self.documentSHA256 { toggle } == Self.mainWifiToggleSHA256)
  }

  @Test func aReferenceTypedWithABindingNamesTheBindingInit() throws {
    let viaBinding: (RemoteString, RemoteBinding<RemoteBool>) -> RemoteToggle = RemoteToggle.init

    let toggle = viaBinding("Wi-Fi", RemoteBinding(Self.flag))

    #expect(try Self.documentSHA256 { toggle } == Self.mainWifiToggleSHA256)
  }
}
