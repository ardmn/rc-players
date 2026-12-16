import Foundation
import RcCreationAppleUI
import RcCreationFoundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import RcWireOperations
import Testing

@testable import RcCreation

/// The Apple component libraries, read back through the native player: what a tap does, what a
/// widget's document declares, and the colours a theme gives.
@Suite struct RemoteAppleUITests {
  /// An iPhone's width in points, for the documents that lay out a screen of controls.
  private static let phoneWidth = 390.0
  /// Tall enough for one control row.
  private static let controlRowHeight = 100.0
  /// iOS `systemGreen` in light mode, the theme's default on-track colour (HIG "Color").
  private static let systemGreen: UInt32 = 0xFF34_C759
  /// The host action of a button inside a toggle's label, the id `SwiftToggleLabels-200x100.rc`
  /// gives it for the CMP player's test.
  private static let innerButtonActionID = 87

  private func open(_ document: RemoteDocument) throws -> NativeSwiftDocumentSession {
    try NativeSwiftDocumentSession.open(data: document.encodedData())
  }

  private func operations(_ document: RemoteDocument) throws -> [WireOperation] {
    try WireDocument.load(from: document.encode()).operations
  }

  /// Every node under `node`, depth first.
  private func flatten(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
    [node] + node.children.flatMap(flatten)
  }

  private func nodes(_ session: NativeSwiftDocumentSession) throws -> [NativeSwiftNodeSnapshot] {
    flatten(try session.snapshot().root)
  }

  /// Whether each node painted `argb` is shown: neither it nor an ancestor is gone.
  private func shown(_ argb: UInt32, in session: NativeSwiftDocumentSession) throws -> [Bool] {
    func walk(_ node: NativeSwiftNodeSnapshot, hidden: Bool) -> [Bool] {
      let hidden = hidden || node.visibility == NativeSwiftVisibility.gone
      return (node.backgroundARGB == argb ? [!hidden] : [])
        + node.children.flatMap { walk($0, hidden: hidden) }
    }
    return walk(try session.snapshot().root, hidden: false)
  }

  /// The colours a rounded background or a canvas paints: what each node draws.
  private func drawnColors(_ session: NativeSwiftDocumentSession) throws -> [UInt32] {
    try nodes(session).flatMap { node in
      node.commands.map(\.colorARGB)
    }
  }

  /// The nodes the player shows: none under a gone node, as a switch's other states are.
  private func shownNodes(_ session: NativeSwiftDocumentSession) throws
    -> [NativeSwiftNodeSnapshot]
  {
    func walk(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
      node.visibility == NativeSwiftVisibility.gone ? [] : [node] + node.children.flatMap(walk)
    }
    return walk(try session.snapshot().root)
  }

  private func texts(_ session: NativeSwiftDocumentSession) throws -> [String] {
    try shownNodes(session).compactMap(\.text?.value)
  }

  /// Each way to make a toggle starts from its variable, flips it on a tap and tells the host, and
  /// follows a host write, reading the value as On or Off.
  @Test(arguments: ToggleForm.allCases, [false, true])
  func toggleFlipsAndFollowsItsVariable(form: ToggleForm, initiallyOn: Bool) throws {
    let wifi = RemoteVariable("wifi", default: initiallyOn)
    let session = try open(
      RemoteDocument(width: Self.phoneWidth, height: Self.controlRowHeight) { form.make(wifi) })
    func state() throws -> (isOnTrackShown: [Bool], value: String?) {
      let row = try #require(try shownNodes(session).first { $0.isClickable })
      return (try shown(Self.systemGreen, in: session), row.accessibility?.stateDescription)
    }
    func expected(_ isOn: Bool) -> (isOnTrackShown: [Bool], value: String?) {
      ([isOn], isOn ? "On" : "Off")
    }

    #expect(try state() == expected(initiallyOn))
    let row = try #require(try shownNodes(session).first { $0.isClickable })
    _ = try session.click(componentID: row.componentID, timeSeconds: 0)
    #expect(try state() == expected(!initiallyOn))
    #expect(session.writtenNamedValues().contains { $0.name == wifi.name })
    #expect(session.setInteger(initiallyOn ? 1 : 0, for: wifi.name))
    #expect(try state() == expected(initiallyOn))
  }

  /// The row is one switch element that merges its label, as AndroidX's RemoteSwitchButton
  /// (RemoteSelectionButton.kt:123-128, androidx-main eea249910d72).
  @Test(arguments: ToggleForm.allCases)
  func toggleRowIsOneSwitchElementMergingItsLabel(form: ToggleForm) throws {
    let session = try open(
      RemoteDocument(width: Self.phoneWidth, height: Self.controlRowHeight) {
        form.make(RemoteVariable("wifi", default: false))
      })

    let clickable = try nodes(session).filter(\.isClickable)
    #expect(clickable.count == 1)
    #expect(clickable.first?.accessibility?.mode == Int(CoreSemantics.modeMerge))
    #expect(clickable.first?.accessibility?.role == Int(CoreSemantics.roleSwitch))
  }

  /// The label is written once, not once per state, so only the track switches.
  @Test(arguments: ToggleForm.allCases)
  func toggleWritesItsLabelOnce(form: ToggleForm) throws {
    let session = try open(
      RemoteDocument(width: Self.phoneWidth, height: Self.controlRowHeight) {
        form.make(RemoteVariable("wifi", default: false))
      })

    #expect(try nodes(session).compactMap(\.text?.value) == [ToggleForm.title])
  }

  /// A function declared to return `RemoteToggle` can return one with any label.
  @Test func aCustomLabelKeepsTheTypeRemoteToggle() throws {
    func wifiToggle() -> RemoteToggle {
      RemoteToggle(isOn: RemoteBinding(RemoteVariable("wifi", default: true))) {
        RemoteText("Wi-Fi")
        RemoteText("Home")
      }
    }

    let session = try open(
      RemoteDocument(width: Self.phoneWidth, height: Self.controlRowHeight) { wifiToggle() })

    #expect(try texts(session) == ["Wi-Fi", "Home"])
  }

  /// A button inside a custom label runs its own host action and leaves the toggle off, as on the
  /// CMP player (`RcSwiftToggleLabelsTest.buttonInACustomLabelRunsItsOwnActionAndLeavesTheToggle`).
  @Test func buttonInACustomLabelRunsItsOwnActionAndLeavesTheToggle() throws {
    let custom = RemoteVariable("custom", default: false)
    let session = try open(
      RemoteDocument(width: Self.phoneWidth, height: Self.controlRowHeight) {
        RemoteToggle(isOn: RemoteBinding(custom)) {
          RemoteButton("Inner", action: .host(id: Self.innerButtonActionID))
        }
      })
    let inner = try #require(
      try shownNodes(session).first {
        $0.isClickable && $0.accessibility?.role != Int(CoreSemantics.roleSwitch)
      })

    let events = try #require(try session.click(componentID: inner.componentID, timeSeconds: 0))

    #expect(events.contains(.action(id: Self.innerButtonActionID)))
    #expect(try shown(Self.systemGreen, in: session) == [false])
    #expect(!session.writtenNamedValues().contains { $0.name == custom.name })
  }

  /// The three `RemoteToggle` initializers, each titled ``title``.
  enum ToggleForm: CaseIterable, CustomTestStringConvertible, Sendable {
    case titleAndVariable
    case titleAndBinding
    case customLabel

    static let title = "Wi-Fi"

    func make(_ isOn: RemoteVariable<Bool>) -> RemoteToggle {
      switch self {
      case .titleAndVariable: RemoteToggle(RemoteString(Self.title), isOn: isOn)
      case .titleAndBinding: RemoteToggle(RemoteString(Self.title), isOn: RemoteBinding(isOn))
      case .customLabel: RemoteToggle(isOn: RemoteBinding(isOn)) { RemoteText(Self.title) }
      }
    }

    var testDescription: String {
      switch self {
      case .titleAndVariable: "RemoteToggle(_:isOn: RemoteVariable)"
      case .titleAndBinding: "RemoteToggle(_:isOn: RemoteBinding)"
      case .customLabel: "RemoteToggle(isOn:label:)"
      }
    }
  }

  /// Base64 of the 1133-byte document main (65c8459cfd40) writes for `RemoteToggle("Wi-Fi",
  /// isOn: flag)` on a 390 x 100 canvas.
  private static let mainToggleDocumentBase64 =
    """
    AASMAAEAAAABAAAAAAAAAAMABQAEAAABhgAGAAQAAABkBAcABD+AAACMAAAAKgAAAACJAAAAKgAAAAQAAAAEZmxh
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

  @Test func toggleWritesMainsDocument() throws {
    let flag = RemoteVariable("flag", default: false)

    let document = try RemoteDocument(width: 390, height: 100) {
      RemoteToggle("Wi-Fi", isOn: flag)
    }.encodedData()
    let expected = try #require(
      Data(base64Encoded: Self.mainToggleDocumentBase64, options: .ignoreUnknownCharacters))

    #expect(document == expected)
  }

  /// A disabled section's controls take no taps and draw dimmed.
  @Test func disabledControlsTakeNoTaps() throws {
    let document = RemoteDocument(width: Self.phoneWidth, height: 400) {
      RemoteList {
        RemoteSection("Locked") {
          RemoteToggle("Wi-Fi", isOn: RemoteVariable("wifi", default: true))
          RemoteStepper("Guests", value: RemoteVariable("guests", default: 2.0), in: 1...8)
          RemoteSegmentedPicker(
            selection: RemoteVariable("range", default: 0), options: ["Day", "Week"])
          RemoteNavigationRow("VPN", action: .host("vpn"))
          RemoteButton("Go", action: .host("go")).buttonStyle(.borderedProminent)
        }
        .disabled()
      }
    }
    let session = try open(document)
    #expect(try nodes(session).filter(\.isClickable).isEmpty)
    // The toggle's on track is not the green it draws when enabled.
    #expect(try shown(Self.systemGreen, in: session).allSatisfy { !$0 })
  }

  @Test func segmentedPickerSelectsTheTappedSegment() throws {
    let selection = RemoteVariable("range", default: 0)
    let session = try open(
      RemoteDocument(width: Self.phoneWidth, height: Self.controlRowHeight) {
        RemoteSegmentedPicker(selection: selection, options: ["Day", "Week", "Month"])
      })
    // The white selection behind exactly one segment.
    func selected() throws -> [Bool] { try shown(0xFFFF_FFFF, in: session) }
    #expect(try selected() == [true, false, false])
    let segments = try nodes(session).filter(\.isClickable)
    try #require(segments.count == 3)
    _ = try session.click(componentID: segments[2].componentID, timeSeconds: 0)
    #expect(try selected() == [false, false, true])
  }

  @Test func stepperStaysInItsRange() throws {
    let guests = RemoteVariable("guests", default: 7.0)
    let session = try open(
      RemoteDocument(width: Self.phoneWidth, height: Self.controlRowHeight) {
        RemoteStepper("Guests: \(guests)", value: guests, in: 1...8)
      })
    let buttons = try nodes(session).filter(\.isClickable)
    try #require(buttons.count == 2)
    #expect(try texts(session).contains("Guests: 7"))
    _ = try session.click(componentID: buttons[1].componentID, timeSeconds: 0)
    _ = try session.click(componentID: buttons[1].componentID, timeSeconds: 1)
    #expect(try texts(session).contains("Guests: 8"))
    _ = try session.click(componentID: buttons[0].componentID, timeSeconds: 2)
    #expect(try texts(session).contains("Guests: 7"))
  }

  @Test func buttonRunsItsActionUnlessDisabled() throws {
    let document = RemoteDocument(width: Self.phoneWidth, height: Self.controlRowHeight) {
      RemoteVStack {
        RemoteButton("Play", symbol: .playFill, action: .host(id: 4))
          .buttonStyle(.borderedProminent)
        RemoteButton("Delete", role: .destructive, action: .host(id: 5)).disabled()
      }
    }
    let session = try open(document)
    let clickable = try nodes(session).filter(\.isClickable)
    try #require(clickable.count == 1)
    let events = try #require(
      try session.click(componentID: clickable[0].componentID, timeSeconds: 0))
    #expect(events.contains(.action(id: 4)))
    // The prominent button is the tint on white text: the default tint is system blue.
    #expect(try drawnColors(session).contains(0xFF00_7AFF))
  }

  @Test func sectionSeparatesItsRows() throws {
    let document = RemoteDocument(width: Self.phoneWidth, height: 400) {
      RemoteList {
        RemoteSection("Network", footer: "Footer") {
          RemoteToggle("Wi-Fi", isOn: RemoteVariable("wifi", default: true))
          RemoteNavigationRow("Bluetooth", symbol: .boltFill, value: "On", action: .host("bt"))
          RemoteNavigationRow("VPN", action: .host("vpn"))
        }
      }
    }
    let session = try open(document)
    #expect(try texts(session) == ["Network", "Wi-Fi", "Bluetooth", "On", "VPN", "Footer"])
    // Two separators between three rows: half-point lines in the separator colour.
    let separators = try nodes(session).filter { $0.heightValue == 0.5 }
    #expect(separators.count == 2)
  }

  @Test func aListScrollsVertically() throws {
    let document = RemoteDocument(width: Self.phoneWidth, height: 200) {
      RemoteList {
        RemoteSection("Rows") {
          for index in 1...20 { RemoteNavigationRow("Row \(index)", action: .host("r")) }
        }
      }
    }
    let scrolled = try nodes(open(document)).filter { $0.scrollDirection != nil }
    #expect(scrolled.map(\.scrollDirection) == [.vertical])
  }

  @Test func themeAndTintReachTheControls() throws {
    let document = RemoteDocument(width: Self.phoneWidth, height: Self.controlRowHeight) {
      RemoteButton("Go", action: .host("go"))
        .buttonStyle(.borderedProminent)
        .tint(.hex(0x123456))
    }
    #expect(try drawnColors(try open(document)).contains(0xFF12_3456))
  }

  @Test func widgetFamiliesHaveTheirSizes() throws {
    for family in RemoteWidgetFamily.allCases {
      let widget = RemoteWidget(family: family, displayScale: 2) { RemoteText("Hi") }
      let snapshot = try NativeSwiftDocumentSession.open(data: Data(try widget.encode())).snapshot()
      #expect(snapshot.width == Int(family.size.width * 2))
      #expect(snapshot.height == Int(family.size.height * 2))
    }
  }

  @Test func widgetURLIsANamedHostAction() throws {
    let widget = RemoteWidget(family: .systemSmall, url: "weather://today") { RemoteText("21°") }
    let session = try open(widget.document)
    let container = try #require(try nodes(session).first(where: \.isClickable))
    let events = try #require(try session.click(componentID: container.componentID, timeSeconds: 0))
    #expect(
      events.contains {
        if case .namedAction(name: RemoteWidget.openURLAction, _) = $0 { true } else { false }
      })
  }

  @Test func accessoryWidgetsAreVibrant() throws {
    let widget = RemoteWidget(family: .accessoryRectangular) { RemoteText("Next") }
    let text = try #require(try nodes(try open(widget.document)).first { $0.text != nil })
    #expect(text.text?.colorARGB == 0xFFFF_FFFF)
  }

  @Test func clockShowsTheTime() throws {
    func textFromFloats(_ document: RemoteDocument) throws -> [TextFromFloat] {
      try operations(document).compactMap {
        if case .textFromFloat(let text) = $0 { text } else { nil }
      }
    }
    let hour24 = try textFromFloats(
      RemoteDocument(width: 100, height: 40) { RemoteText.time(.hourMinute24) })
    #expect(hour24.count == 2)
    #expect(hour24.allSatisfy { $0.flags & TextFromFloat.padPreZero == TextFromFloat.padPreZero })
    #expect(
      hour24[0].value.bitPattern == RemoteWriter.reference(RemoteContextIds.idTimeInHr).bitPattern)
    // The native player resolves it to a time of day.
    let session = try open(
      RemoteDocument(width: 100, height: 40) { RemoteText.time(.hourMinute24) })
    let shown = try #require(try texts(session).first)
    #expect(shown.count == 5 && shown.contains(":"))
  }

  @Test func gaugeAndProgressDrawLiveArcs() throws {
    let value = RemoteVariable("value", default: 0.5)
    let document = RemoteDocument(width: 200, height: 200) {
      RemoteVStack {
        RemoteGauge(value: RemoteFloat(value), label: "Load", currentValueLabel: "\(value)")
        RemoteProgressView(value: RemoteFloat(value)).progressViewStyle(.circular)
        RemoteProgressView()
      }
    }
    let arcs = try operations(document).compactMap {
      if case .drawArc(let arc) = $0 { arc } else { nil }
    }
    // The gauge's track and value, the ring's value, the spinner.
    #expect(arcs.count == 4)
    #expect(arcs.filter { $0.sweepAngle.isNaN }.count == 2)
    #expect(arcs.filter { $0.startAngle.isNaN }.count == 1)
    _ = try open(document).snapshot()
  }

  @Test func everyBuiltInSymbolParses() {
    let symbols: [RemoteSymbol] = [
      .chevronRight, .chevronLeft, .chevronDown, .chevronUp, .checkmark, .xmark, .plus, .minus,
      .circle, .circleFill, .checkmarkCircle, .xmarkCircle, .infoCircle, .ellipsis, .playFill,
      .pauseFill, .boltFill, .heartFill, .starFill, .bellFill,
    ]
    for symbol in symbols {
      #expect(!symbol.parts.isEmpty && symbol.parts.allSatisfy { !$0.path.isEmpty })
    }
  }

  @Test func imagesAreDeclaredOnce() throws {
    let png: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
    let document = RemoteDocument(width: 100, height: 100) {
      RemoteVStack {
        RemoteImage(png: png, pixelWidth: 2, pixelHeight: 2).frame(width: 20, height: 20)
        RemoteImage(png: png, pixelWidth: 2, pixelHeight: 2).scaledToFill()
      }
    }
    let operations = try operations(document)
    let bitmaps = operations.compactMap { if case .bitmapData(let data) = $0 { data } else { nil } }
    try #require(bitmaps.count == 1)
    #expect(bitmaps[0].width == 2 && bitmaps[0].height == 2 && bitmaps[0].bitmap == png)
    let layouts = operations.compactMap {
      if case .imageLayout(let layout) = $0 { layout } else { nil }
    }
    #expect(layouts.map(\.scaleType) == [ImageLayout.scaleFit, ImageLayout.scaleCrop])
    #expect(throws: RemoteEncodingError.invalidImageSize(width: 0, height: 2)) {
      try RemoteDocument(width: 10, height: 10) {
        RemoteImage(png: png, pixelWidth: 0, pixelHeight: 2)
      }.encode()
    }
  }

  @Test func adaptiveSystemColorsResolveToTheLightValue() throws {
    let document = RemoteDocument(width: 100, height: 100) {
      RemoteColor.systemGroupedBackground
    }
    #expect(try nodes(try open(document)).contains { $0.backgroundARGB == 0xFFF2_F2F7 })
  }
}
