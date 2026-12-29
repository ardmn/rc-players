import RcCreation
import RcCreationAppleUI
import RcWireOperations
import Testing

/// The box that centres a framed stack changes nothing that is spoken: of two descriptions of one
/// view the outer one is written, as for a stack that needs no box.
@Suite struct RemoteFramedStackDescriptionTests {
  @Test(
    arguments: DescribedStack.Surroundings.allCases,
    DescribedStack.Content.allCases.flatMap { content in
      DescribedStack.Frame.allCases.map { (content, $0) }
    })
  func aCentredStackSpeaksAsOneWithoutABox(
    surroundings: DescribedStack.Surroundings, stack: (DescribedStack.Content, DescribedStack.Frame)
  ) throws {
    let (content, frame) = stack
    let centred = DescribedStack(content: content, frame: frame, distribution: nil)
    let withoutBox = DescribedStack(content: content, frame: frame, distribution: .top)

    let texts = try surroundings.texts(around: centred)

    #expect(texts == (try surroundings.texts(around: withoutBox)))
    #expect(texts.contains(DescribedStack.outerWords))
    #expect(!texts.contains(DescribedStack.innerWords))
  }

  /// `.contain` leaves the label's views elements of their own beside the row's.
  @Test func aViewInAnAlignedFrameOfAButtonsLabelKeepsItsDescription() throws {
    let content = RemoteColor.red.frame(width: 20, height: 20)
      .accessibilityValue("on").accessibilityLabel("Detail").onTapGesture(.host(id: 1))
      .frame(width: 100, height: 60, alignment: .leading)

    let texts = try DescribedStack.Surroundings.texts(
      RemoteSection {
        RemoteButton(action: .host(id: 3)) { content }
          .accessibilityLabel("Row").accessibilityValue("3")
          .accessibilityElement(children: .contain)
      })

    #expect(Set(texts).isSuperset(of: ["Row", "3", "Detail", "on"]), "\(texts)")
  }
}

/// A stack with a tap and a description, whose variable a text in it declares with another default:
/// a document that wrote both is refused.
struct DescribedStack: RemoteView {
  enum Content: CaseIterable {
    case oneText, twoTexts, ownViewOfOneText
  }

  enum Frame: CaseIterable {
    case height, widthAndHeight
  }

  static let outerWords = "Outer"
  static let innerWords = "Inner"
  private static let name = "title"

  let content: Content
  let frame: Frame
  let distribution: RemoteVerticalDistribution?

  var body: some RemoteView {
    RemoteVStack(spacing: 4, distribution: distribution) {
      switch content {
      case .oneText: title
      case .twoTexts:
        title
        RemoteText("Detail")
      case .ownViewOfOneText: OwnTitle(title: title, hasDetail: false)
      }
    }
    .accessibilityLabel(RemoteString(RemoteVariable(Self.name, default: Self.innerWords)))
    .onTapGesture(.host(id: 1))
    .frame(width: frame == .widthAndHeight ? 100 : nil, height: 100)
  }

  private var title: RemoteText {
    RemoteText(RemoteString(RemoteVariable(Self.name, default: "Child")))
  }

  private struct OwnTitle: RemoteView {
    let title: RemoteText
    let hasDetail: Bool

    var body: some RemoteView {
      title
      if hasDetail { RemoteText("Detail") }
    }
  }
}

extension DescribedStack {
  /// What stands between the stack's frame and its outer description.
  enum Surroundings: CaseIterable {
    case nothing, tappedBackground, alignedFrame, twoAlignedFrames, widerFrame, listRow, listButton

    /// The texts of a document with `stack` in these surroundings, in their order.
    func texts(around stack: DescribedStack) throws -> [String] {
      let label = RemoteString(DescribedStack.outerWords)
      return switch self {
      case .nothing: try Self.texts(stack.accessibilityLabel(label))
      case .tappedBackground:
        try Self.texts(
          stack.background(.blue).onTapGesture(.host(id: 2)).accessibilityLabel(label))
      case .alignedFrame:
        try Self.texts(
          stack.background(.blue).onTapGesture(.host(id: 2))
            .frame(width: 150, alignment: .leading).accessibilityLabel(label))
      case .twoAlignedFrames:
        try Self.texts(
          stack.frame(width: 150, alignment: .leading).frame(width: 180, alignment: .trailing)
            .accessibilityLabel(label))
      case .widerFrame: try Self.texts(stack.frame(width: 150).accessibilityLabel(label))
      case .listRow: try Self.texts(RemoteSection { stack.accessibilityLabel(label) })
      case .listButton:
        try Self.texts(
          RemoteSection {
            RemoteButton(action: .host(id: 3)) { stack }.accessibilityLabel(label)
          })
      }
    }

    static func texts(_ view: some RemoteView) throws -> [String] {
      let document = RemoteDocument(width: 200, height: 200) { view }
      return try WireDocument.load(from: document.encode()).operations.compactMap { operation in
        if case .textData(let text) = operation { text.text } else { nil }
      }
    }
  }
}
