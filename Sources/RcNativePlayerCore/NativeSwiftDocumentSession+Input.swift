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
        invalidateResolution()
        overrideFloat(id, value)
        wroteData = true
      }
      // Re-derive dependent values so the condition reads them.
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

  /// Runs each `RUN_ACTION` body that follows a component, once per frame time. Returns whether
  /// any ran, so the caller can `reapplyResolutionSteps`.
  func runFrameActions(timeSeconds: TimeInterval) throws -> Bool {
    guard !document.runActions.isEmpty, lastRunActionFrameTime != timeSeconds else { return false }
    lastRunActionFrameTime = timeSeconds
    pendingFrameEffects.removeAll()
    var anyActionRan = false
    for runAction in document.runActions where runAction.followsComponent {
      guard !runAction.actions.isEmpty else { continue }
      // A RUN_ACTION holds no host action (the decoder drops them), so nothing reaches the host.
      pendingFrameEffects += try execute(runAction.actions)
      anyActionRan = true
    }
    return anyActionRan
  }

  /// Runs actions in order, each seeing earlier writes; a value write overrides the document's
  /// expression at that id (`executeActionsUnchecked`).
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
        // The id's last declared expression, animated at the last resolution's time
        // (Kotlin's `floatExpressions`).
        guard let expression = document.floatExpressions[expressionID] else { continue }
        overrideFloat(targetID, try evaluatedFloat(expression))
      case .integerValue(let targetID, let value):
        overrideInteger(targetID, value)
      case .floatValue(let targetID, let value):
        let resolved = NativeSwiftFloatExpression.resolve(value, values: floats)
        if resolved.isFinite { overrideFloat(targetID, resolved) }
      case .textValue(let targetID, let textID):
        if let text = currentText(textID) {
          setText(targetID, text)
          // A document write: the id is no longer the host's, even when it copies a host string.
          hostTextIDs.remove(targetID)
        }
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
            if let toneAudio = NativeSwiftToneSynthesizer.synthesize(
              parameters: parameters, values: floats)
            {
              events.append(.playSound(id: id, data: toneAudio))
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

  /// Text `id` now (`RcPlayerState.currentText`): one with a frame-wide producer (`textProducers`)
  /// and no written override is recomputed first, as earlier actions may have changed its inputs.
  /// The numbers it reads are computed again aside, never written back.
  private func currentText(_ id: Int) -> String? {
    var computedFloats: [Int: Float] = [:]
    var computedIntegers: [Int: Int] = [:]
    var visitedNumbers: Set<Int> = []
    for operation in textOperationsInDependencyOrder(computing: id) {
      let numberIDs = operation.numberInputs
      for numberID in numbersInDependencyOrder(computing: numberIDs, visited: &visitedNumbers) {
        computeNumber(numberID, floats: &computedFloats, integers: &computedIntegers)
      }
      applyTextOperation(
        operation, floats: currentValues(numberIDs, computed: computedFloats, stored: floats),
        integers: currentValues(numberIDs, computed: computedIntegers, stored: integers))
    }
    return texts[id]
  }

  /// The replayable expressions (`replayableNumbers`) among `ids` and their inputs, inputs first,
  /// skipping overridden ids and those in `visited`.
  private func numbersInDependencyOrder(computing ids: [Int], visited: inout Set<Int>) -> [Int] {
    func inputs(of id: Int) -> [Int]? {
      guard document.replayableNumbers.contains(id), !overriddenIntegers.contains(id),
        !overriddenFloats.contains(id)
      else { return nil }
      return document.integerExpressions[id]?.inputIDs ?? document.floatExpressions[id]?.inputIDs
    }
    var order: [Int] = []
    var pending: [(numberID: Int, inputsQueued: Bool)] = ids.reversed().map { ($0, false) }
    while let (pendingID, inputsQueued) = pending.popLast() {
      guard let reads = inputs(of: pendingID) else { continue }
      if inputsQueued {
        order.append(pendingID)
      } else if visited.insert(pendingID).inserted {
        pending.append((pendingID, true))
        pending += reads.filter { !visited.contains($0) }.map { ($0, false) }
      }
    }
    return order
  }

  /// Computes the expression at `id` from the values computed so far, else stored, into them. One
  /// that fails keeps its last value, as in a frame that waits on it.
  private func computeNumber(
    _ id: Int, floats computedFloats: inout [Int: Float],
    integers computedIntegers: inout [Int: Int]
  ) {
    if let expression = document.integerExpressions[id] {
      let integerValues = computedIntegers
      guard
        let integerResult = try? NativeSwiftIntegerExpression.evaluate(
          mask: expression.mask, tokens: expression.tokens, offset: expression.offset,
          variable: { integerValues[$0] ?? integerVariable($0) })
      else { return }
      computedIntegers[id] = integerResult
      computedFloats[id] = Float(integerResult)
    } else if let expression = document.floatExpressions[id] {
      let values = currentValues(expression.inputIDs, computed: computedFloats, stored: floats)
      guard
        let floatResult = try? NativeSwiftFloatExpression.evaluate(
          expression.words, values: values, opcode: expression.opcode, offset: expression.offset)
      else { return }
      computedFloats[id] = floatResult
      computedIntegers[id] = nativeSwiftIntegerView(floatResult)
    }
  }

  /// The values at `ids`: computed for this action where there is one, else as stored.
  private func currentValues<Value>(
    _ ids: [Int], computed: [Int: Value], stored: [Int: Value]
  ) -> [Int: Value] {
    ids.reduce(into: [:]) { values, valueID in
      values[valueID] = computed[valueID] ?? stored[valueID]
    }
  }

  /// The text operation that computes `textID`, preceded by the ones computing each text it reads,
  /// so each runs after its inputs. A written text has none: the write replaces the computation.
  /// An iterative post-order walk, O(the texts `textID` depends on).
  private func textOperationsInDependencyOrder(computing textID: Int) -> [ParsedTextOperation] {
    func producer(of id: Int) -> ParsedTextOperation? {
      textOverrides[id] == nil ? document.textProducers[id] : nil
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
