import Foundation

extension NativeSwiftBoundsAnimator {
  /// What the animator remembers about one component between layouts.
  struct Track: Equatable, Sendable {
    /// The bounds shown after its last layout.
    var shownBounds: NativeSwiftComponentBounds
    /// Whether the component was hidden on its last layout.
    var isHidden: Bool
    var motion: Motion?

    /// Where layout last put the component.
    var laidOutBounds: NativeSwiftComponentBounds { motion?.target ?? shownBounds }
    /// Whether a later frame would show other bounds with nothing new laid out.
    var isMoving: Bool { motion != nil }
  }

  /// One component's track, and what the current frame did with it.
  struct ComponentState: Sendable {
    var track: Track
    /// The track the frame `frameNumber` started from; nil in the frame that first laid it out.
    /// Every pass of a frame starts from it, as AndroidX sees only a frame's last layout.
    var trackBeforeFrame: Track?
    /// The last frame that laid it out or hid it.
    var frameNumber: UInt64
    /// The host view that placed it in that frame; nil when the frame only hid it.
    var owner: ObjectIdentifier?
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
    let mayAnimate =
      startsMotion && component.allowsAnimation
      && component.animationSpecID != NativeSwiftAnimationSpec.disabledID
    let motion: Motion?
    switch previous.motion {
    case .some(let running) where running.target == laidOut:
      // AndroidX lets a running motion finish even after animations were turned off.
      motion = running
    case .some(let running) where mayAnimate:
      motion = running.restarted(towards: laidOut, at: timeSeconds, spec: component.animationSpec)
    case .none where mayAnimate && laidOut != previous.shownBounds:
      motion = Motion(
        origin: previous.shownBounds, target: laidOut, startSeconds: timeSeconds,
        spec: component.animationSpec ?? .default)
    default:
      // Nothing to animate, or animations are off: the change shows on this frame.
      motion = nil
    }
    // A motion already at its target (done, or restarted back to where it shows) has ended.
    let running = motion.flatMap { $0.isDone(at: timeSeconds) || $0.origin == $0.target ? nil : $0 }
    return Track(
      shownBounds: running?.bounds(at: timeSeconds) ?? laidOut, isHidden: false, motion: running)
  }
}

extension NativeSwiftBoundsAnimator.Track {
  /// A component shown where `component` is laid out, with nothing running.
  init(settledAt component: NativeSwiftLaidOutComponent) {
    self.init(shownBounds: component.bounds, isHidden: component.isHidden, motion: nil)
  }
}

extension NativeSwiftBoundsAnimator.ComponentState {
  /// A component laid out for the first time, as `component` in frame `frameNumber`.
  init(
    firstLaidOut component: NativeSwiftLaidOutComponent, inFrame frameNumber: UInt64,
    placedBy owner: ObjectIdentifier
  ) {
    self.init(
      track: .init(settledAt: component), trackBeforeFrame: nil, frameNumber: frameNumber,
      owner: owner, isShownAtOnce: true)
  }

  /// Whether a view other than `owner` placed the component in frame `frameNumber`.
  func isPlaced(inFrame frameNumber: UInt64, byAnotherThan owner: ObjectIdentifier) -> Bool {
    self.frameNumber == frameNumber && self.owner != nil && self.owner != owner
  }

  /// Hides the component in frame `frameNumber`: it shows at its laid-out bounds, at once.
  mutating func hide(inFrame frameNumber: UInt64) {
    enter(frameNumber)
    track = NativeSwiftBoundsAnimator.Track(
      shownBounds: track.laidOutBounds, isHidden: true, motion: nil)
    isShownAtOnce = true
  }

  /// Lays the component out as `component` in frame `frameNumber`, from the track the frame started
  /// with. It shows at once when the host lands the frame, when it is hidden now or was before
  /// this frame, and in the frame that first laid it out.
  mutating func layOut(
    _ component: NativeSwiftLaidOutComponent, inFrame frameNumber: UInt64,
    placedBy owner: ObjectIdentifier, landsAtOnce: Bool, timeSeconds: TimeInterval,
    startsMotion: Bool
  ) -> NativeSwiftBoundsAnimator.Track {
    enter(frameNumber)
    self.owner = owner
    let previous = trackBeforeFrame ?? NativeSwiftBoundsAnimator.Track(settledAt: component)
    isShownAtOnce =
      landsAtOnce || component.isHidden || previous.isHidden || trackBeforeFrame == nil
    track = NativeSwiftBoundsAnimator.nextTrack(
      after: previous, laidOut: component, timeSeconds: timeSeconds, showsAtOnce: isShownAtOnce,
      startsMotion: startsMotion)
    return track
  }

  /// Starts frame `frameNumber` from the last frame's track, once per frame.
  private mutating func enter(_ frameNumber: UInt64) {
    guard self.frameNumber != frameNumber else { return }

    trackBeforeFrame = track
    self.frameNumber = frameNumber
    owner = nil
  }
}
