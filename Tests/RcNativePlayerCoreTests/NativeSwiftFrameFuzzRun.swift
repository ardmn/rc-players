import Foundation

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// The frame rules a fuzz sequence must keep, each from the RUN_ACTION frame-state design
/// (review-kit reports/rc-players-run-action-frame-state-design.md).
enum FrameFuzzRule: String, CaseIterable, Sendable {
  /// (b), (c): a paint pass replays the accepted frame on a copy; it changes nothing later.
  case paintPassChangesNothingLater
  /// (b), (c): the result does not depend on how many paint passes ran between requests.
  case resultIndependentOfPaintPassCount
  /// (b), (f) and Revision 4: every paint of one accepted frame at one size draws the same (its
  /// commands, or the shown snapshot's when it returns none for the canvas),
  /// whatever the host wrote, tapped or probed since: host input is not in the frame's start.
  case paintDrawsOnlyTheAcceptedFrame
  /// (c): a refused frame leaves no trace: no value, effect or later observable changes.
  case refusedFrameLeavesNoTrace
  /// (f) and its clarification: a request with nothing changed since the accepted frame (same
  /// time, same read clock fields) is a paint pass of it: the same snapshot at the same sizes, no
  /// RUN_ACTION, no effects, and nothing later changes.
  case unchangedRequestIsAPaintPass
  /// Minimal design, (f): RUN_ACTION and the frame's effects happen exactly once per new frame.
  case runActionAndEffectsOncePerNewFrame
  /// (f) clarification: a host write shows in the next request.
  case hostWriteShowsInTheNextRequest
  /// (d): a request at a good instant is never refused, and no call throws.
  case requestNeverThrows
  /// Frame-model design, change = content over touched ids: what the host sees depends on the
  /// state the writes leave, not on the writes; a write overwritten at once changes nothing.
  case outcomeDependsOnlyOnTheResultingState
}

struct FrameFuzzViolation: Hashable, Sendable, CustomStringConvertible {
  let rule: FrameFuzzRule
  /// The call the rule broke at, an index into the sequence played.
  let step: Int
  /// The case name of that call, which with the rule names the failure's class.
  let callKind: String
  let detail: String

  var classKey: String { "\(rule.rawValue)@\(callKind)" }
  var description: String { "\(classKey) at call \(step): \(detail)" }
}

/// One play of a sequence: what each call showed, and the rules a call broke on its own.
final class FrameFuzzRun {
  typealias IDs = FrameFuzzIDs

  /// The frame a request accepted, as the model knows it.
  private struct Accepted {
    let millis: Int
    let wallSecond: Int64
    let boxWidth: Float
    let tree: String
    let values: String
  }

  let recipe: FrameFuzzRecipe
  private(set) var outputs: [FrameFuzzOutput] = []
  private(set) var violations: [FrameFuzzViolation] = []
  /// The requests the model knew changed nothing since the accepted frame, at its sizes: twins
  /// drop them. A request at new sizes stays: it lays the frame out again.
  private(set) var unchangedRequestSteps: Set<Int> = []
  private var session: NativeSwiftDocumentSession?
  private var host = FrameFuzzHost()
  private var accepted: Accepted?
  /// A host input other than a register write changed something since the accepted frame: the
  /// next request is a frame.
  private var changedSinceAccepted = false
  /// The host's registers when the frame was accepted: registers that differ now make the next
  /// request a frame, however the writes got there.
  private var registersAtTheAcceptedFrame = FrameFuzzHost().registers
  /// A call no rule classifies (a probe, a release that starts no settle) ran since then.
  private var classificationUnknown = false
  /// The accepted frame's paint at each shown box width.
  private var paints: [Float: String] = [:]
  /// Host-written canvas rects the next request must show, by rect index.
  private var pendingRects: [Int: Float] = [:]
  /// What the canvas draws in the snapshot the host shows: a paint that returns nothing for the
  /// canvas draws it.
  private var shownCanvas: [NativeSwiftDrawCommandSnapshot] = []
  private var step = 0
  private var callKind = ""

  init(recipe: FrameFuzzRecipe, calls: [FrameFuzzCall]) {
    self.recipe = recipe
    do {
      session = try NativeSwiftDocumentSession.open(data: recipe.documentData)
    } catch {
      violations.append(
        FrameFuzzViolation(
          rule: .requestNeverThrows, step: 0, callKind: "open", detail: "\(error)"))
      return
    }
    for (index, call) in calls.enumerated() {
      step = index
      callKind = Self.kind(of: call)
      outputs.append(play(call))
    }
  }

  /// The call's case name; a same-instant request also says whether the wall clock moved.
  static func kind(of call: FrameFuzzCall) -> String {
    let name = String(describing: call).prefix { $0.isLetter }.description
    guard case .sameInstant(let jump, _) = call, jump != 0 else { return name }
    return name + "WithAMovedWallClock"
  }

  private func flag(_ rule: FrameFuzzRule, _ detail: String) {
    violations.append(
      FrameFuzzViolation(rule: rule, step: step, callKind: callKind, detail: detail))
  }

  private var values: String {
    session.map { FrameFuzzDigest.of($0.currentValues()) } ?? ""
  }

  private var counter: Float? {
    recipe.counter ? session?.currentValues().floats[IDs.counterID] : nil
  }

  private func output(_ result: String) -> FrameFuzzOutput {
    FrameFuzzOutput(
      result: result, effects: session?.takeFrameEffects() ?? [], values: values)
  }

  // MARK: Calls

  private func play(_ call: FrameFuzzCall) -> FrameFuzzOutput {
    guard let session else { return output("no session") }
    switch call {
    case .frame(let millis, let boxWidth):
      host.clockMillis += millis
      return request(session, boxWidth: boxWidth, wallJumpMillis: 0)
    case .sameInstant(let jump, let boxWidth):
      return request(session, boxWidth: boxWidth, wallJumpMillis: jump)
    case .refused: return refuse(session)
    case .paint(let boxWidth): return paint(session, boxWidth: boxWidth)
    case .setFloat(let writtenFloat): return writeFloat(session, writtenFloat)
    case .rewriteFloat: return writeFloat(session, host.hostFloat)
    case .setInteger(let writtenInteger): return writeInteger(session, writtenInteger)
    case .rewriteInteger: return writeInteger(session, host.hostInteger)
    case .setText(let writtenText): return writeText(session, writtenText)
    case .rewriteText: return writeText(session, host.hostText)
    case .setShown(let shown):
      let written = session.setInteger(shown, for: IDs.shownName)
      if written { (host.shown, _) = (shown, host.hostOwnedRegisters.insert("shown")) }
      return output("\(written)")
    case .tap:
      let events = Result {
        try session.click(componentID: ResolutionTestDocument.clickBoxID, timeSeconds: host.seconds)
      }
      changedSinceAccepted = true
      return output("\(events)")
    case .releaseScroll(let velocityY): return releaseScroll(session, velocityY: velocityY)
    case .visibilityAnimations(let enabled):
      // Turning them off ends the running transitions: a change even when turned on again.
      if enabled != host.visibilityAnimationsEnabled { changedSinceAccepted = true }
      host.visibilityAnimationsEnabled = enabled
      session.setVisibilityAnimationsEnabled(enabled)
      return output("")
    case .theme(let theme):
      host.theme = theme
      session.setRequestedTheme(theme)
      return output("")
    case .density(let density):
      if density > 0 { host.density = density }
      session.setHostDensity(density, fontScale: density > 0 ? 1 : 0)
      return output("")
    case .firstPaint(let millis):
      host.firstPaintMillis = millis
      session.setFirstPaintTime(Double(millis) / FrameFuzzHost.millisPerSecond)
      return output("")
    case .clearFloat:
      let cleared = session.clearNamedValue(IDs.hostFloatName)
      if host.hostOwnedRegisters.remove("float") != nil, host.hostFloat != IDs.hostFloatAtLoad {
        pendingRects[0] = IDs.hostFloatAtLoad
      }
      host.hostFloat = IDs.hostFloatAtLoad
      return output("\(cleared)")
    case .event(let payload):
      let dispatch = Result {
        try session.dispatchEvent(
          type: IDs.eventType, metadata: IDs.eventFilter, data: [payload], timeSeconds: host.seconds
        )
      }
      // The handler walks the document again with the data written: a change outside a frame.
      if recipe.event { changedSinceAccepted = true }
      return output("\(dispatch.map(\.handledFlags))")
    case .particleQuery:
      classificationUnknown = true
      let systems = Result { try session.particleSnapshots(timeSeconds: host.seconds) }
      return output("\(systems.map(\.count))")
    case .probe:
      classificationUnknown = true
      do {
        let probed = try session.probeValues(
          timeSeconds: host.seconds, wallClock: host.wallClock())
        return output(FrameFuzzDigest.of(probed))
      } catch {
        flag(.requestNeverThrows, "probe threw \(error)")
        return output("threw \(error)")
      }
    }
  }

  private func writeFloat(_ session: NativeSwiftDocumentSession, _ value: Float) -> FrameFuzzOutput
  {
    let written = session.setFloat(value, for: IDs.hostFloatName)
    noteHostWrite(written, changed: value != host.hostFloat, rect: 0, shows: value)
    if written { (host.hostFloat, _) = (value, host.hostOwnedRegisters.insert("float")) }
    return output("\(written)")
  }

  private func writeInteger(_ session: NativeSwiftDocumentSession, _ value: Int) -> FrameFuzzOutput
  {
    let written = session.setInteger(value, for: IDs.hostIntegerName)
    noteHostWrite(written, changed: value != host.hostInteger, rect: 1, shows: Float(value))
    if written { (host.hostInteger, _) = (value, host.hostOwnedRegisters.insert("integer")) }
    return output("\(written)")
  }

  /// Texts compare by code units: a decomposed `é` is another text than the composed one.
  private func writeText(_ session: NativeSwiftDocumentSession, _ value: String) -> FrameFuzzOutput
  {
    let written = session.setString(value, for: IDs.hostTextName)
    let changed = !value.utf16.elementsEqual(host.hostText.utf16)
    noteHostWrite(written, changed: changed, rect: 2, shows: Float(value.utf16.count))
    if written { (host.hostText, _) = (value, host.hostOwnedRegisters.insert("text")) }
    return output("\(written)")
  }

  private func noteHostWrite(_ written: Bool, changed: Bool, rect: Int, shows value: Float) {
    if !written { flag(.requestNeverThrows, "the host write was refused") }
    guard written, changed else { return }

    pendingRects[rect] = value
  }

  private func releaseScroll(
    _ session: NativeSwiftDocumentSession, velocityY: Float
  ) -> FrameFuzzOutput {
    typealias Boundary = NativeSwiftFrameBoundaryTests
    do {
      let settles = try session.releaseScroll(
        componentID: Boundary.settlingScrollBoxID,
        sample: NativeSwiftPointerSample(x: 0, y: 0, velocityX: 0, velocityY: velocityY),
        measurement: Boundary.settlingScrollMeasurement, timeSeconds: host.seconds,
        wallClock: host.wallClock())
      if settles { changedSinceAccepted = true } else { classificationUnknown = true }
      return output("\(settles)")
    } catch {
      flag(.requestNeverThrows, "releaseScroll threw \(error)")
      return output("threw \(error)")
    }
  }

  // MARK: Requests

  private func request(
    _ session: NativeSwiftDocumentSession, boxWidth: Float, wallJumpMillis: Int
  ) -> FrameFuzzOutput {
    let wallClock = host.wallClock(jumpMillis: wallJumpMillis)
    let wallSecond = FrameFuzzHost.secondField(wallClock)
    let (valuesBefore, counterBefore) = (values, counter)
    let snapshot: NativeSwiftDocumentSnapshot
    do {
      snapshot = try session.snapshot(
        timeSeconds: host.seconds, wallClock: wallClock,
        measuredComponents: recipe.measured(boxWidth: boxWidth))
    } catch {
      flag(.requestNeverThrows, "a request at \(host.seconds) s threw \(error)")
      return output("threw \(error)")
    }
    let tree = String(describing: snapshot.root)
    shownCanvas = FrameFuzzDigest.canvasCommands(snapshot)
    let effects = session.takeFrameEffects()
    let valuesAfter = values
    let result = FrameFuzzOutput(result: tree, effects: effects, values: valuesAfter)

    let readClockChanged = recipe.readsWallClock && accepted?.wallSecond != wallSecond
    let isNewFrame =
      accepted == nil || accepted?.millis != host.clockMillis || readClockChanged
      || changedSinceAccepted || host.registers != registersAtTheAcceptedFrame
    let acceptHere = {
      self.accepted = Accepted(
        millis: self.host.clockMillis, wallSecond: wallSecond, boxWidth: boxWidth, tree: tree,
        values: valuesAfter)
      (self.changedSinceAccepted, self.classificationUnknown) = (false, false)
      self.registersAtTheAcceptedFrame = self.host.registers
      self.paints = [:]
    }
    if isNewFrame {
      checkNewFrame(effects: effects, counterBefore: counterBefore, snapshot: snapshot)
      pendingRects = [:]
      acceptHere()
    } else if !classificationUnknown, let accepted {
      if boxWidth == accepted.boxWidth { unchangedRequestSteps.insert(step) }
      checkUnchanged(
        accepted, boxWidth: boxWidth, tree: tree, effects: effects,
        values: (valuesBefore, valuesAfter), counterBefore: counterBefore)
      // A paint at new sizes becomes the accepted frame, with the measurements it loaded.
      if boxWidth != accepted.boxWidth {
        self.accepted = Accepted(
          millis: accepted.millis, wallSecond: accepted.wallSecond, boxWidth: boxWidth, tree: tree,
          values: valuesAfter)
      }
    } else if counterBefore == nil || counter != counterBefore {
      // Unclassified: a counter that stepped says the core took a frame; without one, assume it.
      acceptHere()
    }
    return result
  }

  private func checkNewFrame(
    effects: [NativeSwiftEvent], counterBefore: Float?, snapshot: NativeSwiftDocumentSnapshot
  ) {
    if effects != recipe.effectsPerFrame {
      flag(
        .runActionAndEffectsOncePerNewFrame,
        "a new frame played \(effects), expected \(recipe.effectsPerFrame)")
    }
    if let counterBefore, counter != counterBefore + 1 {
      flag(
        .runActionAndEffectsOncePerNewFrame,
        "the counter went \(counterBefore) -> \(counter.map(String.init(describing:)) ?? "nil") in one new frame"
      )
    }
    let rects = FrameFuzzDigest.canvasRects(snapshot)
    for (index, value) in pendingRects.sorted(by: { $0.key < $1.key })
    where rects.indices.contains(index) && rects[index] != value {
      flag(
        .hostWriteShowsInTheNextRequest,
        "host rect \(index) draws \(rects[index]) after the host wrote \(value)")
    }
  }

  private func checkUnchanged(
    _ accepted: Accepted, boxWidth: Float, tree: String, effects: [NativeSwiftEvent],
    values: (before: String, after: String), counterBefore: Float?
  ) {
    if !effects.isEmpty { flag(.unchangedRequestIsAPaintPass, "it played \(effects)") }
    if let counterBefore, counter != counterBefore {
      flag(.unchangedRequestIsAPaintPass, "RUN_ACTION stepped the counter from \(counterBefore)")
    }
    // A request at new sizes lays the accepted frame out again; only its effects are checked.
    guard boxWidth == accepted.boxWidth else { return }
    if values.before != values.after {
      flag(
        .unchangedRequestIsAPaintPass,
        "it changed the session's values: \(FrameFuzzCheck.firstDifference(values.before, values.after))"
      )
    }
    if tree != accepted.tree {
      flag(
        .unchangedRequestIsAPaintPass,
        "the snapshot differs from the accepted frame's: \(FrameFuzzCheck.firstDifference(accepted.tree, tree))"
      )
    }
  }

  private func refuse(_ session: NativeSwiftDocumentSession) -> FrameFuzzOutput {
    let valuesBefore = values
    let refusingSeconds = Double(IDs.refusingSeconds) + host.seconds
    let boxWidth = accepted?.boxWidth ?? FrameFuzzCall.frameBoxWidths[0]
    let threw: Bool
    do {
      _ = try session.snapshot(
        timeSeconds: refusingSeconds, wallClock: host.wallClock(),
        measuredComponents: recipe.measured(boxWidth: boxWidth))
      threw = false
    } catch {
      threw = true
    }
    let after = output("refused \(threw)")
    if !threw { flag(.refusedFrameLeavesNoTrace, "the refusing instant was not refused") }
    if !after.effects.isEmpty { flag(.refusedFrameLeavesNoTrace, "it left \(after.effects)") }
    if threw, after.values != valuesBefore {
      flag(
        .refusedFrameLeavesNoTrace,
        "it changed values: \(FrameFuzzCheck.firstDifference(valuesBefore, after.values))")
    }
    return after
  }

  private func paint(_ session: NativeSwiftDocumentSession, boxWidth: Float) -> FrameFuzzOutput {
    let valuesBefore = values
    let painted: String
    do {
      let commands = try session.paintCommands(
        shownComponents: recipe.measured(boxWidth: boxWidth))
      typealias Matrix = CanvasWireOrderMatrix
      painted = "\(commands[Matrix.canvasID] ?? commands[Matrix.canvasContentID] ?? shownCanvas)"
    } catch {
      flag(.requestNeverThrows, "the paint threw \(error)")
      return output("threw \(error)")
    }
    let after = output(painted)
    if !after.effects.isEmpty { flag(.paintPassChangesNothingLater, "it left \(after.effects)") }
    if after.values != valuesBefore {
      flag(
        .paintPassChangesNothingLater,
        "it changed values: \(FrameFuzzCheck.firstDifference(valuesBefore, after.values))")
    }
    guard accepted != nil else { return after }
    if let earlier = paints[boxWidth], earlier != painted {
      flag(
        .paintDrawsOnlyTheAcceptedFrame,
        "a paint of the accepted frame at \(boxWidth) changed: \(FrameFuzzCheck.firstDifference(earlier, painted))"
      )
    }
    paints[boxWidth] = paints[boxWidth] ?? painted
    return after
  }
}
