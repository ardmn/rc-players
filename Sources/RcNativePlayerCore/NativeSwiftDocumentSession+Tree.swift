import Foundation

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
      && !visibilityTracker.hasActiveTransition
      && !floatAnimationRuntimes.contains {
        !overriddenFloats.contains($0.key) && $0.value.isAnimating(at: Float(timeSeconds))
      }
  }

  func resolve(
    _ node: ParsedNode, values: [Int: Float], colors resolvedColors: [Int: UInt32],
    timeSeconds: TimeInterval, visibilityOverride: Int? = nil, stateBranchActive: Int? = nil
  ) throws -> NativeSwiftNodeSnapshot {
    let text: NativeSwiftTextSnapshot?
    if let source = node.text {
      // A size Android's paint ignores draws at its default size, in pixels; a zero size is
      // still refused, as before.
      let resolvedSize = NativeSwiftFloatExpression.resolve(source.sizeWord, values: values)
      let takesSize = NativeSwiftTextSnapshot.paintTakesTextSize(resolvedSize)
      guard !takesSize || resolvedSize > 0 else {
        throw NativeSwiftCoreError.malformed(
          offset: 0, reason: "\(NativeSwiftWireField.textSize) resolved to 0, which is not positive")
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
            source.sizeWord, densityBehavior: document.densityBehavior))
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
    if visibilityOverride == nil, node.visibilityID != nil,
      let (timeline, state) = visibilityTracker.observe(
        id: node.componentID, visibility: visibility, spec: node.animationSpec,
        specID: node.animationSpecID, timeSeconds: timeSeconds)
    {
      visibility = state.layoutVisibility
      let functionID =
        timeline.isEntering ? timeline.spec.enterFunctionID : timeline.spec.exitFunctionID
      visibilityTransition = NativeSwiftVisibilityTransitionSnapshot(
        from: timeline.from, to: timeline.to, phase: state.phase, progress: state.progress,
        functionID: functionID,
        function: document.functions[functionID].map {
          NativeSwiftVisibilityFunction(
            function: $0, values: values, integers: integers, colors: resolvedColors,
            texts: texts, matrices: document.matrixExpressions, progress: state.progress,
            componentID: node.componentID)
        })
    }

    let maximumWidth = try resolvedFloat(
      node.maximumWidthWord, NativeSwiftWireField.maximumWidth, values: values)
    let maximumHeight = try resolvedFloat(
      node.maximumHeightWord, NativeSwiftWireField.maximumHeight, values: values)

    let resolvedWidth = try resolvedDimension(
      node.widthWord, type: stateLayoutDimension(node, isWidth: true), NativeSwiftWireField.width,
      values: values)
    let resolvedHeight = try resolvedDimension(
      node.heightWord, type: stateLayoutDimension(node, isWidth: false),
      NativeSwiftWireField.height,
      values: values)
    let modifierChain = try Self.modifierChain(of: node) {
      try resolvedFloat($0, $1, values: values)
    }

    return NativeSwiftNodeSnapshot(
      kind: node.kind,
      componentKind: node.componentKind,
      isCanvasContent: node.isCanvasContent,
      componentID: node.componentID,
      children: try resolvedChildren(
        of: node, values: values, colors: resolvedColors, timeSeconds: timeSeconds,
        stateBranchActive: stateBranchActive),
      commands: try node.commands.compactMap { command -> NativeSwiftDrawCommandSnapshot? in
        guard impulseAllows(command.impulseGate) else { return nil }
        return try command.resolve(
          values: values, integers: integers, colors: resolvedColors, texts: texts,
          matrices: document.matrixExpressions)
      },
      isClickable: node.isClickable,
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
      widthValue: resolvedWidth.value,
      heightType: resolvedHeight.type,
      heightValue: resolvedHeight.value,
      padding: modifierChain.padding,
      modifierChain: modifierChain.geometry,
      minimumWidth: try resolvedFloat(
        node.minimumWidthWord, NativeSwiftWireField.minimumWidth, values: values),
      maximumWidth: maximumWidth > 1_000_000 ? -1 : maximumWidth,
      minimumHeight: try resolvedFloat(
        node.minimumHeightWord, NativeSwiftWireField.minimumHeight, values: values),
      maximumHeight: maximumHeight > 1_000_000 ? -1 : maximumHeight,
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
            value.isFinite ? nativeSwiftClampedInt(value) : NativeSwiftCompositingStrategy.auto
          } ?? NativeSwiftCompositingStrategy.auto),
      offsetX: node.offsetXWord.map { NativeSwiftFloatExpression.resolve($0, values: values) } ?? 0,
      offsetY: node.offsetYWord.map { NativeSwiftFloatExpression.resolve($0, values: values) } ?? 0,
      zIndex: node.zIndexWord.map { NativeSwiftFloatExpression.resolve($0, values: values) } ?? 0,
      visibility: visibility,
      backgroundARGB: node.backgroundColorID.flatMap { resolvedColors[$0] } ?? node.backgroundARGB,
      borderARGB: node.borderColorID.flatMap { resolvedColors[$0] } ?? node.borderARGB,
      borderWidth: try resolvedFloat(
        node.borderWidthWord, NativeSwiftWireField.borderWidth, values: values),
      borderCornerRadius: Self.borderCornerRadius(of: node, values: values),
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

  /// The paddings of a modifier chain, added in chain order: the one owner of the padding rule
  /// for the snapshot, the estimate and flattening.
  private struct ChainPaddings {
    /// Whether the paddings count: a state layout takes its active child's size, so it drops its
    /// own padding; the reference reports an 80x80 container for an 80x80 child behind a 20pt
    /// padding, not 120x120.
    let countsPaddings: Bool
    /// Every padding added so far.
    private(set) var sum = NativeSwiftInsets()
    /// The paddings before the first width modifier (left, right) and height modifier (top,
    /// bottom).
    private(set) var outer = NativeSwiftInsets()
    /// Whether a width or a height modifier has been added.
    private var (widthSeen, heightSeen) = (false, false)

    init(of node: ParsedNode) {
      countsPaddings = node.stateIndexID == nil
    }

    /// Adds `modifier` if it is a padding, or notes the paddings before the first width or height.
    /// `resolve` reads a padding word for its wire field.
    mutating func add(
      _ modifier: ParsedChainModifier, resolve: (UInt32, String) throws -> Float
    ) rethrows {
      switch modifier {
      case .padding(let words) where countsPaddings:
        sum.left += try resolve(words.left, NativeSwiftWireField.paddingLeft)
        sum.top += try resolve(words.top, NativeSwiftWireField.paddingTop)
        sum.right += try resolve(words.right, NativeSwiftWireField.paddingRight)
        sum.bottom += try resolve(words.bottom, NativeSwiftWireField.paddingBottom)
      case .width where !widthSeen:
        widthSeen = true
        outer.left = sum.left
        outer.right = sum.right
      case .height where !heightSeen:
        heightSeen = true
        outer.top = sum.top
        outer.bottom = sum.bottom
      case .padding, .width, .height, .background, .border, .clipRect, .roundedClip: break
      }
    }
  }

  /// `node`'s paddings alone, for measurement, which needs no decoration or clip.
  private static func paddings(
    of node: ParsedNode, resolve: (UInt32, String) throws -> Float
  ) rethrows -> ChainPaddings {
    var paddings = ChainPaddings(of: node)
    for modifier in node.orderedModifiers { try paddings.add(modifier, resolve: resolve) }
    return paddings
  }

  /// Every padding summed, and the paddings each size and decoration modifier follows, in one
  /// walk of the chain. `resolve` reads a padding or corner radius word for its wire field.
  private static func modifierChain(
    of node: ParsedNode, resolve: (UInt32, String) throws -> Float
  ) rethrows -> (padding: NativeSwiftInsets, geometry: NativeSwiftModifierChainGeometry) {
    var paddings = ChainPaddings(of: node)
    let hasPaddingOrClip = node.orderedModifiers.contains { modifier in
      switch modifier {
      case .padding: return paddings.countsPaddings
      case .clipRect, .roundedClip: return true
      case .width, .height, .background, .border: return false
      }
    }
    guard hasPaddingOrClip else {
      return (NativeSwiftInsets(), NativeSwiftModifierChainGeometry.empty)
    }
    var (background, border) = (NativeSwiftInsets(), NativeSwiftInsets())
    // Chain positions: the last background and border are the ones painted.
    var (backgroundPosition, borderPosition): (Int?, Int?) = (nil, nil)
    var clips: [(position: Int, inset: NativeSwiftInsets, cornerRadius: Float, isRounded: Bool)] =
      []
    for (position, modifier) in node.orderedModifiers.enumerated() {
      try paddings.add(modifier, resolve: resolve)
      switch modifier {
      case .padding, .width, .height: break
      case .background:
        background = paddings.sum
        backgroundPosition = position
      case .border:
        border = paddings.sum
        borderPosition = position
      case .clipRect:
        clips.append((position, paddings.sum, 0, false))
      case .roundedClip(let words):
        let radii = try words.map { try resolve($0, NativeSwiftWireField.cornerRadius) }
        clips.append((position, paddings.sum, radii.max() ?? 0, true))
      }
    }
    return (
      paddings.sum,
      NativeSwiftModifierChainGeometry(
        outerPadding: paddings.outer, background: background, border: border,
        clips: clips.map { clip in
          NativeSwiftModifierClip(
            inset: clip.inset, cornerRadius: clip.cornerRadius, isRounded: clip.isRounded,
            backgroundPrecedes: backgroundPosition.map { $0 < clip.position } ?? false,
            borderPrecedes: borderPosition.map { $0 < clip.position } ?? false)
        })
    )
  }

  /// `NativeSwiftNodeSnapshot.borderCornerRadius`: AndroidX rounds every shape but a rectangle
  /// with the corner, and a circle with half the shorter side. An unresolved corner reads as none.
  private static func borderCornerRadius(of node: ParsedNode, values: [Int: Float]) -> Float {
    switch node.borderShape {
    case NativeSwiftShapeType.rectangle: return 0
    case NativeSwiftShapeType.circle: return .infinity
    default:
      let radius = NativeSwiftFloatExpression.resolve(node.borderCornerWord, values: values)
      return radius.isFinite ? max(radius, 0) : 0
    }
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
    let paddings = Self.paddings(of: node) { word, _ in float(word) }
    let isWidth = type == NativeSwiftComponentValueType.width
    let (sum, outer) = (paddings.sum, paddings.outer)
    let padding = isWidth ? sum.left + sum.right : sum.top + sum.bottom
    if dimensionType == NativeSwiftDimensionType.exact
      || dimensionType == NativeSwiftDimensionType.exactDp
    {
      return (isWidth ? outer.left + outer.right : outer.top + outer.bottom)
        + max(dimensionValue, 0)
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
  /// their sum. The paddings are summed per edge, as the host's structural test sums them; a
  /// non-finite sum is not zero, so it keeps the wrapper.
  private func flattenedChildren(of node: ParsedNode, values: [Int: Float]) -> [ParsedNode] {
    return node.children.flatMap { child in
      if child.kind == .content, child.widthType == NativeSwiftDimensionType.wrap,
        child.heightType == NativeSwiftDimensionType.wrap,
        Self.paddings(
          of: child,
          resolve: { word, _ in
            NativeSwiftFloatExpression.resolve(word, values: values)
          }
        ).sum == NativeSwiftInsets()
      {
        return flattenedChildren(of: child, values: values)
      }
      return [child]
    }
  }
}
