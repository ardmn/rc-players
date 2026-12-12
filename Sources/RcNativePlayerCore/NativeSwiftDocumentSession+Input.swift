import Foundation

// Taps, gestures, events and the document actions they run.
extension NativeSwiftDocumentSession {
  /// A tap on `componentID`; see `gesture`.
  public func click(componentID: Int, timeSeconds: TimeInterval) throws -> [NativeSwiftEvent]? {
    stateLock.lock()
    defer { stateLock.unlock() }
    return try gesture(.tap, componentID: componentID, sample: nil, timeSeconds: timeSeconds)
  }

  /// Effects emitted while resolving the latest frame. Draining prevents layout refinements from
  /// replaying a sound or haptic that belongs to the frame already presented.
  public func takeFrameEffects() -> [NativeSwiftEvent] {
    stateLock.lock()
    defer { stateLock.unlock() }
    let events = pendingFrameEffects
    pendingFrameEffects.removeAll()
    return events
  }

  /// Fires every legacy click area containing the point, in wire order
  /// (`RcPlayerState.executeClickAreasAt`).
  ///
  /// - Parameter timeSeconds: Unused; input acts on the last resolved values.
  public func clickAreas(x: Float, y: Float, timeSeconds: TimeInterval) throws
    -> [NativeSwiftEvent]?
  {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard x.isFinite, y.isFinite, !document.clickAreas.isEmpty else { return nil }
    var events: [NativeSwiftEvent] = []
    for area in document.clickAreas {
      let left = NativeSwiftFloatExpression.resolve(area.left, values: liveState.walk.tables.floats)
      let top = NativeSwiftFloatExpression.resolve(area.top, values: liveState.walk.tables.floats)
      let right = NativeSwiftFloatExpression.resolve(
        area.right, values: liveState.walk.tables.floats)
      let bottom = NativeSwiftFloatExpression.resolve(
        area.bottom, values: liveState.walk.tables.floats)
      if x >= left && x < right && y >= top && y < bottom {
        events.append(
          .actionWithMetadata(
            id: area.id, metadata: liveState.walk.tables.texts[area.metadataID] ?? "")
        )
      }
    }
    return events.isEmpty ? nil : events
  }

  /// Runs the component's actions for `kind` on the last resolved values, without resolving again
  /// (`RcPlayerState.executeClick`).
  ///
  /// - Parameter timeSeconds: Unused; input acts on the last resolved values.
  public func gesture(
    _ kind: NativeSwiftGestureKind, componentID: Int,
    sample: NativeSwiftPointerSample? = nil, timeSeconds: TimeInterval
  ) throws -> [NativeSwiftEvent]? {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard let node = document.nodes[componentID], node.isClickable,
      node.accessibility?.isEnabled != false, let actions = node.actions[kind]
    else { return nil }
    return try execute(actions)
  }

  /// Delivers a host event to the document's `EVENT_ACTION` handlers.
  ///
  /// AndroidX leaves routing to the host; this is the plain router: every handler for `type`, in
  /// document order. A handler takes the event when its filter equals `metadata`: it
  /// writes `data` into its data ids, slot by slot (a zero id skips a slot), then, unless its
  /// condition evaluates to zero, runs its actions and reports its flags.
  public func dispatchEvent(
    type: Int, metadata: Int, data: [Float] = [], timeSeconds: TimeInterval
  ) throws -> NativeSwiftEventDispatch {
    stateLock.lock()
    defer { stateLock.unlock() }
    var handledFlags: [Int] = []
    var events: [NativeSwiftEvent] = []
    for handler in document.eventHandlers where handler.type == type && handler.filter == metadata {
      var wroteData = false
      for (id, value) in zip(handler.dataIDs, data) where id != 0 && value.isFinite {
        writeAsHost(.actionFloat(value, at: id))
        wroteData = true
      }
      // Re-derive dependent values so the condition reads them.
      if wroteData {
        try changingOutsideAFrame {
          try reapplyResolutionSteps()
          return .acceptedFrame
        }
      }
      if let condition = handler.condition {
        let result = try NativeSwiftFloatExpression.evaluate(
          condition, values: liveState.walk.tables.floats,
          opcode: NativeSwiftWireOpcode.eventAction,
          offset: handler.offset)
        guard result != 0 else { continue }
      }
      events += try execute(handler.actions)
      handledFlags.append(handler.flags)
    }
    return NativeSwiftEventDispatch(handledFlags: handledFlags, events: events)
  }

  /// Runs actions in order, each seeing earlier writes; a value write overrides the document's
  /// expression at that id (`executeActionsUnchecked`). What the run recomputes besides its
  /// writes (a text it reads, an animation it eases) makes the accepted frame stale.
  func execute(_ actions: [ParsedAction]) throws -> [NativeSwiftEvent] {
    var effects: [FrameEffect] = []
    try changingOutsideAFrame {
      effects = try run(actions, in: .hostCall)
      return .acceptedFrame
    }
    return synthesized(effects)
  }

  /// `effects` as events, each tone synthesised now; a tone too long for a payload is dropped.
  func synthesized(_ effects: [FrameEffect]) -> [NativeSwiftEvent] {
    effects.compactMap { effect in
      switch effect {
      case .event(let event): return event
      case .tone(let soundID, let tone):
        guard let toneAudio = NativeSwiftToneSynthesizer.synthesize(tone) else { return nil }

        return .playSound(id: soundID, data: toneAudio)
      }
    }
  }

  /// Runs `actions` as `mode` says (where each value is stored, whether effects are built, whether
  /// animations ease). A tone is returned unsynthesised, for its frame to synthesise once accepted.
  func run(_ actions: [ParsedAction], in mode: CallMode) throws -> [FrameEffect] {
    func store(_ write: ValueWrite) {
      if mode.writesAsHost { writeAsHost(write) } else { apply(write, to: &liveState) }
    }
    var effects: [FrameEffect] = []
    for action in actions where mode.producesEffects || !action.isEffect {
      switch action {
      case .integerExpression(let targetID, let expressionID):
        if let expression = document.integerExpressions[expressionID] {
          let integer = try evaluateInteger(expression)
          store(.actionInteger(integer, at: targetID))
        } else if let integer = liveState.walk.tables.integers[expressionID] {
          store(.actionInteger(integer, at: targetID))
        }
      case .floatExpression(let targetID, let expressionID):
        // The id's last declared expression, animated at the last resolution's time
        // (Kotlin's `floatExpressions`).
        guard let expression = document.floatExpressions[expressionID] else { continue }
        let float = try evaluatedFloat(
          expression, resolveAnimatedValues: mode.resolvesAnimatedValues)
        // Not finite: the target keeps its value, as a step does, and the run goes on.
        guard float.isFinite else { continue }
        store(.actionFloat(float, at: targetID))
      case .integerValue(let targetID, let value):
        store(.actionInteger(value, at: targetID))
      case .floatValue(let targetID, let value):
        let resolved = NativeSwiftFloatExpression.resolve(
          value, values: liveState.walk.tables.floats)
        if resolved.isFinite { store(.actionFloat(resolved, at: targetID)) }
      case .textValue(let targetID, let textID):
        if let text = currentText(textID) {
          store(.actionText(text, at: targetID))
        }
      case .hostAction(let id):
        effects.append(.event(.action(id: id)))
      case .hostMetadataAction(let id, let textID):
        effects.append(
          .event(.actionWithMetadata(id: id, metadata: currentText(textID) ?? "")))
      case .haptic(let type):
        if type >= 0 { effects.append(.event(.haptic(type: type))) }
      case .playSound(let id):
        if let sound = document.sounds[id] {
          switch sound {
          case .data(let soundData): effects.append(.event(.playSound(id: id, data: soundData)))
          case .expression(let parameters):
            if let tone = NativeSwiftToneSynthesizer.tone(
              parameters: parameters, values: liveState.walk.tables.floats)
            {
              effects.append(.tone(soundID: id, tone))
            }
          }
        }
      case .named(let action):
        guard let name = liveState.walk.tables.texts[action.nameTextID] else { continue }
        let value: NativeSwiftActionValue
        switch action.valueType {
        case NativeSwiftHostActionValueType.none: value = .none
        case NativeSwiftHostActionValueType.float:
          value = .float(liveState.walk.tables.floats[action.valueID] ?? 0)
        case NativeSwiftHostActionValueType.integer:
          value = .integer(liveState.walk.tables.integers[action.valueID] ?? 0)
        case NativeSwiftHostActionValueType.string: value = .text(currentText(action.valueID) ?? "")
        default: continue
        }
        effects.append(.event(.namedAction(name: name, value: value)))
      }
    }
    return effects
  }

  /// Text `id` now (`RcPlayerState.currentText`): one with a frame-wide producer (`textProducers`)
  /// and no written override is recomputed first, as earlier actions may have changed its inputs.
  private func currentText(_ id: Int) -> String? {
    for operation in textOperationsInDependencyOrder(computing: id) {
      applyTextOperation(operation)
    }
    return liveState.walk.tables.texts[id]
  }

  /// The text operation that computes `textID`, preceded by the ones computing each text it reads,
  /// so each runs after its inputs. A written text has none: the write replaces the computation.
  /// An iterative post-order walk, O(the texts `textID` depends on).
  private func textOperationsInDependencyOrder(computing textID: Int) -> [ParsedTextOperation] {
    func producer(of id: Int) -> ParsedTextOperation? {
      liveState.walk.textOverrides[id] == nil ? document.textProducers[id] : nil
    }
    var order: [ParsedTextOperation] = []
    var visited: Set<Int> = []
    var pending: [(textID: Int, inputsQueued: Bool)] = [(textID, false)]
    while let (pendingID, inputsQueued) = pending.popLast() {
      guard let operation = producer(of: pendingID) else { continue }
      if inputsQueued {
        order.append(operation)
      } else if visited.insert(pendingID).inserted {
        pending.append((pendingID, true))
        let inputs = operation.textInputs(idLists: document.idLists)
        pending += inputs.filter { !visited.contains($0) }.map { ($0, false) }
      }
    }
    return order
  }
}
