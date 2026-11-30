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

  /// Dispatches every legacy document-space click area containing the point, in wire order, with
  /// the bounds the last resolution left (`RcPlayerState.executeClickAreasAt`).
  ///
  /// - Parameter timeSeconds: Unused; input acts on the values the last resolution left.
  public func clickAreas(x: Float, y: Float, timeSeconds: TimeInterval) throws -> [NativeSwiftEvent]? {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard x.isFinite, y.isFinite, !document.clickAreas.isEmpty else { return nil }
    var events: [NativeSwiftEvent] = []
    for area in document.clickAreas {
      let left = NativeSwiftFloatExpression.resolve(area.left, values: floats)
      let top = NativeSwiftFloatExpression.resolve(area.top, values: floats)
      let right = NativeSwiftFloatExpression.resolve(area.right, values: floats)
      let bottom = NativeSwiftFloatExpression.resolve(area.bottom, values: floats)
      if x >= left && x < right && y >= top && y < bottom {
        events.append(.actionWithMetadata(id: area.id, metadata: texts[area.metadataID] ?? ""))
      }
    }
    return events.isEmpty ? nil : events
  }

  /// Runs the component's actions for `kind` against the values the last resolution left, without
  /// resolving again (`RcPlayerState.executeClick`): a value derived from an earlier action's write
  /// reads as the last frame left it.
  ///
  /// - Parameter timeSeconds: Unused; input acts on the values the last resolution left.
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
  /// AndroidX leaves routing to the host: a handler is registered with whatever router the host
  /// installed for its event type, and the core ships none. This is the plain router: every handler
  /// for `type`, in document order. A handler takes the event when its filter equals `metadata`: it
  /// writes `data` into its data ids, slot by slot (a zero id skips a slot), then, unless its
  /// condition evaluates to zero, runs its actions and reports its flags. After a handler writes
  /// its data the steps run again, so the condition and actions read the values derived from it.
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
        invalidateResolution()
        overrideFloat(id, value)
        wroteData = true
      }
      // The values derived from the event's data are worked out before its condition reads them.
      if wroteData { try reapplyResolutionSteps() }
      if let condition = handler.condition {
        let result = try NativeSwiftFloatExpression.evaluate(
          condition, values: floats, opcode: NativeSwiftWireOpcode.eventAction,
          offset: handler.offset)
        guard result != 0 else { continue }
      }
      events += try execute(handler.actions)
      handledFlags.append(handler.flags)
    }
    return NativeSwiftEventDispatch(handledFlags: handledFlags, events: events)
  }

  /// Runs every `RUN_ACTION` body that follows a component, once per frame instant, as the
  /// reference does each time it paints the document. Returns whether any action ran, so the caller
  /// can apply the steps again (`reapplyResolutionSteps`) and draw the derived values this frame.
  func runFrameActions(timeSeconds: TimeInterval) throws -> Bool {
    guard !document.runActions.isEmpty, lastRunActionFrameTime != timeSeconds else { return false }
    lastRunActionFrameTime = timeSeconds
    pendingFrameEffects.removeAll()
    var ran = false
    for runAction in document.runActions where runAction.followsComponent {
      guard !runAction.actions.isEmpty else { continue }
      // A RUN_ACTION holds no host action (the decoder drops them), so nothing reaches the host.
      pendingFrameEffects += try execute(runAction.actions)
      ran = true
    }
    return ran
  }

  /// Runs a gesture's, handler's or frame's actions in order against the live store, as the
  /// reference's `executeActionsUnchecked` does: each write is visible to the actions after it, and
  /// a value write is an override the document's own expression at that id then leaves alone.
  func execute(_ actions: [ParsedAction]) throws -> [NativeSwiftEvent] {
    // A sequence can mutate state before a later expression fails. Invalidate before executing the
    // first action so an error cannot leave a stale static snapshot cached over that mutation.
    invalidateResolution()
    var events: [NativeSwiftEvent] = []
    for action in actions {
      switch action {
      case .integerExpression(let targetID, let expressionID):
        if let expression = document.integerExpressions[expressionID] {
          overrideInteger(targetID, try evaluateInteger(expression))
        } else if let value = integers[expressionID] {
          overrideInteger(targetID, value)
        }
      case .floatExpression(let targetID, let expressionID):
        // The last expression declared at the id, eased by its animation at the last resolution's
        // instant, as Kotlin's `floatExpressions` map and runtime give it.
        guard let expression = document.floatExpressions[expressionID] else { continue }
        overrideFloat(targetID, try evaluatedFloat(expression))
      case .integerValue(let targetID, let value):
        overrideInteger(targetID, value)
      case .floatValue(let targetID, let value):
        let resolved = NativeSwiftFloatExpression.resolve(value, values: floats)
        if resolved.isFinite { overrideFloat(targetID, resolved) }
      case .textValue(let targetID, let textID):
        if let text = currentText(textID) { setText(targetID, text) }
      case .hostAction(let id):
        events.append(.action(id: id))
      case .hostMetadataAction(let id, let textID):
        events.append(.actionWithMetadata(id: id, metadata: currentText(textID) ?? ""))
      case .haptic(let type):
        if type >= 0 { events.append(.haptic(type: type)) }
      case .playSound(let id):
        if let sound = document.sounds[id] {
          switch sound {
          case .data(let data): events.append(.playSound(id: id, data: data))
          case .expression(let parameters):
            if let data = NativeSwiftToneSynthesizer.synthesize(
              parameters: parameters, values: floats)
            {
              events.append(.playSound(id: id, data: data))
            }
          }
        }
      case .named(let action):
        guard let name = texts[action.nameTextID] else { continue }
        let value: NativeSwiftActionValue
        switch action.valueType {
        case NativeSwiftHostActionValueType.none: value = .none
        case NativeSwiftHostActionValueType.float: value = .float(floats[action.valueID] ?? 0)
        case NativeSwiftHostActionValueType.integer: value = .integer(integers[action.valueID] ?? 0)
        case NativeSwiftHostActionValueType.string: value = .text(currentText(action.valueID) ?? "")
        default: continue
        }
        events.append(.namedAction(name: name, value: value))
      }
    }
    return events
  }

  /// Text `id` as it stands now, for an action that sends or stores it
  /// (`RcPlayerState.currentText`).
  ///
  /// An unwritten text with a producer is recomputed, inputs first, because its inputs may have
  /// moved since the last frame; any other text is sent as it stands. O(the texts `id` depends on).
  private func currentText(_ id: Int) -> String? {
    guard textOverrides[id] == nil, document.textProducers[id] != nil else { return texts[id] }
    var order: [ParsedTextOperation] = []
    var visited: Set<Int> = []
    var stack: [(id: Int, expanded: Bool)] = [(id, false)]
    while let (next, expanded) = stack.popLast() {
      guard textOverrides[next] == nil, let producer = document.textProducers[next] else {
        continue
      }
      if expanded {
        order.append(producer)
        continue
      }
      guard visited.insert(next).inserted else { continue }
      stack.append((next, true))
      for input in producer.textInputs(idLists: document.idLists) where !visited.contains(input) {
        stack.append((input, false))
      }
    }
    for producer in order { applyTextOperation(producer) }
    return texts[id]
  }
}
