import CoreGraphics
import Foundation

#if canImport(RcNativePlayerCore)
  import RcNativePlayerCore
#endif

// Measure version 5, AndroidX's `CompositionalMeasurePolicy` (`LayoutManager.COMPOSITIONAL_MEASURE`,
// the default since a document that declares no `FEATURE_MEASURE_VERSION` takes it).
//
// Every component is measured under min/max constraints by evaluating its modifier chain in
// declaration order: a forward pass narrows the constraints modifier by modifier, the component's
// content is measured once under the result, and a backward pass coerces the size each modifier
// reports back up the chain and moves the content origin (padding, and the centring a coerced
// dimension applies). So `width(50).widthIn(100, 200)` stays 50 and `padding.width` is not
// `width.padding`. A container measures its children with the constraints its layout manager
// gives them (`BoxLayout.computeSize`, `CompositionalLinearMeasure.measureLinear`, ...) and places
// them inside the content box the chain left.
//
// A measurement is kept on the item, keyed on its constraints, and a container *commits* the
// constraints it measured each child with, so the child's own `arrange` reuses exactly the
// measurement its parent sized it from instead of re-measuring at its bounds.

/// Min/max constraints on both axes. A maximum at or past `NativeLayoutEngine.unboundedThreshold`
/// is unbounded (`Constraints.Infinity`).
struct NativeLayoutConstraints: Hashable {
  var minWidth: CGFloat
  var maxWidth: CGFloat
  var minHeight: CGFloat
  var maxHeight: CGFloat

  static func exactly(_ size: CGSize) -> NativeLayoutConstraints {
    NativeLayoutConstraints(
      minWidth: size.width, maxWidth: size.width, minHeight: size.height, maxHeight: size.height)
  }

  static func upTo(_ size: CGSize) -> NativeLayoutConstraints {
    NativeLayoutConstraints(minWidth: 0, maxWidth: size.width, minHeight: 0, maxHeight: size.height)
  }
}

/// What one compositional measurement is keyed on: the constraints, and the viewport a scrolled
/// ancestor set for `fillParentMax*` (negative when none).
struct NativeCompositionalKey: Hashable {
  let constraints: NativeLayoutConstraints
  let viewportWidth: CGFloat
  let viewportHeight: CGFloat
}

/// What a compositional measure decided for one component.
final class NativeCompositionalMeasurement {
  struct Child {
    /// What the child was last measured with; nil when it was never measured.
    var key: NativeCompositionalKey?
    var size: CGSize = .zero
    /// The child's own measure hid it (a FitBox or collapsible container that keeps nothing).
    var isSelfHidden = false
    /// This container hid it (`OVERRIDE_GONE`): a collapse, a FitBox loser, a flow overflow.
    var isOverriddenGone = false
    /// Its position in the container's content box; nil when it is not placed.
    var origin: CGPoint?
    var contentWidth: CGFloat = 0
    var contentHeight: CGFloat = 0
    /// `origin` is already right to left: a position computation ran on the mirrored alignment,
    /// so the arrangement places it as it is.
    var originIsMirrored = false

    var isGone: Bool { key == nil || isSelfHidden || isOverriddenGone }
  }

  let size: CGSize
  /// The content box the chain left, in the component's own coordinates.
  let contentFrame: CGRect
  let isSelfHidden: Bool
  /// One per `NativeLayoutEngine.flattenedLayoutItems(of:)`, in order.
  let children: [Child]
  /// The scroll the chain measured, if any.
  let scroll: (direction: NativeSwiftScrollDirection, host: CGFloat, content: CGFloat)?
  /// Where each element of the chain sits, for a component with press handlers.
  let chainFrames: NativeSwiftChainFrames?

  init(
    size: CGSize, contentFrame: CGRect, isSelfHidden: Bool, children: [Child],
    scroll: (direction: NativeSwiftScrollDirection, host: CGFloat, content: CGFloat)?,
    chainFrames: NativeSwiftChainFrames? = nil
  ) {
    self.size = size
    self.contentFrame = contentFrame
    self.isSelfHidden = isSelfHidden
    self.children = children
    self.scroll = scroll
    self.chainFrames = chainFrames
  }
}

extension NativeLayoutEngine {
  /// `CompositionalMeasurePolicy.UNBOUNDED_THRESHOLD`.
  static let unboundedThreshold = CGFloat(Float.greatestFiniteMagnitude) * 0.5
  /// The maximum an unbounded axis is measured with.
  static let unbounded = CGFloat.greatestFiniteMagnitude

  /// Whether `node` lays out with measure version 5 in this pass.
  func usesCompositionalMeasure(_ node: NativeLayoutNode) -> Bool {
    context.honoursMeasureVersion
      && node.measureVersion >= NativeSwiftMeasureVersion.compositional
  }

  static func isUnbounded(_ value: CGFloat) -> Bool { value >= unboundedThreshold }

  /// `sanitizeNonNegative`.
  static func sanitized(_ value: CGFloat) -> CGFloat {
    value > 0 && value <= CGFloat(Float.greatestFiniteMagnitude) ? value : 0
  }

  /// `clampAxis`.
  static func clampAxis(_ minimum: CGFloat, _ maximum: CGFloat, _ value: CGFloat) -> CGFloat {
    let bounded = value > minimum ? value : minimum
    if !isUnbounded(maximum) { return bounded > maximum ? maximum : bounded }
    return bounded <= CGFloat(Float.greatestFiniteMagnitude) ? bounded : minimum
  }

  private static func clampFillFraction(_ value: CGFloat) -> CGFloat {
    value < 1 ? (value > 0 ? value : 0) : 1
  }

  /// `shrinkAxis`.
  private static func shrinkAxis(_ low: CGFloat, _ high: CGFloat, by delta: CGFloat) -> (
    CGFloat, CGFloat
  ) {
    let amount = delta > 0 ? delta : 0
    let minimum = max(low - amount, 0)
    if isUnbounded(high) { return (minimum, unbounded) }
    let maximum = max(high - amount, 0)
    return (min(minimum, maximum), maximum)
  }

  /// `applyAxisConstraint`.
  private static func applyAxisConstraint(
    _ low: CGFloat, _ high: CGFloat, minimum: CGFloat, maximum: CGFloat, required: Bool
  ) -> (CGFloat, CGFloat) {
    let hasMinimum = minimum >= 0 && minimum <= CGFloat(Float.greatestFiniteMagnitude)
    let hasMaximum = maximum >= 0 && !isUnbounded(maximum)
    if required {
      if hasMinimum && hasMaximum {
        let effectiveHigh = max(0, maximum)
        return (min(max(0, minimum), effectiveHigh), effectiveHigh)
      } else if hasMinimum {
        let effectiveLow = max(0, minimum)
        return (effectiveLow, isUnbounded(high) ? unbounded : max(effectiveLow, high))
      } else if hasMaximum {
        let effectiveHigh = max(0, maximum)
        return (min(low, effectiveHigh), effectiveHigh)
      }
      return (low, high)
    }
    let effectiveLow = hasMinimum ? clampAxis(low, high, minimum) : low
    let effectiveHigh = hasMaximum ? max(effectiveLow, clampAxis(low, high, maximum)) : high
    return (effectiveLow, effectiveHigh)
  }

  // MARK: - Modifier units

  /// `DimensionModifierOperation.resolveVariables`: `EXACT_DP` always multiplies by the density,
  /// and a plain `EXACT` does too in a `DENSITY_BEHAVIOR_DP` document — the same unit padding and
  /// spacing resolve in, which is what `layoutUnitScale` carries.
  private func scaledDimension(type: Int, value: Float) -> CGFloat {
    CGFloat(value)
      * (type == NativeSwiftDimensionType.exactDp
        ? context.layoutDensityScale : context.layoutUnitScale)
  }

  private func scaledConstraint(_ value: Float) -> CGFloat {
    value < 0 ? -1 : CGFloat(value) * context.dimensionConstraintScale
  }

  private func scaledPaddingValues(
    _ left: Float, _ top: Float, _ right: Float, _ bottom: Float
  ) -> (left: CGFloat, top: CGFloat, right: CGFloat, bottom: CGFloat) {
    let scale = context.layoutUnitScale
    return (
      Self.sanitized(CGFloat(left) * scale), Self.sanitized(CGFloat(top) * scale),
      Self.sanitized(CGFloat(right) * scale), Self.sanitized(CGFloat(bottom) * scale)
    )
  }

  // MARK: - Measure

  /// The compositional measurement of `item` under `constraints`, cached on the item.
  func compositionalMeasurement<Item: NativeLayoutItem>(
    of item: Item, _ constraints: NativeLayoutConstraints,
    viewport: CGSize = CGSize(
      width: -1, height: -1)
  ) -> NativeCompositionalMeasurement {
    let key = NativeCompositionalKey(
      constraints: constraints, viewportWidth: viewport.width, viewportHeight: viewport.height)
    let mutable = Self.hasMutableContent(item)
    if !mutable, let cached = item.layoutCache.compositional[key] { return cached }
    let measurement = evaluateChain(item, constraints, viewport: viewport)
    if !mutable { item.layoutCache.compositional[key] = measurement }
    return measurement
  }

  private enum ChainKind {
    case pass
    case padding(CGFloat, CGFloat, CGFloat, CGFloat)
    case dimension
    case
      scroll(NativeSwiftScrollDirection)
  }

  /// `CompositionalMeasurePolicy.measure` and `evalChain`; `inSinglePrecision` keeps each step a
  /// `float`, as they do.
  private func evaluateChain<Item: NativeLayoutItem>(
    _ item: Item, _ incoming: NativeLayoutConstraints, viewport: CGSize,
    inSinglePrecision: Bool = false
  ) -> NativeCompositionalMeasurement {
    func measured(_ length: CGFloat) -> CGFloat {
      inSinglePrecision && !Self.isUnbounded(length) ? CGFloat(Float(length)) : length
    }
    let node = item.layoutNode
    var minW = measured(Self.sanitized(incoming.minWidth))
    var maxW =
      Self.isUnbounded(incoming.maxWidth)
      ? Self.unbounded : max(minW, measured(Self.sanitized(incoming.maxWidth)))
    var minH = measured(Self.sanitized(incoming.minHeight))
    var maxH =
      Self.isUnbounded(incoming.maxHeight)
      ? Self.unbounded : max(minH, measured(Self.sanitized(incoming.maxHeight)))
    var viewportW = measured(viewport.width)
    var viewportH = measured(viewport.height)
    let modifiers = node.layoutModifiers
    var kinds: [ChainKind] = []
    var received: [NativeLayoutConstraints] = []
    kinds.reserveCapacity(modifiers.count)
    received.reserveCapacity(modifiers.count)

    // Forward: narrow the constraints in declaration order.
    for (index, modifier) in modifiers.enumerated() {
      received.append(
        NativeLayoutConstraints(minWidth: minW, maxWidth: maxW, minHeight: minH, maxHeight: maxH))
      switch modifier {
      case .padding(let left, let top, let right, let bottom):
        let pad = scaledPaddingValues(left, top, right, bottom)
        (minW, maxW) = Self.shrinkAxis(minW, maxW, by: measured(pad.left + pad.right))
        (minH, maxH) = Self.shrinkAxis(minH, maxH, by: measured(pad.top + pad.bottom))
        viewportW = viewportW >= 0 ? max(0, viewportW - (pad.left + pad.right)) : -1
        viewportH = viewportH >= 0 ? max(0, viewportH - (pad.top + pad.bottom)) : -1
        kinds.append(.padding(pad.left, pad.top, pad.right, pad.bottom))
      case .dimension(let horizontal, let type, let value):
        let axisMin = horizontal ? minW : minH
        let axisMax = horizontal ? maxW : maxH
        let axisViewport = horizontal ? viewportW : viewportH
        var next = (axisMin, axisMax)
        switch type {
        case NativeSwiftDimensionType.exact, NativeSwiftDimensionType.exactDp:
          let target = Self.clampAxis(axisMin, axisMax, scaledDimension(type: type, value: value))
          next = (target, target)
        case NativeSwiftDimensionType.fill:
          if !Self.isUnbounded(axisMax) {
            let target = Self.clampAxis(
              axisMin, axisMax, axisMax * Self.clampFillFraction(CGFloat(value)))
            next = (target, target)
          }
        case NativeSwiftDimensionType.fillParentMaxWidth where horizontal,
          NativeSwiftDimensionType.fillParentMaxHeight where !horizontal:
          let basis = axisViewport >= 0 ? axisViewport : (!Self.isUnbounded(axisMax) ? axisMax : -1)
          if basis >= 0 {
            let target = Self.clampAxis(
              axisMin, axisMax, basis * Self.clampFillFraction(CGFloat(value)))
            next = (target, target)
          }
        case NativeSwiftDimensionType.intrinsicMin, NativeSwiftDimensionType.intrinsicMax:
          let intrinsic = intrinsicChain(
            item, modifiers: modifiers, from: index + 1, horizontal: horizontal,
            isMax: type == NativeSwiftDimensionType.intrinsicMax,
            crossAvailable: horizontal ? maxH : maxW)
          let target = Self.clampAxis(axisMin, axisMax, intrinsic)
          next = (target, target)
        default:
          break
        }
        if horizontal { (minW, maxW) = next } else { (minH, maxH) = next }
        kinds.append(.dimension)
      case .constraint(let horizontal, let required, let minimum, let maximum):
        if horizontal {
          (minW, maxW) = Self.applyAxisConstraint(
            minW, maxW, minimum: scaledConstraint(minimum), maximum: scaledConstraint(maximum),
            required: required)
        } else {
          (minH, maxH) = Self.applyAxisConstraint(
            minH, maxH, minimum: scaledConstraint(minimum), maximum: scaledConstraint(maximum),
            required: required)
        }
        kinds.append(.dimension)
      case .scroll(let direction):
        if direction == .horizontal {
          if !Self.isUnbounded(maxW) { viewportW = maxW }
          maxW = Self.unbounded
        } else {
          if !Self.isUnbounded(maxH) { viewportH = maxH }
          maxH = Self.unbounded
        }
        kinds.append(.scroll(direction))
      }
      if inSinglePrecision {
        (minW, maxW) = (measured(minW), measured(maxW))
        (minH, maxH) = (measured(minH), measured(maxH))
        (viewportW, viewportH) = (measured(viewportW), measured(viewportH))
      }
    }

    // A container marquee lays its content out at its natural width and slides it through the
    // box (remote-core reads that width as the content's intrinsic one), so its children are
    // measured unbounded along x, as a horizontal scroll's are, and the box keeps its own bound.
    let marqueeSlides =
      item.layoutNode.marquee && item.layoutNode.scrollDirection == nil
      && !item.layoutChildren.isEmpty
    // The content, once, under the final constraints.
    let inner = measureInner(
      item,
      NativeLayoutConstraints(
        minWidth: minW, maxWidth: marqueeSlides ? Self.unbounded : maxW, minHeight: minH,
        maxHeight: maxH),
      viewport: CGSize(width: viewportW, height: viewportH))
    let innerW = max(0, inner.size.width)
    let innerH = max(0, inner.size.height)
    let contentW = Self.clampAxis(minW, maxW, innerW)
    let contentH = Self.clampAxis(minH, maxH, innerH)
    // Overflowing content starts at the box's leading edge, where the marquee slides it from.
    var originX = marqueeSlides && innerW > contentW ? 0 : (contentW - innerW) * 0.5
    var originY = (contentH - innerH) * 0.5
    var width = contentW
    var height = contentH
    var scroll: (direction: NativeSwiftScrollDirection, host: CGFloat, content: CGFloat)?

    // Backward: coerce each modifier's size, innermost first.
    for index in stride(from: kinds.count - 1, through: 0, by: -1) {
      let bounds = received[index]
      switch kinds[index] {
      case .padding(let left, let top, let right, let bottom):
        width = Self.clampAxis(bounds.minWidth, bounds.maxWidth, width + left + right)
        height = Self.clampAxis(bounds.minHeight, bounds.maxHeight, height + top + bottom)
        originX += left
        originY += top
      case .dimension:
        let visibleW = Self.clampAxis(bounds.minWidth, bounds.maxWidth, width)
        let visibleH = Self.clampAxis(bounds.minHeight, bounds.maxHeight, height)
        originX += (visibleW - width) * 0.5
        originY += (visibleH - height) * 0.5
        width = visibleW
        height = visibleH
      case .scroll(let direction):
        let hostW = Self.clampAxis(bounds.minWidth, bounds.maxWidth, width)
        let hostH = Self.clampAxis(bounds.minHeight, bounds.maxHeight, height)
        scroll =
          direction == .horizontal
          ? (direction, hostW, width) : (direction, hostH, height)
        width = hostW
        height = hostH
      case .pass:
        break
      }
    }

    let size = CGSize(width: width, height: height)
    let content = CGRect(x: originX, y: originY, width: contentW, height: contentH)
    let children = inner.place(CGSize(width: contentW, height: contentH), size)
    return NativeCompositionalMeasurement(
      size: size, contentFrame: content, isSelfHidden: inner.isSelfHidden, children: children,
      scroll: scroll,
      chainFrames: node.hasPressRegions
        ? Self.chainFrames(kinds, received, contentW: contentW, contentH: contentH) : nil)
  }

  /// Where each element of the chain this pass measured sits, which is where a press handler
  /// written at that point answers (`NativeSwiftPressRegion`). Nil for a chain holding a modifier
  /// the frames do not model.
  private static func chainFrames(
    _ kinds: [ChainKind], _ received: [NativeLayoutConstraints], contentW: CGFloat,
    contentH: CGFloat
  ) -> NativeSwiftChainFrames? {
    var steps: [NativeSwiftChainFrames.Step] = []
    steps.reserveCapacity(kinds.count)
    for (kind, bounds) in zip(kinds, received) {
      let link: NativeSwiftChainFrames.Link
      switch kind {
      case .padding(let left, let top, let right, let bottom):
        link = .padding(
          left: Float(left), top: Float(top), right: Float(right), bottom: Float(bottom))
      case .dimension:
        link = .dimension
      case .scroll:
        link = .scroll
      case .pass:
        return nil
      }
      steps.append(
        NativeSwiftChainFrames.Step(
          link: link, minWidth: Float(bounds.minWidth), maxWidth: Float(bounds.maxWidth),
          minHeight: Float(bounds.minHeight), maxHeight: Float(bounds.maxHeight)))
    }
    return NativeSwiftChainFrames(
      steps: steps, contentWidth: Float(contentW), contentHeight: Float(contentH))
  }

  /// What a layout manager's `measureInnerCompositional` produced: its size, whether it hid
  /// itself, and how to place its children once the chain has fixed its content box and size.
  private struct InnerMeasure {
    var size: CGSize
    var isSelfHidden = false
    var place: (_ content: CGSize, _ size: CGSize) -> [NativeCompositionalMeasurement.Child]
  }

  private func measureInner<Item: NativeLayoutItem>(
    _ item: Item, _ constraints: NativeLayoutConstraints, viewport: CGSize
  ) -> InnerMeasure {
    let node = item.layoutNode
    let fixedW =
      constraints.minWidth == constraints.maxWidth && !Self.isUnbounded(constraints.maxWidth)
    let fixedH =
      constraints.minHeight == constraints.maxHeight && !Self.isUnbounded(constraints.maxHeight)
    switch node.kind {
    case .text, .image, .custom:
      if fixedW && fixedH {
        return InnerMeasure(
          size: CGSize(width: constraints.maxWidth, height: constraints.maxHeight),
          place: { _, _ in [] })
      }
      let content = item.layoutContentSize(
        fitting: CGSize(width: constraints.maxWidth, height: constraints.maxHeight))
      return InnerMeasure(
        size: CGSize(
          width: Self.clampAxis(constraints.minWidth, constraints.maxWidth, content.width),
          height: Self.clampAxis(constraints.minHeight, constraints.maxHeight, content.height)),
        place: { _, _ in [] })
    case .row where node.flowMaximumItems != nil:
      return measureFlow(item, constraints, viewport: viewport)
    case .row, .column:
      let horizontal = node.kind == .row
      return node.isCollapsible
        ? measureCollapsible(item, horizontal: horizontal, constraints, viewport: viewport)
        : measureLinearContainer(item, horizontal: horizontal, constraints, viewport: viewport)
    case .box where Self.isFitBox(node):
      return measureFitBox(item, constraints, viewport: viewport)
    default:
      return measureBox(item, constraints, fixed: fixedW && fixedH, viewport: viewport)
    }
  }

  private func measureChild<Item: NativeLayoutItem>(
    _ child: Item, _ constraints: NativeLayoutConstraints, viewport: CGSize,
    into state: inout NativeCompositionalMeasurement.Child
  ) {
    let key = NativeCompositionalKey(
      constraints: constraints, viewportWidth: viewport.width, viewportHeight: viewport.height)
    let measured = compositionalMeasurement(of: child, constraints, viewport: viewport)
    state.key = key
    state.size = measured.size
    state.isSelfHidden = measured.isSelfHidden
    state.contentWidth = measured.contentFrame.width
    state.contentHeight = measured.contentFrame.height
  }

  /// A measure followed by the child's `LayoutComputeOperation`s of type measure, which re-measure
  /// it exactly at the size they computed (`applyComputedLayout(TYPE_MEASURE)`).
  private func measureChildApplyingComputes<Item: NativeLayoutItem>(
    _ child: Item, _ constraints: NativeLayoutConstraints, viewport: CGSize, parent: CGSize,
    runsComputes: Bool, into state: inout NativeCompositionalMeasurement.Child
  ) {
    measureChild(child, constraints, viewport: viewport, into: &state)
    guard runsComputes, !child.layoutNode.layoutComputes.isEmpty else { return }
    let computed = computedSize(of: child.layoutNode, measured: state.size, parent: parent)
    if computed != state.size {
      measureChild(child, .exactly(computed), viewport: viewport, into: &state)
    }
  }

  private static func finiteOrZero(_ value: CGFloat) -> CGFloat {
    isUnbounded(value) ? 0 : value
  }

  // MARK: Box

  /// `BoxLayout.computeSize` / `computeWrapSize` and `placeChildren`, and the root and canvas that
  /// share them.
  private func measureBox<Item: NativeLayoutItem>(
    _ item: Item, _ constraints: NativeLayoutConstraints, fixed: Bool, viewport: CGSize
  ) -> InnerMeasure {
    let node = item.layoutNode
    let items = Self.flattenedLayoutItems(of: item)
    var states = [NativeCompositionalMeasurement.Child](repeating: .init(), count: items.count)
    let runsComputes = Self.runsLayoutComputes(node)
    let childConstraints = NativeLayoutConstraints(
      minWidth: 0, maxWidth: constraints.maxWidth, minHeight: 0, maxHeight: constraints.maxHeight)
    let parent = CGSize(
      width: fixed ? constraints.maxWidth : 0, height: fixed ? constraints.maxHeight : 0)
    var wrap = CGSize.zero
    for (index, child) in items.enumerated() {
      measureChildApplyingComputes(
        child, childConstraints, viewport: viewport, parent: parent, runsComputes: runsComputes,
        into: &states[index])
      if !states[index].isGone {
        wrap.width = max(wrap.width, states[index].size.width)
        wrap.height = max(wrap.height, states[index].size.height)
      }
    }
    let size =
      fixed
      ? CGSize(width: constraints.maxWidth, height: constraints.maxHeight)
      : CGSize(
        width: Self.clampAxis(constraints.minWidth, constraints.maxWidth, wrap.width),
        height: Self.clampAxis(constraints.minHeight, constraints.maxHeight, wrap.height))
    let fillsChildren = node.kind == .canvas && node.hasCanvasContent
    let isRoot = node.kind == .root
    return InnerMeasure(size: size) { content, selfSize in
      var placed = states
      for (index, child) in items.enumerated() where !placed[index].isGone {
        if fillsChildren {
          // `placeCanvasChildren`: every child takes the canvas's content box.
          measureChild(child, .exactly(content), viewport: viewport, into: &placed[index])
          placed[index].origin = .zero
          continue
        }
        if isRoot {
          placed[index].origin = .zero
          continue
        }
        let size = placed[index].size
        var origin = self.boxOrigin(size: size, in: content, container: node)
        if runsComputes, !child.layoutNode.layoutComputes.isEmpty {
          // As version 4's `arrangeOverlay`: aligned in the layout direction first, then computed.
          if self.context.layoutDirection == .rightToLeft {
            origin.x = content.width - origin.x - size.width
            placed[index].originIsMirrored = true
          }
          origin =
            self.computedFrame(
              of: child.layoutNode, frame: CGRect(origin: origin, size: size),
              content: CGRect(origin: .zero, size: content), parent: selfSize
            ).origin
        }
        placed[index].origin = origin
      }
      return placed
    }
  }

  private func boxOrigin(size: CGSize, in content: CGSize, container: NativeLayoutNode) -> CGPoint {
    let x: CGFloat
    switch container.horizontalPositioning {
    case NativeSwiftPositioning.center: x = (content.width - size.width) / 2
    case NativeSwiftPositioning.end: x = content.width - size.width
    default: x = 0
    }
    let y: CGFloat
    switch container.verticalPositioning {
    case NativeSwiftPositioning.center: y = (content.height - size.height) / 2
    case NativeSwiftPositioning.bottom: y = content.height - size.height
    default: y = 0
    }
    return CGPoint(x: x, y: y)
  }

  // MARK: FitBox

  /// `FitBoxLayout.measureInnerCompositional`: the first alternative whose minimum fits and whose
  /// measurement then fits is shown; every other one is GONE, and the box hides itself when none
  /// fits.
  private func measureFitBox<Item: NativeLayoutItem>(
    _ item: Item, _ constraints: NativeLayoutConstraints, viewport: CGSize
  ) -> InnerMeasure {
    let node = item.layoutNode
    let items = Self.flattenedLayoutItems(of: item)
    var states = [NativeCompositionalMeasurement.Child](repeating: .init(), count: items.count)
    let unboundedW = Self.isUnbounded(constraints.maxWidth)
    let unboundedH = Self.isUnbounded(constraints.maxHeight)
    var found: CGSize?
    for (index, child) in items.enumerated() {
      guard found == nil else {
        states[index].isOverriddenGone = true
        continue
      }
      let minimumW = max(
        minimumIntrinsic(child, horizontal: true),
        explicitMinimumCost(child.layoutNode, horizontal: true))
      let minimumH = max(
        minimumIntrinsic(child, horizontal: false),
        explicitMinimumCost(child.layoutNode, horizontal: false))
      let minimumFits =
        (unboundedW || minimumW <= constraints.maxWidth)
        && (unboundedH || minimumH <= constraints.maxHeight)
      if minimumFits {
        measureChild(
          child,
          NativeLayoutConstraints(
            minWidth: 0, maxWidth: constraints.maxWidth, minHeight: 0,
            maxHeight: constraints.maxHeight), viewport: viewport, into: &states[index])
        let state = states[index]
        let hasContentFrame = !child.layoutNode.layoutModifiers.isEmpty
        let scroll = child.layoutNode.scrollDirection
        let contentFitsW =
          unboundedW || !hasContentFrame || scroll == .horizontal
          || state.contentWidth <= constraints.maxWidth
        let contentFitsH =
          unboundedH || !hasContentFrame || scroll == .vertical
          || state.contentHeight <= constraints.maxHeight
        let fits =
          !state.isGone
          && (unboundedW || state.size.width <= constraints.maxWidth)
          && (unboundedH || state.size.height <= constraints.maxHeight)
          && contentFitsW && contentFitsH
        if fits {
          found = CGSize(
            width: Self.clampAxis(constraints.minWidth, constraints.maxWidth, state.size.width),
            height: Self.clampAxis(constraints.minHeight, constraints.maxHeight, state.size.height))
          continue
        }
      }
      states[index].isOverriddenGone = true
    }
    return InnerMeasure(size: found ?? .zero, isSelfHidden: found == nil) { content, _ in
      var placed = states
      for index in placed.indices where !placed[index].isGone {
        placed[index].origin = self.boxOrigin(
          size: placed[index].size, in: content, container: node)
      }
      return placed
    }
  }

  // MARK: Row and column

  /// `CompositionalLinearMeasure.effectiveMeasureSpacing`: `SPACE_*` arrangements space children
  /// themselves, so the declared spacing is not added.
  private func measureSpacing(_ node: NativeLayoutNode, mainPositioning: Int) -> CGFloat {
    switch mainPositioning {
    case NativeSwiftPositioning.spaceBetween, NativeSwiftPositioning.spaceEvenly,
      NativeSwiftPositioning.spaceAround:
      return 0
    default:
      let spacing = scaledSpacing(node)
      return spacing > 0 && spacing.isFinite ? spacing : 0
    }
  }

  private static func mainWeight(_ node: NativeLayoutNode, horizontal: Bool) -> CGFloat {
    let type = horizontal ? node.widthType : node.heightType
    guard type == NativeSwiftDimensionType.weight else { return 0 }
    return sanitized(horizontal ? node.widthValue : node.heightValue)
  }

  private static func linearConstraints(
    horizontal: Bool, mainMin: CGFloat, mainMax: CGFloat, crossMin: CGFloat, crossMax: CGFloat
  ) -> NativeLayoutConstraints {
    horizontal
      ? NativeLayoutConstraints(
        minWidth: mainMin, maxWidth: mainMax, minHeight: crossMin, maxHeight: crossMax)
      : NativeLayoutConstraints(
        minWidth: crossMin, maxWidth: crossMax, minHeight: mainMin, maxHeight: mainMax)
  }

  private static func main(_ size: CGSize, _ horizontal: Bool) -> CGFloat {
    horizontal ? size.width : size.height
  }

  private static func cross(_ size: CGSize, _ horizontal: Bool) -> CGFloat {
    horizontal ? size.height : size.width
  }

  /// Whether a component or anything below it fills along `horizontal`'s axis.
  private static func hasMainFillInSubtree<Item: NativeLayoutItem>(
    _ item: Item, horizontal: Bool
  ) -> Bool {
    let fills = item.layoutNode.layoutModifiers.contains { modifier in
      guard case .dimension(let modifierHorizontal, let type, _) = modifier,
        modifierHorizontal == horizontal
      else { return false }
      return NativeSwiftDimensionType.isFill(type)
    }
    return fills
      || item.layoutChildren.contains { hasMainFillInSubtree($0, horizontal: horizontal) }
  }

  private static func hasLayoutComputeInSubtree<Item: NativeLayoutItem>(_ item: Item) -> Bool {
    !item.layoutNode.layoutComputes.isEmpty
      || item.layoutChildren.contains { hasLayoutComputeInSubtree($0) }
  }

  /// `CompositionalLinearMeasure.measureLinear` over `indices` of `items`, updating `states`.
  /// Returns the container's inner size.
  private func measureLinear<Item: NativeLayoutItem>(
    _ items: [Item], indices: [Int], states: inout [NativeCompositionalMeasurement.Child],
    container: NativeLayoutNode, horizontal: Bool, mainPositioning: Int,
    _ constraints: NativeLayoutConstraints, viewport: CGSize, reusesMeasured: Bool,
    parent: CGSize
  ) -> CGSize {
    let mainMin = horizontal ? constraints.minWidth : constraints.minHeight
    let mainMax = horizontal ? constraints.maxWidth : constraints.maxHeight
    let crossMin = horizontal ? constraints.minHeight : constraints.minWidth
    let crossMax = horizontal ? constraints.maxHeight : constraints.maxWidth
    let spacing = measureSpacing(container, mainPositioning: mainPositioning)
    let runsComputes = true
    var totalWeight: CGFloat = 0
    var weightedCount = 0
    var fixedMain: CGFloat = 0
    var fixedCount = 0
    var remaining = mainMax
    let unboundedMain = Self.isUnbounded(mainMax)

    // Pass 1: every child without a weight, against what the earlier ones left.
    for index in indices where !states[index].isOverriddenGone {
      let child = items[index]
      let weight = Self.mainWeight(child.layoutNode, horizontal: horizontal)
      if weight > 0 {
        totalWeight += weight
        weightedCount += 1
        continue
      }
      let reuse =
        reusesMeasured && states[index].key != nil
        && ((child.layoutNode.isCollapsible
          && child.layoutNode.kind == (horizontal ? .row : .column))
          || (!Self.hasLayoutComputeInSubtree(child)
            && !Self.hasMainFillInSubtree(child, horizontal: horizontal)))
      if !reuse {
        measureChildApplyingComputes(
          child,
          Self.linearConstraints(
            horizontal: horizontal, mainMin: 0,
            mainMax: unboundedMain ? Self.unbounded : max(0, remaining), crossMin: 0,
            crossMax: crossMax), viewport: viewport, parent: parent, runsComputes: runsComputes,
          into: &states[index])
      }
      if !states[index].isGone {
        let main = max(0, Self.main(states[index].size, horizontal))
        fixedMain += main
        fixedCount += 1
        if !unboundedMain { remaining = max(0, remaining - main - spacing) }
      }
    }

    // Pass 2: the weighted children share what is left of the target.
    if weightedCount > 0 {
      let active = fixedCount + weightedCount
      let gaps = active > 1 ? spacing * CGFloat(active - 1) : 0
      let target = unboundedMain ? mainMin : mainMax
      let forWeights = max(0, target - fixedMain - gaps)
      for index in indices where !states[index].isOverriddenGone {
        let child = items[index]
        let weight = Self.mainWeight(child.layoutNode, horizontal: horizontal)
        guard weight > 0 else { continue }
        let allocation = totalWeight > 0 ? weight * forWeights / totalWeight : 0
        measureChildApplyingComputes(
          child,
          Self.linearConstraints(
            horizontal: horizontal, mainMin: allocation, mainMax: allocation, crossMin: 0,
            crossMax: crossMax), viewport: viewport, parent: parent, runsComputes: runsComputes,
          into: &states[index])
      }
    }

    // The main sum, the cross extent of the unaligned children, and the span the aligned ones
    // need above and below their shared line.
    var sumMain: CGFloat = 0
    var activeCount = 0
    var maxCross: CGFloat = 0
    var aligned: (before: CGFloat, after: CGFloat)?
    for index in indices where !states[index].isGone {
      let crossSize = max(0, Self.cross(states[index].size, horizontal))
      sumMain += max(0, Self.main(states[index].size, horizontal))
      activeCount += 1
      if let line = items[index].layoutNode.alignBy {
        aligned = (
          max(aligned?.before ?? line, line),
          max(aligned?.after ?? crossSize - line, crossSize - line)
        )
      } else {
        maxCross = max(maxCross, crossSize)
      }
    }
    let alignedSpan = aligned.map { max(0, $0.before + $0.after) } ?? 0
    let gaps = activeCount > 1 ? spacing * CGFloat(activeCount - 1) : 0
    let finalMain = Self.clampAxis(mainMin, mainMax, sumMain + gaps)
    let finalCross = Self.clampAxis(crossMin, crossMax, max(maxCross, alignedSpan))
    return horizontal
      ? CGSize(width: finalMain, height: finalCross) : CGSize(width: finalCross, height: finalMain)
  }

  /// `CompositionalLinearMeasure.placeLinear`.
  private func placeLinear<Item: NativeLayoutItem>(
    _ items: [Item], indices: [Int], states: inout [NativeCompositionalMeasurement.Child],
    container: NativeLayoutNode, horizontal: Bool, mainPositioning: Int, crossPositioning: Int,
    in content: CGSize, offset: CGPoint, parent: CGSize
  ) {
    let selfMain = Self.main(content, horizontal)
    let selfCross = Self.cross(content, horizontal)
    let spacing = measureSpacing(container, mainPositioning: mainPositioning)
    var sumMain: CGFloat = 0
    var activeCount = 0
    var alignedBefore: CGFloat?
    for index in indices where !states[index].isGone {
      sumMain += max(0, Self.main(states[index].size, horizontal))
      activeCount += 1
      if let line = items[index].layoutNode.alignBy {
        alignedBefore = max(alignedBefore ?? line, line)
      }
    }
    let free = max(0, selfMain - sumMain)
    let gaps = activeCount > 1 ? spacing * CGFloat(activeCount - 1) : 0
    var start: CGFloat = 0
    var step = spacing
    switch mainPositioning {
    case NativeSwiftPositioning.center:
      start = (selfMain - (sumMain + gaps)) * 0.5
    case NativeSwiftPositioning.end, NativeSwiftPositioning.bottom:
      start = selfMain - (sumMain + gaps)
    case NativeSwiftPositioning.spaceBetween:
      step = activeCount > 1 ? free / CGFloat(activeCount - 1) : 0
    case NativeSwiftPositioning.spaceEvenly:
      let gap = free / CGFloat(activeCount + 1)
      start = gap
      step = gap
    case NativeSwiftPositioning.spaceAround:
      if activeCount > 0 {
        let gap = free / CGFloat(activeCount)
        start = gap * 0.5
        step = gap
      } else {
        step = 0
      }
    default:
      break
    }
    let runsComputes = true
    var current = start
    for index in indices where !states[index].isGone {
      let size = states[index].size
      let main = max(0, Self.main(size, horizontal))
      let crossSize = max(0, Self.cross(size, horizontal))
      let crossPosition: CGFloat
      // An align-by line overrides the cross positioning (Compose `Row.kt` / `Column.kt`).
      if let before = alignedBefore, let line = items[index].layoutNode.alignBy {
        crossPosition = before - line
      } else {
        switch crossPositioning {
        case NativeSwiftPositioning.center: crossPosition = (selfCross - crossSize) * 0.5
        case NativeSwiftPositioning.end, NativeSwiftPositioning.bottom:
          crossPosition = selfCross - crossSize
        default: crossPosition = 0
        }
      }
      var origin =
        horizontal
        ? CGPoint(x: offset.x + current, y: offset.y + crossPosition)
        : CGPoint(x: offset.x + crossPosition, y: offset.y + current)
      if runsComputes, !items[index].layoutNode.layoutComputes.isEmpty {
        if context.layoutDirection == .rightToLeft {
          origin.x = content.width - origin.x - size.width
          states[index].originIsMirrored = true
        }
        origin =
          computedFrame(
            of: items[index].layoutNode, frame: CGRect(origin: origin, size: size),
            content: .zero, parent: parent
          ).origin
      }
      states[index].origin = origin
      current += main + step
    }
  }

  private func measureLinearContainer<Item: NativeLayoutItem>(
    _ item: Item, horizontal: Bool, _ constraints: NativeLayoutConstraints, viewport: CGSize
  ) -> InnerMeasure {
    let node = item.layoutNode
    let items = Self.flattenedLayoutItems(of: item)
    var states = [NativeCompositionalMeasurement.Child](repeating: .init(), count: items.count)
    let mainPositioning = horizontal ? node.horizontalPositioning : node.verticalPositioning
    let crossPositioning = horizontal ? node.verticalPositioning : node.horizontalPositioning
    let size = measureLinear(
      items, indices: Array(items.indices), states: &states, container: node,
      horizontal: horizontal, mainPositioning: mainPositioning, constraints, viewport: viewport,
      reusesMeasured: false, parent: .zero)
    return InnerMeasure(size: size) { content, selfSize in
      var placed = states
      self.placeLinear(
        items, indices: Array(items.indices), states: &placed, container: node,
        horizontal: horizontal, mainPositioning: mainPositioning,
        crossPositioning: crossPositioning, in: content, offset: .zero, parent: selfSize)
      return placed
    }
  }

  /// `CompositionalLinearMeasure.measureCollapsible`.
  private func measureCollapsible<Item: NativeLayoutItem>(
    _ item: Item, horizontal: Bool, _ constraints: NativeLayoutConstraints, viewport: CGSize
  ) -> InnerMeasure {
    let node = item.layoutNode
    let items = Self.flattenedLayoutItems(of: item)
    var states = [NativeCompositionalMeasurement.Child](repeating: .init(), count: items.count)
    let mainPositioning = horizontal ? node.horizontalPositioning : node.verticalPositioning
    let crossPositioning = horizontal ? node.verticalPositioning : node.horizontalPositioning
    let mainMax = horizontal ? constraints.maxWidth : constraints.maxHeight
    let crossMax = horizontal ? constraints.maxHeight : constraints.maxWidth
    let spacing = measureSpacing(node, mainPositioning: mainPositioning)
    let orientation = horizontal ? 0 : 1
    // Descending priority; an absent priority sorts first and ties keep document order.
    let priorities = items.map { child -> Float? in
      child.layoutNode.collapsiblePriorityOrientation == orientation
        ? child.layoutNode.collapsiblePriority : nil
    }
    let order =
      priorities.contains { $0 != nil }
      ? items.indices.sorted { first, second in
        let left = priorities[first] ?? Float.greatestFiniteMagnitude
        let right = priorities[second] ?? Float.greatestFiniteMagnitude
        return left == right ? first < second : left > right
      } : Array(items.indices)
    let unboundedMain = Self.isUnbounded(mainMax)
    var used: CGFloat = 0
    var kept = 0
    var overflow = false
    for index in order {
      let child = items[index]
      if overflow {
        states[index].isOverriddenGone = true
        continue
      }
      let gap = kept > 0 ? spacing : 0
      let remaining = unboundedMain ? Self.unbounded : max(0, mainMax - used - gap)
      let cost: CGFloat
      if Self.mainWeight(child.layoutNode, horizontal: horizontal) > 0 {
        cost = explicitMinimumCost(child.layoutNode, horizontal: horizontal)
      } else if child.layoutNode.isCollapsible
        && child.layoutNode.kind == (horizontal ? .row : .column)
      {
        measureChildApplyingComputes(
          child,
          Self.linearConstraints(
            horizontal: horizontal, mainMin: 0, mainMax: remaining, crossMin: 0,
            crossMax: crossMax), viewport: viewport, parent: .zero, runsComputes: true,
          into: &states[index])
        if states[index].isGone {
          states[index].isOverriddenGone = true
          overflow = true
          continue
        }
        cost = max(0, Self.main(states[index].size, horizontal))
      } else {
        measureChildApplyingComputes(
          child,
          Self.linearConstraints(
            horizontal: horizontal, mainMin: 0, mainMax: Self.unbounded, crossMin: 0,
            crossMax: crossMax), viewport: viewport, parent: .zero, runsComputes: true,
          into: &states[index])
        if states[index].isGone {
          states[index].isOverriddenGone = true
          continue
        }
        cost = max(0, Self.main(states[index].size, horizontal))
      }
      let next = used + gap + cost
      if !unboundedMain && next > mainMax {
        states[index].isOverriddenGone = true
        overflow = true
      } else {
        used = next
        kept += 1
      }
    }
    guard kept > 0 else {
      return InnerMeasure(size: .zero, isSelfHidden: true) { _, _ in states }
    }
    let size = measureLinear(
      items, indices: Array(items.indices), states: &states, container: node,
      horizontal: horizontal, mainPositioning: mainPositioning, constraints, viewport: viewport,
      reusesMeasured: true, parent: .zero)
    return InnerMeasure(size: size) { content, selfSize in
      var placed = states
      self.placeLinear(
        items, indices: Array(items.indices), states: &placed, container: node,
        horizontal: horizontal, mainPositioning: mainPositioning,
        crossPositioning: crossPositioning, in: content, offset: .zero, parent: selfSize)
      return placed
    }
  }

  // MARK: Flow

  /// `FlowLayout.segmentComponentsCompositional`: which children go on which row, and which
  /// overflow.
  private func segmentFlow<Item: NativeLayoutItem>(
    _ items: [Item], states: inout [NativeCompositionalMeasurement.Child],
    container: NativeLayoutNode, maxWidth: CGFloat, maxHeight: CGFloat, viewport: CGSize
  ) -> [[Int]] {
    let gap = measureSpacing(container, mainPositioning: container.horizontalPositioning)
    let unboundedW = Self.isUnbounded(maxWidth)
    let unboundedH = Self.isUnbounded(maxHeight)
    let maximumItems = container.flowMaximumItems ?? Int.max
    let maximumLines = container.flowMaximumLines ?? Int.max
    var rows: [[Int]] = [[]]
    var currentWidth: CGFloat = 0
    var currentRowHeight: CGFloat = 0
    var totalHeight: CGFloat = 0
    var overflow = false
    for (index, child) in items.enumerated() {
      states[index].isOverriddenGone = false
      if overflow {
        states[index].isOverriddenGone = true
        continue
      }
      let width: CGFloat
      let height: CGFloat
      if Self.mainWeight(child.layoutNode, horizontal: true) > 0 {
        let minimum =
          child.layoutNode.layoutModifiers.compactMap { modifier -> CGFloat? in
            guard case .constraint(true, false, let low, _) = modifier, low >= 0 else { return nil }
            return Self.sanitized(scaledConstraint(low))
          }.first ?? 0
        width = max(minimum, minimumIntrinsic(child, horizontal: true))
        height = minimumIntrinsic(child, horizontal: false)
      } else {
        measureChild(
          child,
          NativeLayoutConstraints(
            minWidth: 0, maxWidth: maxWidth, minHeight: 0, maxHeight: maxHeight),
          viewport: viewport, into: &states[index])
        if states[index].isGone { continue }
        width = states[index].size.width
        height = states[index].size.height
      }
      let rowIsEmpty = rows[rows.count - 1].isEmpty
      let candidate = rowIsEmpty ? width : currentWidth + gap + width
      let needsWrap =
        !rowIsEmpty
        && ((!unboundedW && candidate > maxWidth) || rows[rows.count - 1].count >= maximumItems)
      if needsWrap {
        let exceedsVertical =
          !unboundedH && totalHeight + currentRowHeight + height > maxHeight
        if rows.count >= maximumLines || exceedsVertical {
          overflow = true
          states[index].isOverriddenGone = true
          continue
        }
        totalHeight += currentRowHeight
        rows.append([])
        currentWidth = 0
        currentRowHeight = 0
      } else if rowIsEmpty
        && (maximumLines <= 0 || maximumItems <= 0
          || (!unboundedH && totalHeight + height > maxHeight))
      {
        overflow = true
        states[index].isOverriddenGone = true
        continue
      }
      currentWidth = rows[rows.count - 1].isEmpty ? width : currentWidth + gap + width
      rows[rows.count - 1].append(index)
      currentRowHeight = max(currentRowHeight, height)
    }
    return rows
  }

  /// `FlowLayout.measureInnerCompositional` and `placeChildrenCompositional`.
  private func measureFlow<Item: NativeLayoutItem>(
    _ item: Item, _ constraints: NativeLayoutConstraints, viewport: CGSize
  ) -> InnerMeasure {
    let node = item.layoutNode
    let items = Self.flattenedLayoutItems(of: item)
    var states = [NativeCompositionalMeasurement.Child](repeating: .init(), count: items.count)
    func measureRows(
      _ states: inout [NativeCompositionalMeasurement.Child], minWidth: CGFloat,
      maxWidth: CGFloat, maxHeight: CGFloat
    ) -> (rows: [[Int]], heights: [CGFloat], size: CGSize) {
      let rows = segmentFlow(
        items, states: &states, container: node, maxWidth: maxWidth, maxHeight: maxHeight,
        viewport: viewport)
      var heights: [CGFloat] = []
      var total = CGSize.zero
      for row in rows {
        guard !row.isEmpty else {
          heights.append(0)
          continue
        }
        let size = measureLinear(
          items, indices: row, states: &states, container: node, horizontal: true,
          mainPositioning: node.horizontalPositioning,
          NativeLayoutConstraints(
            minWidth: minWidth, maxWidth: maxWidth, minHeight: 0, maxHeight: maxHeight),
          viewport: viewport, reusesMeasured: true, parent: .zero)
        heights.append(size.height)
        total.width = max(total.width, size.width)
        total.height += size.height
      }
      return (rows, heights, total)
    }
    let measured = measureRows(
      &states, minWidth: 0, maxWidth: constraints.maxWidth, maxHeight: constraints.maxHeight)
    let size = CGSize(
      width: Self.clampAxis(constraints.minWidth, constraints.maxWidth, measured.size.width),
      height: Self.clampAxis(constraints.minHeight, constraints.maxHeight, measured.size.height))
    return InnerMeasure(size: size) { content, selfSize in
      var placed = states
      var layout = measured
      if content != size {
        layout = measureRows(
          &placed, minWidth: content.width, maxWidth: content.width, maxHeight: content.height)
      }
      let rowsHeight = layout.heights.reduce(0, +)
      var y: CGFloat = 0
      if node.verticalPositioning == NativeSwiftPositioning.center {
        y = (content.height - rowsHeight) * 0.5
      } else if node.verticalPositioning == NativeSwiftPositioning.bottom {
        y = content.height - rowsHeight
      }
      for (row, height) in zip(layout.rows, layout.heights) where !row.isEmpty {
        self.placeLinear(
          items, indices: row, states: &placed, container: node, horizontal: true,
          mainPositioning: node.horizontalPositioning,
          crossPositioning: node.verticalPositioning,
          in: CGSize(width: content.width, height: height), offset: CGPoint(x: 0, y: y),
          parent: selfSize)
        y += height
      }
      return placed
    }
  }

  // MARK: - Intrinsics

  /// `CompositionalLinearMeasure.computeExplicitMinCost`: the padding and `widthIn`/`heightIn`
  /// minimums a component declares along an axis, innermost first.
  func explicitMinimumCost(_ node: NativeLayoutNode, horizontal: Bool) -> CGFloat {
    var minimum: CGFloat = 0
    for modifier in node.layoutModifiers.reversed() {
      switch modifier {
      case .padding(let left, let top, let right, let bottom):
        let pad = scaledPaddingValues(left, top, right, bottom)
        minimum += horizontal ? pad.left + pad.right : pad.top + pad.bottom
      case .constraint(let modifierHorizontal, _, let low, _) where modifierHorizontal == horizontal:
        let value = scaledConstraint(low)
        if value >= 0 && value <= CGFloat(Float.greatestFiniteMagnitude) {
          minimum = max(minimum, value)
        }
      default:
        break
      }
    }
    return minimum
  }

  /// A component's `minIntrinsicWidth`/`minIntrinsicHeight` as a FitBox and a flow read it: the
  /// size its own modifiers define, or its children's when that is not exact. A text reports the
  /// width it last measured, which before its first measure is nothing.
  private func minimumIntrinsic<Item: NativeLayoutItem>(_ item: Item, horizontal: Bool) -> CGFloat {
    let node = item.layoutNode
    var leading: CGFloat = 0
    var defined: CGFloat = 0
    var isExact = false
    for modifier in node.layoutModifiers {
      if case .dimension(let modifierHorizontal, let type, let value) = modifier,
        modifierHorizontal == horizontal
      {
        if type == NativeSwiftDimensionType.exact || type == NativeSwiftDimensionType.exactDp {
          defined = scaledDimension(type: type, value: value)
          isExact = true
        }
        break
      }
      if case .padding(let left, let top, let right, let bottom) = modifier {
        let pad = scaledPaddingValues(left, top, right, bottom)
        leading += horizontal ? pad.left + pad.right : pad.top + pad.bottom
      }
    }
    let own = leading + defined
    if isExact { return own }
    switch node.kind {
    case .text, .image, .custom:
      return own
    case .row, .column:
      let children = Self.flattenedLayoutItems(of: item).map {
        minimumIntrinsic($0, horizontal: horizontal)
      }
      let stacks = (node.kind == .row) == horizontal
      return max(own, stacks ? children.reduce(0, +) : children.max() ?? 0)
    default:
      let children = Self.flattenedLayoutItems(of: item).map {
        minimumIntrinsic($0, horizontal: horizontal)
      }
      return max(own, children.max() ?? 0)
    }
  }

  /// `CompositionalMeasurePolicy.computeIntrinsic`.
  func compositionalIntrinsic<Item: NativeLayoutItem>(
    _ item: Item, horizontal: Bool, isMax: Bool, crossAvailable: CGFloat
  ) -> CGFloat {
    intrinsicChain(
      item, modifiers: item.layoutNode.layoutModifiers, from: 0, horizontal: horizontal,
      isMax: isMax, crossAvailable: crossAvailable)
  }

  /// `evalIntrinsicChain`.
  private func intrinsicChain<Item: NativeLayoutItem>(
    _ item: Item, modifiers: [NativeSwiftLayoutModifier], from index: Int, horizontal: Bool,
    isMax: Bool, crossAvailable: CGFloat
  ) -> CGFloat {
    guard index < modifiers.count else {
      return Self.sanitized(
        innerIntrinsic(item, horizontal: horizontal, isMax: isMax, crossAvailable: crossAvailable))
    }
    func next(_ isMax: Bool, _ cross: CGFloat) -> CGFloat {
      intrinsicChain(
        item, modifiers: modifiers, from: index + 1, horizontal: horizontal, isMax: isMax,
        crossAvailable: cross)
    }
    switch modifiers[index] {
    case .padding(let left, let top, let right, let bottom):
      let pad = scaledPaddingValues(left, top, right, bottom)
      let padMain = horizontal ? pad.left + pad.right : pad.top + pad.bottom
      let padCross = horizontal ? pad.top + pad.bottom : pad.left + pad.right
      let nextCross =
        Self.isUnbounded(crossAvailable) ? Self.unbounded : max(0, crossAvailable - padCross)
      return next(isMax, nextCross) + padMain
    case .dimension(let modifierHorizontal, let type, let value):
      let exact = type == NativeSwiftDimensionType.exact || type == NativeSwiftDimensionType.exactDp
      if modifierHorizontal == horizontal {
        if exact { return Self.sanitized(scaledDimension(type: type, value: value)) }
        if type == NativeSwiftDimensionType.intrinsicMin
          || type == NativeSwiftDimensionType.intrinsicMax
        {
          return next(type == NativeSwiftDimensionType.intrinsicMax, crossAvailable)
        }
        return next(isMax, crossAvailable)
      }
      var nextCross = crossAvailable
      if exact {
        let fixed = Self.sanitized(scaledDimension(type: type, value: value))
        nextCross = Self.isUnbounded(crossAvailable) ? fixed : min(crossAvailable, fixed)
      }
      return next(isMax, nextCross)
    case .constraint(let modifierHorizontal, let required, let low, let high):
      let minimum = scaledConstraint(low)
      let maximum = scaledConstraint(high)
      let hasMinimum = minimum >= 0 && minimum <= CGFloat(Float.greatestFiniteMagnitude)
      let hasMaximum = maximum >= 0 && !Self.isUnbounded(maximum)
      if modifierHorizontal == horizontal {
        let inner = next(isMax, crossAvailable)
        var result = hasMinimum ? max(inner, minimum) : inner
        if hasMaximum { result = min(result, hasMinimum ? max(minimum, maximum) : maximum) }
        return Self.sanitized(result)
      }
      var nextCross = crossAvailable
      if hasMaximum {
        nextCross =
          required || Self.isUnbounded(nextCross)
          ? max(0, maximum) : min(nextCross, max(0, maximum))
      }
      return next(isMax, nextCross)
    case .scroll:
      return next(isMax, crossAvailable)
    }
  }

  /// `computeInnerIntrinsicCompositional`.
  private func innerIntrinsic<Item: NativeLayoutItem>(
    _ item: Item, horizontal: Bool, isMax: Bool, crossAvailable: CGFloat
  ) -> CGFloat {
    let node = item.layoutNode
    switch node.kind {
    case .text, .image, .custom:
      let available =
        horizontal
        ? CGSize(width: Self.unbounded, height: crossAvailable)
        : CGSize(width: crossAvailable, height: Self.unbounded)
      let size = item.layoutContentSize(fitting: available)
      return horizontal ? size.width : size.height
    case .row where node.flowMaximumItems == nil, .column:
      return linearIntrinsic(
        item, linearHorizontal: node.kind == .row, queryHorizontal: horizontal, isMax: isMax,
        crossAvailable: crossAvailable)
    default:
      return Self.flattenedLayoutItems(of: item).map {
        compositionalIntrinsic(
          $0, horizontal: horizontal, isMax: isMax, crossAvailable: crossAvailable)
      }.max() ?? 0
    }
  }

  /// `CompositionalLinearMeasure.computeLinearIntrinsic`.
  private func linearIntrinsic<Item: NativeLayoutItem>(
    _ item: Item, linearHorizontal: Bool, queryHorizontal: Bool, isMax: Bool,
    crossAvailable: CGFloat
  ) -> CGFloat {
    let node = item.layoutNode
    let items = Self.flattenedLayoutItems(of: item)
    let spacing = measureSpacing(
      node,
      mainPositioning: linearHorizontal ? node.horizontalPositioning : node.verticalPositioning)
    if linearHorizontal == queryHorizontal {
      var fixed: CGFloat = 0
      var unitSpace: CGFloat = 0
      var totalWeight: CGFloat = 0
      for child in items {
        let weight = Self.mainWeight(child.layoutNode, horizontal: linearHorizontal)
        let main = compositionalIntrinsic(
          child, horizontal: queryHorizontal, isMax: isMax, crossAvailable: crossAvailable)
        if weight > 0 {
          totalWeight += weight
          unitSpace = max(unitSpace, main / weight)
        } else {
          fixed += main
        }
      }
      let gaps = items.count > 1 ? spacing * CGFloat(items.count - 1) : 0
      return fixed + unitSpace * totalWeight + gaps
    }
    var fixed: CGFloat = 0
    var maxCross: CGFloat = 0
    var totalWeight: CGFloat = 0
    var fixedCount = 0
    var weightedCount = 0
    for child in items {
      let weight = Self.mainWeight(child.layoutNode, horizontal: linearHorizontal)
      if weight > 0 {
        totalWeight += weight
        weightedCount += 1
        continue
      }
      let main = compositionalIntrinsic(
        child, horizontal: linearHorizontal, isMax: isMax, crossAvailable: Self.unbounded)
      fixed += main
      fixedCount += 1
      maxCross = max(
        maxCross,
        compositionalIntrinsic(
          child, horizontal: queryHorizontal, isMax: isMax, crossAvailable: main))
    }
    if weightedCount > 0 {
      let active = fixedCount + weightedCount
      let gaps = active > 1 ? spacing * CGFloat(active - 1) : 0
      let unbounded = Self.isUnbounded(crossAvailable)
      let forWeights = unbounded ? Self.unbounded : max(0, crossAvailable - fixed - gaps)
      for child in items {
        let weight = Self.mainWeight(child.layoutNode, horizontal: linearHorizontal)
        guard weight > 0 else { continue }
        let allocation =
          unbounded ? Self.unbounded : (totalWeight > 0 ? weight * forWeights / totalWeight : 0)
        maxCross = max(
          maxCross,
          compositionalIntrinsic(
            child, horizontal: queryHorizontal, isMax: isMax, crossAvailable: allocation))
      }
    }
    return maxCross
  }

  // MARK: - Arrangement

  /// The measurement `item` lays out with at `bounds`: the one its parent sized it from when that
  /// matches, otherwise a measure at exactly its bounds.
  func committedMeasurement<Item: NativeLayoutItem>(of item: Item, in bounds: CGRect)
    -> NativeCompositionalMeasurement
  {
    if let committed = committedMeasurement(of: item, sized: bounds.size) {
      return committed.measurement
    }
    if item.layoutNode.kind == .root {
      return compositionalMeasurement(of: item, .upTo(bounds.size), viewport: bounds.size)
    }
    return compositionalMeasurement(of: item, .exactly(bounds.size))
  }

  /// The measurement the parent of `item` sized it from, and what it measured it with; nil when
  /// `item` has another size now.
  private func committedMeasurement<Item: NativeLayoutItem>(of item: Item, sized size: CGSize)
    -> (key: NativeCompositionalKey, measurement: NativeCompositionalMeasurement)?
  {
    guard let key = item.layoutCache.committed else { return nil }

    let measurement = compositionalMeasurement(
      of: item, key.constraints,
      viewport: CGSize(width: key.viewportWidth, height: key.viewportHeight))
    guard abs(measurement.size.width - size.width) < 0.01,
      abs(measurement.size.height - size.height) < 0.01
    else { return nil }
    return (key, measurement)
  }

  /// The box the picture of `item` is scaled in: `bounds` less its padding.
  ///
  /// The picture is cut to whole points, so the chain is repeated in AndroidX's `float`s. The size
  /// its parent and neighbours read stays as it is.
  func pictureBox<Item: NativeLayoutItem>(of item: Item, in bounds: CGRect) -> CGRect {
    let key = committedMeasurement(of: item, sized: bounds.size)?.key
    let viewport = key.map { CGSize(width: $0.viewportWidth, height: $0.viewportHeight) }
    let measurement = evaluateChain(
      item, key?.constraints ?? .exactly(bounds.size),
      viewport: viewport ?? CGSize(width: -1, height: -1), inSinglePrecision: true)
    return measurement.contentFrame.offsetBy(dx: bounds.minX, dy: bounds.minY)
  }

  /// `arrange(_:in:)` under measure version 5.
  func arrangeCompositional<Item: NativeLayoutItem>(_ item: Item, in bounds: CGRect)
    -> NativeLayoutArrangement<Item>
  {
    var result = NativeLayoutArrangement<Item>()
    let node = item.layoutNode
    guard !Self.isStructural(node) else { return result }
    let measurement = committedMeasurement(of: item, in: bounds)
    let content = measurement.contentFrame.offsetBy(dx: bounds.minX, dy: bounds.minY)
    result.contentFrame = content
    result.chainFrames = measurement.chainFrames
    if measurement.isSelfHidden { result.containerIsHidden = true }
    let items = Self.flattenedLayoutItems(of: item)
    for (child, state) in zip(items, measurement.children) {
      if let key = state.key { child.layoutCache.committed = key }
      let hidden = state.isGone
      result.visibilityChanges.append(
        .init(
          item: child, isHidden: hidden, resetsAlpha: false, isFitBoxAlternative: false,
          isCompositional: true, isOverriddenGone: state.isOverriddenGone))
      guard !hidden, let origin = state.origin else { continue }
      // Right to left (the UIKit host under an RTL interface; AppKit always lays out left to
      // right) mirrors each placement within the content box, as the version 4 arrangement's
      // positions do, before the offset modifier moves it. A horizontal scroll's content box is
      // its whole scrolled extent, so it mirrors across that.
      // A position computation's result is already in the layout direction (`originIsMirrored`).
      let x =
        context.layoutDirection == .rightToLeft && !state.originIsMirrored
        ? content.width - origin.x - state.size.width : origin.x
      let frame = CGRect(
        x: content.minX + x, y: content.minY + origin.y, width: state.size.width,
        height: state.size.height)
      result.placements.append(
        .init(
          item: child,
          frame: frame.offsetBy(
            dx: child.layoutNode.offset.x * context.layoutUnitScale,
            dy: child.layoutNode.offset.y * context.layoutUnitScale)))
    }
    if let scroll = measurement.scroll {
      result.scrollExtent = scroll.content
      let horizontal = scroll.direction == .horizontal
      let lastIsGone =
        Self.lastLayoutChild(of: item)?.layoutNode.visibility == NativeSwiftVisibility.gone
      let lastStart = measurement.children.last { !$0.isGone }?.origin.map {
        horizontal ? $0.x : $0.y
      }
      let capsTravel = node.scrollHasTouchExpression && !lastIsGone
      result.scrollMeasurement = NativeSwiftScrollMeasurement(
        hostDimension: Float(scroll.host), contentDimension: Float(scroll.content),
        maxScrollPosition: capsTravel ? lastStart.map { Float($0) } : nil)
    }
    return result
  }
}
