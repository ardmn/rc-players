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
    /// isOn: variable)` in place of the binding, on a 390 x 100 canvas, except the toggle
    /// expression.
    var mainDocumentBase64: String {
      switch self {
      case .initiallyOn:
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABhgAGAAQAAABkBAcABD+AAACMAAAAKgAAAAGJAAAAKgAAAAQAAAAEZmxh
        Z5AAAAArAAAABwAAAAMAAAAqAAEAFAABABCQAAAALAAAABcAAAAFAAAAKgABABQAAQAQAAAAAQABAAtmAAAALQAA
        AAVXaS1GaWYAAAAuAAAAA09mZsQAAAAvAAAAAAAAAAD/AAAA/////1EAAAAwAAAAB0GIAAD/gAAh/4AAG0FgAAD/
        sQAD/7EABP+xAAPEAAAAMQAAAAAAAAAAM3h4gFx4eIBmAAAAMgAAAAJPbsQAAAAzAAAAAAAAAAD/NMdZ/zDRWMj/
        ////2f////7/////AAAAAQAAAAQAAAAryf////3K/////P////8AAAABAAAABMn////7y/////r/////AAAAAQAA
        AAIAAAAAO9oAAAABAAAAKgAAAAEAAAAs1voAAAAtAgAAAAAAAAAuAQEByf////nQ////+P////8AAAAtAAAAL/+A
        ADAAAAAAQ8gAAP////8AAQAFAAAAA3////8QAAAAAz+AAADJ////99bWyv////b/////AAAAAQAAAAI6QUAAAAAA
        AAAAAAAAAAAAABAAAAAAQkwAAEMAAAAAQfgAADZBeAAAQXgAAEF4AABBeAAAEAAAAAE/gAAAQwAAAAE/gAAAyf//
        //XK////9P////8AAAABAAAABDcAAAACAAAAMQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQAAAAAT+AAABD
        AAAAAT+AAADJ////89bWyv////L/////AAAAAQAAAAQ6QAAAAEAAAABAAAAAQAAAADZBWAAAQVgAAEFYAABBWAAA
        EAAAAABB2AAAQwAAAABB2AAANwAAAAAAAAAAAAAAAAAAAAA/gAAAP4AAAD+AAAA/gAAAAAAAAMn////x1tbW1tbW
        1tbK////8P////8AAAABAAAABMn////vy////+7/////AAAAAQAAAAIAAAAAO9oAAAABAAAAKgAAAAEAAAAs1voA
        AAAtAgAAAAAAAAAyAQEByf///+3Q////7P////8AAAAtAAAAL/+AADAAAAAAQ8gAAP////8AAQAFAAAAA3////8Q
        AAAAAz+AAADJ////69bWyv///+r/////AAAAAwAAAAI6QUAAAAAAAAAAAAAAAAAAABAAAAAAQkwAAEMAAAAAQfgA
        ADZBeAAAQXgAAEF4AABBeAAAEAAAAAE/gAAAQwAAAAE/gAAAyf///+nK////6P////8AAAABAAAABDcAAAACAAAA
        MwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQAAAAAT+AAABDAAAAAT+AAADJ////59bWyv///+b/////AAAA
        AQAAAAQ6QAAAAEAAAABAAAAAQAAAADZBWAAAQVgAAEFYAABBWAAAEAAAAABB2AAAQwAAAABB2AAANwAAAAAAAAAA
        AAAAAAAAAAA/gAAAP4AAAD+AAAA/gAAAAAAAAMn////l1tbW1tbW1tbW1tY=
        """
      case .emptyTitle:
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABhgAGAAQAAABkBAcABD+AAACMAAAAKgAAAACJAAAAKgAAAAQAAAAEZmxh
        Z5AAAAArAAAABwAAAAMAAAAqAAEAFAABABCQAAAALAAAABcAAAAFAAAAKgABABQAAQAQAAAAAQABAAtmAAAALQAA
        AABmAAAALgAAAANPZmbEAAAALwAAAAAAAAAA/wAAAP////9RAAAAMAAAAAdBiAAA/4AAIf+AABtBYAAA/7EAA/+x
        AAT/sQADxAAAADEAAAAAAAAAADN4eIBceHiAZgAAADIAAAACT27EAAAAMwAAAAAAAAAA/zTHWf8w0VjI/////9n/
        ///+/////wAAAAEAAAAEAAAAK8n////9yv////z/////AAAAAQAAAATJ////+8v////6/////wAAAAEAAAACAAAA
        ADvaAAAAAQAAACoAAAABAAAALNb6AAAALQIAAAAAAAAALgEBAcn////50P////j/////AAAALQAAAC//gAAwAAAA
        AEPIAAD/////AAEABQAAAAN/////EAAAAAM/gAAAyf////fW1sr////2/////wAAAAEAAAACOkFAAAAAAAAAAAAA
        AAAAAAAQAAAAAEJMAABDAAAAAEH4AAA2QXgAAEF4AABBeAAAQXgAABAAAAABP4AAAEMAAAABP4AAAMn////1yv//
        //T/////AAAAAQAAAAQ3AAAAAgAAADEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAAAAE/gAAAQwAAAAE/
        gAAAyf////PW1sr////y/////wAAAAEAAAAEOkAAAABAAAAAQAAAAEAAAAA2QVgAAEFYAABBWAAAQVgAABAAAAAA
        QdgAAEMAAAAAQdgAADcAAAAAAAAAAAAAAAAAAAAAP4AAAD+AAAA/gAAAP4AAAAAAAADJ////8dbW1tbW1tbWyv//
        //D/////AAAAAQAAAATJ////78v////u/////wAAAAEAAAACAAAAADvaAAAAAQAAACoAAAABAAAALNb6AAAALQIA
        AAAAAAAAMgEBAcn////t0P///+z/////AAAALQAAAC//gAAwAAAAAEPIAAD/////AAEABQAAAAN/////EAAAAAM/
        gAAAyf///+vW1sr////q/////wAAAAMAAAACOkFAAAAAAAAAAAAAAAAAAAAQAAAAAEJMAABDAAAAAEH4AAA2QXgA
        AEF4AABBeAAAQXgAABAAAAABP4AAAEMAAAABP4AAAMn////pyv///+j/////AAAAAQAAAAQ3AAAAAgAAADMAAAAA
        AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAAAAE/gAAAQwAAAAE/gAAAyf///+fW1sr////m/////wAAAAEAAAAE
        OkAAAABAAAAAQAAAAEAAAAA2QVgAAEFYAABBWAAAQVgAABAAAAAAQdgAAEMAAAAAQdgAADcAAAAAAAAAAAAAAAAA
        AAAAP4AAAD+AAAA/gAAAP4AAAAAAAADJ////5dbW1tbW1tbW1tbW
        """
      case .interpolatedTitle:
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABhgAGAAQAAABkBAcABD+AAACMAAAAKgAAAACJAAAAKgAAAAQAAAAEZmxh
        Z5AAAAArAAAABwAAAAMAAAAqAAEAFAABABCQAAAALAAAABcAAAAFAAAAKgABABQAAQAQAAAAAQABAAtmAAAALQAA
        AAZXaS1GaSCMAAAALgAAAAOJAAAALgAAAAQAAAAFY291bnSHAAAAL/+AAC4ACgAAAAAAB4gAAAAwAAAALQAAAC9m
        AAAAMQAAAANPZmbEAAAAMgAAAAAAAAAA/wAAAP////9RAAAAMwAAAAdBiAAA/4AAIf+AABtBYAAA/7EAA/+xAAT/
        sQADxAAAADQAAAAAAAAAADN4eIBceHiAZgAAADUAAAACT27EAAAANgAAAAAAAAAA/zTHWf8w0VjI/////9n////+
        /////wAAAAEAAAAEAAAAK8n////9yv////z/////AAAAAQAAAATJ////+8v////6/////wAAAAEAAAACAAAAADva
        AAAAAQAAACoAAAABAAAALNb6AAAAMAIAAAAAAAAAMQEBAcn////50P////j/////AAAAMAAAADL/gAAzAAAAAEPI
        AAD/////AAEABQAAAAN/////EAAAAAM/gAAAyf////fW1sr////2/////wAAAAEAAAACOkFAAAAAAAAAAAAAAAAA
        AAAQAAAAAEJMAABDAAAAAEH4AAA2QXgAAEF4AABBeAAAQXgAABAAAAABP4AAAEMAAAABP4AAAMn////1yv////T/
        ////AAAAAQAAAAQ3AAAAAgAAADQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAAAAE/gAAAQwAAAAE/gAAA
        yf////PW1sr////y/////wAAAAEAAAAEOkAAAABAAAAAQAAAAEAAAAA2QVgAAEFYAABBWAAAQVgAABAAAAAAQdgA
        AEMAAAAAQdgAADcAAAAAAAAAAAAAAAAAAAAAP4AAAD+AAAA/gAAAP4AAAAAAAADJ////8dbW1tbW1tbWyv////D/
        ////AAAAAQAAAATJ////78v////u/////wAAAAEAAAACAAAAADvaAAAAAQAAACoAAAABAAAALNb6AAAAMAIAAAAA
        AAAANQEBAcn////t0P///+z/////AAAAMAAAADL/gAAzAAAAAEPIAAD/////AAEABQAAAAN/////EAAAAAM/gAAA
        yf///+vW1sr////q/////wAAAAMAAAACOkFAAAAAAAAAAAAAAAAAAAAQAAAAAEJMAABDAAAAAEH4AAA2QXgAAEF4
        AABBeAAAQXgAABAAAAABP4AAAEMAAAABP4AAAMn////pyv///+j/////AAAAAQAAAAQ3AAAAAgAAADYAAAAAAAAA
        AAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAAAAE/gAAAQwAAAAE/gAAAyf///+fW1sr////m/////wAAAAEAAAAEOkAA
        AABAAAAAQAAAAEAAAAA2QVgAAEFYAABBWAAAQVgAABAAAAAAQdgAAEMAAAAAQdgAADcAAAAAAAAAAAAAAAAAAAAA
        P4AAAD+AAAA/gAAAP4AAAAAAAADJ////5dbW1tbW1tbW1tbW
        """
      case .hostStringTitle:
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABhgAGAAQAAABkBAcABD+AAACMAAAAKgAAAACJAAAAKgAAAAQAAAAEZmxh
        Z5AAAAArAAAABwAAAAMAAAAqAAEAFAABABCQAAAALAAAABcAAAAFAAAAKgABABQAAQAQAAAAAQABAAtmAAAALQAA
        AARIb21liQAAAC0AAAAAAAAABHNzaWRmAAAALgAAAANPZmbEAAAALwAAAAAAAAAA/wAAAP////9RAAAAMAAAAAdB
        iAAA/4AAIf+AABtBYAAA/7EAA/+xAAT/sQADxAAAADEAAAAAAAAAADN4eIBceHiAZgAAADIAAAACT27EAAAAMwAA
        AAAAAAAA/zTHWf8w0VjI/////9n////+/////wAAAAEAAAAEAAAAK8n////9yv////z/////AAAAAQAAAATJ////
        +8v////6/////wAAAAEAAAACAAAAADvaAAAAAQAAACoAAAABAAAALNb6AAAALQIAAAAAAAAALgEBAcn////50P//
        //j/////AAAALQAAAC//gAAwAAAAAEPIAAD/////AAEABQAAAAN/////EAAAAAM/gAAAyf////fW1sr////2////
        /wAAAAEAAAACOkFAAAAAAAAAAAAAAAAAAAAQAAAAAEJMAABDAAAAAEH4AAA2QXgAAEF4AABBeAAAQXgAABAAAAAB
        P4AAAEMAAAABP4AAAMn////1yv////T/////AAAAAQAAAAQ3AAAAAgAAADEAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
        AAAAAAAAEAAAAAE/gAAAQwAAAAE/gAAAyf////PW1sr////y/////wAAAAEAAAAEOkAAAABAAAAAQAAAAEAAAAA2
        QVgAAEFYAABBWAAAQVgAABAAAAAAQdgAAEMAAAAAQdgAADcAAAAAAAAAAAAAAAAAAAAAP4AAAD+AAAA/gAAAP4AA
        AAAAAADJ////8dbW1tbW1tbWyv////D/////AAAAAQAAAATJ////78v////u/////wAAAAEAAAACAAAAADvaAAAA
        AQAAACoAAAABAAAALNb6AAAALQIAAAAAAAAAMgEBAcn////t0P///+z/////AAAALQAAAC//gAAwAAAAAEPIAAD/
        ////AAEABQAAAAN/////EAAAAAM/gAAAyf///+vW1sr////q/////wAAAAMAAAACOkFAAAAAAAAAAAAAAAAAAAAQ
        AAAAAEJMAABDAAAAAEH4AAA2QXgAAEF4AABBeAAAQXgAABAAAAABP4AAAEMAAAABP4AAAMn////pyv///+j/////
        AAAAAQAAAAQ3AAAAAgAAADMAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAAAAE/gAAAQwAAAAE/gAAAyf//
        /+fW1sr////m/////wAAAAEAAAAEOkAAAABAAAAAQAAAAEAAAAA2QVgAAEFYAABBWAAAQVgAABAAAAAAQdgAAEMA
        AAAAQdgAADcAAAAAAAAAAAAAAAAAAAAAP4AAAD+AAAA/gAAAP4AAAAAAAADJ////5dbW1tbW1tbW1tbW
        """
      case .twoTogglesOnOneBinding:
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABhgAGAAQAAABkBAcABD+AAACMAAAAKgAAAACJAAAAKgAAAAQAAAAEZmxh
        Z5AAAAArAAAABwAAAAMAAAAqAAEAFAABABCQAAAALAAAABcAAAAFAAAAKgABABQAAQAQAAAAAQABAAtmAAAALQAA
        AAVXaS1GaWYAAAAuAAAAA09mZsQAAAAvAAAAAAAAAAD/AAAA/////1EAAAAwAAAAB0GIAAD/gAAh/4AAG0FgAAD/
        sQAD/7EABP+xAAPEAAAAMQAAAAAAAAAAM3h4gFx4eIBmAAAAMgAAAAJPbsQAAAAzAAAAAAAAAAD/NMdZ/zDRWGYA
        AAA0AAAACFdpcmVsZXNzyP/////M/////v////8AAAACAAAABAAAAADJ/////dn////8/////wAAAAEAAAAEAAAA
        K8n////7yv////r/////AAAAAQAAAATJ////+cv////4/////wAAAAEAAAACAAAAADvaAAAAAQAAACoAAAABAAAA
        LNb6AAAALQIAAAAAAAAALgEBAcn////30P////b/////AAAALQAAAC//gAAwAAAAAEPIAAD/////AAEABQAAAAN/
        ////EAAAAAM/gAAAyf////XW1sr////0/////wAAAAEAAAACOkFAAAAAAAAAAAAAAAAAAAAQAAAAAEJMAABDAAAA
        AEH4AAA2QXgAAEF4AABBeAAAQXgAABAAAAABP4AAAEMAAAABP4AAAMn////zyv////L/////AAAAAQAAAAQ3AAAA
        AgAAADEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAAAAE/gAAAQwAAAAE/gAAAyf////HW1sr////w////
        /wAAAAEAAAAEOkAAAABAAAAAQAAAAEAAAAA2QVgAAEFYAABBWAAAQVgAABAAAAAAQdgAAEMAAAAAQdgAADcAAAAA
        AAAAAAAAAAAAAAAAP4AAAD+AAAA/gAAAP4AAAAAAAADJ////79bW1tbW1tbWyv///+7/////AAAAAQAAAATJ////
        7cv////s/////wAAAAEAAAACAAAAADvaAAAAAQAAACoAAAABAAAALNb6AAAALQIAAAAAAAAAMgEBAcn////r0P//
        /+r/////AAAALQAAAC//gAAwAAAAAEPIAAD/////AAEABQAAAAN/////EAAAAAM/gAAAyf///+nW1sr////o////
        /wAAAAMAAAACOkFAAAAAAAAAAAAAAAAAAAAQAAAAAEJMAABDAAAAAEH4AAA2QXgAAEF4AABBeAAAQXgAABAAAAAB
        P4AAAEMAAAABP4AAAMn////nyv///+b/////AAAAAQAAAAQ3AAAAAgAAADMAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
        AAAAAAAAEAAAAAE/gAAAQwAAAAE/gAAAyf///+XW1sr////k/////wAAAAEAAAAEOkAAAABAAAAAQAAAAEAAAAA2
        QVgAAEFYAABBWAAAQVgAABAAAAAAQdgAAEMAAAAAQdgAADcAAAAAAAAAAAAAAAAAAAAAP4AAAD+AAAA/gAAAP4AA
        AAAAAADJ////49bW1tbW1tbW1tbZ////4v////8AAAABAAAABAAAACvJ////4cr////g/////wAAAAEAAAAEyf//
        /9/L////3v////8AAAABAAAAAgAAAAA72gAAAAEAAAAqAAAAAQAAACzW+gAAADQCAAAAAAAAAC4BAQHJ////3dD/
        ///c/////wAAADQAAAAv/4AAMAAAAABDyAAA/////wABAAUAAAADf////xAAAAADP4AAAMn////b1tbK////2v//
        //8AAAABAAAAAjpBQAAAAAAAAAAAAAAAAAAAEAAAAABCTAAAQwAAAABB+AAANkF4AABBeAAAQXgAAEF4AAAQAAAA
        AT+AAABDAAAAAT+AAADJ////2cr////Y/////wAAAAEAAAAENwAAAAIAAAAxAAAAAAAAAAAAAAAAAAAAAAAAAAAA
        AAAAAAAAABAAAAABP4AAAEMAAAABP4AAAMn////X1tbK////1v////8AAAABAAAABDpAAAAAQAAAAEAAAABAAAAA
        NkFYAABBWAAAQVgAAEFYAAAQAAAAAEHYAABDAAAAAEHYAAA3AAAAAAAAAAAAAAAAAAAAAD+AAAA/gAAAP4AAAD+A
        AAAAAAAAyf///9XW1tbW1tbW1sr////U/////wAAAAEAAAAEyf///9PL////0v////8AAAABAAAAAgAAAAA72gAA
        AAEAAAAqAAAAAQAAACzW+gAAADQCAAAAAAAAADIBAQHJ////0dD////Q/////wAAADQAAAAv/4AAMAAAAABDyAAA
        /////wABAAUAAAADf////xAAAAADP4AAAMn////P1tbK////zv////8AAAADAAAAAjpBQAAAAAAAAAAAAAAAAAAA
        EAAAAABCTAAAQwAAAABB+AAANkF4AABBeAAAQXgAAEF4AAAQAAAAAT+AAABDAAAAAT+AAADJ////zcr////M////
        /wAAAAEAAAAENwAAAAIAAAAzAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABAAAAABP4AAAEMAAAABP4AAAMn/
        ///L1tbK////yv////8AAAABAAAABDpAAAAAQAAAAEAAAABAAAAANkFYAABBWAAAQVgAAEFYAAAQAAAAAEHYAABD
        AAAAAEHYAAA3AAAAAAAAAAAAAAAAAAAAAD+AAAA/gAAAP4AAAD+AAAAAAAAAyf///8nW1tbW1tbW1tbW1tbW
        """
      case .disabled:
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABhgAGAAQAAABkBAcABD+AAACMAAAAKgAAAACJAAAAKgAAAAQAAAAEZmxh
        Z5AAAAArAAAABwAAAAMAAAAqAAEAFAABABBmAAAALAAAAAVXaS1GaWYAAAAtAAAAA09mZsQAAAAuAAAAAAAAAABN
        PDxDTevr9VEAAAAvAAAAB0GIAAD/gAAh/4AAG0FgAAD/sQAD/7EABP+xAAPEAAAAMAAAAAAAAAAAM3h4gFx4eIBm
        AAAAMQAAAAJPbsQAAAAyAAAAAAAAAAAfdnaAPXZ2gMj/////2f////7/////AAAAAQAAAAQAAAAryf////3K////
        /P////8AAAABAAAABMn////7y/////r/////AAAAAQAAAAIAAAAA+gAAACwCAAAAAAAAAC0BAQDJ////+dD////4
        /////wAAACwAAAAu/4AALwAAAABDyAAA/////wABAAUAAAADf////xAAAAADP4AAAMn////31tbK////9v////8A
        AAABAAAAAjpBQAAAAAAAAAAAAAAAAAAAEAAAAABCTAAAQwAAAABB+AAANkF4AABBeAAAQXgAAEF4AAAQAAAAAT+A
        AABDAAAAAT+AAADJ////9cr////0/////wAAAAEAAAAENwAAAAIAAAAwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
        AAAAABAAAAABP4AAAEMAAAABP4AAAMn////z1tbK////8v////8AAAABAAAABDpAAAAAQAAAAEAAAABAAAAANkFY
        AABBWAAAQVgAAEFYAAAQAAAAAEHYAABDAAAAAEHYAAA3AAAAAAAAAAAAAAAAAAAAAD+AAAA/gAAAP4AAAD+AAAAA
        AAAAyf////HW1tbW1tbW1sr////w/////wAAAAEAAAAEyf///+/L////7v////8AAAABAAAAAgAAAAD6AAAALAIA
        AAAAAAAAMQEBAMn////t0P///+z/////AAAALAAAAC7/gAAvAAAAAEPIAAD/////AAEABQAAAAN/////EAAAAAM/
        gAAAyf///+vW1sr////q/////wAAAAMAAAACOkFAAAAAAAAAAAAAAAAAAAAQAAAAAEJMAABDAAAAAEH4AAA2QXgA
        AEF4AABBeAAAQXgAABAAAAABP4AAAEMAAAABP4AAAMn////pyv///+j/////AAAAAQAAAAQ3AAAAAgAAADIAAAAA
        AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAAAAE/gAAAQwAAAAE/gAAAyf///+fW1sr////m/////wAAAAEAAAAE
        OkAAAABAAAAAQAAAAEAAAAA2QVgAAEFYAABBWAAAQVgAABAAAAAAQdgAAEMAAAAAQdgAADcAAAAAAAAAAAAAAAAA
        AAAAP4AAAD+AAAA/gAAAP4AAAAAAAADJ////5dbW1tbW1tbW1tbW
        """
      case .bindingThroughChildViews: RemoteAppleUITests.mainToggleDocumentBase64
      }
    }
  }

  /// The document `content` writes on a control row.
  private static func document(@RemoteViewBuilder _ content: () -> some RemoteView) throws -> Data {
    try RemoteDocument(width: phoneWidth, height: controlRowHeight, content: content).encodedData()
  }

  /// Main's document, except the toggle expression, for `RemoteToggle("Wi-Fi", isOn: flag)` on a control row.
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
