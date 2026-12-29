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
    FramedContent("two with a view modifier") { OwnPair().modifier(OwnPadding()) },
    FramedContent("two with the same view modifier twice") {
      OwnPair().modifier(OwnPadding()).modifier(OwnPadding())
    },
    FramedContent("two with a view modifier that holds itself") {
      OwnPair().modifier(OwnPaddings(depth: 1))
    },
    FramedContent("a view modifier that puts itself around two") {
      Own().modifier(OwnReplacement(depth: 1))
    },
    FramedContent("a view of two that is also hidden in a stack") { OwnTwig(isHidden: false) },
    FramedContent("a view modifier that adds one") { Own().modifier(OwnBadge()) },
    FramedContent("two, weighted") { OwnPair().flexWeight(1) },
    FramedContent("a text and a background around nothing") {
      RemoteText("a")
      EmptyRemoteView().background(.black, in: .roundedRectangle(cornerRadius: 4))
    },
    FramedContent("a text and a rounded background around two") {
      RemoteText("a")
      OwnPair().background(.black, in: .roundedRectangle(cornerRadius: 4))
    },
    // Each level is another type, so the types never tell that there is one child.
    FramedContent("a view of itself with another argument") { OwnGenericTree<Int>(depth: 1) },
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
    FramedContent("a view with a view modifier") { Own().modifier(OwnPadding()) },
    FramedContent("a view with two view modifiers") {
      Own().modifier(OwnPadding()).modifier(OwnPadding())
    },
    FramedContent("a view with a view modifier that holds itself") {
      Own().modifier(OwnPaddings(depth: 1))
    },
    FramedContent("a view with a view modifier 32 times") {
      Own().modifier(Twice(Twice(Twice(Twice(Twice(OwnPadding()))))))
    },
    FramedContent("two in a stack of a view modifier that holds itself") {
      OwnPair().modifier(OwnGroup(depth: 1))
    },
    FramedContent("a view of itself with another argument, in a stack of its view modifier") {
      OwnGenericTree<Int>(depth: 1).modifier(OwnLayers())
    },
    FramedContent("two in a stack of their view modifier") { OwnPair().modifier(OwnLayers()) },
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

  /// The stack of a view modifier does not know the view it is put around.
  @Test func anUnknownModifiedViewIsCentredByABox() throws {
    func boxCount(_ distribution: RemoteVerticalDistribution?) throws -> Int {
      try FramedContent.boxCount(of: OwnPair().modifier(OwnColumn(distribution: distribution)))
    }

    #expect(try boxCount(nil) == boxCount(.top) + 1)
  }

  /// Also where the same view modifier is put around a view in it.
  @Test func anUnknownViewOfAModifierThatHoldsItselfIsCentredByABox() throws {
    func boxCount(_ distribution: RemoteVerticalDistribution?) throws -> Int {
      try FramedContent.boxCount(
        of: OwnPair().modifier(OwnColumns(depth: 0, distribution: distribution))
          .frame(height: 100))
    }

    #expect(try boxCount(nil) == boxCount(.top) + 1)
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
      try Self.boxCount(
        of: RemoteVStack(spacing: 4, distribution: distribution, content: content)
          .frame(height: 100))
    }
  }

  static func boxCount(of view: some RemoteView) throws -> Int {
    let document = RemoteDocument(width: 200, height: 200) { view }
    return try WireDocument.load(from: document.encode()).operations.count {
      $0.opCode == .boxLayout
    }
  }

  func centringBoxCount() throws -> Int { try boxCount(nil) - boxCount(.top) }
}

private struct Own: RemoteView {
  var body: some RemoteView { RemoteText("a") }
}

private struct OwnPadding: RemoteViewModifier {
  func body(content: Content) -> some RemoteView { content.padding(1) }
}

/// Holds itself `depth` times.
private struct OwnPaddings: RemoteViewModifier {
  let depth: Int

  @RemoteViewBuilder func body(content: Content)
    -> RemoteConditionalContent<RemoteModifiedByViewModifier<Content, OwnPaddings>, Content>
  {
    if depth > 0 { content.modifier(OwnPaddings(depth: depth - 1)) } else { content }
  }
}

private struct OwnGroup: RemoteViewModifier {
  let depth: Int

  @RemoteViewBuilder func body(content: Content)
    -> RemoteConditionalContent<
      RemoteModifiedByViewModifier<Content, OwnGroup>, RemoteZStack<Content>
    >
  {
    if depth > 0 { content.modifier(OwnGroup(depth: depth - 1)) } else { RemoteZStack { content } }
  }
}

private struct OwnReplacement: RemoteViewModifier {
  let depth: Int

  @RemoteViewBuilder func body(content: Content)
    -> RemoteConditionalContent<RemoteModifiedByViewModifier<OwnPair, OwnReplacement>, Content>
  {
    if depth > 0 { OwnPair().modifier(OwnReplacement(depth: depth - 1)) } else { content }
  }
}

private struct Twice<Modifier: RemoteViewModifier>: RemoteViewModifier {
  let modifier: Modifier

  init(_ modifier: Modifier) { self.modifier = modifier }

  func body(content: Content) -> some RemoteView { content.modifier(modifier).modifier(modifier) }
}

private struct OwnColumn: RemoteViewModifier {
  let distribution: RemoteVerticalDistribution?

  func body(content: Content) -> some RemoteView {
    RemoteVStack(spacing: 4, distribution: distribution) {
      RemoteEnvironmentReader { _ in content }
    }
    .frame(height: 100)
  }
}

private struct OwnColumns: RemoteViewModifier {
  let depth: Int
  let distribution: RemoteVerticalDistribution?

  func body(content: Content)
    -> RemoteVStack<
      RemoteConditionalContent<RemoteModifiedByViewModifier<Content, OwnColumns>, Content>
    >
  {
    RemoteVStack(spacing: 4, distribution: distribution) {
      if depth > 0 {
        content.modifier(OwnColumns(depth: depth - 1, distribution: distribution))
      } else {
        content
      }
    }
  }
}

private struct OwnLayers: RemoteViewModifier {
  func body(content: Content) -> some RemoteView { RemoteZStack { content } }
}

private struct OwnBadge: RemoteViewModifier {
  @RemoteViewBuilder func body(content: Content) -> some RemoteView {
    content
    RemoteText("1")
  }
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

private struct OwnGenericTree<Argument>: RemoteView {
  let depth: Int

  var body: RemoteConditionalContent<OwnGenericTree<[Argument]>, RemoteText> {
    if depth > 0 { OwnGenericTree<[Argument]>(depth: depth - 1) } else { RemoteText("a") }
  }
}

private struct OwnTreeOfPairs: RemoteView {
  let depth: Int

  var body: RemoteConditionalContent<OwnTreeOfPairs, OwnPair> {
    if depth > 0 { OwnTreeOfPairs(depth: depth - 1) } else { OwnPair() }
  }
}

/// `OwnBranch` and `OwnBranches` hold each other, and one is met inside the other first.
private struct OwnTwig: RemoteView {
  let isHidden: Bool

  var body: some RemoteView {
    if isHidden { OwnBranches(depth: 0).modifier(OwnLayers()) } else { OwnBranch(depth: 0) }
  }
}

private struct OwnBranch: RemoteView {
  let depth: Int

  var body: OwnBranches { OwnBranches(depth: depth) }
}

private struct OwnBranches: RemoteView {
  let depth: Int

  var body: RemoteConditionalContent<OwnBranch, OwnPair> {
    if depth > 0 { OwnBranch(depth: depth - 1) } else { OwnPair() }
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
