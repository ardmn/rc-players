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
/// binding's host variable, and code written against main's init still resolves to it. The expected
/// documents are main's title init with that variable, pinned to main's bytes by
/// `RemoteAppleUITests.toggleWritesMainsDocument`.
@Suite struct RemoteToggleBindingTests {
  /// An iPhone's width in points: a row of controls.
  private static let phoneWidth = 390.0
  /// Tall enough for one control row.
  private static let controlRowHeight = 100.0

  private static let flag = RemoteVariable("flag", default: false)
  private static let count = RemoteVariable("count", default: 3)
  private static let ssid = RemoteVariable("ssid", default: "Home")

  /// A matrix cell: a document built with a binding, and the same document built with main's init
  /// and the binding's variable in its place.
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

    /// The same views written with main's init and the binding's variable.
    @RemoteViewBuilder var mainForm: some RemoteView {
      let flag = RemoteToggleBindingTests.flag
      switch self {
      case .initiallyOn: RemoteToggle("Wi-Fi", isOn: RemoteVariable("flag", default: true))
      case .emptyTitle: RemoteToggle("", isOn: flag)
      case .interpolatedTitle: RemoteToggle("Wi-Fi \(RemoteToggleBindingTests.count)", isOn: flag)
      case .hostStringTitle: RemoteToggle(RemoteString(RemoteToggleBindingTests.ssid), isOn: flag)
      case .twoTogglesOnOneBinding:
        RemoteVStack {
          RemoteToggle("Wi-Fi", isOn: flag)
          RemoteToggle("Wireless", isOn: flag)
        }
      case .bindingThroughChildViews: RemoteToggle("Wi-Fi", isOn: flag)
      case .disabled: RemoteToggle("Wi-Fi", isOn: flag).disabled()
      }
    }
  }

  /// The document `content` writes on a control row.
  private static func document(@RemoteViewBuilder _ content: () -> some RemoteView) throws -> Data {
    try RemoteDocument(width: phoneWidth, height: controlRowHeight, content: content).encodedData()
  }

  /// Main's 1133-byte document for `RemoteToggle("Wi-Fi", isOn: flag)` on a control row.
  private static func mainWifiToggleDocument() throws -> Data {
    try #require(
      Data(
        base64Encoded: RemoteAppleUITests.mainToggleDocumentBase64,
        options: .ignoreUnknownCharacters))
  }

  @Test(arguments: Cell.allCases)
  func aBindingToggleWritesMainsDocument(cell: Cell) throws {
    #expect(try Self.document { cell.content } == Self.document { cell.mainForm })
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
      #expect(try Self.document { toggle } == Self.mainWifiToggleDocument())
    }
  }

  @Test func aClientProtocolThatNamesItsIsOnTypeBuildsMainsToggle() throws {
    func make<Toggle: TitledToggle & RemoteView>(_: Toggle.Type, isOn: Toggle.IsOn) -> Toggle {
      Toggle("Wi-Fi", isOn: isOn)
    }

    let toggle = make(RemoteToggle.self, isOn: Self.flag)

    #expect(try Self.document { toggle } == Self.mainWifiToggleDocument())
  }

  @Test func aReferenceTypedWithABindingNamesTheBindingInit() throws {
    let viaBinding: (RemoteString, RemoteBinding<RemoteBool>) -> RemoteToggle = RemoteToggle.init

    let toggle = viaBinding("Wi-Fi", RemoteBinding(Self.flag))

    #expect(try Self.document { toggle } == Self.mainWifiToggleDocument())
  }
}
