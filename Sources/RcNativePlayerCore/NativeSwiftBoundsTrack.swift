import Foundation

extension NativeSwiftBoundsAnimator {
  /// What the animator remembers about one component between frames.
  struct Track: Equatable, Sendable {
    /// The bounds shown on the last frame.
    var shownBounds: NativeSwiftComponentBounds
    /// Where layout put the component on the last frame.
    var laidOutBounds: NativeSwiftComponentBounds
    /// Whether the component was hidden, or not laid out, on the last frame.
    var isHidden: Bool
    var motion: Motion?

    /// Whether a later frame would show other bounds with nothing new laid out.
    var isMoving: Bool { motion != nil }
  }

  /// One component's track after the last frame that laid it out.
  struct ComponentState: Sendable {
    var track: Track
    /// The frame that laid it out.
    var frameNumber: UInt64
    /// The host view that last laid it out.
    var owner: ObjectIdentifier
    /// Whether it showed its laid-out bounds at once in that frame.
    var isShownAtOnce: Bool
  }

  /// One component's track after a frame that laid it out as `component` at `timeSeconds`: at once
  /// when `showsAtOnce`, else through a motion when the host allows one.
  static func nextTrack(
    after previous: Track, laidOut component: NativeSwiftLaidOutComponent,
    timeSeconds: TimeInterval, showsAtOnce: Bool, startsMotion: Bool
  ) -> Track {
    guard !showsAtOnce else { return Track(settledAt: component) }

    let laidOut = component.bounds
    var track = previous
    track.laidOutBounds = laidOut
    let mayAnimate =
      startsMotion && component.allowsAnimation
      && component.animationSpecID != NativeSwiftAnimationSpec.disabledID
    var motion = track.motion
    switch motion {
    case .some(let running) where running.target == laidOut:
      // AndroidX lets a running motion finish even after animations were turned off.
      break
    case .some(let running) where mayAnimate:
      motion = running.restarted(towards: laidOut, at: timeSeconds, spec: component.animationSpec)
    case .none where mayAnimate && laidOut != track.shownBounds:
      motion = Motion(
        origin: track.shownBounds, target: laidOut, startSeconds: timeSeconds,
        spec: component.animationSpec ?? .default)
    default:
      // Nothing to animate, or animations are off: the change shows on this frame.
      motion = nil
    }
    track.shownBounds = motion?.bounds(at: timeSeconds) ?? laidOut
    // A motion already at its target (done, or restarted back to where it shows) has ended.
    track.motion = motion.flatMap {
      $0.isDone(at: timeSeconds) || $0.origin == $0.target ? nil : $0
    }
    return track
  }
}

extension NativeSwiftBoundsAnimator.Track {
  /// A component shown where `component` is laid out, with nothing running.
  init(settledAt component: NativeSwiftLaidOutComponent) {
    self.init(
      shownBounds: component.bounds, laidOutBounds: component.bounds,
      isHidden: component.isHidden, motion: nil)
  }
}

extension NativeSwiftBoundsAnimator.ComponentState {
  /// A component laid out for the first time, as `component` in frame `frameNumber`.
  init(
    firstLaidOut component: NativeSwiftLaidOutComponent, inFrame frameNumber: UInt64,
    placedBy owner: ObjectIdentifier
  ) {
    self.init(
      track: .init(settledAt: component), frameNumber: frameNumber, owner: owner,
      isShownAtOnce: true)
  }

  /// Whether a view other than `owner` laid the component out in frame `frameNumber`.
  func isPlaced(inFrame frameNumber: UInt64, byAnotherThan owner: ObjectIdentifier) -> Bool {
    self.frameNumber == frameNumber && self.owner != owner
  }

  /// Lays the component out as `component` in frame `frameNumber`. It shows at once when the host
  /// lands the frame, when it is hidden now or was on its last frame, and on a repeat pass of a
  /// frame that showed it at once.
  mutating func layOut(
    _ component: NativeSwiftLaidOutComponent, inFrame frameNumber: UInt64,
    placedBy owner: ObjectIdentifier, landsAtOnce: Bool, timeSeconds: TimeInterval,
    startsMotion: Bool
  ) -> NativeSwiftBoundsAnimator.Track {
    let isRepeatPass = self.frameNumber == frameNumber
    isShownAtOnce =
      landsAtOnce || component.isHidden || track.isHidden || (isRepeatPass && isShownAtOnce)
    track = NativeSwiftBoundsAnimator.nextTrack(
      after: track, laidOut: component, timeSeconds: timeSeconds, showsAtOnce: isShownAtOnce,
      startsMotion: startsMotion)
    self.frameNumber = frameNumber
    self.owner = owner
    return track
  }
}
