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

extension RemoteToggle: TitledToggle {}

/// `RemoteToggle(_:isOn:)` with a binding writes the document main's title toggle writes for the
/// binding's host variable, and code written against main's init still resolves to it. Expected
/// documents are main's (6a7899ba0) for `RemoteToggle(title, isOn: variable)`.
@Suite struct RemoteToggleBindingTests {
  /// An iPhone's width in points: a row of controls.
  private static let phoneWidth = 390.0
  /// Tall enough for one control row.
  private static let controlRowHeight = 100.0

  private static let flag = RemoteVariable("flag", default: false)
  private static let count = RemoteVariable("count", default: 3)
  private static let ssid = RemoteVariable("ssid", default: "Home")

  /// A matrix cell: a document built with a binding, and main's document for the same views with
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

    /// Base64 of the document main (6a7899ba0) writes for the same views with `RemoteToggle(title,
    /// isOn: variable)` in place of the binding, on a 390 x 100 canvas.
    var mainDocumentBase64: String {
      switch self {
      case .initiallyOn:
        """
        AASMAAEAAAABAAAAAAAAAAQABQAEAAABhgAGAAQAAABkBAcABD+AAAAADgAEAAACAIwAAAAqAAAAAYkAAAAqAAAA
        BAAAAARmbGFnkAAAACsAAAAGAAAAAwAAAAEAAAAqAAEAAmYAAAAsAAAABVdpLUZpZgAAAC0AAAADT2ZmxAAAAC4A
        AAAAAAAAAP8AAAD/////UQAAAC8AAAAHQYgAAP+AACH/gAAbQWAAAP+xAAP/sQAE/7EAA8QAAAAwAAAAAAAAAAAz
        eHiAXHh4gGYAAAAxAAAAAk9uxAAAADIAAAAAAAAAAP80x1n/MNFYyP/////Z/////v////8AAAABAAAABAAAACrJ
        /////cr////8/////wAAAAEAAAAEyf////vL////+v////8AAAABAAAAAgAAAAA72gAAAAEAAAAqAAAAAQAAACvW
        +gAAACwCAAAAAAAAAC0BAQHJ////+dD////4/////wAAACwAAAAu/4AALwAAAABDyAAA/////wABAAUAAAADf///
        /xAAAAADP4AAAMn////31tbK////9v////8AAAABAAAAAjpBQAAAAAAAAAAAAAAAAAAAEAAAAABCTAAAQwAAAABB
        +AAANkF4AABBeAAAQXgAAEF4AAAQAAAAAT+AAABDAAAAAT+AAADJ////9cr////0/////wAAAAEAAAAENwAAAAIA
        AAAwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABAAAAABP4AAAEMAAAABP4AAAMn////z1tbK////8v////8A
        AAABAAAABDpAAAAAQAAAAEAAAABAAAAANkFYAABBWAAAQVgAAEFYAAAQAAAAAEHYAABDAAAAAEHYAAA3AAAAAAAA
        AAAAAAAAAAAAAD+AAAA/gAAAP4AAAD+AAAAAAAAAyf////HW1tbW1tbW1sr////w/////wAAAAEAAAAEyf///+/L
        ////7v////8AAAABAAAAAgAAAAA72gAAAAEAAAAqAAAAAQAAACvW+gAAACwCAAAAAAAAADEBAQHJ////7dD////s
        /////wAAACwAAAAu/4AALwAAAABDyAAA/////wABAAUAAAADf////xAAAAADP4AAAMn////r1tbK////6v////8A
        AAADAAAAAjpBQAAAAAAAAAAAAAAAAAAAEAAAAABCTAAAQwAAAABB+AAANkF4AABBeAAAQXgAAEF4AAAQAAAAAT+A
        AABDAAAAAT+AAADJ////6cr////o/////wAAAAEAAAAENwAAAAIAAAAyAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
        AAAAABAAAAABP4AAAEMAAAABP4AAAMn////n1tbK////5v////8AAAABAAAABDpAAAAAQAAAAEAAAABAAAAANkFY
        AABBWAAAQVgAAEFYAAAQAAAAAEHYAABDAAAAAEHYAAA3AAAAAAAAAAAAAAAAAAAAAD+AAAA/gAAAP4AAAD+AAAAA
        AAAAyf///+XW1tbW1tbW1tbW1g==
        """
      case .emptyTitle:
        """
        AASMAAEAAAABAAAAAAAAAAQABQAEAAABhgAGAAQAAABkBAcABD+AAAAADgAEAAACAIwAAAAqAAAAAIkAAAAqAAAA
        BAAAAARmbGFnkAAAACsAAAAGAAAAAwAAAAEAAAAqAAEAAmYAAAAsAAAAAGYAAAAtAAAAA09mZsQAAAAuAAAAAAAA
        AAD/AAAA/////1EAAAAvAAAAB0GIAAD/gAAh/4AAG0FgAAD/sQAD/7EABP+xAAPEAAAAMAAAAAAAAAAAM3h4gFx4
        eIBmAAAAMQAAAAJPbsQAAAAyAAAAAAAAAAD/NMdZ/zDRWMj/////2f////7/////AAAAAQAAAAQAAAAqyf////3K
        /////P////8AAAABAAAABMn////7y/////r/////AAAAAQAAAAIAAAAAO9oAAAABAAAAKgAAAAEAAAAr1voAAAAs
        AgAAAAAAAAAtAQEByf////nQ////+P////8AAAAsAAAALv+AAC8AAAAAQ8gAAP////8AAQAFAAAAA3////8QAAAA
        Az+AAADJ////99bWyv////b/////AAAAAQAAAAI6QUAAAAAAAAAAAAAAAAAAABAAAAAAQkwAAEMAAAAAQfgAADZB
        eAAAQXgAAEF4AABBeAAAEAAAAAE/gAAAQwAAAAE/gAAAyf////XK////9P////8AAAABAAAABDcAAAACAAAAMAAA
        AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQAAAAAT+AAABDAAAAAT+AAADJ////89bWyv////L/////AAAAAQAA
        AAQ6QAAAAEAAAABAAAAAQAAAADZBWAAAQVgAAEFYAABBWAAAEAAAAABB2AAAQwAAAABB2AAANwAAAAAAAAAAAAAA
        AAAAAAA/gAAAP4AAAD+AAAA/gAAAAAAAAMn////x1tbW1tbW1tbK////8P////8AAAABAAAABMn////vy////+7/
        ////AAAAAQAAAAIAAAAAO9oAAAABAAAAKgAAAAEAAAAr1voAAAAsAgAAAAAAAAAxAQEByf///+3Q////7P////8A
        AAAsAAAALv+AAC8AAAAAQ8gAAP////8AAQAFAAAAA3////8QAAAAAz+AAADJ////69bWyv///+r/////AAAAAwAA
        AAI6QUAAAAAAAAAAAAAAAAAAABAAAAAAQkwAAEMAAAAAQfgAADZBeAAAQXgAAEF4AABBeAAAEAAAAAE/gAAAQwAA
        AAE/gAAAyf///+nK////6P////8AAAABAAAABDcAAAACAAAAMgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQ
        AAAAAT+AAABDAAAAAT+AAADJ////59bWyv///+b/////AAAAAQAAAAQ6QAAAAEAAAABAAAAAQAAAADZBWAAAQVgA
        AEFYAABBWAAAEAAAAABB2AAAQwAAAABB2AAANwAAAAAAAAAAAAAAAAAAAAA/gAAAP4AAAD+AAAA/gAAAAAAAAMn/
        ///l1tbW1tbW1tbW1tY=
        """
      case .interpolatedTitle:
        """
        AASMAAEAAAABAAAAAAAAAAQABQAEAAABhgAGAAQAAABkBAcABD+AAAAADgAEAAACAIwAAAAqAAAAAIkAAAAqAAAA
        BAAAAARmbGFnkAAAACsAAAAGAAAAAwAAAAEAAAAqAAEAAmYAAAAsAAAABldpLUZpIIwAAAAtAAAAA4kAAAAtAAAA
        BAAAAAVjb3VudIcAAAAu/4AALQAKAAAAAAAHiAAAAC8AAAAsAAAALmYAAAAwAAAAA09mZsQAAAAxAAAAAAAAAAD/
        AAAA/////1EAAAAyAAAAB0GIAAD/gAAh/4AAG0FgAAD/sQAD/7EABP+xAAPEAAAAMwAAAAAAAAAAM3h4gFx4eIBm
        AAAANAAAAAJPbsQAAAA1AAAAAAAAAAD/NMdZ/zDRWMj/////2f////7/////AAAAAQAAAAQAAAAqyf////3K////
        /P////8AAAABAAAABMn////7y/////r/////AAAAAQAAAAIAAAAAO9oAAAABAAAAKgAAAAEAAAAr1voAAAAvAgAA
        AAAAAAAwAQEByf////nQ////+P////8AAAAvAAAAMf+AADIAAAAAQ8gAAP////8AAQAFAAAAA3////8QAAAAAz+A
        AADJ////99bWyv////b/////AAAAAQAAAAI6QUAAAAAAAAAAAAAAAAAAABAAAAAAQkwAAEMAAAAAQfgAADZBeAAA
        QXgAAEF4AABBeAAAEAAAAAE/gAAAQwAAAAE/gAAAyf////XK////9P////8AAAABAAAABDcAAAACAAAAMwAAAAAA
        AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQAAAAAT+AAABDAAAAAT+AAADJ////89bWyv////L/////AAAAAQAAAAQ6
        QAAAAEAAAABAAAAAQAAAADZBWAAAQVgAAEFYAABBWAAAEAAAAABB2AAAQwAAAABB2AAANwAAAAAAAAAAAAAAAAAA
        AAA/gAAAP4AAAD+AAAA/gAAAAAAAAMn////x1tbW1tbW1tbK////8P////8AAAABAAAABMn////vy////+7/////
        AAAAAQAAAAIAAAAAO9oAAAABAAAAKgAAAAEAAAAr1voAAAAvAgAAAAAAAAA0AQEByf///+3Q////7P////8AAAAv
        AAAAMf+AADIAAAAAQ8gAAP////8AAQAFAAAAA3////8QAAAAAz+AAADJ////69bWyv///+r/////AAAAAwAAAAI6
        QUAAAAAAAAAAAAAAAAAAABAAAAAAQkwAAEMAAAAAQfgAADZBeAAAQXgAAEF4AABBeAAAEAAAAAE/gAAAQwAAAAE/
        gAAAyf///+nK////6P////8AAAABAAAABDcAAAACAAAANQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQAAAA
        AT+AAABDAAAAAT+AAADJ////59bWyv///+b/////AAAAAQAAAAQ6QAAAAEAAAABAAAAAQAAAADZBWAAAQVgAAEFY
        AABBWAAAEAAAAABB2AAAQwAAAABB2AAANwAAAAAAAAAAAAAAAAAAAAA/gAAAP4AAAD+AAAA/gAAAAAAAAMn////l
        1tbW1tbW1tbW1tY=
        """
      case .hostStringTitle:
        """
        AASMAAEAAAABAAAAAAAAAAQABQAEAAABhgAGAAQAAABkBAcABD+AAAAADgAEAAACAIwAAAAqAAAAAIkAAAAqAAAA
        BAAAAARmbGFnkAAAACsAAAAGAAAAAwAAAAEAAAAqAAEAAmYAAAAsAAAABEhvbWWJAAAALAAAAAAAAAAEc3NpZGYA
        AAAtAAAAA09mZsQAAAAuAAAAAAAAAAD/AAAA/////1EAAAAvAAAAB0GIAAD/gAAh/4AAG0FgAAD/sQAD/7EABP+x
        AAPEAAAAMAAAAAAAAAAAM3h4gFx4eIBmAAAAMQAAAAJPbsQAAAAyAAAAAAAAAAD/NMdZ/zDRWMj/////2f////7/
        ////AAAAAQAAAAQAAAAqyf////3K/////P////8AAAABAAAABMn////7y/////r/////AAAAAQAAAAIAAAAAO9oA
        AAABAAAAKgAAAAEAAAAr1voAAAAsAgAAAAAAAAAtAQEByf////nQ////+P////8AAAAsAAAALv+AAC8AAAAAQ8gA
        AP////8AAQAFAAAAA3////8QAAAAAz+AAADJ////99bWyv////b/////AAAAAQAAAAI6QUAAAAAAAAAAAAAAAAAA
        ABAAAAAAQkwAAEMAAAAAQfgAADZBeAAAQXgAAEF4AABBeAAAEAAAAAE/gAAAQwAAAAE/gAAAyf////XK////9P//
        //8AAAABAAAABDcAAAACAAAAMAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQAAAAAT+AAABDAAAAAT+AAADJ
        ////89bWyv////L/////AAAAAQAAAAQ6QAAAAEAAAABAAAAAQAAAADZBWAAAQVgAAEFYAABBWAAAEAAAAABB2AAA
        QwAAAABB2AAANwAAAAAAAAAAAAAAAAAAAAA/gAAAP4AAAD+AAAA/gAAAAAAAAMn////x1tbW1tbW1tbK////8P//
        //8AAAABAAAABMn////vy////+7/////AAAAAQAAAAIAAAAAO9oAAAABAAAAKgAAAAEAAAAr1voAAAAsAgAAAAAA
        AAAxAQEByf///+3Q////7P////8AAAAsAAAALv+AAC8AAAAAQ8gAAP////8AAQAFAAAAA3////8QAAAAAz+AAADJ
        ////69bWyv///+r/////AAAAAwAAAAI6QUAAAAAAAAAAAAAAAAAAABAAAAAAQkwAAEMAAAAAQfgAADZBeAAAQXgA
        AEF4AABBeAAAEAAAAAE/gAAAQwAAAAE/gAAAyf///+nK////6P////8AAAABAAAABDcAAAACAAAAMgAAAAAAAAAA
        AAAAAAAAAAAAAAAAAAAAAAAAAAAQAAAAAT+AAABDAAAAAT+AAADJ////59bWyv///+b/////AAAAAQAAAAQ6QAAA
        AEAAAABAAAAAQAAAADZBWAAAQVgAAEFYAABBWAAAEAAAAABB2AAAQwAAAABB2AAANwAAAAAAAAAAAAAAAAAAAAA/
        gAAAP4AAAD+AAAA/gAAAAAAAAMn////l1tbW1tbW1tbW1tY=
        """
      case .twoTogglesOnOneBinding:
        """
        AASMAAEAAAABAAAAAAAAAAQABQAEAAABhgAGAAQAAABkBAcABD+AAAAADgAEAAACAIwAAAAqAAAAAIkAAAAqAAAA
        BAAAAARmbGFnkAAAACsAAAAGAAAAAwAAAAEAAAAqAAEAAmYAAAAsAAAABVdpLUZpZgAAAC0AAAADT2ZmxAAAAC4A
        AAAAAAAAAP8AAAD/////UQAAAC8AAAAHQYgAAP+AACH/gAAbQWAAAP+xAAP/sQAE/7EAA8QAAAAwAAAAAAAAAAAz
        eHiAXHh4gGYAAAAxAAAAAk9uxAAAADIAAAAAAAAAAP80x1n/MNFYZgAAADMAAAAIV2lyZWxlc3PI/////8z////+
        /////wAAAAIAAAAEAAAAAMn////92f////z/////AAAAAQAAAAQAAAAqyf////vK////+v////8AAAABAAAABMn/
        ///5y/////j/////AAAAAQAAAAIAAAAAO9oAAAABAAAAKgAAAAEAAAAr1voAAAAsAgAAAAAAAAAtAQEByf////fQ
        ////9v////8AAAAsAAAALv+AAC8AAAAAQ8gAAP////8AAQAFAAAAA3////8QAAAAAz+AAADJ////9dbWyv////T/
        ////AAAAAQAAAAI6QUAAAAAAAAAAAAAAAAAAABAAAAAAQkwAAEMAAAAAQfgAADZBeAAAQXgAAEF4AABBeAAAEAAA
        AAE/gAAAQwAAAAE/gAAAyf////PK////8v////8AAAABAAAABDcAAAACAAAAMAAAAAAAAAAAAAAAAAAAAAAAAAAA
        AAAAAAAAAAAQAAAAAT+AAABDAAAAAT+AAADJ////8dbWyv////D/////AAAAAQAAAAQ6QAAAAEAAAABAAAAAQAAA
        ADZBWAAAQVgAAEFYAABBWAAAEAAAAABB2AAAQwAAAABB2AAANwAAAAAAAAAAAAAAAAAAAAA/gAAAP4AAAD+AAAA/
        gAAAAAAAAMn////v1tbW1tbW1tbK////7v////8AAAABAAAABMn////ty////+z/////AAAAAQAAAAIAAAAAO9oA
        AAABAAAAKgAAAAEAAAAr1voAAAAsAgAAAAAAAAAxAQEByf///+vQ////6v////8AAAAsAAAALv+AAC8AAAAAQ8gA
        AP////8AAQAFAAAAA3////8QAAAAAz+AAADJ////6dbWyv///+j/////AAAAAwAAAAI6QUAAAAAAAAAAAAAAAAAA
        ABAAAAAAQkwAAEMAAAAAQfgAADZBeAAAQXgAAEF4AABBeAAAEAAAAAE/gAAAQwAAAAE/gAAAyf///+fK////5v//
        //8AAAABAAAABDcAAAACAAAAMgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQAAAAAT+AAABDAAAAAT+AAADJ
        ////5dbWyv///+T/////AAAAAQAAAAQ6QAAAAEAAAABAAAAAQAAAADZBWAAAQVgAAEFYAABBWAAAEAAAAABB2AAA
        QwAAAABB2AAANwAAAAAAAAAAAAAAAAAAAAA/gAAAP4AAAD+AAAA/gAAAAAAAAMn////j1tbW1tbW1tbW1tn////i
        /////wAAAAEAAAAEAAAAKsn////hyv///+D/////AAAAAQAAAATJ////38v////e/////wAAAAEAAAACAAAAADva
        AAAAAQAAACoAAAABAAAAK9b6AAAAMwIAAAAAAAAALQEBAcn////d0P///9z/////AAAAMwAAAC7/gAAvAAAAAEPI
        AAD/////AAEABQAAAAN/////EAAAAAM/gAAAyf///9vW1sr////a/////wAAAAEAAAACOkFAAAAAAAAAAAAAAAAA
        AAAQAAAAAEJMAABDAAAAAEH4AAA2QXgAAEF4AABBeAAAQXgAABAAAAABP4AAAEMAAAABP4AAAMn////Zyv///9j/
        ////AAAAAQAAAAQ3AAAAAgAAADAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAAAAE/gAAAQwAAAAE/gAAA
        yf///9fW1sr////W/////wAAAAEAAAAEOkAAAABAAAAAQAAAAEAAAAA2QVgAAEFYAABBWAAAQVgAABAAAAAAQdgA
        AEMAAAAAQdgAADcAAAAAAAAAAAAAAAAAAAAAP4AAAD+AAAA/gAAAP4AAAAAAAADJ////1dbW1tbW1tbWyv///9T/
        ////AAAAAQAAAATJ////08v////S/////wAAAAEAAAACAAAAADvaAAAAAQAAACoAAAABAAAAK9b6AAAAMwIAAAAA
        AAAAMQEBAcn////R0P///9D/////AAAAMwAAAC7/gAAvAAAAAEPIAAD/////AAEABQAAAAN/////EAAAAAM/gAAA
        yf///8/W1sr////O/////wAAAAMAAAACOkFAAAAAAAAAAAAAAAAAAAAQAAAAAEJMAABDAAAAAEH4AAA2QXgAAEF4
        AABBeAAAQXgAABAAAAABP4AAAEMAAAABP4AAAMn////Nyv///8z/////AAAAAQAAAAQ3AAAAAgAAADIAAAAAAAAA
        AAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAAAAE/gAAAQwAAAAE/gAAAyf///8vW1sr////K/////wAAAAEAAAAEOkAA
        AABAAAAAQAAAAEAAAAA2QVgAAEFYAABBWAAAQVgAABAAAAAAQdgAAEMAAAAAQdgAADcAAAAAAAAAAAAAAAAAAAAA
        P4AAAD+AAAA/gAAAP4AAAAAAAADJ////ydbW1tbW1tbW1tbW1tY=
        """
      case .disabled:
        """
        AASMAAEAAAABAAAAAAAAAAQABQAEAAABhgAGAAQAAABkBAcABD+AAAAADgAEAAACAIwAAAAqAAAAAIkAAAAqAAAA
        BAAAAARmbGFnZgAAACsAAAAFV2ktRmlmAAAALAAAAANPZmbEAAAALQAAAAAAAAAATTw8Q03r6/VRAAAALgAAAAdB
        iAAA/4AAIf+AABtBYAAA/7EAA/+xAAT/sQADxAAAAC8AAAAAAAAAADN4eIBceHiAZgAAADAAAAACT27EAAAAMQAA
        AAAAAAAAH3Z2gD12doDI/////9n////+/////wAAAAEAAAAEAAAAKsn////9yv////z/////AAAAAQAAAATJ////
        +8v////6/////wAAAAEAAAACAAAAAPoAAAArAgAAAAAAAAAsAQEAyf////nQ////+P////8AAAArAAAALf+AAC4A
        AAAAQ8gAAP////8AAQAFAAAAA3////8QAAAAAz+AAADJ////99bWyv////b/////AAAAAQAAAAI6QUAAAAAAAAAA
        AAAAAAAAABAAAAAAQkwAAEMAAAAAQfgAADZBeAAAQXgAAEF4AABBeAAAEAAAAAE/gAAAQwAAAAE/gAAAyf////XK
        ////9P////8AAAABAAAABDcAAAACAAAALwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQAAAAAT+AAABDAAAA
        AT+AAADJ////89bWyv////L/////AAAAAQAAAAQ6QAAAAEAAAABAAAAAQAAAADZBWAAAQVgAAEFYAABBWAAAEAAA
        AABB2AAAQwAAAABB2AAANwAAAAAAAAAAAAAAAAAAAAA/gAAAP4AAAD+AAAA/gAAAAAAAAMn////x1tbW1tbW1tbK
        ////8P////8AAAABAAAABMn////vy////+7/////AAAAAQAAAAIAAAAA+gAAACsCAAAAAAAAADABAQDJ////7dD/
        ///s/////wAAACsAAAAt/4AALgAAAABDyAAA/////wABAAUAAAADf////xAAAAADP4AAAMn////r1tbK////6v//
        //8AAAADAAAAAjpBQAAAAAAAAAAAAAAAAAAAEAAAAABCTAAAQwAAAABB+AAANkF4AABBeAAAQXgAAEF4AAAQAAAA
        AT+AAABDAAAAAT+AAADJ////6cr////o/////wAAAAEAAAAENwAAAAIAAAAxAAAAAAAAAAAAAAAAAAAAAAAAAAAA
        AAAAAAAAABAAAAABP4AAAEMAAAABP4AAAMn////n1tbK////5v////8AAAABAAAABDpAAAAAQAAAAEAAAABAAAAA
        NkFYAABBWAAAQVgAAEFYAAAQAAAAAEHYAABDAAAAAEHYAAA3AAAAAAAAAAAAAAAAAAAAAD+AAAA/gAAAP4AAAD+A
        AAAAAAAAyf///+XW1tbW1tbW1tbW1g==
        """
      case .bindingThroughChildViews: RemoteAppleUITests.mainToggleDocumentBase64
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
    let expected = try #require(
      Data(base64Encoded: cell.mainDocumentBase64, options: .ignoreUnknownCharacters))

    #expect(try Self.document { cell.content } == expected)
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
