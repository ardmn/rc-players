import CoreGraphics
import Foundation
import QuartzCore
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

#if canImport(UIKit)
  import UIKit

  private typealias BackingHostView = UIView
  private typealias BackingCanvasView = NativeCanvasView
#elseif canImport(AppKit)
  import AppKit

  private typealias BackingHostView = NSView
  private typealias BackingCanvasView = NativeMacCanvasView
#endif

#if canImport(UIKit) || canImport(AppKit)
  @MainActor
  private func backingWidths(in view: BackingHostView) -> [CGFloat] {
    var widths = view.subviews.flatMap(backingWidths)
    if view is BackingCanvasView { widths.append(view.bounds.width) }
    let layer: CALayer? = view.layer
    if let mask = layer?.mask { widths.append(mask.bounds.width) }
    return widths
  }
#endif

extension ModifierChainDocument {
  /// Clips before any decoration are folded into the box rather than allocated as masks.
  static func clippedOnTheBox(clipCount: Int) -> Data {
    decorated(
      Array(repeating: .roundedClip(radius: side / 4), count: clipCount)
        + [.background(.red), .width(side), .height(side)])
  }

  /// The box with a background and then `clipCount` rounded clips, each of which masks the content.
  static func clippedAfterTheBackground(clipCount: Int) -> Data {
    decorated(
      [.background(.red)] + Array(repeating: .roundedClip(radius: side / 4), count: clipCount)
        + [.width(side), .height(side)])
  }

  /// Clip counts whose costs differ by one mask per extra clip.
  static let (fewerClips, moreClips) = (1, 3)

  /// Boxes nested in one another, each holding the next in its content.
  static let nestedBoxCount = 7

  /// `nestedBoxCount` boxes clipped on their own bounds, and the same with each clip after a
  /// background, which keeps each box's content in a masked container view.
  static let (nestedBoxesClippedOnTheBox, nestedBoxesClippedInAContainer) = (
    nestedBoxes([.clipRect], count: nestedBoxCount),
    nestedBoxes([.background(.red), .clipRect], count: nestedBoxCount)
  )

  /// A box with no content clipped on its own bounds, and the same with the clip after a
  /// background, which masks its content container.
  static let (emptyBoxClippedOnTheBox, emptyBoxClippedInAContainer) = (
    decorated([.clipRect, .width(side), .height(side)], childInContentWrapper: false),
    decorated(
      [.background(.red), .clipRect, .width(side), .height(side)], childInContentWrapper: false)
  )

  /// A clickable box whose clip, a circle, is written before or after its background.
  static func clickableCircle(clipBeforeBackground: Bool) -> Data {
    let clip = Modifier.roundedClip(radius: side / 2)
    return decorated(
      (clipBeforeBackground ? [clip, .background(.red)] : [.background(.red), clip])
        + [.click, .width(side), .height(side)])
  }

  /// A point in the box but outside its circle: one point in from the top-left corner.
  static let cornerOutsideTheCircle = CGPoint(x: 1, y: 1)
}

/// The smallest limit, from 1 up to `ceiling`, that `accepts`.
private func smallestAcceptedLimit(upTo ceiling: Int = 256, _ accepts: (Int) -> Bool) -> Int? {
  (1...ceiling).first(where: accepts)
}

/// A component's decorations move between its own layer and their sublayers or mask as a new
/// frame changes the paddings before them.
@MainActor @Suite struct NativeModifierDecorationsTransitionTests {
  private static let bounds = CGRect(x: 0, y: 0, width: 40, height: 40)
  private static let inset = NativeSwiftInsets(left: 8, top: 8, right: 8, bottom: 8)
  private static let red = CGColor(red: 1, green: 0, blue: 0, alpha: 1)

  private static func layer() -> CALayer {
    let layer = CALayer()
    layer.bounds = bounds
    return layer
  }

  private static func decorations(backgroundInset: NativeSwiftInsets) -> NativeModifierDecorations {
    NativeModifierDecorations(
      background: red, chain: NativeSwiftModifierChainGeometry(background: backgroundInset))
  }

  @Test func anInsetBackgroundMovesBackToTheLayerWhenItsPaddingGoesAway() {
    let layer = Self.layer()

    Self.decorations(backgroundInset: Self.inset).apply(to: layer)

    #expect(layer.backgroundColor == nil)
    let inset = CGFloat(Self.inset.left)
    #expect(layer.sublayers?.map(\.frame) == [Self.bounds.insetBy(dx: inset, dy: inset)])

    Self.decorations(backgroundInset: NativeSwiftInsets()).apply(to: layer)

    #expect(layer.backgroundColor == Self.red)
    #expect(layer.sublayers == nil || layer.sublayers?.isEmpty == true)
  }

  /// Paddings are document units; the host's scale turns them into points.
  @Test func anInsetFollowsTheInsetScale() {
    let layer = Self.layer()
    let scale: CGFloat = 2
    let decorations = NativeModifierDecorations(
      background: Self.red, chain: NativeSwiftModifierChainGeometry(background: Self.inset),
      insetScale: scale)

    decorations.apply(to: layer)

    let scaledInset = CGFloat(Self.inset.left) * scale
    #expect(
      layer.sublayers?.map(\.frame) == [Self.bounds.insetBy(dx: scaledInset, dy: scaledInset)])
  }

  @Test func anInsetClipMasksUntilItsPaddingGoesAway() {
    let layer = Self.layer()
    let decorations = NativeModifierDecorations(
      chain: NativeSwiftModifierChainGeometry(clips: [NativeSwiftModifierClip(inset: Self.inset)]))

    decorations.apply(to: layer)

    #expect(layer.mask != nil)
    #expect(!layer.masksToBounds)

    NativeModifierDecorations(
      chain: NativeSwiftModifierChainGeometry(clips: [NativeSwiftModifierClip()])
    ).apply(to: layer)

    #expect(layer.mask == nil)
    #expect(layer.masksToBounds)
  }

  /// Each inset clip nests its mask in the one before, and a clip that goes away takes its mask
  /// with it.
  @Test func eachInsetClipNestsAMaskUntilItGoesAway() {
    let layer = Self.layer()
    let outerClip = NativeSwiftModifierClip(inset: Self.inset)
    let decorations = NativeModifierDecorations(
      chain: NativeSwiftModifierChainGeometry(clips: [outerClip, outerClip]))

    decorations.apply(to: layer)

    #expect(layer.mask?.mask != nil)
    #expect(layer.mask?.mask?.mask == nil)

    NativeModifierDecorations(chain: NativeSwiftModifierChainGeometry(clips: [outerClip]))
      .apply(to: layer)

    #expect(layer.mask != nil)
    #expect(layer.mask?.mask == nil)
  }

  /// A clip after the background masks only the content, so the background keeps its corners,
  /// until the clip goes away and takes the content's mask with it.
  @Test func aClipAfterTheBackgroundMasksOnlyTheContentUntilItGoesAway() throws {
    let (layer, content) = (Self.layer(), Self.layer())
    let clip = NativeSwiftModifierClip(
      inset: Self.inset, cornerRadius: Float(Self.inset.left), backgroundPrecedes: true)
    let chain = NativeSwiftModifierChainGeometry(background: Self.inset, clips: [clip])

    NativeModifierDecorations(background: Self.red, chain: chain)
      .apply(to: layer, content: content)

    let backgroundKey = NativeModifierDecorations.backgroundLayerKey
    let background = try #require(layer.value(forKey: backgroundKey) as? CALayer)
    #expect(background.mask == nil)
    #expect(layer.mask == nil)
    #expect(!layer.masksToBounds)
    #expect(content.mask != nil)
    #expect(!content.masksToBounds)

    NativeModifierDecorations(background: Self.red, clipsContentToBox: true, chain: chain)
      .apply(to: layer, content: content)

    #expect(content.masksToBounds)
    #expect(!layer.masksToBounds)

    NativeModifierDecorations(
      background: Self.red, clipsContentToBox: true,
      chain: NativeSwiftModifierChainGeometry(background: Self.inset)
    ).apply(to: layer, content: content)

    #expect(content.mask == nil)
  }
}

#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit

  @MainActor @Suite struct NativeAppKitModifierChainTests {
    private typealias Document = ModifierChainDocument

    /// The value a click writes after one click at `point`, in document coordinates.
    private static func tapCount(
      afterClickingAt point: CGPoint, in document: Data = Document.childOverflowingAnInsetClip
    ) throws -> Float? {
      let click: [String: Any] = ["kind": "click", "x": point.x, "y": point.y, "at": 0]
      let frame = try NativeAppKitWindowController.renderFrame(
        data: document, executionLimits: .init(),
        values: NativeMacValueRequest(floats: [String(Document.tapCountID)]),
        steps: try JSONDecoder().decode(
          [NativeMacInputStep].self, from: JSONSerialization.data(withJSONObject: [click])))
      let floats = frame.values?["floats"] as? [String: Any]
      return (floats?[String(Document.tapCountID)] as? NSNumber)?.floatValue
    }

    @Test func aChildOutsideAnInsetClipStillTakesAClick() throws {
      #expect(try Self.tapCount(afterClickingAt: Document.insideInsetClip) == 1)
      #expect(try Self.tapCount(afterClickingAt: Document.pastInsetClip) == 1)
      #expect(try Self.tapCount(afterClickingAt: Document.pastTheBox) == 0)
    }

    /// AndroidX `Component.onTouchDown` tests only the box (`Component.java:1062` and `contains`
    /// at `:881-890`, androidx eea249910d72), so a rounded clip's corner takes a click in either
    /// order.
    @Test(arguments: [false, true])
    func aRoundedClipsCornerTakesAClick(clipBeforeBackground: Bool) throws {
      let document = Document.clickableCircle(clipBeforeBackground: clipBeforeBackground)

      let count = try Self.tapCount(afterClickingAt: Document.cornerOutsideTheCircle, in: document)

      #expect(count == 1)
    }

    /// Each component's laid-out frame, by component id, as the conformance tree reports it.
    private static func frames(of document: Data) throws -> [Int: CGRect] {
      let tree = try NativeAppKitWindowController.renderFrame(
        data: document, executionLimits: .init()
      ).tree
      return Dictionary(
        uniqueKeysWithValues: tree.compactMap { entry -> (Int, CGRect)? in
          guard let componentID = entry["id"] as? Int, let x = entry["x"] as? Double,
            let y = entry["y"] as? Double, let width = entry["width"] as? Double,
            let height = entry["height"] as? Double
          else { return nil }
          return (componentID, CGRect(x: x, y: y, width: width, height: height))
        })
    }

    @Test func aLeadingPaddingBeforeTheWidthWidensTheBoxAndMovesItsNeighbour() throws {
      let leading: Float = 8
      let document = Document.row(
        positioning: NativeSwiftPositioning.center,
        padded: [.padding(left: leading), .width(Document.side), .height(Document.side)])

      let frames = try Self.frames(of: document)

      let paddedWidth = leading + Document.side
      let start = (Document.rowWidth - paddedWidth - Document.side) / 2
      #expect(frames[Document.paddedBoxID]?.minX == CGFloat(start))
      #expect(frames[Document.paddedBoxID]?.width == CGFloat(paddedWidth))
      #expect(frames[Document.neighbourID]?.minX == CGFloat(start + paddedWidth))
      #expect(frames[Document.paddedChildID]?.width == CGFloat(Document.side))
    }

    @Test func aPaddingAfterTheWidthStaysInsideIt() throws {
      let leading: Float = 8
      let document = Document.row(
        positioning: NativeSwiftPositioning.start,
        padded: [.width(Document.side), .height(Document.side), .padding(left: leading)])

      let frames = try Self.frames(of: document)

      #expect(frames[Document.paddedBoxID]?.width == CGFloat(Document.side))
      #expect(frames[Document.neighbourID]?.minX == CGFloat(Document.side))
      #expect(frames[Document.paddedChildID]?.width == CGFloat(Document.side - leading))
    }

    /// SwiftUI's `.padding(.trailing, 4).frame(width: 20).padding(.leading, 8)`: the leading
    /// padding is written first and is outside, the trailing one inside, and the content is what
    /// both leave of the exact width.
    @Test func onlyThePaddingBeforeTheWidthIsOutsideIt() throws {
      let (leading, trailing): (Float, Float) = (8, 4)
      let document = Document.row(
        positioning: NativeSwiftPositioning.start,
        padded: [
          .padding(left: leading), .width(Document.side), .height(Document.side),
          .padding(right: trailing),
        ])

      let frames = try Self.frames(of: document)

      #expect(frames[Document.paddedBoxID]?.width == CGFloat(leading + Document.side))
      #expect(frames[Document.neighbourID]?.minX == CGFloat(leading + Document.side))
      #expect(frames[Document.paddedChildID]?.width == CGFloat(Document.side - trailing))
    }

    @Test func aTopPaddingBeforeTheHeightMakesTheBoxTaller() throws {
      let (top, bottom): (Float, Float) = (6, 2)
      let document = Document.row(
        positioning: NativeSwiftPositioning.start,
        padded: [.width(Document.side), .padding(top: top, bottom: bottom), .height(Document.side)])

      let frames = try Self.frames(of: document)

      #expect(frames[Document.paddedBoxID]?.width == CGFloat(Document.side))
      #expect(frames[Document.paddedBoxID]?.height == CGFloat(top + Document.side + bottom))
      #expect(frames[Document.paddedChildID]?.height == CGFloat(Document.side))
    }

    /// `computeModifierDefinedWidth` raises the size to the `widthIn` minimum inside the outer
    /// padding: `s + max(w, min) + e`.
    @Test func aMinimumWidthRaisesTheSizeInsideTheOuterPadding() throws {
      // A minimum above the declared width, so it decides the size.
      let (leading, minimum): (Float, Float) = (8, Document.side * 2)
      let document = Document.row(
        positioning: NativeSwiftPositioning.start,
        padded: [
          .padding(left: leading), .minimumWidth(minimum), .width(Document.side),
          .height(Document.side),
        ])

      let frames = try Self.frames(of: document)

      #expect(frames[Document.paddedBoxID]?.width == CGFloat(leading + minimum))
      #expect(frames[Document.paddedChildID]?.width == CGFloat(minimum))
    }

    /// AndroidX `RowLayout` gives the weights what the measured children leave, and a padded
    /// child's measured width carries its outside padding.
    @Test func aWeightedNeighbourTakesWhatThePaddedBoxLeaves() throws {
      let leading: Float = 8
      let document = Document.row(
        positioning: NativeSwiftPositioning.start, weightedNeighbour: true,
        padded: [.padding(left: leading), .width(Document.side), .height(Document.side)])

      let frames = try Self.frames(of: document)

      let paddedWidth = leading + Document.side
      #expect(frames[Document.neighbourID]?.minX == CGFloat(paddedWidth))
      #expect(frames[Document.neighbourID]?.width == CGFloat(Document.rowWidth - paddedWidth))
    }

    /// Paddings that cancel out in the insets can still put a large padding outside the size, so
    /// the outer padding is held to the coordinate limit as the insets are.
    @Test func anOuterPaddingBeyondTheCoordinateLimitIsRefused() throws {
      let outsideLeft: Float = 1_000
      let limit = Double(outsideLeft) / 2
      let document = Document.cancellingPaddings(outsideLeft: outsideLeft)
      let limits = try RemoteComposeNativeExecutionLimits(maximumCoordinateMagnitude: limit)

      #expect(
        throws: RemoteComposeNativeLimitError.coordinateTooLarge(
          componentID: Document.paddedBoxID, field: NativeFrameBudget.layoutField,
          actual: Double(outsideLeft), maximum: limit)
      ) {
        try NativeAppKitWindowController.renderFrame(data: document, executionLimits: limits)
      }
    }

    /// The smallest frame work and nesting depth at which `document` renders.
    private static func smallestLimits(of document: Data) -> (work: Int?, depth: Int?) {
      func renders(_ limits: () throws -> RemoteComposeNativeExecutionLimits) -> Bool {
        (try? NativeAppKitWindowController.renderFrame(data: document, executionLimits: limits()))
          != nil
      }
      return (
        smallestAcceptedLimit { work in renders { try .init(maximumFrameWork: work) } },
        smallestAcceptedLimit { depth in renders { try .init(maximumNestingDepth: depth) } }
      )
    }

    /// Each clip after a decoration nests one more mask layer: one more unit of frame work and one
    /// more level of nesting, checked before the view is built.
    @Test func eachMaskedClipCostsOneWorkUnitAndOneLevel() throws {
      let fewer = Self.smallestLimits(
        of: Document.clippedAfterTheBackground(clipCount: Document.fewerClips))
      let more = Self.smallestLimits(
        of: Document.clippedAfterTheBackground(clipCount: Document.moreClips))
      let extraMasks = Document.moreClips - Document.fewerClips

      let fewerWork = try #require(fewer.work)
      let fewerDepth = try #require(fewer.depth)
      #expect(more.work == fewerWork + extraMasks)
      #expect(more.depth == fewerDepth + extraMasks)
    }

    @Test func aBoxClipCostsWorkWithoutAddingANestingLevel() throws {
      let fewer = Self.smallestLimits(of: Document.clippedOnTheBox(clipCount: Document.fewerClips))
      let more = Self.smallestLimits(of: Document.clippedOnTheBox(clipCount: Document.moreClips))

      let fewerWork = try #require(fewer.work)
      let depth = try #require(fewer.depth)
      #expect(more.work == fewerWork + Document.moreClips - Document.fewerClips)
      #expect(more.depth == depth)
    }

    /// Each box's content container puts everything below the box one level deeper.
    @Test func eachContentContainerCostsOneLevel() throws {
      let onTheBox = Self.smallestLimits(of: Document.nestedBoxesClippedOnTheBox)
      let inAContainer = Self.smallestLimits(of: Document.nestedBoxesClippedInAContainer)

      let onTheBoxDepth = try #require(onTheBox.depth)
      #expect(inAContainer.depth == onTheBoxDepth + Document.nestedBoxCount)
    }

    /// A clip on a content container is a mask one level below the container, itself one level
    /// below the box.
    @Test func aContentMaskHangsBelowItsContainer() throws {
      let onTheBox = Self.smallestLimits(of: Document.emptyBoxClippedOnTheBox)
      let inAContainer = Self.smallestLimits(of: Document.emptyBoxClippedInAContainer)
      let (containerLevel, maskLevel) = (1, 1)

      let onTheBoxDepth = try #require(onTheBox.depth)
      #expect(inAContainer.depth == onTheBoxDepth + containerLevel + maskLevel)
    }

    /// Every clip's corner radius is held to the coordinate limit, not only the last one's.
    @Test(arguments: Document.oversizedBackingOutsets)
    func anOversizedBackingOutsetRefusesTheFrame(_ document: Data) throws {
      let limit = Document.backingDimensionLimit
      let limits = try RemoteComposeNativeExecutionLimits(maximumCanvasDimension: limit)

      #expect(
        throws: RemoteComposeNativeLimitError.canvasTooLarge(
          actual: 2 * Double(Document.excessiveCanvasOutset), maximum: limit)
      ) {
        try NativeAppKitWindowController.renderFrame(data: document, executionLimits: limits)
      }
    }

    @Test func actualCanvasAndMaskSurfacesFitTheHostLimit() throws {
      let limit = Document.backingDimensionLimit
      let limits = try RemoteComposeNativeExecutionLimits(maximumCanvasDimension: limit)
      let canvasDocument = Document.canvasWithHorizontalOutsets(
        Document.canvasOutsetThatFitsWithoutTheBox, clip: true)

      let view = try NativeAppKitWindowController.makeView(
        data: canvasDocument, executionLimits: limits)
      view.layoutSubtreeIfNeeded()

      #expect(backingWidths(in: view) == [CGFloat(limit), CGFloat(limit)])
    }

    @Test func layoutOnlyCanvasWithLargeOutsetsNeedsNoBacking() throws {
      let limits = try RemoteComposeNativeExecutionLimits(
        maximumCanvasDimension: Document.backingDimensionLimit)
      let view = try NativeAppKitWindowController.makeView(
        data: Document.layoutOnlyCanvasWithHorizontalOutsets(), executionLimits: limits)
      view.layoutSubtreeIfNeeded()

      #expect(backingWidths(in: view).isEmpty)
    }

    @Test func aFirstClipRadiusBeyondTheCoordinateLimitIsRefused() throws {
      let smallRadius = Document.side / 2
      let limit = Double(Document.canvasSide)
      let hugeRadius = Float(limit) * 2
      let document = Document.decorated([
        .roundedClip(radius: hugeRadius), .roundedClip(radius: smallRadius),
        .width(Document.side), .height(Document.side),
      ])
      let limits = try RemoteComposeNativeExecutionLimits(maximumCoordinateMagnitude: limit)

      #expect(
        throws: RemoteComposeNativeLimitError.coordinateTooLarge(
          componentID: Document.paddedBoxID, field: NativeFrameBudget.layoutField,
          actual: Double(hugeRadius), maximum: limit)
      ) {
        try NativeAppKitWindowController.renderFrame(data: document, executionLimits: limits)
      }
    }
  }
#endif

#if canImport(UIKit)
  extension UIView {
    /// The first layer in this view's tree, this view's included, holding a value for `key`.
    fileprivate func firstLayer(holding key: String) -> CALayer? {
      layer.value(forKey: key) != nil
        ? layer : subviews.lazy.compactMap { $0.firstLayer(holding: key) }.first
    }
  }

  extension [CALayer] {
    /// These sibling layers in the order Core Animation paints them: by zPosition, then by index.
    fileprivate var paintOrder: [CALayer] {
      enumerated().sorted { ($0.element.zPosition, $0.offset) < ($1.element.zPosition, $1.offset) }
        .map(\.element)
    }
  }

  @MainActor @Suite struct NativeUIKitModifierChainTests {
    private typealias Document = ModifierChainDocument

    @Test func aChildOutsideAnInsetClipStillTakesATap() throws {
      let view = try ModifierChainPixels.view(Document.childOverflowingAnInsetClip)

      #expect(view.hitTest(Document.insideInsetClip, with: nil) != nil)
      #expect(view.hitTest(Document.pastInsetClip, with: nil) != nil)
    }

    /// AndroidX `Component.onTouchDown` tests only the box (`Component.java:1062` and `contains`
    /// at `:881-890`, androidx eea249910d72), so a rounded clip's corner takes a tap in either
    /// order.
    @Test(arguments: [false, true])
    func aRoundedClipsCornerTakesATap(clipBeforeBackground: Bool) throws {
      let view = try ModifierChainPixels.view(
        Document.clickableCircle(clipBeforeBackground: clipBeforeBackground))

      #expect(view.hitTest(Document.cornerOutsideTheCircle, with: nil) != nil)
    }

    /// An inset background follows a change of the document's scale.
    @Test func anInsetBackgroundFollowsTheDocumentScale() throws {
      let root = try ModifierChainPixels.view(
        Document.decorated(
          [
            .padding(Document.clipInset), .background(.red), .width(Document.side),
            .height(Document.side),
          ]))
      let scale: CGFloat = 2
      let backgroundKey = NativeModifierDecorations.backgroundLayerKey

      root.documentScale = scale
      root.layoutDensityScale = scale
      root.layoutIfNeeded()

      let box = try #require(root.firstLayer(holding: backgroundKey))
      let background = try #require(box.value(forKey: backgroundKey) as? CALayer)
      #expect(background.frame.minX == CGFloat(Document.clipInset) * scale)
    }

    /// AndroidX `Component.onTouchDown` refuses a point outside the component's box, clip or not.
    @Test func aChildPastAnInsetClippedBoxTakesNoTap() throws {
      let view = try ModifierChainPixels.view(Document.childOverflowingAnInsetClip)

      #expect(view.hitTest(Document.pastTheBox, with: nil) == nil)
    }

    /// AndroidX `ComponentModifiers.paint` paints the modifiers before every child; Core Animation
    /// paints sibling layers by zPosition, then in sublayer order.
    @Test(arguments: [-1, -Float.infinity])
    func anInsetBackgroundPaintsBelowADirectChildWithANegativeZIndex(zIndex: Float) throws {
      let document = Document.decorated(
        [
          .padding(Document.side / 2), .width(Document.side), .height(Document.side),
          .background(.red),
        ],
        child: (side: Document.side, color: .blue), childModifiers: [.zIndex(zIndex)],
        childInContentWrapper: false)
      let backgroundKey = NativeModifierDecorations.backgroundLayerKey
      // The root view keeps the box's child views, whose layers are the siblings under test.
      let root = try ModifierChainPixels.view(document)
      let box = try #require(root.firstLayer(holding: backgroundKey))
      let background = try #require(box.value(forKey: backgroundKey) as? CALayer)
      let siblings = try #require(box.sublayers)

      #expect(siblings.contains { $0.zPosition < 0 && $0 !== background })
      #expect(siblings.paintOrder.first === background)
      withExtendedLifetime(root) {}
    }

    /// A clip on the box after the background is a mask on the content, and still refuses a tap
    /// past the box.
    @Test func aChildPastABoxClipAfterTheBackgroundTakesNoTap() throws {
      let view = try ModifierChainPixels.view(
        Document.decorated(
          [
            .background(.red), .roundedClip(radius: 2), .width(Document.side),
            .height(Document.side),
          ],
          child: (side: Document.side, color: .blue),
          childModifiers: [.offset(x: Document.side / 2), .click]))
      let pastTheBox = CGPoint(x: CGFloat(Document.side + 2), y: CGFloat(Document.side / 2))

      #expect(view.hitTest(pastTheBox, with: nil) == nil)
    }

    /// Whether the content sits in its own masked view depends on the chain's order, so a node
    /// that changes it is rebuilt rather than updated in place.
    @Test func aClipMovedAfterTheBackgroundRebuildsTheView() throws {
      let size: [Document.Modifier] = [.width(Document.side), .height(Document.side)]
      let clipFirst = Document.decorated(
        [.padding(Document.clipInset), .roundedClip(radius: 2), .background(.red)] + size)
      let backgroundFirst = Document.decorated(
        [.padding(Document.clipInset), .background(.red), .roundedClip(radius: 2)] + size)
      let view = try ModifierChainPixels.view(clipFirst)
      let next = try NativeSwiftDocumentSession.open(data: backgroundFirst).snapshot()

      #expect(
        !view.canUpdate(
          with: NativeNode(swiftSnapshot: next.root, densityBehavior: next.densityBehavior),
          images: [:], fontNames: [:]))
    }

    /// The smallest frame work and nesting depth at which `document`'s first frame is accepted.
    private static func smallestLimits(of document: Data) async throws -> (work: Int?, depth: Int?)
    {
      let (engine, frame) = try await NativePlayerEngine.open(
        data: document, maximumDocumentBytes: document.count)
      defer { withExtendedLifetime(engine) {} }
      func accepts(_ limits: () throws -> RemoteComposeNativeExecutionLimits) -> Bool {
        (try? NativeDocument(frame: frame, timeSeconds: 0, limits: limits())) != nil
      }
      return (
        smallestAcceptedLimit { work in accepts { try .init(maximumFrameWork: work) } },
        smallestAcceptedLimit { depth in accepts { try .init(maximumNestingDepth: depth) } }
      )
    }

    /// Each clip after the background nests one more mask layer: one more unit of frame work and
    /// one more level of nesting, checked before the view is built.
    @Test func eachMaskedClipCostsOneWorkUnitAndOneLevel() async throws {
      let fewer = try await Self.smallestLimits(
        of: Document.clippedAfterTheBackground(clipCount: Document.fewerClips))
      let more = try await Self.smallestLimits(
        of: Document.clippedAfterTheBackground(clipCount: Document.moreClips))
      let extraMasks = Document.moreClips - Document.fewerClips

      let fewerWork = try #require(fewer.work)
      let fewerDepth = try #require(fewer.depth)
      #expect(more.work == fewerWork + extraMasks)
      #expect(more.depth == fewerDepth + extraMasks)
    }

    @Test func aBoxClipCostsWorkWithoutAddingANestingLevel() async throws {
      let fewer = try await Self.smallestLimits(
        of: Document.clippedOnTheBox(clipCount: Document.fewerClips))
      let more = try await Self.smallestLimits(
        of: Document.clippedOnTheBox(clipCount: Document.moreClips))

      let fewerWork = try #require(fewer.work)
      let depth = try #require(fewer.depth)
      #expect(more.work == fewerWork + Document.moreClips - Document.fewerClips)
      #expect(more.depth == depth)
    }

    /// Each box's content container puts everything below the box one level deeper.
    @Test func eachContentContainerCostsOneLevel() async throws {
      let onTheBox = try await Self.smallestLimits(of: Document.nestedBoxesClippedOnTheBox)
      let inAContainer = try await Self.smallestLimits(of: Document.nestedBoxesClippedInAContainer)

      let onTheBoxDepth = try #require(onTheBox.depth)
      #expect(inAContainer.depth == onTheBoxDepth + Document.nestedBoxCount)
    }

    /// A clip on a content container is a mask one level below the container, itself one level
    /// below the box.
    @Test func aContentMaskHangsBelowItsContainer() async throws {
      let onTheBox = try await Self.smallestLimits(of: Document.emptyBoxClippedOnTheBox)
      let inAContainer = try await Self.smallestLimits(of: Document.emptyBoxClippedInAContainer)
      let (containerLevel, maskLevel) = (1, 1)

      let onTheBoxDepth = try #require(onTheBox.depth)
      #expect(inAContainer.depth == onTheBoxDepth + containerLevel + maskLevel)
    }

    /// Paddings that cancel out in the insets can still put a large padding outside the size, so
    /// the outer padding is held to the coordinate limit as the insets are.
    @Test func anOuterPaddingBeyondTheCoordinateLimitIsRefused() async throws {
      let outsideLeft: Float = 1_000
      let limit = Double(outsideLeft) / 2
      let document = Document.cancellingPaddings(outsideLeft: outsideLeft)
      let limits = try RemoteComposeNativeExecutionLimits(maximumCoordinateMagnitude: limit)
      let (engine, frame) = try await NativePlayerEngine.open(
        data: document, maximumDocumentBytes: document.count)

      #expect(
        throws: RemoteComposeNativeLimitError.coordinateTooLarge(
          componentID: Document.paddedBoxID, field: NativeFrameBudget.layoutField,
          actual: Double(outsideLeft), maximum: limit)
      ) {
        try NativeDocument(frame: frame, timeSeconds: 0, limits: limits)
      }
      withExtendedLifetime(engine) {}
    }

    @Test(arguments: Document.oversizedBackingOutsets)
    func anOversizedBackingOutsetRefusesTheFrame(_ document: Data) async throws {
      let limit = Document.backingDimensionLimit
      let limits = try RemoteComposeNativeExecutionLimits(maximumCanvasDimension: limit)
      let (_, frame) = try await NativePlayerEngine.open(
        data: document, maximumDocumentBytes: document.count)

      #expect(
        throws: RemoteComposeNativeLimitError.canvasTooLarge(
          actual: 2 * Double(Document.excessiveCanvasOutset), maximum: limit)
      ) {
        try NativeDocument(frame: frame, timeSeconds: 0, limits: limits)
      }
    }

    @Test func actualCanvasAndMaskSurfacesFitTheHostLimit() async throws {
      let limit = Document.backingDimensionLimit
      let limits = try RemoteComposeNativeExecutionLimits(maximumCanvasDimension: limit)
      let canvasDocument = Document.canvasWithHorizontalOutsets(
        Document.canvasOutsetThatFitsWithoutTheBox, clip: true)
      let view = try await Self.laidOutDocument(canvasDocument, limits: limits)

      #expect(backingWidths(in: view) == [CGFloat(limit), CGFloat(limit)])
    }

    @Test func layoutOnlyCanvasWithLargeOutsetsNeedsNoBacking() async throws {
      let limits = try RemoteComposeNativeExecutionLimits(
        maximumCanvasDimension: Document.backingDimensionLimit)
      let view = try await Self.laidOutDocument(
        Document.layoutOnlyCanvasWithHorizontalOutsets(), limits: limits)

      #expect(backingWidths(in: view).isEmpty)
    }

    @Test(arguments: [false, true])
    func paddingThatExhaustsCanvasContentKeepsTheTranslatedDrawingViewport(wrapsDrawing: Bool)
      async throws
    {
      let limits = try RemoteComposeNativeExecutionLimits(
        maximumCanvasDimension: Document.backingDimensionLimit)
      let document = Document.canvasWithPaddingLargerThanItsSize(wrapsDrawing: wrapsDrawing)
      let view = try await Self.laidOutDocument(document, limits: limits)

      #expect(backingWidths(in: view) == [CGFloat(Document.side + Document.leadingCanvasPadding)])
    }

    private static func laidOutDocument(_ data: Data, limits: RemoteComposeNativeExecutionLimits)
      async throws -> NativeDocumentView
    {
      let (_, frame) = try await NativePlayerEngine.open(
        data: data, maximumDocumentBytes: data.count)
      let model = try NativeDocument(frame: frame, timeSeconds: 0, limits: limits)
      let view = NativeDocumentView(
        document: model, resources: try resourceStore(of: model), customComponents: .init(),
        onGesture: { _, _, _ in }, onClickArea: { _, _ in }, onCustomReturn: { _, _, _ in },
        onScrollLayout: { _ in false })

      view.frame = CGRect(origin: .zero, size: model.size)
      view.layoutIfNeeded()
      return view
    }

    @Test func aFirstClipRadiusBeyondTheCoordinateLimitIsRefused() async throws {
      let smallRadius = Document.side / 2
      let limit = Double(Document.canvasSide)
      let hugeRadius = Float(limit) * 2
      let document = Document.decorated([
        .roundedClip(radius: hugeRadius), .roundedClip(radius: smallRadius),
        .width(Document.side), .height(Document.side),
      ])
      let limits = try RemoteComposeNativeExecutionLimits(maximumCoordinateMagnitude: limit)
      let (_, frame) = try await NativePlayerEngine.open(
        data: document, maximumDocumentBytes: document.count)

      #expect(
        throws: RemoteComposeNativeLimitError.coordinateTooLarge(
          componentID: Document.paddedBoxID, field: NativeFrameBudget.layoutField,
          actual: Double(hugeRadius), maximum: limit)
      ) {
        try NativeDocument(frame: frame, timeSeconds: 0, limits: limits)
      }
    }
  }
#endif
