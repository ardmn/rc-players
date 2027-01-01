import Foundation
#if canImport(RcNumerics)
  import RcNumerics
#endif

// Resolving the component tree into a snapshot, and estimating component sizes.
extension NativeSwiftDocumentSession {
  func canReuseStaticSnapshot(
    timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?
  ) -> Bool {
    (!document.needsWallClockRefresh || wallClock == nil)
      && (wallClock == nil || document.timeAttributes.isEmpty)
      && !document.needsContinuousFrames
      && !document.hasMarquee
      && document.impulses.isEmpty
      && document.particleOperations.isEmpty
      && document.runActions.isEmpty
      && document.frameEffects.isEmpty
      && !visibilityTracker.hasDrawnTransition
      && !visibilityTracker.endsReportedTransition(by: timeSeconds)
      && !floatAnimationRuntimes.contains {
        !overriddenFloats.contains($0.key) && $0.value.isAnimating(at: Float(timeSeconds))
      }
  }

  /// A component and its subtree, with the frame's values.
  ///
  /// This is the recursive step, one call per tree level, so its own stack frame stays small: the
  /// node's values are resolved in `resolvedPrelude` before its children, as the snapshot's fields
  /// are evaluated, and the snapshot is built in `resolvedSnapshot` after them. Neither is on the
  /// stack while the children resolve. Built in one function, the debug-build frame of that
  /// function (over 16 KB) times the tree depth overflowed a 512 KB secondary thread — the stack
  /// size of Swift's cooperative pool and Swift Testing's workers on Darwin.
  func resolve(
    _ node: ParsedNode, values: [Int: Float], colors resolvedColors: [Int: UInt32],
    timeSeconds: TimeInterval, visibilityOverride: Int? = nil, stateBranchActive: Int? = nil
  ) throws -> NativeSwiftNodeSnapshot {
    let prelude = try resolvedPrelude(
      node, values: values, colors: resolvedColors, timeSeconds: timeSeconds,
      visibilityOverride: visibilityOverride)
    let children = try resolvedChildren(
      of: node, values: values, colors: resolvedColors, timeSeconds: timeSeconds,
      stateBranchActive: stateBranchActive)
    return try resolvedSnapshot(
      node, prelude: prelude, children: children, values: values, colors: resolvedColors)
  }

  /// What `resolve` evaluates for a component before its children, in that order: its text,
  /// custom properties, visibility (with its transition, which may load function arguments) and
  /// sizes.
  private struct ResolvedPrelude {
    let text: NativeSwiftTextSnapshot?
    let custom: NativeSwiftCustomSnapshot?
    let visibility: Int
    let visibilityTransition: NativeSwiftVisibilityTransitionSnapshot?
    let presentedVisibility: Int?
    let maximumWidth: Float
    let maximumHeight: Float
    let cornerRadius: Float
    let resolvedWidth: (type: Int, value: Float)
    let resolvedHeight: (type: Int, value: Float)
  }

  @inline(never)
  private func resolvedPrelude(
    _ node: ParsedNode, values: [Int: Float], colors resolvedColors: [Int: UInt32],
    timeSeconds: TimeInterval, visibilityOverride: Int?
  ) throws -> ResolvedPrelude {
    let text: NativeSwiftTextSnapshot?
    if let source = node.text {
      // A size Android's paint ignores draws at its default size, in pixels; a zero size is
      // still refused, as before.
      let resolvedSize = NativeSwiftFloatExpression.resolve(source.sizeWord, values: values)
      let takesSize = NativeSwiftTextSnapshot.paintTakesTextSize(resolvedSize)
      guard !takesSize || resolvedSize > 0 else {
        throw NativeSwiftCoreError.malformed(
          offset: 0, reason: "\(NativeSwiftWireField.textSize) resolved to 0, which is not positive"
        )
      }
      let size = takesSize ? resolvedSize : NativeSwiftTextSnapshot.androidDefaultSize
      // A weight variable with no value yet keeps the normal weight.
      let resolvedWeight =
        NativeSwiftFloatExpression.referenceID(source.weightWord).map {
          values[$0] ?? NativeSwiftTextSnapshot.normalWeight
        } ?? Float(bitPattern: source.weightWord)
      let weight = NativeSwiftTextSnapshot.fontWeight(resolvedWeight)
      text = NativeSwiftTextSnapshot(
        value: texts[source.textID] ?? "",
        colorARGB: source.colorID.flatMap { resolvedColors[$0] } ?? source.colorARGB,
        size: size,
        style: source.style,
        weight: weight,
        familyID: source.familyID,
        familyName: texts[source.familyID],
        alignment: source.alignment,
        overflow: source.overflow,
        maximumLines: source.maximumLines,
        autosize: try source.autosize.map { range in
          // An unset bound is -1 on the wire (or absent). The Compose player's defaults: 400 for
          // the maximum, 4 for the minimum, and the minimum never above the maximum.
          var minimum: Float = -1
          if let word = range.minimumWord {
            minimum = try resolvedFloat(word, "autosize minimum", values: values)
          }
          var maximum: Float = -1
          if let word = range.maximumWord {
            maximum = try resolvedFloat(word, "autosize maximum", values: values)
          }
          let resolvedMaximum = maximum > 0 ? maximum : 400
          return NativeSwiftTextAutosize(
            minimumFontSize: min(minimum > 0 ? minimum : 4, resolvedMaximum),
            maximumFontSize: resolvedMaximum)
        },
        fontSettings: fontSettings(source, values: values),
        sizeIsDensityTyped: takesSize
          && NativeSwiftTextSnapshot.isDensityTypedFontSize(
            source.sizeWord, densityBehavior: document.densityBehavior)
      )
    } else {
      text = nil
    }

    let custom: NativeSwiftCustomSnapshot?
    if let source = node.custom {
      guard let config = texts[source.configID] else {
        throw NativeSwiftCoreError.malformed(
          offset: source.offset,
          reason: "Custom component \(node.componentID) has no config text")
      }
      let properties = source.properties.map { property in
        let floatValue =
          property.dataType == NativeSwiftCustomPropertyType.floatProperty
          ? NativeSwiftFloatExpression.resolve(
            UInt32(bitPattern: Int32(property.valueBits)), values: values)
          : 0
        let integerValue: Int
        let textValue: String?
        switch property.dataType {
        case NativeSwiftCustomPropertyType.stringProperty:
          integerValue = property.valueBits
          textValue = texts[property.valueBits]
        case NativeSwiftCustomPropertyType.colorIDProperty:
          integerValue = Int(Int32(bitPattern: resolvedColors[property.valueBits] ?? 0))
          textValue = nil
        default:
          integerValue = property.valueBits
          textValue = nil
        }
        return NativeSwiftCustomPropertySnapshot(
          id: property.type, dataType: property.dataType, floatValue: floatValue,
          integerValue: integerValue, textValue: textValue)
      }
      custom = NativeSwiftCustomSnapshot(config: config, properties: properties)
    } else {
      custom = nil
    }

    // A state layout's branches take their visibility from the layout, not a transition.
    var visibility =
      visibilityOverride ?? node.visibilityID.map { resolvedVisibility(of: $0) }
      ?? NativeSwiftVisibility.visible
    var visibilityTransition: NativeSwiftVisibilityTransitionSnapshot?
    var presentedVisibility: Int?
    if visibilityOverride == nil, node.visibilityID != nil,
      let (timeline, state) = visibilityTracker.observe(
        id: node.componentID, visibility: visibility, spec: node.animationSpec,
        specID: node.animationSpecID, timeSeconds: timeSeconds,
        willReplace: { writeUndo.replaced(track: node.componentID, $0) })
    {
      presentedVisibility = timeline.presentedVisibility(
        state,
        compositional: measureVersion >= NativeSwiftMeasureVersion.compositional)
      if timeline.isCustom {
        visibility = state.layoutVisibility
        let functionID =
          timeline.isEntering ? timeline.spec.enterFunctionID : timeline.spec.exitFunctionID
        let function = document.functions[functionID]
        if state.phase == .playing, let function {
          loadVisibilityFunctionArguments(
            function, progress: state.progress, componentID: node.componentID)
        }
        visibilityTransition = NativeSwiftVisibilityTransitionSnapshot(
          from: timeline.from, to: timeline.to, phase: state.phase, progress: state.progress,
          functionID: functionID,
          function: function.map {
            NativeSwiftVisibilityFunction(
              function: $0, values: values, integers: integers, colors: resolvedColors,
              texts: texts, matrices: document.matrixExpressions, progress: state.progress,
              componentID: node.componentID)
          })
      }
    }

    let maximumWidth = try resolvedFloat(
      node.maximumWidthWord, NativeSwiftWireField.maximumWidth, values: values)
    let maximumHeight = try resolvedFloat(
      node.maximumHeightWord, NativeSwiftWireField.maximumHeight, values: values)
    let cornerRadii = try node.cornerRadiusWords.map {
      try resolvedFloat($0, NativeSwiftWireField.cornerRadius, values: values)
    }
    let cornerRadius = cornerRadii.max() ?? 0

    let resolvedWidth = try resolvedDimension(
      node.widthWord, type: stateLayoutDimension(node, isWidth: true), NativeSwiftWireField.width,
      values: values)
    let resolvedHeight = try resolvedDimension(
      node.heightWord, type: stateLayoutDimension(node, isWidth: false),
      NativeSwiftWireField.height,
      values: values)

    return ResolvedPrelude(
      text: text, custom: custom, visibility: visibility,
      visibilityTransition: visibilityTransition, presentedVisibility: presentedVisibility,
      maximumWidth: maximumWidth, maximumHeight: maximumHeight, cornerRadius: cornerRadius,
      resolvedWidth: resolvedWidth, resolvedHeight: resolvedHeight)
  }

  /// A component's snapshot from its prelude and resolved children: everything `resolve`
  /// evaluates after the children, in the snapshot's field order.
  @inline(never)
  private func resolvedSnapshot(
    _ node: ParsedNode, prelude: ResolvedPrelude, children: [NativeSwiftNodeSnapshot],
    values: [Int: Float], colors resolvedColors: [Int: UInt32]
  ) throws -> NativeSwiftNodeSnapshot {
    let text = prelude.text
    let custom = prelude.custom
    let visibility = prelude.visibility
    let visibilityTransition = prelude.visibilityTransition
    let presentedVisibility = prelude.presentedVisibility
    let maximumWidth = prelude.maximumWidth
    let maximumHeight = prelude.maximumHeight
    let cornerRadius = prelude.cornerRadius
    let resolvedWidth = prelude.resolvedWidth
    let resolvedHeight = prelude.resolvedHeight

    var snapshot = NativeSwiftNodeSnapshot(
      kind: node.kind,
      isCanvasContent: node.isCanvasContent,
      isClickable: node.isClickable,
      componentKind: node.componentKind,
      componentID: node.componentID,
      children: children,
      commands: try node.commands.compactMap { command -> NativeSwiftDrawCommandSnapshot? in
        guard impulseAllows(command.impulseGate) else { return nil }
        return try command.resolve(
          values: values, integers: integers, colors: resolvedColors, texts: texts,
          matrices: document.matrixExpressions)
      },
      supportedGestures: node.actions.keys.sorted { $0.rawValue < $1.rawValue },
      accessibility: node.accessibility.map {
        NativeSwiftAccessibilitySnapshot(
          contentDescriptionID: $0.contentDescriptionID, role: $0.role, textID: $0.textID,
          stateDescriptionID: $0.stateDescriptionID, mode: $0.mode,
          contentDescription: texts[$0.contentDescriptionID], text: texts[$0.textID],
          stateDescription: texts[$0.stateDescriptionID], isEnabled: $0.isEnabled,
          isClickable: $0.isClickable)
      },
      // A state layout takes the active child's size whatever the document asks for, matching the
      // reference: a fill modifier on the container itself is dropped rather than honoured, which
      // is what makes the container's own background and border cover the branch and not the
      // parent.
      widthType: resolvedWidth.type,
      heightType: resolvedHeight.type,
      widthValue: resolvedWidth.value,
      heightValue: resolvedHeight.value,
      // A state layout takes the active child's size, so its own padding is dropped with its fill:
      // the reference reports an 80x80 container for an 80x80 child behind a 20pt padding modifier,
      // not 120x120, and the child sits at the container's origin. Keeping the padding made the
      // container's background and border cover 40 points more than the branch.
      padding: node.stateIndexID != nil
        ? NativeSwiftInsets()
        : NativeSwiftInsets(
          left: try resolvedFloat(
            node.paddingWords.left, NativeSwiftWireField.paddingLeft, values: values),
          top: try resolvedFloat(
            node.paddingWords.top, NativeSwiftWireField.paddingTop, values: values),
          right: try resolvedFloat(
            node.paddingWords.right, NativeSwiftWireField.paddingRight, values: values),
          bottom: try resolvedFloat(
            node.paddingWords.bottom, NativeSwiftWireField.paddingBottom, values: values)),
      minimumWidth: try resolvedFloat(
        node.minimumWidthWord, NativeSwiftWireField.minimumWidth, values: values),
      maximumWidth: maximumWidth > 1_000_000 ? -1 : maximumWidth,
      minimumHeight: try resolvedFloat(
        node.minimumHeightWord, NativeSwiftWireField.minimumHeight, values: values),
      maximumHeight: maximumHeight > 1_000_000 ? -1 : maximumHeight,
      cornerRadius: cornerRadius,
      clipsToBounds: node.clipsToBounds,
      graphicsLayer: node.graphicsLayer.isEmpty
        ? nil
        : NativeSwiftGraphicsLayerSnapshot(
          // AndroidX's `GraphicsLayerModifierOperation` ids (#423): 5/6 are the transform origin,
          // 7/8 the translation, 11 the alpha, and 13 the compositing strategy. An absent origin
          // is the declared 0, the top-left, as AndroidX's embedded player and
          // `RcGraphicsLayerValues` in `rc-player-runtime` read it.
          scaleX: node.graphicsLayer[NativeSwiftGraphicsLayerAttribute.scaleX] ?? 1,
          scaleY: node.graphicsLayer[NativeSwiftGraphicsLayerAttribute.scaleY] ?? 1,
          translationX: node.graphicsLayer[NativeSwiftGraphicsLayerAttribute.translationX] ?? 0,
          translationY: node.graphicsLayer[NativeSwiftGraphicsLayerAttribute.translationY] ?? 0,
          rotationZ: node.graphicsLayer[NativeSwiftGraphicsLayerAttribute.rotationZ] ?? 0,
          alpha: node.graphicsLayer[NativeSwiftGraphicsLayerAttribute.alpha] ?? 1,
          transformOriginX: node.graphicsLayer[NativeSwiftGraphicsLayerAttribute.transformOriginX]
            ?? 0,
          transformOriginY: node.graphicsLayer[NativeSwiftGraphicsLayerAttribute.transformOriginY]
            ?? 0,
          compositingStrategy: node.graphicsLayer[
            NativeSwiftGraphicsLayerAttribute.compositingStrategy
          ]
          .map { value in
            value.isFinite ? RcFloatConversion.clampedInt(value) : NativeSwiftCompositingStrategy.auto
          } ?? NativeSwiftCompositingStrategy.auto),
      offsetX: node.offsetWords.reduce(0) {
        $0 + NativeSwiftFloatExpression.resolve($1.x, values: values)
      },
      offsetY: node.offsetWords.reduce(0) {
        $0 + NativeSwiftFloatExpression.resolve($1.y, values: values)
      },
      zIndex: node.zIndexWord.map { NativeSwiftFloatExpression.resolve($0, values: values) } ?? 0,
      visibility: visibility,
      backgroundARGB: node.backgroundColorID.flatMap { resolvedColors[$0] } ?? node.backgroundARGB,
      borderARGB: node.borderColorID.flatMap { resolvedColors[$0] } ?? node.borderARGB,
      borderWidth: try resolvedFloat(
        node.borderWidthWord, NativeSwiftWireField.borderWidth, values: values),
      horizontalPositioning: node.horizontalPositioning,
      verticalPositioning: node.verticalPositioning,
      animationID: node.animationID,
      animationSpecID: node.animationSpecID,
      animationSpec: node.animationSpec,
      spacing: try resolvedFloat(node.spacingWord, "spacing", values: values),
      stateIndex: node.stateIndexID.flatMap { indexID in
        // Clamped against the *branches*, not the wrapper: the normal shape wraps every
        // alternative in one content node, and clamping against that would always report 0.
        let branches = stateBranches(of: node)
        return branches.isEmpty
          ? nil : min(max(integerVariable(indexID), 0), branches.count - 1)
      },
      flowMaximumItems: node.flowMaximumItems,
      flowMaximumLines: node.flowMaximumLines,
      isCollapsible: node.isCollapsible,
      collapsiblePriority: try node.collapsiblePriorityWord.map {
        try resolvedFloat($0, NativeSwiftWireField.collapsiblePriority, values: values)
      },
      collapsiblePriorityOrientation: node.collapsiblePriorityOrientation,
      scrollDirection: node.scrollDirection,
      scrollPositionID: node.scrollPositionWord.flatMap {
        NativeSwiftFloatExpression.referenceID($0)
      },
      scrollOffset: node.scrollPositionWord.map {
        NativeSwiftFloatExpression.resolve($0, values: values)
      } ?? 0,
      scrollMaximum: node.scrollMaximumWord.map {
        NativeSwiftFloatExpression.resolve($0, values: values)
      } ?? 0,
      scrollMaxID: node.scrollMaxID,
      scrollNotchMaxID: node.scrollNotchMaxID,
      scrollHasTouchExpression: node.scrollHasTouchExpression,
      // Refused as the Kotlin player's support check refuses it: the delays and spacing finite.
      // Any velocity is taken; one that cannot sweep holds the content still.
      marquee: try node.marqueeVelocityWord.map {
        NativeSwiftMarqueeSnapshot(
          iterations: node.marqueeIterations, animationMode: node.marqueeAnimationMode,
          repeatDelayMillis: try resolvedFloat(
            node.marqueeRepeatDelayWord, NativeSwiftWireField.marqueeRepeatDelay, values: values),
          initialDelayMillis: try resolvedFloat(
            node.marqueeInitialDelayWord, NativeSwiftWireField.marqueeInitialDelay, values: values),
          spacing: try resolvedFloat(
            node.marqueeSpacingWord, NativeSwiftWireField.marqueeSpacing, values: values),
          velocity: NativeSwiftFloatExpression.resolve($0, values: values))
      },
      text: text,
      custom: custom,
      layoutComputes: node.layoutComputes.map { resolvedLayoutCompute($0, values: values) },
      visibilityTransition: visibilityTransition)
    snapshot.measureVersion = measureVersion
    snapshot.onlyHoldsChildren =
      node.onlyHoldsChildren && !document.boundComponentIDs.contains(node.componentID)
    snapshot.presentedVisibility = presentedVisibility ?? visibility
    snapshot.alignBy = node.alignByWord.flatMap { word -> Float? in
      guard node.kind == .text else { return 0 }
      if let id = NativeSwiftFloatExpression.referenceID(word),
        id == NativeSwiftAlignByLine.firstBaseline || id == NativeSwiftAlignByLine.lastBaseline
      {
        return nil
      }
      let value = NativeSwiftFloatExpression.resolve(word, values: values)
      return value.isFinite ? value : 0
    }
    // A state layout takes its active branch's size, as its collapsed fields above drop its own
    // size and padding; its scroll still applies.
    snapshot.layoutModifiers = node.layoutModifiers.filter { modifier in
      guard node.stateIndexID != nil else { return true }
      if case .scroll = modifier { return true }
      return false
    }.map { resolvedLayoutModifier($0, values: values) }
    let press = resolvedPressRegions(
      node.pressSteps, values: values, chainIsAsWritten: node.stateIndexID == nil)
    snapshot.pressRegions = press.regions
    snapshot.roundedClip = node.roundedClip
    if measureVersion < NativeSwiftMeasureVersion.compositional {
      // Its layout can make a box smaller than AndroidX does, by the paddings after the clip.
      if node.roundedClip != .none { snapshot.roundedClip = .misplaced }
    } else if node.roundedClip.insetPosition != nil {
      if let clip = press.clips.first {
        snapshot.insetClipOffset = NativeSwiftPoint(x: clip.offsetX, y: clip.offsetY)
      } else {
        snapshot.roundedClip = .misplaced
      }
    }
    return snapshot
  }

  /// `NativeSwiftPressRegion`s and the box at each clip, from a component's press steps with the
  /// frame's values. A value that is not a finite number moves nothing, as a padding or offset
  /// that does not resolve.
  /// `chainIsAsWritten` is false when the snapshot's `layoutModifiers` drop some of the wire's, so
  /// a position counted on the wire names no element of the chain the host lays out.
  private func resolvedPressRegions(
    _ steps: [ParsedPressStep], values: [Int: Float], chainIsAsWritten: Bool
  ) -> (regions: [NativeSwiftPressRegion], clips: [NativeSwiftPressRegion.Box]) {
    func finite(_ word: UInt32) -> Float {
      let value = NativeSwiftFloatExpression.resolve(word, values: values)
      return value.isFinite ? value : 0
    }
    var box = NativeSwiftPressRegion.Box()
    var clips: [NativeSwiftPressRegion.Box] = []
    var regions: [NativeSwiftPressRegion] = []
    for step in steps {
      switch step {
      case .padding(let words):
        box.left += finite(words.left)
        box.top += finite(words.top)
        box.right += finite(words.right)
        box.bottom += finite(words.bottom)
      case .offset(let x, let y):
        box.offsetX += finite(x)
        box.offsetY += finite(y)
      case .clip(let position):
        box.chainPosition = chainIsAsWritten ? position : nil
        clips.append(box)
      case .handler(let gesture, let position):
        box.chainPosition = chainIsAsWritten ? position : nil
        regions.append(NativeSwiftPressRegion(gesture: gesture, box: box, clips: clips))
      }
    }
    return (regions, clips)
  }

  /// A chain modifier with the frame's values. A value that does not resolve to a finite number is
  /// what AndroidX's sanitizing reads it as: no size, no padding, a bound not applied.
  private func resolvedLayoutModifier(
    _ modifier: ParsedLayoutModifier, values: [Int: Float]
  ) -> NativeSwiftLayoutModifier {
    func finite(_ word: UInt32, otherwise fallback: Float) -> Float {
      // `Utils.isNanId`: a NaN whose payload is id 0 references nothing — it is the modifier's own
      // "unset" NaN (a plain `fillMaxWidth()` writes one), not a read of variable 0.
      if Float(bitPattern: word).isNaN, NativeSwiftFloatExpression.referenceID(word) == 0 {
        return fallback
      }
      let value = NativeSwiftFloatExpression.resolve(word, values: values)
      return value.isFinite ? value : fallback
    }
    switch modifier {
    case .dimension(let horizontal, let type, let word):
      // A fill's NaN is its default fraction, the whole axis.
      let fallback: Float = NativeSwiftDimensionType.isFill(type) ? 1 : 0
      return .dimension(
        horizontal: horizontal, type: type, value: finite(word, otherwise: fallback))
    case .constraint(let horizontal, let required, let minimumWord, let maximumWord):
      return .constraint(
        horizontal: horizontal, required: required, minimum: finite(minimumWord, otherwise: -1),
        maximum: finite(maximumWord, otherwise: -1))
    case .padding(let words):
      return .padding(
        left: finite(words.left, otherwise: 0), top: finite(words.top, otherwise: 0),
        right: finite(words.right, otherwise: 0), bottom: finite(words.bottom, otherwise: 0))
    case .scroll(let direction):
      return .scroll(direction)
    }
  }

  /// A component's `LayoutComputeOperation` with the frame's values and lists its body reads, so a
  /// host's layout pass can run it without reaching back into the session.
  private func resolvedLayoutCompute(
    _ compute: ParsedLayoutCompute, values: [Int: Float]
  ) -> NativeSwiftLayoutComputeSnapshot {
    var readValues: [Int: Float] = [:]
    var listIDs: Set<Int> = [compute.boundsID]
    for step in compute.steps {
      for id in step.referencedIDs {
        if let value = values[id] { readValues[id] = value }
        if id & NativeSwiftIDRegion.mask == NativeSwiftIDRegion.array { listIDs.insert(id) }
      }
      if case .update(let listID, _, _) = step { listIDs.insert(listID) }
    }
    var lists: [Int: [Float]] = [:]
    for id in listIDs {
      if let list = floatList(id: id, staticFirst: true, values: values) { lists[id] = list }
    }
    // A list is dynamic when it is a DynamicFloatList and no static list of the same id shadows
    // it, as `floatList(staticFirst:)` reads it: the reference seeds the component's box into, and
    // applies `UpdateDynamicFloatList` to, only those.
    // A list a host overrides is not dynamic: the body reads the host's values, and an update to
    // the document's list underneath stays invisible while the override stands, as on the Kotlin
    // player.
    let dynamicListIDs = listIDs.filter {
      document.dynamicFloatLists[$0] != nil && document.floatLists[$0] == nil
        && floatArrayOverrides[$0] == nil
    }
    return NativeSwiftLayoutComputeSnapshot(
      type: compute.type, boundsID: compute.boundsID, animateChanges: compute.animateChanges,
      steps: compute.steps, dynamicListIDs: dynamicListIDs, lists: lists, values: readValues)
  }

  /// A state layout's branches, unwrapping the bare content node they usually share.
  private func stateBranches(of node: ParsedNode) -> [ParsedNode] {
    guard node.children.count == 1, node.children[0].kind == .content,
      !node.children[0].children.isEmpty
    else { return node.children }
    return node.children[0].children
  }

  /// The width or height type a state layout resolves with; every other node keeps its own.
  ///
  /// The reference's `StateLayout` adopts its active child's size, so **its own dimension is
  /// dropped whatever kind it is** — a `FILL` modifier made the container cover the whole parent and
  /// paint its background over the branch, and a fixed one held the container at a size the branch
  /// never had. `interaction_click_button` declares `height(100)` on a container whose branches are
  /// 40 and 80 tall, and the reference reports 40 and then 80. Bounds (`widthIn`/`heightIn`) still
  /// apply: they constrain the child's size rather than replacing it.
  /// A width or height modifier's value. A bare `fillMaxWidth()`/`fillMaxHeight()` writes the
  /// canonical NaN as its fraction, which the reference reads as 1 (`fillFraction()` in
  /// `RcNativeSnapshot.kt`); resolved as an expression reference it would become 0 and be
  /// indistinguishable from an explicit zero fraction, so the raw word is checked here, where it
  /// still exists.
  private func resolveOptionalFloat(_ word: UInt32, values: [Int: Float]) -> Float? {
    if let id = NativeSwiftFloatExpression.referenceID(word) {
      guard let value = values[id], value.isFinite else { return nil }
      return value
    }
    let value = Float(bitPattern: word)
    return value.isFinite ? value : nil
  }

  private func resolvedDimension(
    _ word: UInt32, type: Int, _ field: String, values: [Int: Float]
  ) throws -> (type: Int, value: Float) {
    if NativeSwiftDimensionType.isFill(type) && word == Float.nan.bitPattern {
      return (type, 1)
    }
    if type == NativeSwiftDimensionType.weight {
      guard let value = resolveOptionalFloat(word, values: values), value > 0 else {
        return (NativeSwiftDimensionType.wrap, 0)
      }
      return (type, value)
    }
    return (type, try resolvedFloat(word, field, values: values))
  }

  private func stateLayoutDimension(_ node: ParsedNode, isWidth: Bool) -> Int {
    guard node.stateIndexID != nil else { return isWidth ? node.widthType : node.heightType }
    return NativeSwiftDimensionType.wrap
  }

  /// A node's children, with a state layout's inactive branches marked GONE.
  ///
  /// A `StateLayout` shows one child — the one its index integer selects — and keeps the others
  /// GONE so they can take part in a transition. Laid out as a plain box it showed *every* branch
  /// stacked, which is the single largest remaining raster difference on the native lane.
  private func resolvedChildren(
    of node: ParsedNode, values: [Int: Float], colors resolvedColors: [Int: UInt32],
    timeSeconds: TimeInterval, stateBranchActive: Int? = nil
  ) throws -> [NativeSwiftNodeSnapshot] {
    // A state layout's own index decides which of *its* branches is shown, and the branches are
    // usually wrapped in the same bare content node every other container uses.
    if let indexID = node.stateIndexID, !node.children.isEmpty {
      let wrapper =
        node.children.count == 1 && node.children[0].kind == .content
        ? node.children[0] : nil
      let branches = stateBranches(of: node)
      guard !branches.isEmpty else {
        return try node.children.map {
          try resolve($0, values: values, colors: resolvedColors, timeSeconds: timeSeconds)
        }
      }
      let active = min(max(integerVariable(indexID), 0), branches.count - 1)
      if let wrapper {
        return [
          try resolve(
            wrapper, values: values, colors: resolvedColors, timeSeconds: timeSeconds,
            stateBranchActive: active)
        ]
      }
      return try node.children.enumerated().map { position, child in
        try resolve(
          child, values: values, colors: resolvedColors, timeSeconds: timeSeconds,
          visibilityOverride: position == active
            ? NativeSwiftVisibility.visible : NativeSwiftVisibility.gone)
      }
    }
    return try node.children.enumerated().map { position, child in
      try resolve(
        child, values: values, colors: resolvedColors, timeSeconds: timeSeconds,
        visibilityOverride: stateBranchActive.map {
          position == $0 ? NativeSwiftVisibility.visible : NativeSwiftVisibility.gone
        })
    }
  }

  /// Resolves a float field that a document may either state outright or compute.
  ///
  /// A literal word is its own bit pattern, so `resolve` is a strict generalisation of the eager
  /// `Float` these fields used to hold; a NaN-boxed word is a reference into `values`. Validation
  /// that used to run while parsing runs here, because a computed field has nothing to validate
  /// until it resolves — and failing here is what keeps a garbage value from reaching UIKit.
  /// A `CoreText`'s font settings with their tags and values resolved. A tag with no text, or a
  /// value that does not resolve to a number, is dropped, as the Compose player drops it.
  private func fontSettings(
    _ source: ParsedText, values: [Int: Float]
  ) -> [NativeSwiftFontSetting] {
    var settings: [NativeSwiftFontSetting] = []
    for (tagID, word) in zip(source.fontSettingTagIDs, source.fontSettingValueWords) {
      guard let tag = texts[tagID], !tag.isEmpty else { continue }
      let value = NativeSwiftFloatExpression.resolve(word, values: values)
      if value.isFinite { settings.append(NativeSwiftFontSetting(tag: tag, value: value)) }
    }
    return settings
  }

  private func resolvedFloat(
    _ word: UInt32, _ field: String, values: [Int: Float], positive: Bool = false
  ) throws -> Float {
    let value = NativeSwiftFloatExpression.resolve(word, values: values)
    guard value.isFinite else {
      throw NativeSwiftCoreError.malformed(offset: 0, reason: "\(field) resolved to \(value)")
    }
    guard !positive || value > 0 else {
      throw NativeSwiftCoreError.malformed(
        offset: 0, reason: "\(field) resolved to \(value), which is not positive")
    }
    return value
  }

  /// Visibility as the protocol encodes it, including its override bits.
  ///
  /// Above 15 the value is a mask -- OVERRIDE_GONE 16, OVERRIDE_VISIBLE 32, OVERRIDE_INVISIBLE 64 --
  /// and the plain 0/1/2 meanings apply only below that. The order matters and is the reference's:
  /// visible wins over gone, gone over invisible, and anything unrecognised is gone rather than
  /// visible, so an unknown state hides a component instead of drawing it in an undefined one.
  private func resolvedVisibility(of id: Int) -> Int {
    // An unset integer reads 0, and 0 is GONE -- not visible. That is the reference's behaviour and
    // the corpus asserts it: `column_child_visibility` binds three children to integers the document
    // never assigns, and expects all three GONE while their unmodified ancestors stay VISIBLE.
    // Defaulting to visible instead looks safer and is wrong; a component whose visibility nobody
    // has decided is hidden, not shown.
    let value = integers[id] ?? NativeSwiftVisibility.gone
    if value >= NativeSwiftVisibility.overrideGone {
      if value & NativeSwiftVisibility.overrideVisible == NativeSwiftVisibility.overrideVisible {
        return NativeSwiftVisibility.visible
      }
      if value & NativeSwiftVisibility.overrideGone == NativeSwiftVisibility.overrideGone {
        return NativeSwiftVisibility.gone
      }
      if value & NativeSwiftVisibility.overrideInvisible == NativeSwiftVisibility.overrideInvisible
      {
        return NativeSwiftVisibility.invisible
      }
      return NativeSwiftVisibility.gone
    }
    switch value {
    case NativeSwiftVisibility.visible: return NativeSwiftVisibility.visible
    case NativeSwiftVisibility.gone: return NativeSwiftVisibility.gone
    case NativeSwiftVisibility.invisible: return NativeSwiftVisibility.invisible
    default: return NativeSwiftVisibility.gone
    }
  }

  /// A node's estimated width or height, memoised in `estimates`.
  ///
  /// The estimate is a pure function of the node, the dimension, `available` (fixed per dimension)
  /// and `values`, so a caller may keep `estimates` for as long as `values` does not change.
  func estimatedDimension(
    of node: ParsedNode, type: Int, available: Float, values: [Int: Float],
    estimates: inout [NativeSwiftEstimateKey: Float]
  ) -> Float {
    let key = NativeSwiftEstimateKey(node: ObjectIdentifier(node), type: type)
    if let cached = estimates[key] { return cached }
    let estimate = uncachedEstimatedDimension(
      of: node, type: type, available: available, values: values, estimates: &estimates)
    estimates[key] = estimate
    return estimate
  }

  private func uncachedEstimatedDimension(
    of node: ParsedNode, type: Int, available: Float, values: [Int: Float],
    estimates: inout [NativeSwiftEstimateKey: Float]
  ) -> Float {
    // Measurement runs before the final resolution pass and must not throw: an unresolvable field
    // reads as zero here and is rejected properly by `resolvedFloat` when the snapshot is built.
    func float(_ word: UInt32) -> Float {
      let value = NativeSwiftFloatExpression.resolve(word, values: values)
      return value.isFinite ? value : 0
    }
    let dimensionType =
      type == NativeSwiftComponentValueType.width ? node.widthType : node.heightType
    let dimensionWord =
      type == NativeSwiftComponentValueType.width ? node.widthWord : node.heightWord
    let dimensionValue = float(dimensionWord)
    if dimensionType == NativeSwiftDimensionType.exact
      || dimensionType == NativeSwiftDimensionType.exactDp
    {
      return max(dimensionValue, 0)
    }
    if NativeSwiftDimensionType.isFill(dimensionType) {
      // A bare fill writes the canonical NaN, which `float` would resolve to 0; the reference
      // reads it as a fraction of 1.
      let fraction = dimensionWord == Float.nan.bitPattern ? 1 : max(dimensionValue, 0)
      return ancestorDimension(
        of: node, type: type, available: available, values: values, estimates: &estimates)
        * fraction
    }
    // A fill child contributes nothing to a wrapping parent's intrinsic size: the parent decides
    // the child's size, not the other way round. Including one used to make a wrap box that
    // contains a fill canvas measure the whole document, because the fill's own estimate resolved
    // to `available`.
    let children = flattenedChildren(of: node, values: values).filter {
      !NativeSwiftDimensionType.isFill(
        type == NativeSwiftComponentValueType.width ? $0.widthType : $0.heightType)
    }
    var childDimensions: [Float] = []
    childDimensions.reserveCapacity(children.count)
    for child in children {
      childDimensions.append(
        estimatedDimension(
          of: child, type: type, available: available, values: values, estimates: &estimates))
    }
    let intrinsic: Float
    if let text = node.text {
      if type == NativeSwiftComponentValueType.width {
        intrinsic = Float(texts[text.textID]?.count ?? 0) * float(text.sizeWord) * 0.6
      } else {
        intrinsic = float(text.sizeWord) * 1.2
      }
    } else if type == NativeSwiftComponentValueType.width {
      intrinsic = node.kind == .row ? childDimensions.reduce(0, +) : childDimensions.max() ?? 0
    } else {
      intrinsic =
        node.kind == .column
        ? childDimensions.reduce(0, +)
          + float(node.spacingWord) * Float(max(childDimensions.count - 1, 0))
        : childDimensions.max() ?? 0
    }
    let padding =
      type == NativeSwiftComponentValueType.width
      ? float(node.paddingWords.left) + float(node.paddingWords.right)
      : float(node.paddingWords.top) + float(node.paddingWords.bottom)
    let minimum = type == NativeSwiftComponentValueType.height ? float(node.minimumHeightWord) : 0
    return max(intrinsic + padding, minimum)
  }

  /// The size a fill resolves to: the nearest ancestor that has one, not the document.
  ///
  /// A fill's size is its parent's, so a chain of transparent wrappers and fills has to be walked
  /// up until something determinate is found. Returning `available` at the first fill is what made
  /// an icon inside a 52-unit button measure the 454-unit canvas; the reference measures the
  /// component the layout actually gave it. Falls back to the document when no ancestor decides.
  private func ancestorDimension(
    of node: ParsedNode, type: Int, available: Float, values: [Int: Float],
    estimates: inout [NativeSwiftEstimateKey: Float]
  ) -> Float {
    func float(_ word: UInt32) -> Float {
      let value = NativeSwiftFloatExpression.resolve(word, values: values)
      return value.isFinite ? value : 0
    }
    var current = node.parent
    var depth = 0
    while let candidate = current, depth < 64 {
      let dimensionType =
        type == NativeSwiftComponentValueType.width ? candidate.widthType : candidate.heightType
      let dimensionValue = float(
        type == NativeSwiftComponentValueType.width ? candidate.widthWord : candidate.heightWord)
      if dimensionType == NativeSwiftDimensionType.exact
        || dimensionType == NativeSwiftDimensionType.exactDp
      {
        return max(dimensionValue, 0)
      }
      if !NativeSwiftDimensionType.isFill(dimensionType) {
        let intrinsic = estimatedDimension(
          of: candidate, type: type, available: available, values: values,
          estimates: &estimates)
        if intrinsic > 0 { return intrinsic }
      }
      current = candidate.parent
      depth += 1
    }
    return available
  }

  /// Flattens a bare content wrapper into its parent for measurement.
  ///
  /// The padding test runs on resolved values, not on words: a wrapper whose padding is computed
  /// and comes out zero is just as bare as one that says `0`, and comparing the encoded words
  /// would keep it — and so measure a row's grandchildren as one child's maximum rather than
  /// their sum.
  private func flattenedChildren(of node: ParsedNode, values: [Int: Float]) -> [ParsedNode] {
    func isZero(_ word: UInt32) -> Bool {
      NativeSwiftFloatExpression.resolve(word, values: values) == 0
    }
    return node.children.flatMap { child in
      if child.kind == .content, child.widthType == NativeSwiftDimensionType.wrap,
        child.heightType == NativeSwiftDimensionType.wrap,
        isZero(child.paddingWords.left), isZero(child.paddingWords.top),
        isZero(child.paddingWords.right), isZero(child.paddingWords.bottom)
      {
        return flattenedChildren(of: child, values: values)
      }
      return [child]
    }
  }
}

extension NativeSwiftDocumentSession {
  /// Leaves a playing custom visibility animation's progress and component id in the arguments of
  /// its function, as `ComponentAnimation.executeCustomAnimation` loads them before it runs the
  /// function and leaves them there afterwards: a document — or a probe — reading those variables
  /// sees the last call's values. The bounds arguments are the host's, which lays the component
  /// out; they keep whatever they held.
  func loadVisibilityFunctionArguments(
    _ function: ParsedFunction, progress: Float, componentID: Int
  ) {
    let arguments = function.argumentIDs
    if arguments.indices.contains(NativeSwiftVisibilityFunctionArgument.progress) {
      storeFloat(arguments[NativeSwiftVisibilityFunctionArgument.progress], progress)
    }
    if arguments.indices.contains(NativeSwiftVisibilityFunctionArgument.componentID) {
      // `loadInteger` then `loadFloat`: both views hold the id.
      setInteger(arguments[NativeSwiftVisibilityFunctionArgument.componentID], componentID)
    }
  }
}
