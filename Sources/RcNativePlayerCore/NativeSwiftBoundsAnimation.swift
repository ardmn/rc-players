import Foundation

// Restates AndroidX remote-core's layout animation (androidx-main eea249910d72, remote-core
// operations/layout/Component.java `layout` and animation/AnimateMeasure.java) in our own words.

/// A component's bounds in its parent, as layout placed it and before any offset modifier, which
/// the reference applies when painting rather than when laying out.
public struct NativeSwiftComponentBounds: Equatable, Sendable {
  public var x: Float
  public var y: Float
  public var width: Float
  public var height: Float

  public init(x: Float, y: Float, width: Float, height: Float) {
    self.x = x
    self.y = y
    self.width = width
    self.height = height
  }

  /// The bounds `progress` of the way from `origin` to `target`, edge by edge.
  static func interpolated(
    from origin: NativeSwiftComponentBounds, to target: NativeSwiftComponentBounds, progress: Float
  ) -> NativeSwiftComponentBounds {
    func mix(_ start: Float, _ end: Float) -> Float { start * (1 - progress) + end * progress }
    return NativeSwiftComponentBounds(
      x: mix(origin.x, target.x), y: mix(origin.y, target.y),
      width: mix(origin.width, target.width), height: mix(origin.height, target.height))
  }
}

/// One component of a laid-out frame, as the bounds animator reads it.
public struct NativeSwiftLaidOutComponent: Equatable, Sendable {
  public let componentID: Int
  public let bounds: NativeSwiftComponentBounds
  /// Whether the component is gone or invisible in this layout. Bounds to or from a hidden
  /// component land at once: its visibility change is the visibility tracker's to play.
  public let isHidden: Bool
  /// The component's `animationSpecID` and `animationSpec`, from its node snapshot.
  public let animationSpecID: Int?
  public let animationSpec: NativeSwiftAnimationSpec?

  public init(
    componentID: Int, bounds: NativeSwiftComponentBounds, isHidden: Bool, animationSpecID: Int?,
    animationSpec: NativeSwiftAnimationSpec?
  ) {
    self.componentID = componentID
    self.bounds = bounds
    self.isHidden = isHidden
    self.animationSpecID = animationSpecID
    self.animationSpec = animationSpec
  }
}

/// The size and position animations one document session is playing, by component id.
///
/// A layout change shows one frame late, as the reference lays out before updating variables, then
/// animates over the component's `AnimationSpec`; an animating component retargets at once.
struct NativeSwiftBoundsAnimator {
  /// A running animation: `origin` to `target` over `spec`'s motion, from `startSeconds`.
  struct Motion {
    var origin: NativeSwiftComponentBounds
    var target: NativeSwiftComponentBounds
    let startSeconds: TimeInterval
    let spec: NativeSwiftAnimationSpec

    /// The eased progress at `timeSeconds`: 0 before the start (a clock that went back replays from
    /// the origin), 1 from the end on, and 1 for a zero duration, which has nothing to animate.
    func progress(at timeSeconds: TimeInterval) -> Float {
      guard spec.motionDuration > 0 else { return 1 }
      let elapsedMillis = Float((timeSeconds - startSeconds) * millisecondsPerSecond)
      let fraction = elapsedMillis.isNaN ? 0 : min(max(elapsedMillis / spec.motionDuration, 0), 1)
      return NativeSwiftFloatAnimationRuntime.easedFraction(
        fraction, easingType: spec.motionEasingType)
    }
  }

  /// What the animator holds for one component between frames.
  struct Track {
    /// The bounds shown on the last frame.
    var shownBounds: NativeSwiftComponentBounds
    var shownIsHidden: Bool
    /// Where layout put the component on the last frame: this frame's target unless it animates.
    var laidOutBounds: NativeSwiftComponentBounds
    var laidOutIsHidden: Bool
    var motion: Motion?
  }

  private(set) var tracks: [Int: Track] = [:]

  /// Whether another frame would change what is shown: an animation is running, or a layout change
  /// is waiting out its one-frame lag.
  var needsNextFrame: Bool {
    tracks.values.contains { $0.motion != nil || $0.laidOutBounds != $0.shownBounds }
  }

  /// Advances every component to `timeSeconds` and returns the bounds to show, in order.
  /// Duplicate ids pass through as laid out; a component missing from the frame is forgotten.
  mutating func advance(
    _ components: [NativeSwiftLaidOutComponent], timeSeconds: TimeInterval
  ) -> [NativeSwiftComponentBounds] {
    var occurrences: [Int: Int] = [:]
    for component in components { occurrences[component.componentID, default: 0] += 1 }
    var advanced: [Int: Track] = [:]
    let shown = components.map { component -> NativeSwiftComponentBounds in
      guard occurrences[component.componentID] == 1 else { return component.bounds }
      let track = Self.nextTrack(
        after: tracks[component.componentID], laidOut: component, timeSeconds: timeSeconds)
      advanced[component.componentID] = track
      return track.shownBounds
    }
    tracks = advanced
    return shown
  }

  /// One component's track after a frame that laid it out as `component` at `timeSeconds`.
  static func nextTrack(
    after previous: Track?, laidOut component: NativeSwiftLaidOutComponent,
    timeSeconds: TimeInterval
  ) -> Track {
    let laidOut = component.bounds
    guard var track = previous else {
      // A first layout never animates.
      return Track(
        shownBounds: laidOut, shownIsHidden: component.isHidden, laidOutBounds: laidOut,
        laidOutIsHidden: component.isHidden)
    }
    let isAnimating = track.motion != nil
    let target = isAnimating ? laidOut : track.laidOutBounds
    let targetIsHidden = isAnimating ? component.isHidden : track.laidOutIsHidden
    track.laidOutBounds = laidOut
    track.laidOutIsHidden = component.isHidden
    let animates =
      !targetIsHidden && !track.shownIsHidden
      && component.animationSpecID != NativeSwiftAnimationSpec.disabledID
    if var motion = track.motion, animates {
      let progress = motion.progress(at: timeSeconds)
      if target != motion.target {
        // A retarget: from where the component is now, on the first animation's schedule.
        motion.origin = .interpolated(from: motion.origin, to: motion.target, progress: progress)
        motion.target = target
      }
      track.motion = progress < 1 ? motion : nil
      track.shownBounds = .interpolated(from: motion.origin, to: target, progress: progress)
    } else if target != track.shownBounds, animates {
      let motion = Motion(
        origin: track.shownBounds, target: target, startSeconds: timeSeconds,
        spec: component.animationSpec ?? .default)
      let progress = motion.progress(at: timeSeconds)
      track.motion = progress < 1 ? motion : nil
      track.shownBounds = .interpolated(from: motion.origin, to: target, progress: progress)
    } else {
      track.motion = nil
      track.shownBounds = target
    }
    track.shownIsHidden = targetIsHidden
    return track
  }

  private static let millisecondsPerSecond: TimeInterval = 1_000
}

extension NativeSwiftAnimationSpec {
  /// The id of AndroidX `AnimationSpec.DISABLED` (`AnimationSpec.java`): a component that adopts it
  /// never animates its layout or visibility changes.
  static let disabledID = 0
}
