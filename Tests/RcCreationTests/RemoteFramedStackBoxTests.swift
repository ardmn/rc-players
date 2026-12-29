import RcCreation
import RcWireOperations
import Testing

/// A framed stack with a gap is centred in a box where its content may be several children: the gaps
/// beside a child that fills the stack would move the middle. One child has no gap and needs no box.
@Suite struct RemoteFramedStackBoxTests {
  private static let several: [FramedContent] = [
    FramedContent("two texts") {
      RemoteText("a")
      RemoteText("b")
    },
    FramedContent("a loop over two") {
      RemoteForEach([1, 2], id: \.self) { _ in RemoteText("a") }
    },
    FramedContent("a chosen branch of two") {
      if isShown {
        RemoteText("a")
        RemoteText("b")
      }
    },
    FramedContent("two erased as one") { AnyRemoteView(OwnPair()) },
    FramedContent("a view of two") { OwnPair() },
    FramedContent("a view of a view of two") { OwnContent { OwnPair() } },
    FramedContent("a view that may add one") { OwnWithOption(hasDetail: false) },
    FramedContent("a view of a loop") {
      OwnContent { RemoteForEach([1], id: \.self) { _ in Own() } }
    },
    FramedContent("a view of an erased one") { OwnContent { AnyRemoteView(Own()) } },
    FramedContent("a view with a modified body of two") { OwnContent { OwnPair().padding(1) } },
    FramedContent("a reader of two") { RemoteEnvironmentReader { _ in OwnPair() } },
    FramedContent("a button, whose style makes any view") {
      RemoteButton(action: .host(id: 1)) { RemoteText("a") }
    },
    FramedContent("two, weighted") { OwnPair().flexWeight(1) },
    FramedContent("a text and a background around nothing") {
      RemoteText("a")
      EmptyRemoteView().background(.black, in: .roundedRectangle(cornerRadius: 4))
    },
    FramedContent("a text and a rounded background around two") {
      RemoteText("a")
      OwnPair().background(.black, in: .roundedRectangle(cornerRadius: 4))
    },
    FramedContent("a view of itself or of two") { OwnTreeOfPairs(depth: 1) },
    FramedContent("a text and a fixed space") {
      RemoteText("a")
      RemoteSpacer(length: 4)
    },
  ]

  private static let one: [FramedContent] = [
    FramedContent("nothing") { EmptyRemoteView() },
    FramedContent("a text") { RemoteText("a") },
    FramedContent("a text beside nothing") {
      RemoteText("a")
      EmptyRemoteView()
    },
    FramedContent("a loop over one") { RemoteForEach([1], id: \.self) { _ in RemoteText("a") } },
    FramedContent("a text and a branch not taken") {
      RemoteText("a")
      if !isShown { RemoteText("b") }
    },
    FramedContent("a view") { Own() },
    FramedContent("a view of a view") { OwnContent { Own() } },
    FramedContent("a view of a modified one") { OwnContent { Own().padding(1).tint(.black) } },
    FramedContent("a view of either of two") { OwnEither(isFirst: true) },
    FramedContent("a view of a row of two") { OwnContent { RemoteHStack { OwnPair() } } },
    FramedContent("an erased view") { AnyRemoteView(Own()) },
    FramedContent("a reader") { RemoteEnvironmentReader { _ in Own() } },
    FramedContent("a view of a reader") { OwnContent { RemoteEnvironmentReader { _ in Own() } } },
    FramedContent("a text and a switch without states") {
      RemoteText("a")
      RemoteSwitch(0, in: 0..<0) { _ in RemoteText("b") }
    },
    FramedContent("a switch between pairs") { RemoteSwitch(0, in: 0..<2) { _ in OwnPair() } },
    FramedContent("one, weighted") { Own().flexWeight(1) },
    FramedContent("a rounded background around two") {
      OwnPair().background(.black, in: .roundedRectangle(cornerRadius: 4))
    },
    FramedContent("a text and an uneven background around nothing") {
      RemoteText("a")
      EmptyRemoteView().background(.black, in: unevenCorners)
    },
    FramedContent("a view of itself, ended") { OwnTree(depth: 0) },
    FramedContent("a view of itself") { OwnTree(depth: 3) },
  ]

  @Test(arguments: several)
  func severalChildrenAreCentredByABox(content: FramedContent) throws {
    #expect(try content.centringBoxCount() == 1)
  }

  @Test(arguments: one)
  func oneChildIsCentredWithoutABox(content: FramedContent) throws {
    #expect(try content.centringBoxCount() == 0)
  }

  /// The one spoken description is written once, so its `title` is declared beside no other.
  @Test func aStacksDescriptionMayGiveItsChildsVariableAnotherDefault() throws {
    try Self.checkDescriptions {
      Self.title
      if !isShown { RemoteText("Detail") }
    }
  }

  @Test func theDescriptionOfAStackInABoxMayToo() throws {
    try Self.checkDescriptions {
      OwnContent {
        Self.title
        if !isShown { RemoteText("Detail") }
      }
    }
    try Self.checkDescriptions {
      Self.title
      RemoteText("Detail")
    }
  }

  private static let title = RemoteText(
    RemoteString(RemoteVariable("title", default: "Child")))

  /// A row described twice speaks the outer words, with no trace of the inner ones.
  private static func checkDescriptions<Content: RemoteStackContent>(
    @RemoteViewBuilder _ content: () -> Content
  ) throws {
    let row = RemoteHStack(spacing: 4, content: content)
      .accessibilityLabel(RemoteString(RemoteVariable("title", default: "Inner")))
      .onTapGesture(.host(id: 1))
      .frame(width: 100)
      .background(.blue)
      .onTapGesture(.host(id: 2))
      .accessibilityLabel("Outer")

    let document = RemoteDocument(width: 200, height: 200) { row }
    let texts = try WireDocument.load(from: document.encode()).operations.compactMap {
      if case .textData(let text) = $0 { text.text } else { nil }
    }

    #expect(texts.contains("Outer"))
    #expect(!texts.contains("Inner"))
  }
}

/// A condition the compiler does not see through.
private let isShown = !CommandLine.arguments.isEmpty

/// The content of a column 4 points apart, 100 high.
struct FramedContent: CustomTestStringConvertible, Sendable {
  let testDescription: String
  /// The boxes a column with this content writes; a set distribution centres nothing.
  private let boxCount: @Sendable (RemoteVerticalDistribution?) throws -> Int

  init<Content: RemoteStackContent>(
    _ name: String, @RemoteViewBuilder content: @escaping @Sendable () -> Content
  ) {
    testDescription = name
    boxCount = { distribution in
      let document = RemoteDocument(width: 200, height: 200) {
        RemoteVStack(spacing: 4, distribution: distribution, content: content).frame(height: 100)
      }
      return try WireDocument.load(from: document.encode()).operations.count {
        $0.opCode == .boxLayout
      }
    }
  }

  func centringBoxCount() throws -> Int { try boxCount(nil) - boxCount(.top) }
}

private struct Own: RemoteView {
  var body: some RemoteView { RemoteText("a") }
}

private struct OwnPair: RemoteView {
  var body: some RemoteView {
    RemoteText("a")
    RemoteText("b")
  }
}

private struct OwnWithOption: RemoteView {
  let hasDetail: Bool

  var body: some RemoteView {
    RemoteText("a")
    if hasDetail { RemoteText("b") }
  }
}

private struct OwnEither: RemoteView {
  let isFirst: Bool

  var body: some RemoteView {
    if isFirst { RemoteText("a") } else { RemoteColor.black.frame(width: 4, height: 4) }
  }
}

/// Holds itself `depth` times, then a text.
private struct OwnTree: RemoteView {
  let depth: Int

  var body: RemoteConditionalContent<OwnTree, RemoteText> {
    if depth > 0 { OwnTree(depth: depth - 1) } else { RemoteText("a") }
  }
}

private struct OwnTreeOfPairs: RemoteView {
  let depth: Int

  var body: RemoteConditionalContent<OwnTreeOfPairs, OwnPair> {
    if depth > 0 { OwnTreeOfPairs(depth: depth - 1) } else { OwnPair() }
  }
}

/// A shape whose background clips its content instead of drawing a box behind it.
private let unevenCorners = RemoteShape.roundedCorners(
  topLeading: 1, topTrailing: 2, bottomLeading: 3, bottomTrailing: 4)

private struct OwnContent<Content: RemoteView>: RemoteView {
  let content: Content

  init(@RemoteViewBuilder content: () -> Content) { self.content = content() }

  var body: some RemoteView { content }
}
