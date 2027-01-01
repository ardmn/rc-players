#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import CoreGraphics
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore

  /// The input matrix: every chain × every content × both densities, for one rounded clip written
  /// before any background or border. Places are AndroidX's at 81a15b38f0c7, never the player's.
  struct InsetClipScene: CustomTestStringConvertible {
    let chain: InsetClipChain
    let content: InsetClipContent
    let density: Int

    static let densities = [1, 2]
    static let all = InsetClipChain.allCases.flatMap { chain in
      InsetClipContent.allCases.flatMap { content in
        densities.map { InsetClipScene(chain: chain, content: content, density: $0) }
      }
    }

    var testDescription: String { "\(chain), \(content), density \(density)" }

    /// The document, or the same without its clip.
    func document(clips: Bool = true) -> WrapperDocument {
      var document = WrapperDocument(
        items: [content.item(chain.modifiers(clips: clips), size: chain.contentSize)])
      document.label = InsetClipContent.solidLine
      document.floats[WrapperVariables.scrollPosition] = InsetClipChain.scrolledDistance
      if density != 1 { document.dpDensity = Float(density) }
      return document
    }

    /// How far, in pixels, `pixelCentre` is outside what AndroidX paints; negative inside.
    func distance(to pixelCentre: CGPoint) -> CGFloat {
      let scale = CGFloat(density)
      return max(
        chain.clip.scaled(by: scale).distance(to: pixelCentre),
        content.painted(in: chain.contentFrame).scaled(by: scale).distance(to: pixelCentre))
    }

    /// The part of the picture the expectation speaks about, in pixels.
    var judged: CGRect {
      chain.judged.applying(
        CGAffineTransform(scaleX: CGFloat(density), y: CGFloat(density)))
    }

    /// The corners the clip cuts from what is painted, in pixels.
    var cutCorners: [CGRect] {
      let corners = chain.clip.scaled(by: CGFloat(density)).cornerSquares
      return chain.cutCorners.intersection(content.corners).sorted().map { corners[$0] }
    }
  }

  /// The modifiers around the clip, and where AndroidX puts it.
  enum InsetClipChain: CaseIterable {
    /// The knob of a switch.
    case knobPadding
    /// The knob of a switch that is on.
    case knobAtTheEnd
    case unevenPadding
    case offsetBeforeTheClip
    case offsetAfterTheClip
    case requiredWidth
    /// Reaches out of the component's own box, on the left out of the page too.
    case requiredWidthWithoutPadding
    case scroll
    /// Counts as 0 (`PaddingModifierOperation.java:64-66`).
    case negativePadding
    case radiusOverHalfTheHeight
    case radiusOfZero
    case radiusOfZeroWithoutPadding
    /// Skia rounds nothing by a radius below 0.
    case negativeRadius

    static let scrolledDistance: Float = 10

    private static let inset: Float = 8
    private static let smallRadius: Float = 6
    /// What the clip holds in every chain but the knob's.
    private static let contentSize = CGSize(width: 40, height: 24)
    private static let widthRequired: Float = 60
    private static let roomForRequiredWidth: Float = 20
    private static let scrolledHeight: CGFloat = 60
    private static let offset = CGVector(dx: 5, dy: 7)

    /// Whether the clip still cuts the whole box: one layer can't cut at a viewport and a longer
    /// clip, and a clip that can leave the component's box would show what the box hides.
    var isCutTooWide: Bool {
      switch self {
      case .scroll, .offsetAfterTheClip, .requiredWidth: true
      default: false
      }
    }

    /// The size written after the clip.
    var contentSize: CGSize? {
      switch self {
      case .knobPadding, .knobAtTheEnd: CGSize(width: 27, height: 27)
      case .requiredWidth, .requiredWidthWithoutPadding: nil
      case .scroll: CGSize(width: Self.contentSize.width, height: Self.scrolledHeight)
      default: Self.contentSize
      }
    }

    func modifiers(clips: Bool) -> [WrapperModifier] {
      let move = WrapperModifier.offset(x: Float(Self.offset.dx), y: Float(Self.offset.dy))
      let viewport = WrapperModifier.size(
        width: Float(Self.contentSize.width), height: Float(Self.contentSize.height))
      let clip = clips ? [WrapperModifier.roundedClip(radius: writtenRadius)] : []
      return switch self {
      case .knobPadding: [.padding(2)] + clip
      case .knobAtTheEnd: [.unevenPadding(left: 22, top: 2, right: 2, bottom: 2)] + clip
      case .unevenPadding: [.unevenPadding(left: 8, top: 4, right: 2, bottom: 6)] + clip
      case .offsetBeforeTheClip: [.padding(Self.inset), move] + clip
      case .offsetAfterTheClip: [.padding(Self.inset)] + clip + [move]
      case .requiredWidth:
        [.padding(Self.roomForRequiredWidth), viewport, .requiredWidth(Self.widthRequired)] + clip
      case .requiredWidthWithoutPadding: [viewport, .requiredWidth(Self.widthRequired)] + clip
      case .scroll:
        [.padding(Self.inset), viewport, .draggedVerticalScroll(position: Self.scrolledDistance)]
          + clip
      case .negativePadding: [.padding(-5)] + clip
      case .radiusOverHalfTheHeight, .radiusOfZero, .negativeRadius:
        [.padding(Self.inset)] + clip
      case .radiusOfZeroWithoutPadding: clip
      }
    }

    private var writtenRadius: Float {
      switch self {
      case .knobPadding, .knobAtTheEnd: 13.5
      case .radiusOverHalfTheHeight: 100
      case .radiusOfZero, .radiusOfZeroWithoutPadding: 0
      case .negativeRadius: -5
      default: Self.smallRadius
      }
    }

    var clip: RoundedShape {
      let radius = CGFloat(Self.smallRadius)
      return switch self {
      // `CompositionalMeasurePolicy.java:968-983`, `:1009-1013`.
      case .knobPadding: RoundedShape(CGRect(x: 2, y: 2, width: 27, height: 27), radius: 13.5)
      case .knobAtTheEnd: RoundedShape(CGRect(x: 22, y: 2, width: 27, height: 27), radius: 13.5)
      case .unevenPadding:
        RoundedShape(CGRect(x: 8, y: 4, width: 40, height: 24), radius: radius)
      // `ComponentModifiers.java:646-659`: only an offset before the clip moves it.
      case .offsetBeforeTheClip:
        RoundedShape(CGRect(x: 13, y: 15, width: 40, height: 24), radius: radius)
      case .offsetAfterTheClip:
        RoundedShape(CGRect(x: 8, y: 8, width: 40, height: 24), radius: radius)
      // `CompositionalMeasurePolicy.java:656-676`: centred, 10 further left than the padding of 20.
      case .requiredWidth:
        RoundedShape(CGRect(x: 10, y: 20, width: 60, height: 24), radius: radius)
      case .requiredWidthWithoutPadding:
        RoundedShape(CGRect(x: -10, y: 0, width: 60, height: 24), radius: radius)
      // `CompositionalMeasurePolicy.java:987-1007`, `LayoutComponent.java:827-839`.
      case .scroll: RoundedShape(CGRect(x: 8, y: 8, width: 40, height: 60), radius: radius)
      case .negativePadding:
        RoundedShape(CGRect(x: 0, y: 0, width: 40, height: 24), radius: radius)
      // `AndroidPaintContext.java:1530-1552`: Skia shrinks radii that do not fit to half the side.
      case .radiusOverHalfTheHeight:
        RoundedShape(CGRect(x: 8, y: 8, width: 40, height: 24), radius: 12)
      case .radiusOfZero, .negativeRadius: RoundedShape(CGRect(x: 8, y: 8, width: 40, height: 24))
      case .radiusOfZeroWithoutPadding: RoundedShape(CGRect(x: 0, y: 0, width: 40, height: 24))
      }
    }

    /// Where the content is: at the clip, unless an offset follows it.
    var contentFrame: CGRect {
      self == .offsetAfterTheClip
        ? clip.frame.offsetBy(dx: Self.offset.dx, dy: Self.offset.dy) : clip.frame
    }

    /// The whole picture; of a scroll only its viewport and what is beside and above it, since the
    /// matrix does not say who cuts the content below.
    var judged: CGRect {
      let side = CGFloat(WrapperDocument.side)
      let viewportBottom = CGFloat(Self.inset) + Self.contentSize.height
      return CGRect(x: 0, y: 0, width: side, height: self == .scroll ? viewportBottom : side)
    }

    /// Which of `RoundedShape.cornerSquares` hold content that the clip cuts away.
    fileprivate var cutCorners: Set<Int> {
      switch self {
      case .offsetAfterTheClip: [3]  // lint-ok: R13 bottom right: the content has left the others
      case .scroll: [0, 1]
      case .radiusOfZero, .radiusOfZeroWithoutPadding, .negativeRadius: []
      // The page cuts the left ones.
      case .requiredWidthWithoutPadding: [1, 3]  // lint-ok: R13 the right corners
      default: [0, 1, 2, 3]  // lint-ok: R13 every corner
      }
    }
  }

  /// What the clipped component shows.
  enum InsetClipContent: CaseIterable {
    /// A background, written after the clip.
    case color
    case picture
    case text
    /// Children that reach out of the clip on every side.
    case stack

    static let componentID = WrapperScene.first
    /// A line of full blocks, wider than any content here.
    static let solidLine = String(repeating: "\u{2588}", count: 20)
    private static let reach: Float = 10

    func item(_ chain: [WrapperModifier], size: CGSize?) -> WrapperItem {
      let sized = size.map {
        [WrapperModifier.size(width: Float($0.width), height: Float($0.height))]
      }
      let modifiers = chain + (sized ?? [])
      return switch self {
      case .color:
        .node(.box, componentID: Self.componentID, modifiers + [.background(.red)])
      case .picture: .node(.image, componentID: Self.componentID, modifiers)
      case .text: .node(.text, componentID: Self.componentID, modifiers)
      case .stack:
        .node(
          .box, componentID: Self.componentID, modifiers,
          [WrapperScene.wrapped(Self.childrenReachingOut(of: size ?? Self.requiredSize))])
      }
    }

    /// The content of the chain that has no size after its clip.
    private static let requiredSize = CGSize(width: 60, height: 24)

    /// One child moved towards each corner: together they cover the content and `reach` around it.
    private static func childrenReachingOut(of size: CGSize) -> [WrapperItem] {
      let moves = [-reach, reach].flatMap { y in [-reach, reach].map { x in (x: x, y: y) } }
      return moves.enumerated().map { index, move in
        .node(
          .box, componentID: WrapperScene.second + index,
          [
            .offset(x: move.x, y: move.y),
            .size(width: Float(size.width), height: Float(size.height)), .background(.blue),
          ])
      }
    }

    /// What the content covers without a clip.
    func painted(in contentFrame: CGRect) -> RoundedShape {
      let reach = -CGFloat(Self.reach)
      return RoundedShape(
        self == .stack ? contentFrame.insetBy(dx: reach, dy: reach) : contentFrame)
    }

    /// Which of `RoundedShape.cornerSquares` it paints; one line of text ends above the lower ones.
    fileprivate var corners: Set<Int> {
      self == .text ? [0, 1] : [0, 1, 2, 3]  // lint-ok: R13 every corner
    }

    /// Whether it covers all of its frame, so that a blank pixel inside is a fault.
    var isSolid: Bool { self != .text }
  }
#endif
