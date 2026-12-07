import Foundation

// Taps, gestures, events and the document actions they run.
extension NativeSwiftDocumentSession {
  /// A tap on `componentID`; see `gesture`.
  public func click(componentID: Int, timeSeconds: TimeInterval) throws -> [NativeSwiftEvent]? {
    stateLock.lock()
    defer { stateLock.unlock() }
    return try gesture(.tap, componentID: componentID, sample: nil, timeSeconds: timeSeconds)
  }

  @_spi(RemoteComposeController)
  public var hasTextInputs: Bool { document.hasTextInputs }

  @_spi(RemoteComposeController)
  public func textInputValue(componentID: Int) -> String? {
    stateLock.lock()
    defer { stateLock.unlock() }
    return document.nodes[componentID]?.textInputID.flatMap { texts[$0] }
  }

  /// The text and first CoreText bound to it, if present, for a native editor to present.
  @_spi(RemoteComposeController)
  public func textInput(componentID: Int) -> (value: String, labelComponentID: Int?)? {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard let node = document.nodes[componentID], let textID = node.textInputID,
      let currentText = texts[textID]
    else { return nil }
    // The wire reader caps both node count and depth. Traverse only on activation in wire order.
    var pending = Array(node.children.reversed())
    while let child = pending.popLast() {
      if child.componentKind == NativeSwiftNodeSnapshot.coreTextComponentKind,
        child.text?.textID == textID
      {
        return (currentText, child.componentID)
      }
      // A nested input owns the CoreText it wraps, even if the two layouts share a DATA_TEXT.
      if child.textInputID == nil { pending.append(contentsOf: child.children.reversed()) }
    }
    return (currentText, nil)
  }

  /// Child indices for direct text consumers in a static, presentation-only document.
  /// A renderer can cache these paths for this edit session and check its own geometry before
  /// installing only the new labels. The caller still resolves and admits the complete candidate.
  @_spi(RemoteComposeController)
  public func fixedTextPlacementPaths(componentID: Int) -> [[Int]]? {
    guard let textID = document.nodes[componentID]?.textInputID,
      !document.needsContinuousFrames, !document.needsWallClockRefresh,
      document.operationCensus.allSatisfy(Self.isStaticTextPlacementOperation)
    else { return nil }

    var path: [Int] = []
    var placements: [[Int]] = []
    // A sparse update is useful while its indexed visits cost fewer steps than a full tree walk.
    // This also keeps storage linear in the node count when many labels share the edited text.
    var remainingVisits = document.nodes.count
    func collect(_ node: ParsedNode) -> Bool {
      if let text = node.text {
        // These text IDs change label style and host font registration, not just the visible value.
        guard text.familyID != textID, !text.fontSettingTagIDs.contains(textID) else {
          return false
        }
        if text.textID == textID {
          guard node.commands.isEmpty, node.children.isEmpty, text.autosize == nil,
            path.count < remainingVisits
          else { return false }
          remainingVisits -= path.count
          placements.append(path)
        }
      }
      for (index, child) in node.children.enumerated() {
        path.append(index)
        if !collect(child) { return false }
        path.removeLast()
      }
      return true
    }
    return collect(document.root) && !placements.isEmpty ? placements : nil
  }

  private static func isStaticTextPlacementOperation(_ opcode: Int) -> Bool {
    typealias Op = NativeSwiftWireOpcode
    // This list describes a tree with stable child indices and no consumers of DATA_TEXT outside
    // CoreText/TextLayout. Unknown/new operations use ordinary resolution and reconciliation.
    return switch opcode {
    case Op.header, Op.dataText, Op.colorConstant, Op.layoutRoot, Op.layoutContent,
      Op.layoutBox, Op.layoutRow, Op.layoutColumn, Op.layoutTextInput, Op.coreText, Op.layoutText,
      Op.modifierWidth, Op.modifierHeight, Op.modifierWidthIn, Op.modifierHeightIn,
      Op.modifierPadding, Op.modifierBackground, Op.modifierBorder, Op.modifierClipRect,
      Op.modifierRoundedClipRect, Op.containerEnd:
      true
    default:
      false
    }
  }

  /// Why a plain single-line text input cannot hold `text`, or `nil` when it can.
  @_spi(RemoteComposeController)
  public static func textInputRefusal(_ text: String) -> String? {
    if text.utf8.count > NativeSwiftDocumentDecoder.maximumStringBytes {
      return "Text input exceeds \(NativeSwiftDocumentDecoder.maximumStringBytes) UTF-8 bytes"
    }
    if text.contains(where: \.isNewline) {
      return "\(NativeSwiftNodeSnapshot.textInputComponentKind) requires single-line text"
    }
    return nil
  }

  /// Updates a text input's DATA_TEXT. The next resolution publishes its dependent values.
  ///
  /// - Throws: `NativeSwiftCoreError` when `componentID` is not a text input or the input cannot
  ///   hold `editedText`; the DATA_TEXT keeps its value.
  @_spi(RemoteComposeController)
  public func editTextInput(_ editedText: String, componentID: Int) throws {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard let textID = document.nodes[componentID]?.textInputID, let previous = texts[textID]
    else {
      throw NativeSwiftCoreError.malformed(
        offset: 0, reason: "Component \(componentID) is not an editable text input")
    }
    if let refusal = Self.textInputRefusal(editedText) {
      throw NativeSwiftCoreError.malformed(offset: 0, reason: refusal)
    }

    if !editedText.utf8.elementsEqual(previous.utf8) {
      setText(textID, editedText)
      hostTextIDs.remove(textID)
      invalidateResolution()
    }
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
  private func currentText(_ id: Int) -> String? {
    for operation in textOperationsInDependencyOrder(computing: id) {
      applyTextOperation(operation)
    }
    return texts[id]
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
