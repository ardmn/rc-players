#if RemoteState
  @_spi(RemoteComposeController) import RcNativePlayerCore
  import Testing

  @testable import RcCreation

  private let initialStatus = "idle"
  private let initialCount = 3
  /// The host integer after the host rewrites it, shown by the text written next.
  private let rewrittenCount = 7
  private let initialTitle = "t"
  private let hostCount = RemoteVariable("hostCount", default: initialCount)
  private let hostTitle = RemoteVariable("title", default: initialTitle)
  /// The name the host action of ``StatusScreen`` sends the status by.
  private let statusHostName = "status"
  private let rewrittenTitle = "u"
  private let tapTitles = ["First", "Second"]
  private let readerTitle = "Read"
  /// Two spellings of "é" that Swift's `==` treats as equal but whose UTF-8 bytes differ.
  private let composedE = "\u{E9}"
  private let decomposedE = "e\u{301}"

  /// The states of ``StatusScreen`` as bindings, with the values they read.
  private struct Fields {
    let status: RemoteBinding<RemoteString>
    let count: RemoteBinding<RemoteInt>
    let note: RemoteBinding<RemoteString>
    let flag: RemoteBinding<RemoteBool>
  }

  /// Five readers of `status` (a text, an interpolation, a select, an accessibility label and a
  /// host action's value), then one tap box per group.
  private struct StatusScreen: RemoteView {
    @RemoteState private var status = RemoteString(initialStatus)
    static let countDeclaredAt = "\(#fileID):\(#line + 1)"
    @RemoteState private var count = RemoteInt(initialCount)
    static let noteDeclaredAt = "\(#fileID):\(#line + 1)"
    @RemoteState private var note = RemoteString("a")
    @RemoteState private var flag = false
    let first: @Sendable (Fields) -> [RemoteAction]
    let second: @Sendable (Fields) -> [RemoteAction]

    init(
      first: @escaping @Sendable (Fields) -> [RemoteAction],
      second: @escaping @Sendable (Fields) -> [RemoteAction]
    ) {
      (self.first, self.second) = (first, second)
    }

    var body: some RemoteView {
      let fields = Fields(status: $status, count: $count, note: $note, flag: $flag)
      RemoteVStack {
        RemoteText(status)
        RemoteText("\(status)?")
        RemoteText(flag.select(ifTrue: "no", ifFalse: status))
        RemoteText(tapTitles[0]).onTapGesture(first(fields))
        RemoteText(tapTitles[1]).onTapGesture(second(fields))
        RemoteText(readerTitle)
          .accessibilityLabel(status)
          .onTapGesture(.host(statusHostName, value: status))
      }
    }
  }

  /// A child that writes a computed text through the binding it was given.
  private struct LabelChild: RemoteView {
    @RemoteBinding var label: RemoteString

    var body: some RemoteView {
      RemoteText(tapTitles[0]).onTapGesture($label.set(toText: "\(hostCount)!"))
    }
  }

  private struct LabelParent: RemoteView {
    @RemoteState private var status: RemoteString

    init() { _status = RemoteState(wrappedValue: RemoteString(initialStatus)) }

    var body: some RemoteView {
      RemoteVStack {
        RemoteText(status)
        LabelChild(label: $status)
      }
    }
  }

  /// A state's binding, and the actions it makes, as they are while one document is encoded.
  private final class BindingCapture: @unchecked Sendable {
    var binding: RemoteBinding<RemoteString>?
    var composed: RemoteAction?
    var decomposed: RemoteAction?
  }

  private struct CapturingOwner: RemoteView {
    static let declaredAt = "\(#fileID):\(#line + 1)"
    @RemoteState private var status = RemoteString(initialStatus)
    let capture: BindingCapture

    var body: some RemoteView {
      capture.binding = $status
      capture.composed = $status.set(to: composedE)
      capture.decomposed = $status.set(to: decomposedE)
      return RemoteText(status)
    }
  }

  /// A view that writes its own state from a text computed in `source`.
  private struct StatusWriter: RemoteView {
    @RemoteState private var status = RemoteString(initialStatus)
    let source: RemoteString

    var body: some RemoteView {
      RemoteText(status).onTapGesture($status.set(toText: source))
    }
  }

  /// One view with two tap modifiers: the first writes a computed text, the second the count.
  private struct TwoTapModifiers: RemoteView {
    @RemoteState private var status = RemoteString(initialStatus)
    static let countDeclaredAt = "\(#fileID):\(#line + 1)"
    @RemoteState private var count = RemoteInt(initialCount)

    var body: some RemoteView {
      RemoteText(tapTitles[0])
        .onTapGesture($status.set(toText: "\(count)"))
        .onTapGesture($count.set(to: count + 1))
    }
  }

  @Suite struct RemoteBindingSetTextTests {
    private func screen(
      _ first: @escaping @Sendable (Fields) -> [RemoteAction],
      _ second: @escaping @Sendable (Fields) -> [RemoteAction] = { _ in [] }
    ) -> RemoteDocument {
      RemoteDocument.stateTestScreen { StatusScreen(first: first, second: second) }
    }

    private func play(
      _ first: @escaping @Sendable (Fields) -> [RemoteAction],
      _ second: @escaping @Sendable (Fields) -> [RemoteAction] = { _ in [] }
    ) throws -> ControlSessionProbe {
      try ControlSessionProbe(screen(first, second))
    }

    /// What each reader of `status` shows: the texts, the accessibility label and the host
    /// action's value.
    private struct Readers: Equatable {
      let texts: [String]
      let label: String
      let hostEvents: [NativeSwiftEvent]?
    }

    /// The readers when `status` reads `status`, and the flag is on or not.
    private func shown(_ status: String, flagOn: Bool = false) -> Readers {
      Readers(
        texts: [status, "\(status)?", flagOn ? "no" : status] + tapTitles + [readerTitle],
        label: status,
        hostEvents: [.namedAction(name: statusHostName, value: .text(status))])
    }

    /// Reads every reader of the screen, tapping the host action by its accessibility label.
    private func observe(_ probe: ControlSessionProbe) throws -> Readers {
      let label = try #require(probe.controls().last?.dropLast(": ?".count))
      return Readers(
        texts: try probe.texts(), label: String(label), hostEvents: try probe.tap(String(label)))
    }

    private func refusal(
      _ first: @escaping @Sendable (Fields) -> [RemoteAction]
    ) -> RemoteEncodingError? {
      do { _ = try screen(first).encode() } catch { return error }
      return nil
    }

    @Test(arguments: ["Done", ""])
    func aLiteralTextWritesTheBytesOfTheStringOverload(literal: String) throws {
      let computed = try screen({ [$0.status.set(toText: RemoteString(literal))] }).encode()
      let constant = try screen({ [$0.status.set(to: literal)] }).encode()

      #expect(computed == constant)
    }

    @Test(arguments: ["Done", ""])
    func aLiteralTextIsShownByEveryReaderAfterATap(literal: String) throws {
      let probe = try play { [$0.status.set(toText: RemoteString(literal))] }

      try probe.tap(tapTitles[0])

      #expect(try observe(probe) == shown(literal))
    }

    @Test func aHostIntegerIsReadAtEachTap() throws {
      let probe = try play { [$0.status.set(toText: "Count \(hostCount)")] }

      try probe.tap(tapTitles[0])
      let afterFirst = try observe(probe)
      #expect(probe.session.setInteger(rewrittenCount, for: hostCount.name))
      try probe.tap(tapTitles[0])

      #expect(afterFirst == shown("Count \(initialCount)"))
      #expect(try observe(probe) == shown("Count \(rewrittenCount)"))
    }

    @Test func aStateExpressionIsComputedAtTheTap() throws {
      let probe = try play { [$0.status.set(toText: "\($0.count.wrappedValue + 1)")] }

      try probe.tap(tapTitles[0])

      #expect(try observe(probe) == shown("\(initialCount + 1)"))
    }

    @Test(arguments: [(flagOn: false, written: "Off"), (flagOn: true, written: "On")])
    func aSelectWritesTheBranchTheFlagChoosesAtTheTap(flagOn: Bool, written: String) throws {
      let probe = try play(
        { [$0.status.set(toText: $0.flag.wrappedValue.select(ifTrue: "On", ifFalse: "Off"))] },
        { [$0.flag.toggle()] })

      if flagOn { try probe.tap(tapTitles[1]) }
      try probe.tap(tapTitles[0])

      #expect(try observe(probe) == shown(written, flagOn: flagOn))
    }

    @Test func aBareHostTextIsCopiedAtTheTapNotFollowed() throws {
      let probe = try play { [$0.status.set(toText: RemoteString(hostTitle))] }

      try probe.tap(tapTitles[0])
      #expect(probe.session.setString(rewrittenTitle, for: hostTitle.name))

      #expect(try observe(probe) == shown(initialTitle))
    }

    @Test func aTextReadingTheStatusSeesTheValueOfThePreviousTap() throws {
      let probe = try play { [$0.status.set(toText: "\($0.status.wrappedValue)!")] }

      try probe.tap(tapTitles[0])
      let afterFirst = try observe(probe)
      try probe.tap(tapTitles[0])

      #expect(afterFirst == shown("idle!"))
      #expect(try observe(probe) == shown("idle!!"))
    }

    @Test func aChildWritesThroughTheBindingItWasGiven() throws {
      let probe = try ControlSessionProbe(RemoteDocument.stateTestScreen { LabelParent() })

      try probe.tap(tapTitles[0])

      #expect(try probe.texts() == ["\(initialCount)!", tapTitles[0]])
    }

    @Test func aWriteToAStateNoDocumentInstalledAddsNothingToATap() throws {
      let neverInstalled = RemoteState(wrappedValue: RemoteString(initialStatus)).projectedValue

      let withWrite = RemoteDocument.stateTestScreen {
        RemoteText("Tap").onTapGesture(neverInstalled.set(toText: "Done"))
      }
      let withoutActions = RemoteDocument.stateTestScreen { RemoteText("Tap").onTapGesture([]) }

      #expect(try withWrite.encode() == withoutActions.encode())
    }

    @Test func aBindingFromAnotherDocumentIsRefusedAsAWriteTarget() throws {
      let capture = BindingCapture()
      _ = try RemoteDocument.stateTestScreen { CapturingOwner(capture: capture) }.encode()
      let binding = try #require(capture.binding)

      let document = RemoteDocument.stateTestScreen {
        RemoteText("Tap").onTapGesture(binding.set(toText: "Done"))
      }

      #expect(throws: RemoteEncodingError.unsupportedContent(anotherDocumentRefusal)) {
        try document.encode()
      }
    }

    @Test func aSourceReadingAStateOfAnotherDocumentIsRefusedAsAWriteSource() throws {
      let capture = BindingCapture()
      _ = try RemoteDocument.stateTestScreen { CapturingOwner(capture: capture) }.encode()
      let source = try #require(capture.binding).wrappedValue

      let document = RemoteDocument.stateTestScreen { StatusWriter(source: source) }

      #expect(throws: RemoteEncodingError.unsupportedContent(anotherDocumentRefusal)) {
        try document.encode()
      }
    }

    /// Pins the current behaviour of `set(to: String)`, not a spec: actions on canonically equal
    /// literals compare equal although their bytes differ.
    @Test func theStringOverloadComparesCanonicallyEqualLiteralsAsEqual() throws {
      let capture = BindingCapture()
      _ = try RemoteDocument.stateTestScreen { CapturingOwner(capture: capture) }.encode()
      let composed = try #require(capture.composed)
      let decomposed = try #require(capture.decomposed)

      #expect(composed == decomposed)
    }

    @Test func aTextReadingTheCountWrittenBeforeItIsRefused() {
      let error = refusal {
        [
          $0.count.set(to: $0.count.wrappedValue + 1),
          $0.status.set(toText: "\($0.count.wrappedValue)"),
        ]
      }

      #expect(
        error == .tapTouchesAKeyAnotherActionWrites(name: StatusScreen.countDeclaredAt, action: 1))
    }

    @Test func aTextReadingTheCountWrittenAfterItIsAllowed() throws {
      let probe = try play {
        [
          $0.status.set(toText: "\($0.count.wrappedValue)"),
          $0.count.set(to: $0.count.wrappedValue + 1),
        ]
      }

      try probe.tap(tapTitles[0])

      #expect(try observe(probe) == shown("\(initialCount)"))
    }

    @Test func aBareTextStateReadAfterItsWriteIsAllowed() throws {
      let probe = try play {
        [$0.note.set(to: "x"), $0.status.set(toText: $0.note.wrappedValue)]
      }

      try probe.tap(tapTitles[0])

      #expect(try observe(probe) == shown("x"))
    }

    @Test func aComputedTextReadingATextStateWrittenBeforeItIsRefused() {
      let error = refusal {
        [$0.note.set(to: "x"), $0.status.set(toText: "\($0.note.wrappedValue)!")]
      }

      #expect(
        error == .tapTouchesAKeyAnotherActionWrites(name: StatusScreen.noteDeclaredAt, action: 1))
    }

    @Test func aTextReadingAStateWrittenByAnEarlierComputedTextIsRefused() {
      let error = refusal {
        [
          $0.note.set(toText: "\($0.count.wrappedValue)"),
          $0.status.set(toText: "\($0.note.wrappedValue)!"),
        ]
      }

      #expect(
        error == .tapTouchesAKeyAnotherActionWrites(name: StatusScreen.noteDeclaredAt, action: 1))
    }

    @Test func aTextReadingTheCountWrittenByAnotherTapModifierIsRefused() {
      var error: RemoteEncodingError?
      do {
        _ = try RemoteDocument.stateTestScreen { TwoTapModifiers() }.encode()
      } catch let refused {
        error = refused
      }

      #expect(
        error
          == .tapTouchesAKeyAnotherActionWrites(name: TwoTapModifiers.countDeclaredAt, action: 1))
    }

    /// Writes run in order, so the last wins (ClickModifierOperation.java:226-228).
    @Test func theLastOfTwoWritesToTheSameStateWins() throws {
      let probe = try play {
        [$0.status.set(toText: "first"), $0.status.set(toText: "second")]
      }

      try probe.tap(tapTitles[0])

      #expect(try observe(probe) == shown("second"))
    }

    private var anotherDocumentRefusal: String {
      "RemoteState declared at \(CapturingOwner.declaredAt) was installed by another document"
    }
  }
#endif
