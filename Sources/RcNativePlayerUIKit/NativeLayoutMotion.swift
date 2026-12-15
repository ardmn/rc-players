#if canImport(UIKit)
  import UIKit
  #if canImport(RcNativePlayerCore)
    import RcNativePlayerCore
  #endif

  /// What every component view of one document reads when layout places it: AndroidX's
  /// `RemoteContext.currentTime` and `isAnimationEnabled()`. It holds no views, so a view holding it
  /// is never in a cycle.
  @MainActor
  final class NativeLayoutMotionContext {
    /// The host clock when this frame's layout or motion tick started (RemoteComposeView.java:1258,
    /// 1362 at androidx-main 2aaa8d5aa2cf); a component relayout UIKit starts alone reads the last one.
    var now: TimeInterval = 0
    /// Whether a component whose layout changes may move: off under Reduce Motion.
    var animationsEnabled = true
    /// Whether a component is mid-motion: the document asks for display frames while it is.
    private(set) var hasMotion = false
    /// Told when a motion starts while none was running.
    var onMotionStart: () -> Void = {}

    func noteMotionStarted() {
      guard !hasMotion else { return }
      hasMotion = true
      onMotionStart()
    }

    /// Moves every component of `root` that is mid-motion to where it is at `now`.
    func advance(_ root: NativeComponentView, at now: TimeInterval) {
      self.now = now
      hasMotion = root.advanceLayoutMotions(at: now)
    }
  }

  /// Display frames for layout motion, apart from the document's frame driver: they move components
  /// between document frames without resolving the document (`tickAnimationsCompositional`).
  @MainActor
  final class NativeLayoutMotionFrames: NSObject {
    /// One frame's work; false once its owner is gone, which stops the frames.
    private let onFrame: () -> Bool
    private var link: CADisplayLink?

    init(onFrame: @escaping () -> Bool) {
      self.onFrame = onFrame
    }

    /// Starts or stops the frames.
    func run(_ running: Bool) {
      guard running else {
        link?.invalidate()
        link = nil
        return
      }
      guard link == nil else { return }
      let link = CADisplayLink(target: self, selector: #selector(fire))
      if #available(iOS 15.0, *) { link.preferredFrameRateRange = .default }
      link.add(to: .main, forMode: .common)
      self.link = link
    }

    @objc private func fire() {
      if !onFrame() { run(false) }
    }
  }

  extension NativeComponentView {
    /// Shows this component at `placement`, a frame its container's layout gave it (offset modifier
    /// included), moving there from where it is shown when it may animate:
    /// `Component.applyCompositionalLayout` (Component.java:1250-1346).
    func place(at placement: CGRect, layoutComputesRan: Bool) {
      let offset = layoutOffset
      let spec = node.layoutMotionSpec
      let canAnimate =
        spec != nil && motionContext.animationsEnabled
        && layoutComputesAllowMotion(layoutComputesRan: layoutComputesRan)
      let placed = NativeSwiftLayoutPlacement.place(
        target: placement.offsetBy(dx: -offset.x, dy: -offset.y), laidOut: laidOutFrame,
        motion: layoutMotion, canAnimate: canAnimate, spec: spec ?? .default,
        now: motionContext.now)
      // A size change starts at the shown size, so UIKit would not re-arrange the children yet;
      // AndroidX measures them against the new layout at once (Component.java:1262-1268).
      if placed.laidOut.size != laidOutFrame?.size { setNeedsLayout() }
      laidOutFrame = placed.laidOut
      layoutMotion = placed.motion
      frame = placed.shown.offsetBy(dx: offset.x, dy: offset.y)
      if placed.motion != nil { motionContext.noteMotionStarted() }
    }

    /// Forgets where layout put this component: hidden or gone, its next placement is a first one
    /// (ComponentAnimation.java:325-345).
    func forgetLayoutPlacement() {
      laidOutFrame = nil
      layoutMotion = nil
    }

    /// The bounds this container arranges its children in: the size layout gave it, not the size it
    /// shows mid-motion, as AndroidX measures children against the authoritative layout.
    var arrangementBounds: CGRect {
      guard layoutMotion != nil, let laidOutFrame else { return bounds }
      return CGRect(origin: bounds.origin, size: laidOutFrame.size)
    }

    /// Moves this subtree's components that are mid-motion to where they are at `now`, and ends
    /// the motions that are done (`tickAnimationsCompositional`, Component.java:1413-1454).
    /// - Returns: Whether one of them still moves.
    func advanceLayoutMotions(at now: TimeInterval) -> Bool {
      var moving = false
      if let motion = layoutMotion, let laidOutFrame {
        let offset = layoutOffset
        if now.isFinite, !motion.isDone(at: now) {
          frame = motion.bounds(at: now).offsetBy(dx: offset.x, dy: offset.y)
          moving = true
        } else {
          frame = laidOutFrame.offsetBy(dx: offset.x, dy: offset.y)
          layoutMotion = nil
        }
      }
      for child in componentChildren where child.advanceLayoutMotions(at: now) {
        moving = true
      }
      return moving
    }

    /// The offset modifier as layout applied it: outside the motion, as AndroidX paints it.
    private var layoutOffset: CGPoint {
      CGPoint(x: node.offset.x * documentScale, y: node.offset.y * documentScale)
    }

    /// Whether the last `LayoutCompute` allows a motion: `ComponentMeasure.getAllowsAnimation`
    /// (Component.java:1282, LayoutComputeOperation.java:274), for the containers the layout runs
    /// computes in.
    private func layoutComputesAllowMotion(layoutComputesRan: Bool) -> Bool {
      guard layoutComputesRan, let compute = node.layout.layoutComputes.last else { return true }
      return compute.animateChanges
    }
  }
#endif
