import CoreGraphics
import Foundation
import QuartzCore

#if canImport(UIKit)
  import UIKit
#elseif canImport(AppKit)
  import AppKit
#endif

#if canImport(RcNativePlayerCore)
  @_spi(LayoutAnimation) import RcNativePlayerCore
#endif

/// The size and position animations of one document session, as its host's containers place their
/// children; main-actor isolated, as those views are. Captures attach none and show each layout.
@MainActor
final class NativeLayoutAnimations {
  private var animator = NativeSwiftBoundsAnimator()
  private var motionClock = NativeLayoutMotionClock()
  /// The host size and density the root was last laid out in.
  private var hostLayout: (rootSize: CGSize, densityScale: CGFloat)?

  /// Reads Reduce Motion: the system setting unless a test supplies another.
  private let reducesMotion: @MainActor () -> Bool
  /// Monotonic seconds that always move, unlike a host or test clock: the system's unless a test
  /// supplies another.
  private let systemSeconds: @MainActor () -> TimeInterval

  init(
    reducesMotion: @escaping @MainActor () -> Bool = NativeLayoutAnimations.systemReducesMotion,
    systemSeconds: @escaping @MainActor () -> TimeInterval = CACurrentMediaTime
  ) {
    self.reducesMotion = reducesMotion
    self.systemSeconds = systemSeconds
  }

  /// Told whether a later frame is needed, each time that changes; set by `start`.
  private(set) var onFrameDemandChange: @MainActor (Bool) -> Void = { _ in }

  /// Whether a layout change may start or retarget an animation; a running one plays to its end.
  /// Off under Reduce Motion.
  var animationsEnabled: Bool {
    get { animator.animationsEnabled }
    set { animator.animationsEnabled = newValue }
  }

  /// Whether a later frame would show something else with nothing new written.
  var needsNextFrame: Bool { animator.needsNextFrame }

  /// Starts a frame at `timeSeconds` for a host that installs a frame and then lays it out,
  /// telling `onFrameDemandChange` when it needs frames; animations are off under Reduce Motion.
  func start(
    at timeSeconds: TimeInterval, framesFollow: Bool,
    onFrameDemandChange: @escaping @MainActor (Bool) -> Void
  ) {
    self.onFrameDemandChange = onFrameDemandChange
    followReduceMotion()
    beginFrame(at: timeSeconds, framesFollow: framesFollow)
  }

  /// Turns animations off while Reduce Motion is on.
  func followReduceMotion() {
    animationsEnabled = !reducesMotion()
  }

  /// Whether the system's Reduce Motion is on.
  static func systemReducesMotion() -> Bool {
    #if canImport(UIKit)
      UIAccessibility.isReduceMotionEnabled
    #elseif canImport(AppKit)
      NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    #endif
  }

  /// Starts the next resolved frame, at document time `timeSeconds`; a refinement of the same
  /// frame does not start another. Unless `framesFollow`, the frame shows its layout at once: no
  /// later frame would finish an animation.
  func beginFrame(at timeSeconds: TimeInterval, framesFollow: Bool = true) {
    let motionSeconds = motionClock.motionSeconds(
      documentSeconds: timeSeconds, systemSeconds: systemSeconds())
    updatingDemand { $0.beginFrame(at: motionSeconds) }
    if !framesFollow { hostChangedLayout() }
  }

  /// Records the size and density the host lays the root out in; a change lands every component
  /// at once instead of animating it, as does `hostChangedLayout()`. When the root's height
  /// follows the document (a wrapping player), only its width is the host's.
  func hostLaidOutRoot(size: CGSize, densityScale: CGFloat, heightFollowsDocument: Bool = false) {
    let hostGivenSize = heightFollowsDocument ? CGSize(width: size.width, height: 0) : size
    defer { hostLayout = (hostGivenSize, densityScale) }
    guard let hostLayout,
      hostLayout.rootSize != hostGivenSize || hostLayout.densityScale != densityScale
    else { return }
    hostChangedLayout()
  }

  /// The host changed the layout itself (text size, say): this frame shows it without animating.
  func hostChangedLayout() {
    animator.landUntilNextFrame()
  }

  /// Writes `arrangement`'s placements where the bounds animations show them, once `container`
  /// applied its visibility changes, and hands these animations to every item it covers, in
  /// O(covered items). A hidden item that is not placed keeps its frame.
  func place<Item: NativeAnimatedLayoutItem>(
    _ arrangement: NativeLayoutArrangement<Item>, in container: Item, engine: NativeLayoutEngine
  ) {
    let containerNode = container.layoutNode
    let containerRunsLayoutComputes = NativeLayoutEngine.runsLayoutComputes(containerNode)
    updatingDemand { animator in
      // A collapsible row or a FitBox with nothing that fits hid itself in its own layout: it
      // shows again at its laid-out bounds at once.
      if arrangement.containerIsHidden == true {
        animator.hideInCurrentFrame(componentID: containerNode.componentID)
      }
      let containerShownAtOnce = animator.isShownAtOnce(componentID: containerNode.componentID)
      for placement in arrangement.placements {
        Self.recordLaidOutFrame(of: placement)
        placement.item.frame = Self.layOut(
          placement, inContainerShownAtOnce: containerShownAtOnce,
          containerRunsLayoutComputes: containerRunsLayoutComputes, animator: &animator,
          engine: engine)
      }
      NativeLayoutEngine.forEachCoveredLayoutItem(of: container) { item in
        // Placed or not, so a reused view never keeps a closed session's animations.
        if item.layoutAnimations !== self { item.layoutAnimations = self }
        // A gone item is not placed; it still has to show again at once.
        if item.isHidden { animator.hideUnplaced(componentID: item.layoutNode.componentID) }
      }
    }
  }

  /// Keeps where layout put `placement`'s item, which its own children are arranged in.
  private static func recordLaidOutFrame<Item: NativeAnimatedLayoutItem>(
    of placement: NativeLayoutArrangement<Item>.Placement
  ) {
    let item = placement.item
    if let previous = item.laidOutFrame, previous.size != placement.frame.size {
      // Its children are arranged in this size, which its shown frame may not change yet.
      item.setNeedsLayout()
    }
    item.laidOutFrame = placement.frame
  }

  /// Lays `placement` out through `animator` and returns the frame to show for it.
  private static func layOut<Item: NativeAnimatedLayoutItem>(
    _ placement: NativeLayoutArrangement<Item>.Placement, inContainerShownAtOnce: Bool,
    containerRunsLayoutComputes: Bool, animator: inout NativeSwiftBoundsAnimator,
    engine: NativeLayoutEngine
  ) -> CGRect {
    let node = placement.item.layoutNode
    // The reference applies an offset when painting, so only the placement itself animates.
    let offset = engine.placementOffset(of: node)
    let laidOut = NativeSwiftComponentBounds(
      placement.frame.offsetBy(dx: -offset.dx, dy: -offset.dy))
    let shown = animator.layOut(
      NativeSwiftLaidOutComponent(
        componentID: node.componentID, bounds: laidOut, isHidden: placement.item.isHidden,
        animationSpecID: node.animationSpecID, animationSpec: node.animationSpec,
        allowsAnimation: node.allowsBoundsAnimation(
          inContainerRunningLayoutComputes: containerRunsLayoutComputes)),
      placedBy: ObjectIdentifier(placement.item), inContainerShownAtOnce: inContainerShownAtOnce)
    // A settled frame is written as laid out, not rounded through the animator's floats.
    return shown == laidOut
      ? placement.frame : CGRect(shown).offsetBy(dx: offset.dx, dy: offset.dy)
  }

  private func updatingDemand(_ change: (inout NativeSwiftBoundsAnimator) -> Void) {
    let neededNextFrame = animator.needsNextFrame
    change(&animator)
    if animator.needsNextFrame != neededNextFrame { onFrameDemandChange(animator.needsNextFrame) }
  }
}

#if canImport(UIKit)
  extension NativeLayoutAnimations {
    /// Lands this frame at once when the host's traits changed in a way that moves the layout.
    func traitsChanged(from previous: UITraitCollection?, to current: UITraitCollection) {
      if Self.changesLayout(from: previous, to: current) { hostChangedLayout() }
    }

    /// Whether a trait change moves the layout (text size, display scale, direction), as opposed
    /// to one that only repaints, such as Dark Mode.
    static func changesLayout(from previous: UITraitCollection?, to current: UITraitCollection)
      -> Bool
    {
      guard let previous else { return true }

      return previous.preferredContentSizeCategory != current.preferredContentSizeCategory
        || previous.displayScale != current.displayScale
        || previous.layoutDirection != current.layoutDirection
        || previous.legibilityWeight != current.legibilityWeight
    }
  }
#endif

/// The time size animations run on: the document's, plus the system time that passed while the
/// document's clock stood still (frozen, or not a number). AndroidX times them on the system clock
/// (RemoteComposeView.java:1351, RemoteComposePlayer.kt:232), so a host clock that stops never
/// holds a motion forever.
struct NativeLayoutMotionClock {
  private var lastDocumentSeconds: TimeInterval?
  private var lastSystemSeconds: TimeInterval?
  /// The motion time last handed out; nil until a frame had a finite time to hand out.
  private var motionSeconds: TimeInterval?
  /// System time already counted since the document clock last moved: its next step forward
  /// covers that time, so it is taken back from that step.
  private var countedStillSeconds: TimeInterval = 0

  /// The motion time of a frame at `documentSeconds`, read at `systemSeconds`.
  mutating func motionSeconds(documentSeconds: TimeInterval, systemSeconds: TimeInterval)
    -> TimeInterval
  {
    let systemStep = lastSystemSeconds.map { max(systemSeconds - $0, 0) } ?? 0
    lastSystemSeconds = systemSeconds
    let documentStep = documentSeconds - (lastDocumentSeconds ?? .nan)
    let documentClockTurnedFinite = documentSeconds.isFinite && lastDocumentSeconds == nil
    if documentSeconds.isFinite { lastDocumentSeconds = documentSeconds }
    let next: TimeInterval?
    switch (motionSeconds, documentStep.isFinite && documentStep != 0) {
    case (.none, _):
      // The first frame: the document's time, or the system time once one passed.
      next = documentSeconds.isFinite ? documentSeconds : (systemStep > 0 ? systemStep : nil)
    case (.some(let last), true) where documentStep > 0:
      next = last + max(documentStep - countedStillSeconds, 0)
      countedStillSeconds = 0
    case (.some(let last), true):
      // The document clock went back: motions go back with it, as on the reference.
      next = last + documentStep
      countedStillSeconds = 0
    case (.some(let last), false):
      // Stood still, was not a number, or turned finite: the system time carries motions on.
      next = last + systemStep
      countedStillSeconds = documentClockTurnedFinite ? 0 : countedStillSeconds + systemStep
    }
    motionSeconds = next
    return next ?? documentSeconds
  }
}

/// A host view that its container places through the document's bounds animations.
@MainActor
protocol NativeAnimatedLayoutItem: NativeLayoutItem {
  var frame: CGRect { get set }
  var bounds: CGRect { get }
  var isHidden: Bool { get }
  /// Where its container's layout last placed it, before the bounds animations: the reference lays
  /// a component's children out in its target size, not the size it is animating through.
  var laidOutFrame: CGRect? { get set }
  /// The animations its container placed it through; nil until then, and for a host with none.
  var layoutAnimations: NativeLayoutAnimations? { get set }
  func setNeedsLayout()
}

extension NativeAnimatedLayoutItem {
  /// The bounds this container arranges its children in: its laid-out size, mapped into its own
  /// bounds under a transform (a graphics layer's scale), where its frame is not its size.
  var arrangedBounds: CGRect {
    // A settled view's bounds are its laid-out size under any transform, a rotation included.
    guard let laidOutFrame, laidOutFrame.size != frame.size, frame.width > 0, frame.height > 0
    else { return bounds }

    let boundsPerFramePoint = CGSize(
      width: bounds.width / frame.width, height: bounds.height / frame.height)
    return CGRect(
      origin: .zero,
      size: CGSize(
        width: laidOutFrame.width * boundsPerFramePoint.width,
        height: laidOutFrame.height * boundsPerFramePoint.height))
  }

  /// Writes `arrangement`'s placements onto its items: through the bounds animations when this
  /// view has them, as laid out otherwise.
  func place(_ arrangement: NativeLayoutArrangement<Self>, engine: NativeLayoutEngine) {
    guard let layoutAnimations else {
      for placement in arrangement.placements { placement.item.frame = placement.frame }
      return
    }
    layoutAnimations.place(arrangement, in: self, engine: engine)
  }
}

extension NativeLayoutEngine {
  /// Every item a container's layout covers, placed or not: its children, and the children of the
  /// structural wrappers and FitBox content it looks through, with those wrappers themselves.
  /// Calls `body` on each, without allocating: it runs on every layout pass of an animation.
  static func forEachCoveredLayoutItem<Item: NativeLayoutItem>(
    of item: Item, _ body: (Item) -> Void
  ) {
    let looksThroughFitBoxContent = isFitBox(item.layoutNode)
    for child in item.layoutChildren {
      body(child)
      let looksThrough =
        isStructural(child.layoutNode)
        || (looksThroughFitBoxContent && isFitBoxContent(child.layoutNode))
      if looksThrough { forEachCoveredLayoutItem(of: child, body) }
    }
  }
}

extension NativeLayoutNode {
  /// False when the last LayoutCompute a container that runs them applies (measure ones, then
  /// position ones, each with its bounds array: LayoutComputeOperation.java:226-274) does not
  /// animate its changes.
  func allowsBoundsAnimation(inContainerRunningLayoutComputes containerRunsLayoutComputes: Bool)
    -> Bool
  {
    guard containerRunsLayoutComputes, !layoutComputes.isEmpty else { return true }

    func lastApplied(_ type: Int) -> NativeSwiftLayoutComputeSnapshot? {
      layoutComputes.last { $0.type == type && $0.hasBoundsArray }
    }
    let applied =
      lastApplied(NativeSwiftLayoutComputeType.position)
      ?? lastApplied(NativeSwiftLayoutComputeType.measure)
    return applied?.animateChanges ?? true
  }
}

/// How a text whose box animates paints: its lines keep the width it was laid out at, and the
/// block is aligned in, and clipped to, the content box it is animating through, as AndroidX
/// TextLayout and CoreText paint it (TextLayout.java:339-367, CoreText.java:533-567).
struct NativeSizeAnimatingText {
  /// The text's content box as laid out, which its lines are broken in.
  var laidOutContent: CGRect
  /// The text's content box this frame.
  var shownContent: CGRect

  /// Above the error of a size stored in the bounds animator's `Float`s (under 0.001 pt below
  /// 16384 pt) and far below a pixel, so a box that only moves does not read as resizing.
  static let sizeTolerance: CGFloat = 1.0 / 256

  /// `label`, placed in `laidOutContent`, moved by its alignment's share of the width the shown
  /// box differs by while it resizes: the reference aligns the block in the shown width.
  func aligned(_ label: CGRect, style: NativeSizeAnimatingTextStyle) -> CGRect {
    guard isResizing else { return label }

    let alignment = NativeTextPolicy.alignment(
      value: style.alignment, justified: style.isJustified, direction: style.direction)
    return label.offsetBy(dx: alignment.shareOfExtraWidth * widthDifference, dy: 0)
  }

  /// The shown content box `text` clips to while it differs from the laid-out one; a visible
  /// overflow clips only one run wider than it (TextLayout.java:355-378, CoreText.java:549-572).
  ///
  /// - Parameters:
  ///   - ascent: the font's ascent in points, a positive distance.
  ///   - pointsPerDocumentUnit: the points one document unit, the reference's canvas unit, takes.
  ///   - oneLineWidth: measures the width `text` takes on one line; called only when the
  ///     choice between one run and lines depends on it.
  func clip(
    _ text: String, style: NativeSizeAnimatingTextStyle, ascent: CGFloat,
    pointsPerDocumentUnit: CGFloat, oneLineWidth: () -> CGFloat
  ) -> CGRect? {
    let run = NativeTextRun(
      text: text, maximumLines: style.maximumLines, ascent: ascent,
      pointsPerDocumentUnit: pointsPerDocumentUnit)
    let clips =
      isResizing
      && (style.overflow != NativeSwiftTextOverflow.visible
        || run.paintsAsOneRun(
          widerThan: shownContent.width, laidOutIn: laidOutContent.width,
          oneLineWidth: oneLineWidth))
    return clips ? shownContent : nil
  }

  private var widthDifference: CGFloat { shownContent.width - laidOutContent.width }

  private var isResizing: Bool {
    abs(widthDifference) > Self.sizeTolerance
      || abs(shownContent.height - laidOutContent.height) > Self.sizeTolerance
  }
}

/// The parts of a text's style that decide how it paints while its box animates, read the same
/// way by the UIKit and AppKit players.
struct NativeSizeAnimatingTextStyle {
  var alignment: NativeSwiftTextAlignment
  var isJustified: Bool
  /// The direction a start or end alignment resolves in.
  var direction: NativeTextDirection
  /// A `NativeSwiftTextOverflow` value.
  var overflow: Int
  /// The most lines the document lets the text take.
  var maximumLines: Int
}

/// A text as the reference measures it to choose between painting it as one run and laying it
/// out as lines (TextLayout.java:509-560, CoreText.java:800-882).
struct NativeTextRun {
  /// The characters the text shows.
  var text: String
  /// The most lines the document lets the text take.
  var maximumLines: Int
  /// The font's ascent in points, a positive distance.
  var ascent: CGFloat
  /// The points one document unit takes: the reference measures text in those canvas units.
  var pointsPerDocumentUnit: CGFloat

  /// Whether the reference paints the text as one run wider than `shownWidth`: no line or tab
  /// break, and one line allowed or its width plus ascent within `laidOutWidth`.
  ///
  /// - Parameter oneLineWidth: measures the width the whole text takes on one line; not called
  ///   for a text with a line or tab break.
  func paintsAsOneRun(
    widerThan shownWidth: CGFloat, laidOutIn laidOutWidth: CGFloat, oneLineWidth: () -> CGFloat
  ) -> Bool {
    let breaksLines = text.unicodeScalars.contains { $0 == "\n" || $0 == "\t" }
    return !breaksLines
      && isOneRun(ofWidth: oneLineWidth(), widerThan: shownWidth, laidOutIn: laidOutWidth)
  }

  /// Whether a run `width` wide with no line break paints as one run wider than `shownWidth`.
  private func isOneRun(
    ofWidth width: CGFloat, widerThan shownWidth: CGFloat, laidOutIn laidOutWidth: CGFloat
  ) -> Bool {
    let wraps = maximumLines > 1 && laidOutWidth > 0 && width + roundedAscent > laidOutWidth
    return !wraps && width > shownWidth
  }

  /// The ascent as the reference reports it: `Math.round` of the negative ascent in document
  /// units (AndroidPaintContext.java:647), so half a unit rounds towards the baseline.
  private var roundedAscent: CGFloat {
    guard pointsPerDocumentUnit > 0 else { return ascent }

    let negativeAscentInDocumentUnits = -ascent / pointsPerDocumentUnit
    return -(negativeAscentInDocumentUnits + 0.5).rounded(.down) * pointsPerDocumentUnit
  }
}

extension CALayer {
  /// Masks this layer to `frame`, in its own coordinates, reusing its mask, or unmasks it when
  /// `frame` is nil.
  func mask(to frame: CGRect?) {
    guard let frame else {
      mask = nil
      return
    }

    let shownMask = mask ?? Self.opaqueMask()
    // The mask follows the animation frame by frame, so its own implicit animation is disabled.
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    shownMask.frame = frame
    CATransaction.commit()
    mask = shownMask
  }

  private static func opaqueMask() -> CALayer {
    let mask = CALayer()
    mask.backgroundColor = CGColor(gray: 0, alpha: 1)
    return mask
  }
}

extension NativeResolvedTextAlignment {
  /// The part of a box's extra width that goes before a block aligned this way.
  fileprivate var shareOfExtraWidth: CGFloat {
    switch self {
    case .left, .justified: 0
    case .center: 0.5
    case .right: 1
    }
  }
}

extension NativeSwiftComponentBounds {
  fileprivate init(_ rect: CGRect) {
    self.init(
      x: Float(rect.minX), y: Float(rect.minY), width: Float(rect.width),
      height: Float(rect.height))
  }
}

extension CGRect {
  fileprivate init(_ bounds: NativeSwiftComponentBounds) {
    self.init(
      x: CGFloat(bounds.x), y: CGFloat(bounds.y), width: CGFloat(bounds.width),
      height: CGFloat(bounds.height))
  }
}
