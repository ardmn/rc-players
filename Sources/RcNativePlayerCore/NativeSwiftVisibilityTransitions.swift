import Foundation

/// How one component's change of visibility plays, as remote-core 1.0.0-alpha22's
/// `AnimateMeasure` plays it: which phase it is in, how far its visibility animation has got, and
/// whether the component still holds the layout space it is leaving.
///
/// A transition is an enter (gone or invisible to visible) or an exit (visible to gone or
/// invisible). Its visibility animation runs over the spec's visibility duration on its visibility
/// curve, 0 to 1 both ways; the side's `NativeSwiftAnimationSequence` orders it against the layout
/// change, which takes the motion duration:
///
/// - `concurrent`: the visibility animation starts at once, and the transition ends when both the
///   visibility animation and the motion are over.
/// - `before`: the visibility animation starts at once and the transition ends with it. An exit
///   keeps its layout space until then (`Component.isHoldingLayoutForBeforeAnimation`); an enter
///   takes its space at once, as the reference measures it (`getMeasureVisibility` holds only an
///   exit).
/// - `after`: the visibility animation waits out the motion duration — an entering component
///   paints nothing meanwhile, an exiting one paints as it is — and the transition ends once it
///   has then played.
///
/// This player has no layout motion: a component's space opens or closes at once, and the motion
/// duration is only the time an `after` side waits.
struct NativeSwiftVisibilityTimeline: Equatable {
  let spec: NativeSwiftAnimationSpec
  let from: Int
  let to: Int

  /// Whether a change from `from` to `to` is a transition at all: one side visible and the other
  /// not. A change between gone and invisible paints nothing either side, and plays nothing.
  static func isTransition(from: Int, to: Int) -> Bool {
    from != to && (from == NativeSwiftVisibility.visible || to == NativeSwiftVisibility.visible)
  }

  var isEntering: Bool { to == NativeSwiftVisibility.visible }

  /// The side's `NativeSwiftAnimationSequence`.
  var sequence: Int { isEntering ? spec.enterSequence : spec.exitSequence }

  /// Whether the side's animation is `NativeSwiftLayoutAnimation.custom`, the only one this player
  /// draws (see `NativeSwiftVisibilityTransitionSnapshot`).
  var isCustom: Bool {
    (isEntering ? spec.enterKind : spec.exitKind) == NativeSwiftLayoutAnimation.custom
  }

  /// The visibility the reference reports for the component while the transition plays —
  /// `Component.mVisibility`, which `isVisible`, `isInvisible` and the corpus's `tree` probe read —
  /// given the visibility it lays out with in `state`.
  ///
  /// Under the compositional measure an exit keeps the component VISIBLE until it is over, whatever
  /// its animation and sequence (`Component.applyCompositionalLayout` sets the current visibility
  /// only `if (!mComponentAnimation.isExiting())`), and an enter shows it at once. Under the
  /// legacy measure `AnimateMeasure`'s constructor and `updateTarget` set the target at once
  /// unless the side plays `before` the layout, and `apply` sets it once the animation is done.
  ///
  /// A change to or from GONE keeps the visibility it lays out with: the reference also keeps such
  /// a component visible, but at the bounds it held before its space closed, and this player does
  /// not animate bounds.
  func presentedVisibility(_ state: State, compositional: Bool) -> Int {
    guard from != NativeSwiftVisibility.gone, to != NativeSwiftVisibility.gone, !state.isDone
    else { return state.layoutVisibility }
    if compositional {
      return isEntering ? to : from
    }
    return sequence == NativeSwiftAnimationSequence.before ? from : to
  }

  struct State: Equatable {
    let phase: NativeSwiftVisibilityTransitionSnapshot.Phase
    /// The eased visibility progress, 0 to 1.
    let progress: Float
    /// The visibility the component lays out with: `from` while an exit holds its space.
    let layoutVisibility: Int
    let isDone: Bool
  }

  /// Time before the start reads as the start.
  private static func elapsed(_ rawElapsed: Float) -> Float {
    rawElapsed.isFinite ? max(rawElapsed, 0) : 0
  }

  /// Whether the transition is over `elapsedMillis` after it began.
  func isDone(elapsedMillis: Float) -> Bool {
    let elapsed = Self.elapsed(elapsedMillis)
    return switch sequence {
    case NativeSwiftAnimationSequence.after:
      elapsed >= spec.motionDuration + spec.visibilityDuration
    case NativeSwiftAnimationSequence.before: elapsed >= spec.visibilityDuration
    default: elapsed >= max(spec.motionDuration, spec.visibilityDuration)
    }
  }

  /// The transition `elapsedMillis` after it began.
  func state(elapsedMillis: Float) -> State {
    let elapsed = Self.elapsed(elapsedMillis)
    let motion = spec.motionDuration
    let visibility = spec.visibilityDuration
    func eased(_ time: Float) -> Float {
      // A zero duration has nothing to animate: the reference's curve reads past its end.
      guard visibility > 0 else { return 1 }
      let fraction = min(max(time / visibility, 0), 1)
      return NativeSwiftFloatAnimationRuntime.easedFraction(
        fraction, easingType: spec.visibilityEasingType)
    }
    let phase: NativeSwiftVisibilityTransitionSnapshot.Phase
    let progress: Float
    let isDone = isDone(elapsedMillis: elapsedMillis)
    switch sequence {
    case NativeSwiftAnimationSequence.after:
      if elapsed < motion {
        phase = isEntering ? .waiting : .holding
        progress = 0
      } else {
        phase = .playing
        progress = eased(elapsed - motion)
      }
    case NativeSwiftAnimationSequence.before:
      phase = .playing
      progress = eased(elapsed)
    default:
      phase = .playing
      progress = eased(elapsed)
    }
    let holdsSpace =
      !isEntering && sequence == NativeSwiftAnimationSequence.before && !isDone
    return State(
      phase: phase, progress: progress, layoutVisibility: holdsSpace ? from : to, isDone: isDone)
  }
}

/// A component's visibility transition in one frame: the custom visibility animation a host plays
/// in place of the component's own drawing.
///
/// Only a side whose animation is `NativeSwiftLayoutAnimation.custom` is reported. The built-in
/// animations — fades, slides, rotate, particles — are not run by this player, so a component with
/// one lays out and draws with its new visibility at once, as it always has, though it reports the
/// visibility the reference does meanwhile (`NativeSwiftNodeSnapshot.presentedVisibility`). While
/// a transition is reported the component
/// lays out as `NativeSwiftNodeSnapshot.visibility` says (its old visibility while an exit holds
/// its space) and the host draws it according to `phase`:
///
/// - `waiting`: nothing at all;
/// - `holding`: the component as it is, at its old bounds;
/// - `playing`: `function`'s drawing at `progress`; without a function — the side names none, or
///   one the document does not define — the component as it is, as the reference paints it.
///
/// An exiting component keeps the bounds it last had while its space closes, as the reference
/// paints it at its original bounds.
public struct NativeSwiftVisibilityTransitionSnapshot: Sendable {
  public enum Phase: Sendable, Equatable {
    /// An `after` enter waiting for the motion duration: the component paints nothing.
    case waiting
    /// An `after` exit waiting for the motion duration: the component paints as it is.
    case holding
    /// The visibility animation is playing.
    case playing
  }

  /// The visibility the component is changing from and to.
  public let from: Int
  public let to: Int
  public let phase: Phase
  /// The eased visibility progress, 0 to 1 on the way in and on the way out alike.
  public let progress: Float
  /// The side's function id as the spec names it, or `NativeSwiftFunctionDefine.unsetID`.
  public let functionID: Int
  /// The function to draw the component with while `playing`, bound to this frame's values, or nil
  /// when the document defines no function under `functionID`.
  public let function: NativeSwiftVisibilityFunction?

  public var isEntering: Bool { to == NativeSwiftVisibility.visible }
}

/// A custom visibility animation's `FloatFunctionDefine`, bound to one frame's values, ready to be
/// called for one component.
///
/// The host calls it with the component's bounds in its parent once it has laid the component out,
/// and replays the commands it returns in the parent's space, from a reset paint, instead of the
/// component's own drawing. Its `NativeSwiftDrawKind.drawContent` commands draw the component,
/// clipped to its bounds in a layer at the command's alpha, or — inside a component offscreen
/// target — the target's component at the target's origin.
public struct NativeSwiftVisibilityFunction: @unchecked Sendable {
  // `@unchecked` because the parsed body holds the decoder's command values, which are immutable
  // once decoded but are not declared `Sendable`. Nothing here is mutated after construction.
  let function: ParsedFunction
  let values: [Int: Float]
  let integers: [Int: Int]
  let colors: [Int: UInt32]
  let texts: [Int: String]
  let matrices: [Int: ParsedMatrixExpression]
  /// The progress and component the call passes, which the frame decides.
  public let progress: Float
  public let componentID: Int

  public var id: Int { function.id }

  /// The arguments a call passes for a component at `x`, `y` and `width` by `height` in its parent,
  /// in `NativeSwiftVisibilityFunctionArgument` order, as `AnimateMeasure.executeCustomAnimation`
  /// computes them: the origin floored to a whole pixel and the size widened to cover the
  /// component from there.
  public func arguments(x: Float, y: Float, width: Float, height: Float) -> [Float] {
    let left = x.rounded(.down)
    let top = y.rounded(.down)
    var arguments = [Float](repeating: 0, count: NativeSwiftVisibilityFunctionArgument.count)
    arguments[NativeSwiftVisibilityFunctionArgument.progress] = progress
    arguments[NativeSwiftVisibilityFunctionArgument.width] = (x - left + width).rounded(.up)
    arguments[NativeSwiftVisibilityFunctionArgument.height] = (y - top + height).rounded(.up)
    arguments[NativeSwiftVisibilityFunctionArgument.x] = left
    arguments[NativeSwiftVisibilityFunctionArgument.y] = top
    arguments[NativeSwiftVisibilityFunctionArgument.componentID] = Float(componentID)
    return arguments
  }

  /// The function's drawing for a component at `x`, `y` and `width` by `height` in its parent.
  ///
  /// The arguments are loaded into the function's argument ids — as many as it declares — the
  /// component id as an integer too, then the body runs in wire order: each expression just before
  /// the command that follows it, each command against the values at its position. Throws when an expression does not evaluate to a finite
  /// number, a command cannot resolve or resolves to a non-finite value; a host then paints the
  /// component as it is.
  public func commands(x: Float, y: Float, width: Float, height: Float) throws
    -> [NativeSwiftDrawCommandSnapshot]
  {
    var values = values
    var integers = integers
    let arguments = arguments(x: x, y: y, width: width, height: height)
    for (index, id) in function.argumentIDs.prefix(arguments.count).enumerated() {
      values[id] = arguments[index]
      if index == NativeSwiftVisibilityFunctionArgument.componentID {
        integers[id] = componentID
      }
    }
    // Expressions and draws run in body order: an id the body sets again between two draws gives
    // each draw the value at its own position, as the reference's sequential execution does.
    var nextExpression = 0
    func evaluateExpressions(through position: Int) throws {
      while nextExpression < function.expressions.count,
        function.expressionPositions[nextExpression] <= position
      {
        let expression = function.expressions[nextExpression]
        values[expression.id] = try NativeSwiftFloatExpression.evaluate(
          expression.words, values: values, opcode: expression.opcode, offset: expression.offset)
        nextExpression += 1
      }
    }
    var resolved: [NativeSwiftDrawCommandSnapshot] = []
    resolved.reserveCapacity(function.commands.count)
    for (position, parsed) in function.commands.enumerated() {
      try evaluateExpressions(through: position)
      let command = try parsed.resolve(
        values: values, integers: integers, colors: colors, texts: texts, matrices: matrices)
      // The frame's own commands pass a host's numeric budget; these are resolved after it, so the
      // same rule — every geometry value finite — is applied here.
      let numbers =
        command.geometryValues + command.path.flatMap(\.values)
        + [command.strokeWidth, command.alpha]
      guard numbers.allSatisfy(\.isFinite) else {
        throw NativeSwiftCoreError.malformed(
          offset: function.offset,
          reason: "FloatFunctionDefine \(function.id) drew a non-finite value")
      }
      resolved.append(command)
    }
    // Trailing expressions draw nothing, but a non-finite one is still a malformed body.
    try evaluateExpressions(through: function.commands.count)
    return resolved
  }
}

/// The visibility transitions a session is playing, by component id; see
/// `NativeSwiftVisibilityTimeline`.
struct NativeSwiftVisibilityTracker {
  struct Track {
    /// The visibility the document last asked for.
    var target: Int
    var timeline: NativeSwiftVisibilityTimeline?
    var startSeconds: TimeInterval = 0
  }

  private(set) var tracks: [Int: Track] = [:]
  /// Whether visibility changes animate at all: the reference's `isAnimationEnabled`. A host turns
  /// it off under Reduce Motion, where its frames stop, and every change then lands at once.
  var animationsEnabled = true {
    didSet {
      guard !animationsEnabled else { return }
      for id in tracks.keys { tracks[id]?.timeline = nil }
    }
  }

  /// Whether a transition this player draws is playing: a `CUSTOM` side
  /// (`NativeSwiftVisibilityTimeline.isCustom`). Only such a transition changes what a frame paints
  /// as it plays, so only it asks a host for continuous frames and keeps a session from reusing its
  /// last snapshot.
  var hasDrawnTransition: Bool { tracks.values.contains { $0.timeline?.isCustom == true } }

  /// Whether a transition that is only reported — timed so the component reports the visibility the
  /// reference does, but not drawn — is over by `timeSeconds`, so that the visibility its component
  /// reports has changed since it was last resolved.
  ///
  /// The reported visibility (`NativeSwiftVisibilityTimeline.presentedVisibility`) holds one value
  /// from a transition's start until it is done, and then the visibility the component lays out
  /// with. A snapshot resolved while one plays therefore stays right until the transition ends, and
  /// a session can reuse it until then instead of resolving every frame; at a time this reports, it
  /// resolves again, which retires the transition. It is the same test `observe` applies.
  func endsReportedTransition(by timeSeconds: TimeInterval) -> Bool {
    tracks.values.contains { track in
      guard let timeline = track.timeline, !timeline.isCustom else { return false }
      return timeline.isDone(elapsedMillis: Float((timeSeconds - track.startSeconds) * 1_000))
    }
  }

  /// Records that component `id` asks for `visibility` at `timeSeconds` and returns the transition
  /// it is in, if any, with its state then.
  ///
  /// The first observation of a component never animates, as the reference's first layout does
  /// not. A change while a transition plays retargets it from the visibility it was heading to,
  /// starting again, as `AnimateMeasure.updateTarget` does. A spec whose id is 0 — the reference's
  /// `AnimationSpec.DISABLED` — never starts one, and a component without a spec plays
  /// `AnimationSpec.DEFAULT`, as `Component.mAnimationSpec` starts out.
  ///
  /// Every animation is timed, so that the visibility the component reports follows the reference
  /// (`NativeSwiftVisibilityTimeline.presentedVisibility`), but only a `CUSTOM` side is drawn
  /// (`NativeSwiftVisibilityTimeline.isCustom`) and asks for frames (`hasDrawnTransition`); any
  /// other is resolved again only once it is over (`endsReportedTransition(by:)`).
  mutating func observe(
    id: Int, visibility: Int, spec: NativeSwiftAnimationSpec?, specID: Int?,
    timeSeconds: TimeInterval, willReplace: (Track?) -> Void
  ) -> (timeline: NativeSwiftVisibilityTimeline, state: NativeSwiftVisibilityTimeline.State)? {
    guard var track = tracks[id] else {
      willReplace(nil)
      tracks[id] = Track(target: visibility)
      return nil
    }
    if visibility != track.target {
      willReplace(track)
      let from = track.target
      track.target = visibility
      track.timeline = nil
      if animationsEnabled, specID != 0,
        NativeSwiftVisibilityTimeline.isTransition(from: from, to: visibility)
      {
        track.timeline = NativeSwiftVisibilityTimeline(
          spec: spec ?? .default, from: from, to: visibility)
        track.startSeconds = timeSeconds
      }
      tracks[id] = track
    }
    guard let timeline = track.timeline else { return nil }
    let state = timeline.state(elapsedMillis: Float((timeSeconds - track.startSeconds) * 1_000))
    guard !state.isDone else {
      willReplace(track)
      track.timeline = nil
      tracks[id] = track
      return nil
    }
    return (timeline, state)
  }

  mutating func putBack(_ track: Track?, of id: Int) { tracks[id] = track }
}

/// The exits a container starts when its compositional layout hides a child it showed: a `FitBox`
/// giving an alternative up, a collapsible row or column collapsing one, a flow dropping one that
/// overflows (`OVERRIDE_GONE`).
///
/// remote-core 1.0.0-alpha26 runs such a change through the child's own `ComponentAnimation`, as
/// it does a change of the child's own visibility. `Component.applyCompositionalLayout` lays the
/// child out GONE, and `ComponentAnimation.onLayoutChanged` drops any motion and starts a presence
/// track at the bounds the child held (`mExitX` …). While that track plays the child keeps
/// `mVisibility` VISIBLE (`if (!mComponentAnimation.isExiting())`), and so do its descendants,
/// whose `mAncestorVisibility` follows it. The corpus's `tree` probe reads that.
///
/// This player does not draw the fade: the child is hidden at once, at the frame it was last laid
/// out at, which is the exit box. Like an exit to INVISIBLE (`NativeSwiftVisibilityTimeline`), the
/// child reports the visibility the reference does until its exit would have played. A change of
/// the child's own visibility to GONE is not a layout exit and is not tracked here.
public struct NativeSwiftLayoutExitTracker: Sendable {
  private struct Entry: Sendable {
    var isDisplayed: Bool
    var exitStartSeconds: TimeInterval?
    var exitMilliseconds: Float = 0
  }

  private var entries: [Int: Entry] = [:]

  public init() {}

  /// How long, in milliseconds, an exit to GONE plays under the compositional measure: its
  /// presence track, after the motion duration when the exit plays `after` the layout change
  /// (`ComponentAnimation.onLayoutChanged`, whose geometry track a GONE layout has just dropped,
  /// so the frozen delay is the whole motion duration). A duration that is not a positive finite
  /// number counts as 0, as `sanitizeDuration` reads it.
  public static func exitToGoneMilliseconds(_ spec: NativeSwiftAnimationSpec) -> Float {
    func sanitized(_ value: Float) -> Float { value > 0 && value.isFinite ? value : 0 }
    let delay =
      spec.exitSequence == NativeSwiftAnimationSequence.after ? sanitized(spec.motionDuration) : 0
    return delay + sanitized(spec.visibilityDuration)
  }

  /// Records how a container's layout at `timeSeconds` left component `id`: displayed, or hidden,
  /// and if hidden whether the container hid it (`isOverriddenGone`) rather than its own GONE.
  ///
  /// The first observation never starts an exit, as the reference's first layout does not
  /// animate. A displayed component a container hides starts one on `spec` — `AnimationSpec.DEFAULT`
  /// when it names none — unless its spec id is 0, the reference's `AnimationSpec.DISABLED`. A
  /// hidden component that stays hidden keeps the exit it is playing, as the reference keeps an
  /// in-flight presence track over unrelated layouts. Shown again, or hidden by its own visibility,
  /// it plays none.
  public mutating func observe(
    id: Int, isDisplayed: Bool, isOverriddenGone: Bool, spec: NativeSwiftAnimationSpec?,
    specID: Int?, timeSeconds: TimeInterval
  ) {
    guard let previous = entries[id], !isDisplayed, isOverriddenGone else {
      entries[id] = Entry(isDisplayed: isDisplayed)
      return
    }
    guard previous.isDisplayed else { return }
    var entry = Entry(isDisplayed: false)
    if specID != 0 {
      entry.exitStartSeconds = timeSeconds
      entry.exitMilliseconds = Self.exitToGoneMilliseconds(spec ?? .default)
    }
    entries[id] = entry
  }

  /// Whether component `id` is playing the exit a container's layout started, at `timeSeconds`:
  /// `ComponentAnimation.isExiting` until `isPresenceDone`, on whole milliseconds as the
  /// reference's clock counts them. An exit that ends at `timeSeconds` is over.
  public func isExiting(id: Int, atSeconds timeSeconds: TimeInterval) -> Bool {
    guard let entry = entries[id], let start = entry.exitStartSeconds else { return false }
    let elapsed = ((timeSeconds - start) * 1_000).rounded()
    return elapsed.isFinite && elapsed < Double(entry.exitMilliseconds)
  }
}
