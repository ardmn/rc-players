import Foundation
import RcCreation
import RcCreationAppleUI
@_spi(RemoteComposeController) import RcNativePlayerCore
@_spi(RemoteComposeController) import RcNativePlayerTestDocuments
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
/// documents play as main's (de488a340) do for `RemoteToggle(title, isOn: variable)`.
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

    /// main's (de488a340) bytes for the same views with `RemoteToggle(title, isOn: variable)` in
    /// place of the binding, on a 390 x 100 canvas.
    var mainDocumentBase64: String {
      switch self {
      case .initiallyOn:
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABhgAGAAQAAABkBAcABD+AAACMAAAAKgAAAAGJAAAAKgAAAAQAAAAEZmxh
        Z5AAAAArAAAABgAAAAMAAAABAAAAKgABAAJmAAAALAAAAAVXaS1GaWYAAAAtAAAAA09mZsQAAAAuAAAAAAAAAAD/
        AAAA/////1EAAAAvAAAAB0GIAAD/gAAh/4AAG0FgAAD/sQAD/7EABP+xAAPEAAAAMAAAAAAAAAAAM3h4gFx4eIBm
        AAAAMQAAAAJPbsQAAAAyAAAAAAAAAAD/NMdZ/zDRWMj/////2f////7/////AAAAAQAAAAQAAAAqyf////3K////
        /P////8AAAABAAAABMn////7y/////r/////AAAAAQAAAAIAAAAAO9oAAAABAAAAKgAAAAEAAAAr1voAAAAsAgAA
        AAAAAAAtAQEByf////nQ////+P////8AAAAsAAAALv+AAC8AAAAAQ8gAAP////8AAQAFAAAAA3////8QAAAAAz+A
        AADJ////99bWyv////b/////AAAAAQAAAAI6QUAAAAAAAAAAAAAAAAAAABAAAAAAQkwAAEMAAAAAQfgAADZBeAAA
        QXgAAEF4AABBeAAAEAAAAAE/gAAAQwAAAAE/gAAAyf////XK////9P////8AAAABAAAABDcAAAACAAAAMAAAAAAA
        AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQAAAAAT+AAABDAAAAAT+AAADJ////89bWyv////L/////AAAAAQAAAAQ6
        QAAAAEAAAABAAAAAQAAAADZBWAAAQVgAAEFYAABBWAAAEAAAAABB2AAAQwAAAABB2AAANwAAAAAAAAAAAAAAAAAA
        AAA/gAAAP4AAAD+AAAA/gAAAAAAAAMn////x1tbW1tbW1tbK////8P////8AAAABAAAABMn////vy////+7/////
        AAAAAQAAAAIAAAAAO9oAAAABAAAAKgAAAAEAAAAr1voAAAAsAgAAAAAAAAAxAQEByf///+3Q////7P////8AAAAs
        AAAALv+AAC8AAAAAQ8gAAP////8AAQAFAAAAA3////8QAAAAAz+AAADJ////69bWyv///+r/////AAAAAwAAAAI6
        QUAAAAAAAAAAAAAAAAAAABAAAAAAQkwAAEMAAAAAQfgAADZBeAAAQXgAAEF4AABBeAAAEAAAAAE/gAAAQwAAAAE/
        gAAAyf///+nK////6P////8AAAABAAAABDcAAAACAAAAMgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQAAAA
        AT+AAABDAAAAAT+AAADJ////59bWyv///+b/////AAAAAQAAAAQ6QAAAAEAAAABAAAAAQAAAADZBWAAAQVgAAEFY
        AABBWAAAEAAAAABB2AAAQwAAAABB2AAANwAAAAAAAAAAAAAAAAAAAAA/gAAAP4AAAD+AAAA/gAAAAAAAAMn////l
        1tbW1tbW1tbW1tY=
        """
      case .emptyTitle:
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABhgAGAAQAAABkBAcABD+AAACMAAAAKgAAAACJAAAAKgAAAAQAAAAEZmxh
        Z5AAAAArAAAABgAAAAMAAAABAAAAKgABAAJmAAAALAAAAABmAAAALQAAAANPZmbEAAAALgAAAAAAAAAA/wAAAP//
        //9RAAAALwAAAAdBiAAA/4AAIf+AABtBYAAA/7EAA/+xAAT/sQADxAAAADAAAAAAAAAAADN4eIBceHiAZgAAADEA
        AAACT27EAAAAMgAAAAAAAAAA/zTHWf8w0VjI/////9n////+/////wAAAAEAAAAEAAAAKsn////9yv////z/////
        AAAAAQAAAATJ////+8v////6/////wAAAAEAAAACAAAAADvaAAAAAQAAACoAAAABAAAAK9b6AAAALAIAAAAAAAAA
        LQEBAcn////50P////j/////AAAALAAAAC7/gAAvAAAAAEPIAAD/////AAEABQAAAAN/////EAAAAAM/gAAAyf//
        //fW1sr////2/////wAAAAEAAAACOkFAAAAAAAAAAAAAAAAAAAAQAAAAAEJMAABDAAAAAEH4AAA2QXgAAEF4AABB
        eAAAQXgAABAAAAABP4AAAEMAAAABP4AAAMn////1yv////T/////AAAAAQAAAAQ3AAAAAgAAADAAAAAAAAAAAAAA
        AAAAAAAAAAAAAAAAAAAAAAAAEAAAAAE/gAAAQwAAAAE/gAAAyf////PW1sr////y/////wAAAAEAAAAEOkAAAABA
        AAAAQAAAAEAAAAA2QVgAAEFYAABBWAAAQVgAABAAAAAAQdgAAEMAAAAAQdgAADcAAAAAAAAAAAAAAAAAAAAAP4AA
        AD+AAAA/gAAAP4AAAAAAAADJ////8dbW1tbW1tbWyv////D/////AAAAAQAAAATJ////78v////u/////wAAAAEA
        AAACAAAAADvaAAAAAQAAACoAAAABAAAAK9b6AAAALAIAAAAAAAAAMQEBAcn////t0P///+z/////AAAALAAAAC7/
        gAAvAAAAAEPIAAD/////AAEABQAAAAN/////EAAAAAM/gAAAyf///+vW1sr////q/////wAAAAMAAAACOkFAAAAA
        AAAAAAAAAAAAAAAQAAAAAEJMAABDAAAAAEH4AAA2QXgAAEF4AABBeAAAQXgAABAAAAABP4AAAEMAAAABP4AAAMn/
        ///pyv///+j/////AAAAAQAAAAQ3AAAAAgAAADIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAAAAE/gAAA
        QwAAAAE/gAAAyf///+fW1sr////m/////wAAAAEAAAAEOkAAAABAAAAAQAAAAEAAAAA2QVgAAEFYAABBWAAAQVgA
        ABAAAAAAQdgAAEMAAAAAQdgAADcAAAAAAAAAAAAAAAAAAAAAP4AAAD+AAAA/gAAAP4AAAAAAAADJ////5dbW1tbW
        1tbW1tbW
        """
      case .interpolatedTitle:
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABhgAGAAQAAABkBAcABD+AAACMAAAAKgAAAACJAAAAKgAAAAQAAAAEZmxh
        Z5AAAAArAAAABgAAAAMAAAABAAAAKgABAAJmAAAALAAAAAZXaS1GaSCMAAAALQAAAAOJAAAALQAAAAQAAAAFY291
        bnSHAAAALv+AAC0ACgAAAAAAB4gAAAAvAAAALAAAAC5mAAAAMAAAAANPZmbEAAAAMQAAAAAAAAAA/wAAAP////9R
        AAAAMgAAAAdBiAAA/4AAIf+AABtBYAAA/7EAA/+xAAT/sQADxAAAADMAAAAAAAAAADN4eIBceHiAZgAAADQAAAAC
        T27EAAAANQAAAAAAAAAA/zTHWf8w0VjI/////9n////+/////wAAAAEAAAAEAAAAKsn////9yv////z/////AAAA
        AQAAAATJ////+8v////6/////wAAAAEAAAACAAAAADvaAAAAAQAAACoAAAABAAAAK9b6AAAALwIAAAAAAAAAMAEB
        Acn////50P////j/////AAAALwAAADH/gAAyAAAAAEPIAAD/////AAEABQAAAAN/////EAAAAAM/gAAAyf////fW
        1sr////2/////wAAAAEAAAACOkFAAAAAAAAAAAAAAAAAAAAQAAAAAEJMAABDAAAAAEH4AAA2QXgAAEF4AABBeAAA
        QXgAABAAAAABP4AAAEMAAAABP4AAAMn////1yv////T/////AAAAAQAAAAQ3AAAAAgAAADMAAAAAAAAAAAAAAAAA
        AAAAAAAAAAAAAAAAAAAAEAAAAAE/gAAAQwAAAAE/gAAAyf////PW1sr////y/////wAAAAEAAAAEOkAAAABAAAAA
        QAAAAEAAAAA2QVgAAEFYAABBWAAAQVgAABAAAAAAQdgAAEMAAAAAQdgAADcAAAAAAAAAAAAAAAAAAAAAP4AAAD+A
        AAA/gAAAP4AAAAAAAADJ////8dbW1tbW1tbWyv////D/////AAAAAQAAAATJ////78v////u/////wAAAAEAAAAC
        AAAAADvaAAAAAQAAACoAAAABAAAAK9b6AAAALwIAAAAAAAAANAEBAcn////t0P///+z/////AAAALwAAADH/gAAy
        AAAAAEPIAAD/////AAEABQAAAAN/////EAAAAAM/gAAAyf///+vW1sr////q/////wAAAAMAAAACOkFAAAAAAAAA
        AAAAAAAAAAAQAAAAAEJMAABDAAAAAEH4AAA2QXgAAEF4AABBeAAAQXgAABAAAAABP4AAAEMAAAABP4AAAMn////p
        yv///+j/////AAAAAQAAAAQ3AAAAAgAAADUAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAAAAE/gAAAQwAA
        AAE/gAAAyf///+fW1sr////m/////wAAAAEAAAAEOkAAAABAAAAAQAAAAEAAAAA2QVgAAEFYAABBWAAAQVgAABAA
        AAAAQdgAAEMAAAAAQdgAADcAAAAAAAAAAAAAAAAAAAAAP4AAAD+AAAA/gAAAP4AAAAAAAADJ////5dbW1tbW1tbW
        1tbW
        """
      case .hostStringTitle:
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABhgAGAAQAAABkBAcABD+AAACMAAAAKgAAAACJAAAAKgAAAAQAAAAEZmxh
        Z5AAAAArAAAABgAAAAMAAAABAAAAKgABAAJmAAAALAAAAARIb21liQAAACwAAAAAAAAABHNzaWRmAAAALQAAAANP
        ZmbEAAAALgAAAAAAAAAA/wAAAP////9RAAAALwAAAAdBiAAA/4AAIf+AABtBYAAA/7EAA/+xAAT/sQADxAAAADAA
        AAAAAAAAADN4eIBceHiAZgAAADEAAAACT27EAAAAMgAAAAAAAAAA/zTHWf8w0VjI/////9n////+/////wAAAAEA
        AAAEAAAAKsn////9yv////z/////AAAAAQAAAATJ////+8v////6/////wAAAAEAAAACAAAAADvaAAAAAQAAACoA
        AAABAAAAK9b6AAAALAIAAAAAAAAALQEBAcn////50P////j/////AAAALAAAAC7/gAAvAAAAAEPIAAD/////AAEA
        BQAAAAN/////EAAAAAM/gAAAyf////fW1sr////2/////wAAAAEAAAACOkFAAAAAAAAAAAAAAAAAAAAQAAAAAEJM
        AABDAAAAAEH4AAA2QXgAAEF4AABBeAAAQXgAABAAAAABP4AAAEMAAAABP4AAAMn////1yv////T/////AAAAAQAA
        AAQ3AAAAAgAAADAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAAAAE/gAAAQwAAAAE/gAAAyf////PW1sr/
        ///y/////wAAAAEAAAAEOkAAAABAAAAAQAAAAEAAAAA2QVgAAEFYAABBWAAAQVgAABAAAAAAQdgAAEMAAAAAQdgA
        ADcAAAAAAAAAAAAAAAAAAAAAP4AAAD+AAAA/gAAAP4AAAAAAAADJ////8dbW1tbW1tbWyv////D/////AAAAAQAA
        AATJ////78v////u/////wAAAAEAAAACAAAAADvaAAAAAQAAACoAAAABAAAAK9b6AAAALAIAAAAAAAAAMQEBAcn/
        ///t0P///+z/////AAAALAAAAC7/gAAvAAAAAEPIAAD/////AAEABQAAAAN/////EAAAAAM/gAAAyf///+vW1sr/
        ///q/////wAAAAMAAAACOkFAAAAAAAAAAAAAAAAAAAAQAAAAAEJMAABDAAAAAEH4AAA2QXgAAEF4AABBeAAAQXgA
        ABAAAAABP4AAAEMAAAABP4AAAMn////pyv///+j/////AAAAAQAAAAQ3AAAAAgAAADIAAAAAAAAAAAAAAAAAAAAA
        AAAAAAAAAAAAAAAAEAAAAAE/gAAAQwAAAAE/gAAAyf///+fW1sr////m/////wAAAAEAAAAEOkAAAABAAAAAQAAA
        AEAAAAA2QVgAAEFYAABBWAAAQVgAABAAAAAAQdgAAEMAAAAAQdgAADcAAAAAAAAAAAAAAAAAAAAAP4AAAD+AAAA/
        gAAAP4AAAAAAAADJ////5dbW1tbW1tbW1tbW
        """
      case .twoTogglesOnOneBinding:
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABhgAGAAQAAABkBAcABD+AAACMAAAAKgAAAACJAAAAKgAAAAQAAAAEZmxh
        Z5AAAAArAAAABgAAAAMAAAABAAAAKgABAAJmAAAALAAAAAVXaS1GaWYAAAAtAAAAA09mZsQAAAAuAAAAAAAAAAD/
        AAAA/////1EAAAAvAAAAB0GIAAD/gAAh/4AAG0FgAAD/sQAD/7EABP+xAAPEAAAAMAAAAAAAAAAAM3h4gFx4eIBm
        AAAAMQAAAAJPbsQAAAAyAAAAAAAAAAD/NMdZ/zDRWGYAAAAzAAAACFdpcmVsZXNzyP/////M/////v////8AAAAC
        AAAABAAAAADJ/////dn////8/////wAAAAEAAAAEAAAAKsn////7yv////r/////AAAAAQAAAATJ////+cv////4
        /////wAAAAEAAAACAAAAADvaAAAAAQAAACoAAAABAAAAK9b6AAAALAIAAAAAAAAALQEBAcn////30P////b/////
        AAAALAAAAC7/gAAvAAAAAEPIAAD/////AAEABQAAAAN/////EAAAAAM/gAAAyf////XW1sr////0/////wAAAAEA
        AAACOkFAAAAAAAAAAAAAAAAAAAAQAAAAAEJMAABDAAAAAEH4AAA2QXgAAEF4AABBeAAAQXgAABAAAAABP4AAAEMA
        AAABP4AAAMn////zyv////L/////AAAAAQAAAAQ3AAAAAgAAADAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
        EAAAAAE/gAAAQwAAAAE/gAAAyf////HW1sr////w/////wAAAAEAAAAEOkAAAABAAAAAQAAAAEAAAAA2QVgAAEFY
        AABBWAAAQVgAABAAAAAAQdgAAEMAAAAAQdgAADcAAAAAAAAAAAAAAAAAAAAAP4AAAD+AAAA/gAAAP4AAAAAAAADJ
        ////79bW1tbW1tbWyv///+7/////AAAAAQAAAATJ////7cv////s/////wAAAAEAAAACAAAAADvaAAAAAQAAACoA
        AAABAAAAK9b6AAAALAIAAAAAAAAAMQEBAcn////r0P///+r/////AAAALAAAAC7/gAAvAAAAAEPIAAD/////AAEA
        BQAAAAN/////EAAAAAM/gAAAyf///+nW1sr////o/////wAAAAMAAAACOkFAAAAAAAAAAAAAAAAAAAAQAAAAAEJM
        AABDAAAAAEH4AAA2QXgAAEF4AABBeAAAQXgAABAAAAABP4AAAEMAAAABP4AAAMn////nyv///+b/////AAAAAQAA
        AAQ3AAAAAgAAADIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAAAAE/gAAAQwAAAAE/gAAAyf///+XW1sr/
        ///k/////wAAAAEAAAAEOkAAAABAAAAAQAAAAEAAAAA2QVgAAEFYAABBWAAAQVgAABAAAAAAQdgAAEMAAAAAQdgA
        ADcAAAAAAAAAAAAAAAAAAAAAP4AAAD+AAAA/gAAAP4AAAAAAAADJ////49bW1tbW1tbW1tbZ////4v////8AAAAB
        AAAABAAAACrJ////4cr////g/////wAAAAEAAAAEyf///9/L////3v////8AAAABAAAAAgAAAAA72gAAAAEAAAAq
        AAAAAQAAACvW+gAAADMCAAAAAAAAAC0BAQHJ////3dD////c/////wAAADMAAAAu/4AALwAAAABDyAAA/////wAB
        AAUAAAADf////xAAAAADP4AAAMn////b1tbK////2v////8AAAABAAAAAjpBQAAAAAAAAAAAAAAAAAAAEAAAAABC
        TAAAQwAAAABB+AAANkF4AABBeAAAQXgAAEF4AAAQAAAAAT+AAABDAAAAAT+AAADJ////2cr////Y/////wAAAAEA
        AAAENwAAAAIAAAAwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABAAAAABP4AAAEMAAAABP4AAAMn////X1tbK
        ////1v////8AAAABAAAABDpAAAAAQAAAAEAAAABAAAAANkFYAABBWAAAQVgAAEFYAAAQAAAAAEHYAABDAAAAAEHY
        AAA3AAAAAAAAAAAAAAAAAAAAAD+AAAA/gAAAP4AAAD+AAAAAAAAAyf///9XW1tbW1tbW1sr////U/////wAAAAEA
        AAAEyf///9PL////0v////8AAAABAAAAAgAAAAA72gAAAAEAAAAqAAAAAQAAACvW+gAAADMCAAAAAAAAADEBAQHJ
        ////0dD////Q/////wAAADMAAAAu/4AALwAAAABDyAAA/////wABAAUAAAADf////xAAAAADP4AAAMn////P1tbK
        ////zv////8AAAADAAAAAjpBQAAAAAAAAAAAAAAAAAAAEAAAAABCTAAAQwAAAABB+AAANkF4AABBeAAAQXgAAEF4
        AAAQAAAAAT+AAABDAAAAAT+AAADJ////zcr////M/////wAAAAEAAAAENwAAAAIAAAAyAAAAAAAAAAAAAAAAAAAA
        AAAAAAAAAAAAAAAAABAAAAABP4AAAEMAAAABP4AAAMn////L1tbK////yv////8AAAABAAAABDpAAAAAQAAAAEAA
        AABAAAAANkFYAABBWAAAQVgAAEFYAAAQAAAAAEHYAABDAAAAAEHYAAA3AAAAAAAAAAAAAAAAAAAAAD+AAAA/gAAA
        P4AAAD+AAAAAAAAAyf///8nW1tbW1tbW1tbW1tbW
        """
      case .disabled:
        """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAABhgAGAAQAAABkBAcABD+AAACMAAAAKgAAAACJAAAAKgAAAAQAAAAEZmxh
        Z2YAAAArAAAABVdpLUZpZgAAACwAAAADT2ZmxAAAAC0AAAAAAAAAAE08PENN6+v1UQAAAC4AAAAHQYgAAP+AACH/
        gAAbQWAAAP+xAAP/sQAE/7EAA8QAAAAvAAAAAAAAAAAzeHiAXHh4gGYAAAAwAAAAAk9uxAAAADEAAAAAAAAAAB92
        doA9dnaAyP/////Z/////v////8AAAABAAAABAAAACrJ/////cr////8/////wAAAAEAAAAEyf////vL////+v//
        //8AAAABAAAAAgAAAAD6AAAAKwIAAAAAAAAALAEBAMn////50P////j/////AAAAKwAAAC3/gAAuAAAAAEPIAAD/
        ////AAEABQAAAAN/////EAAAAAM/gAAAyf////fW1sr////2/////wAAAAEAAAACOkFAAAAAAAAAAAAAAAAAAAAQ
        AAAAAEJMAABDAAAAAEH4AAA2QXgAAEF4AABBeAAAQXgAABAAAAABP4AAAEMAAAABP4AAAMn////1yv////T/////
        AAAAAQAAAAQ3AAAAAgAAAC8AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAAAAE/gAAAQwAAAAE/gAAAyf//
        //PW1sr////y/////wAAAAEAAAAEOkAAAABAAAAAQAAAAEAAAAA2QVgAAEFYAABBWAAAQVgAABAAAAAAQdgAAEMA
        AAAAQdgAADcAAAAAAAAAAAAAAAAAAAAAP4AAAD+AAAA/gAAAP4AAAAAAAADJ////8dbW1tbW1tbWyv////D/////
        AAAAAQAAAATJ////78v////u/////wAAAAEAAAACAAAAAPoAAAArAgAAAAAAAAAwAQEAyf///+3Q////7P////8A
        AAArAAAALf+AAC4AAAAAQ8gAAP////8AAQAFAAAAA3////8QAAAAAz+AAADJ////69bWyv///+r/////AAAAAwAA
        AAI6QUAAAAAAAAAAAAAAAAAAABAAAAAAQkwAAEMAAAAAQfgAADZBeAAAQXgAAEF4AABBeAAAEAAAAAE/gAAAQwAA
        AAE/gAAAyf///+nK////6P////8AAAABAAAABDcAAAACAAAAMQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQ
        AAAAAT+AAABDAAAAAT+AAADJ////59bWyv///+b/////AAAAAQAAAAQ6QAAAAEAAAABAAAAAQAAAADZBWAAAQVgA
        AEFYAABBWAAAEAAAAABB2AAAQwAAAABB2AAANwAAAAAAAAAAAAAAAAAAAAA/gAAAP4AAAD+AAAA/gAAAAAAAAMn/
        ///l1tbW1tbW1tbW1tY=
        """
      case .bindingThroughChildViews: RemoteAppleUITests.mainToggleDocumentBase64
      }
    }
  }

  /// The document `content` writes on a control row.
  private static func document(@RemoteViewBuilder _ content: () -> some RemoteView) throws -> Data {
    try RemoteDocument(width: phoneWidth, height: controlRowHeight, content: content).encodedData()
  }

  /// Expects `toggle`, encoded live, to play as main's `RemoteToggle("Wi-Fi", isOn: flag)` does.
  private static func expectPlaysAsMainsWifiToggle(_ toggle: some RemoteView) throws {
    let main = try PlayedControls.bytes(ofBase64: RemoteAppleUITests.mainToggleDocumentBase64)

    #expect(
      try PlayedDocument.observations(of: document { toggle }, hostBool: flag.name)
        == PlayedDocument.observations(of: main, hostBool: flag.name))
  }

  @Test(arguments: Cell.allCases)
  func aBindingToggleDocumentPlaysAsMainsDoes(cell: Cell) throws {
    let main = try PlayedControls.bytes(ofBase64: cell.mainDocumentBase64)

    #expect(
      try PlayedDocument.observations(of: Self.document { cell.content }, hostBool: Self.flag.name)
        == PlayedDocument.observations(of: main, hostBool: Self.flag.name))
  }

  /// Any value but the counter's default 0, so a tap that happened would show as a write.
  private static let buttonWrittenValue = 4

  private static let tapCountName = "hiddenButtonTapCount"

  private static func writtenValues(containerVisibility: RemoteVisibility) throws
    -> [String: NativeSwiftNamedValue]
  {
    let tapCount = RemoteVariable(tapCountName, default: 0)
    let document = try Self.document {
      RemoteVStack {
        RemoteToggle("Hidden toggle", isOn: Self.flag)
        RemoteButton(
          "Hidden button",
          action: RemoteBinding(tapCount).set(to: RemoteInt(Self.buttonWrittenValue)))
      }.visibility(containerVisibility)
    }
    return try PlayedDocument.writtenValues(of: document, hostBool: Self.flag.name)
  }

  @Test func playedJourneySkipsAnInvisibleContainer() throws {
    let writes = try Self.writtenValues(containerVisibility: .invisible)

    #expect(writes[Self.tapCountName] == nil)
  }

  @Test func playedJourneyTapsAVisibleButtonWritingTheSameCounter() throws {
    let writes = try Self.writtenValues(containerVisibility: .visible)

    #expect(writes[Self.tapCountName] == .integer(Self.buttonWrittenValue))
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
      try Self.expectPlaysAsMainsWifiToggle(toggle)
    }
  }

  @Test func aClientProtocolThatNamesItsIsOnTypeBuildsMainsToggle() throws {
    func make<Toggle: TitledToggle & RemoteView>(_: Toggle.Type, isOn: Toggle.IsOn) -> Toggle {
      Toggle("Wi-Fi", isOn: isOn)
    }

    let toggle = make(RemoteToggle.self, isOn: Self.flag)

    try Self.expectPlaysAsMainsWifiToggle(toggle)
  }

  @Test func aReferenceTypedWithABindingNamesTheBindingInit() throws {
    let viaBinding: (RemoteString, RemoteBinding<RemoteBool>) -> RemoteToggle = RemoteToggle.init

    let toggle = viaBinding("Wi-Fi", RemoteBinding(Self.flag))

    try Self.expectPlaysAsMainsWifiToggle(toggle)
  }
}
