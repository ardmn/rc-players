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

  /// A component's track and the frame that laid it out.
  struct LaidOutTrack: Sendable {
    var track: Track
    var frameNumber: UInt64
  }

  /// One component's state: its track after the last frame that laid it out, and its track before
  /// that frame, which a second layout pass of the same frame starts from again.
  struct ComponentState: Sendable {
    var current: LaidOutTrack
    var beforeFrame: LaidOutTrack?
    /// The host view that laid it out in `current`'s frame; nil when it was hidden and not placed.
    var owner: ObjectIdentifier?
    /// Whether it showed its laid-out bounds at once in `current`'s frame.
    var isShownAtOnce: Bool
  }

  /// Whether a component shows its laid-out bounds at once: on its first layout, when the host
  /// changed the layout itself, and when it is hidden on this frame or was on the last.
  static func showsAtOnce(
    after previous: Track?, laidOut component: NativeSwiftLaidOutComponent, landsAtOnce: Bool
  ) -> Bool {
    guard let previous else { return true }

    return landsAtOnce || component.isHidden || previous.isHidden
  }

  /// One component's track after a frame that laid it out as `component` at `timeSeconds`.
  ///
  /// - Parameters:
  ///   - clockWentBack: Whether `timeSeconds` is earlier than the last shown frame's time.
  ///   - motionStartSeconds: When a new motion starts; nil while no frame had a finite time.
  ///   - startsMotion: Whether the host allows a change to start or retarget a motion.
  static func nextTrack(
    after previous: Track?, laidOut component: NativeSwiftLaidOutComponent,
    timeSeconds: TimeInterval, clockWentBack: Bool, motionStartSeconds: TimeInterval?,
    startsMotion: Bool, landsAtOnce: Bool
  ) -> Track {
    let laidOut = component.bounds
    guard var track = previous,
      !showsAtOnce(after: previous, laidOut: component, landsAtOnce: landsAtOnce)
    else {
      return Track(settledAt: component)
    }

    track.laidOutBounds = laidOut
    let mayAnimate =
      startsMotion && component.allowsAnimation
      && component.animationSpecID != NativeSwiftAnimationSpec.disabledID
    var motion = track.motion
    if motion?.startSeconds == nil { motion?.startSeconds = motionStartSeconds }
    switch motion {
    case .some(let running) where running.target == laidOut:
      // AndroidX lets a running motion finish even after animations were turned off.
      break
    case .some(let running) where mayAnimate:
      motion = running.restarted(
        towards: laidOut, at: timeSeconds, shownBounds: track.shownBounds,
        clockWentBackSinceShown: clockWentBack, startingAt: motionStartSeconds,
        spec: component.animationSpec)
    case .none where mayAnimate && laidOut != track.shownBounds:
      motion = Motion(
        origin: track.shownBounds, target: laidOut, startSeconds: motionStartSeconds,
        spec: component.animationSpec ?? .default)
    default:
      // Nothing to animate, or animations are off: the change shows on this frame.
      motion = nil
    }
    track.shownBounds = motion?.bounds(at: timeSeconds) ?? laidOut
    track.motion = motion.flatMap { $0.isDone(at: timeSeconds) ? nil : $0 }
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
  /// Whether a view other than `owner` laid the component out in frame `frameNumber`.
  func isPlaced(inFrame frameNumber: UInt64, byAnotherThan owner: ObjectIdentifier) -> Bool {
    current.frameNumber == frameNumber && self.owner.map { $0 != owner } == true
  }

  /// Lays the component out as `component` in frame `frameNumber` and returns its new track. A
  /// repeat of the same frame starts again from the track before it.
  mutating func layOut(
    _ component: NativeSwiftLaidOutComponent, inFrame frameNumber: UInt64,
    placedBy owner: ObjectIdentifier, landsAtOnce: Bool, timeSeconds: TimeInterval,
    clockWentBack: Bool, motionStartSeconds: TimeInterval?, startsMotion: Bool
  ) -> NativeSwiftBoundsAnimator.Track {
    if current.frameNumber != frameNumber { beforeFrame = current }
    var previousTrack = beforeFrame?.track
    // Not placed on the last frame means it was gone or hidden there: it shows again at once.
    if let previousFrame = beforeFrame?.frameNumber, previousFrame + 1 < frameNumber {
      previousTrack?.isHidden = true
    }
    let track = NativeSwiftBoundsAnimator.nextTrack(
      after: previousTrack, laidOut: component, timeSeconds: timeSeconds,
      clockWentBack: clockWentBack, motionStartSeconds: motionStartSeconds,
      startsMotion: startsMotion, landsAtOnce: landsAtOnce)
    isShownAtOnce = NativeSwiftBoundsAnimator.showsAtOnce(
      after: previousTrack, laidOut: component, landsAtOnce: landsAtOnce)
    current = .init(track: track, frameNumber: frameNumber)
    self.owner = owner
    return track
  }
}
