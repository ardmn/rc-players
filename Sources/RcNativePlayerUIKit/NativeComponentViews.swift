#if canImport(UIKit)
  import CoreText
  #if canImport(RcNativePlayerCore)
    import RcNativePlayerCore
  #endif
  #if canImport(RcPlayerAppleFonts)
    import RcPlayerAppleFonts
  #endif
  import UIKit

  struct NativeDocument {
    let size: CGSize
    let density: CGFloat
    let densityBehavior: Int
    let androidCompatibility: RemoteComposeNativePlayerAndroidCompatibility
    let root: NativeNode
    let images: [NativeImageResource]
    let clickAreas: [NativeSwiftClickAreaSnapshot]
    let fonts: [NativeFontResource]
    let downloadableFonts: [NativeDownloadableFont]
    let diagnostics: RemoteComposeNativePlayerDiagnostics
    let rootSizing: Int
    let rootMode: Int
    let rootAlignment: Int
    let frameSchedule: NativeFrameSchedule
    let executionBudget: NativeFrameBudget
    /// Components whose measured geometry the document binds to a float, and scrolls whose extents
    /// it reads. Empty for almost every document; when it is not, the root view reports their real
    /// sizes back for a second pass.
    let boundComponents: Set<Int>
    /// Whether a scroll in `boundComponents` is measured, so a layout pass arranges it first.
    let measuresScrolls: Bool
    /// Whether the document binds a component's measured size, which a frame only estimates, so
    /// every frame is refined; one that only reads scroll extents is refined when they change.
    let bindsComponentSizes: Bool
    /// Set only when `boundComponents` is not empty. See `refined(measuredComponents:)`.
    private(set) var sessionCopy: NativeFrameSessionCopy?
    /// The scroll layout this document was resolved with: its frame's session's, or the one a
    /// refinement loaded.
    private(set) var heldScrollLayout: [Int: NativeSwiftScrollMeasurement] = [:]
    /// The frame time this document was resolved at.
    ///
    /// A refinement re-resolves the session against real geometry, and it must do so at the same
    /// instant the frame it is refining was taken at — otherwise an animated document's refinement
    /// snaps back to zero, and a player that refines after every layout pass then alternates
    /// between the animated frame and a static one.
    let timeSeconds: TimeInterval
    /// The host's absolute time at that instant, for the same reason: a calendar field must not
    /// jump when the refinement re-resolves.
    let wallClock: NativeSwiftWallClock?
    let limits: RemoteComposeNativeExecutionLimits

    init(
      frame: NativeSnapshotSessionHandle.Frame, timeSeconds: TimeInterval,
      limits: RemoteComposeNativeExecutionLimits,
      androidCompatibility: RemoteComposeNativePlayerAndroidCompatibility = .disabled
    ) throws {
      try self.init(
        swiftSnapshot: frame.snapshot, timeSeconds: timeSeconds, wallClock: frame.wallClock,
        limits: limits, androidCompatibility: androidCompatibility)
      sessionCopy = frame.sessionCopy
      heldScrollLayout = frame.heldScrollLayout
    }

    /// Whether refining against `measuredComponents` would change nothing: no size binding, and the
    /// same scroll layout this was resolved with (never the empty one an unarranged pass measures).
    func isResolved(from measuredComponents: [Int: NativeSwiftMeasuredSize]) -> Bool {
      !bindsComponentSizes && !heldScrollLayout.isEmpty
        && measuredComponents.compactMapValues(\.scroll) == heldScrollLayout
    }

    /// This document re-resolved against what the host actually laid its components out at.
    ///
    /// Returns nil when there is nothing to re-resolve, or when the refined snapshot fails a budget
    /// check the first one passed — a refinement is an improvement, never a reason to fail a
    /// document that already rendered.
    func refined(measuredComponents: [Int: NativeSwiftMeasuredSize]) -> NativeDocument? {
      guard let sessionCopy, !measuredComponents.isEmpty else { return nil }
      guard
        let snapshot = try? sessionCopy.refinedSnapshot(
          timeSeconds: timeSeconds, wallClock: wallClock, measuredComponents: measuredComponents),
        var document = try? NativeDocument(
          swiftSnapshot: snapshot, timeSeconds: timeSeconds, wallClock: wallClock, limits: limits,
          androidCompatibility: androidCompatibility)
      else { return nil }
      document.sessionCopy = sessionCopy
      document.heldScrollLayout = measuredComponents.compactMapValues(\.scroll)
      return document
    }

    private init(
      swiftSnapshot: NativeSwiftDocumentSnapshot, timeSeconds: TimeInterval,
      wallClock: NativeSwiftWallClock?, limits: RemoteComposeNativeExecutionLimits,
      androidCompatibility: RemoteComposeNativePlayerAndroidCompatibility
    ) throws {
      self.timeSeconds = timeSeconds
      self.wallClock = wallClock
      var budget = NativeFrameBudget(hostStrings: swiftSnapshot.hostStrings)
      var downloadableByID: [Int: NativeDownloadableFont] = [:]
      try budget.validateDocumentDimensions(
        [Double(swiftSnapshot.width), Double(swiftSnapshot.height)], limits: limits)
      var pending: [(NativeSwiftNodeSnapshot, Int)] = [(swiftSnapshot.root, 1)]
      while let (node, depth) = pending.popLast() {
        try budget.recordNode(depth: depth, limits: limits)
        try budget.validateLayoutDimension(
          value: Double(node.widthValue), type: node.widthType, componentID: node.componentID,
          field: "width", limits: limits)
        try budget.validateLayoutDimension(
          value: Double(node.heightValue), type: node.heightType, componentID: node.componentID,
          field: "height", limits: limits)
        try budget.validateNumbers(
          [
            node.padding.left, node.padding.top, node.padding.right, node.padding.bottom,
            node.spacing,
          ]
          .map(Double.init), componentID: node.componentID, field: "layout", limits: limits)
        if let text = node.text {
          try budget.recordCommand(pathElementCount: 0, strings: [text.value], limits: limits)
          try budget.validateFinite(
            [text.size, text.weight].map(Double.init), componentID: node.componentID,
            field: "text")
          if let family = text.familyName?.trimmingCharacters(in: .whitespacesAndNewlines),
            family.lowercased().hasPrefix("google:")
          {
            let name = String(family.dropFirst("google:".count)).trimmingCharacters(
              in: .whitespacesAndNewlines)
            if !name.isEmpty {
              downloadableByID[text.familyID] = NativeDownloadableFont(id: text.familyID, family: name)
            }
          }
        }
        for command in node.commands {
          try budget.recordCommand(
            pathElementCount: command.path.count, strings: command.typesetStrings, limits: limits)
          try budget.validateNumbers(
            command.geometryValues.map(Double.init)
              + [Double(command.strokeWidth), Double(command.alpha)]
              + command.typesetTextSizes.map(Double.init)
              + command.path.flatMap { $0.values.map(Double.init) },
            componentID: node.componentID, field: "draw", limits: limits)
        }
        if let custom = node.custom {
          try budget.recordWork(custom.properties.count, limits: limits)
          try budget.recordStrings(
            [Optional(custom.config)] + custom.properties.map(\.textValue), limits: limits)
        }
        pending.append(contentsOf: node.children.map { ($0, depth + 1) })
      }
      executionBudget = budget
      boundComponents = swiftSnapshot.boundComponents
      measuresScrolls = !swiftSnapshot.measuredScrolls.isEmpty
      bindsComponentSizes = !swiftSnapshot.sizeBoundComponents.isEmpty
      self.limits = limits
      density = CGFloat(swiftSnapshot.density)
      guard density.isFinite, density > 0 else {
        throw RemoteComposeNativePlayerError.decode("Document density must be finite and positive")
      }
      densityBehavior = swiftSnapshot.densityBehavior
      self.androidCompatibility = androidCompatibility
      size = CGSize(width: swiftSnapshot.width, height: swiftSnapshot.height)
      root = NativeNode(
        swiftSnapshot: swiftSnapshot.root,
        densityBehavior: swiftSnapshot.densityBehavior)
      images = swiftSnapshot.images.map {
        NativeImageResource(
          id: $0.id, width: $0.width, height: $0.height, type: $0.type,
          encoding: $0.encoding, data: $0.data)
      }
      clickAreas = swiftSnapshot.clickAreas
      fonts = []
      downloadableFonts = downloadableByID.values.sorted { $0.id < $1.id }
      diagnostics = RemoteComposeNativePlayerDiagnostics(
        issues: NativeDensityPolicy.diagnostics(
          density: swiftSnapshot.density,
          densityBehavior: swiftSnapshot.densityBehavior,
          androidCompatibility: androidCompatibility,
          componentID: swiftSnapshot.root.componentID),
        unsupportedOpcodes: [], notes: [])
      rootSizing = 2
      rootMode = 4
      rootAlignment = 34
      frameSchedule = NativeFrameSchedule(
        needsContinuousFrames: swiftSnapshot.needsContinuousFrames,
        requestsNextFrame: false,
        // A document that reads a discrete wall-clock field has to be re-resolved at least once a
        // second, or its clock freezes on the first frame; one with a WAKE_IN or an impulse asks
        // for its own time. The driver re-arms this after each wake.
        wakeAfter: swiftSnapshot.hostWakeAfter)
    }

    func diagnostics(availableCustomComponents: Set<String>)
      -> RemoteComposeNativePlayerDiagnostics
    {
      var issues = diagnostics.issues
      var pending = [root]
      while let node = pending.popLast() {
        if let custom = node.custom, !availableCustomComponents.contains(custom.config) {
          issues.append(
            RemoteComposeNativePlayerDiagnostic(
              severity: .unsupported, opcode: NativeSwiftWireOpcode.layoutCustom, operationName: "Custom",
              componentID: node.componentID,
              reason: "Host custom component '\(custom.config)' is not registered"))
        }
        pending.append(contentsOf: node.children)
      }
      return RemoteComposeNativePlayerDiagnostics(
        issues: issues,
        unsupportedOpcodes: Array(
          Set(
            diagnostics.unsupportedOpcodes + (issues.count > diagnostics.issues.count ? [93] : []))
        ).sorted(),
        notes: diagnostics.notes)
    }

  }

  struct NativeImageResource {
    let id: Int
    let width: Int
    let height: Int
    let type: Int
    let encoding: Int
    let data: Data

  }

  struct NativeFontResource {
    let id: Int
    let type: Int
    let data: Data

  }

  struct NativeDownloadableFont {
    let id: Int
    let family: String
  }

  struct NativeNode {
    enum Kind: Equatable {
      case root
      case content
      case canvas
      case group
      case box
      case row
      case column
      case text
      case image
      case custom
    }

    let kind: Kind
    let componentID: Int
    let commands: [NativeDrawCommand]
    let children: [NativeNode]
    /// What the shared accessibility policy reads of this node, resolved by the document core's
    /// snapshot so both hosts start from the same descriptor, labels and actions.
    let semanticDescriptor: NativeAccessibilityDescriptor?
    let semanticLocalLabels: [String]
    let semanticClickActionTypes: [NativeSwiftGestureKind]
    let gestureTypes: [NativeSwiftGestureKind]
    let widthType: Int
    let widthValue: CGFloat
    let heightType: Int
    let heightValue: CGFloat
    let minimumHeight: CGFloat
    let minimumWidth: CGFloat
    let maximumWidth: CGFloat?
    let maximumHeight: CGFloat?
    let padding: UIEdgeInsets
    let cornerRadius: CGFloat
    let clipsToBounds: Bool
    let graphicsLayer: NativeSwiftGraphicsLayerSnapshot?
    let backgroundColor: UIColor?
    let horizontalPositioning: Int
    let verticalPositioning: Int
    let spacing: CGFloat
    /// Set on `FlowLayout`: children wrap onto further lines, bounded by these. Nil for every other
    /// container.
    let flowMaximumItems: Int?
    let flowMaximumLines: Int?
    /// Set on the collapsible row/column family; see `NativeSwiftCollapsible`.
    let isCollapsible: Bool
    let collapsiblePriority: CGFloat?
    let collapsiblePriorityOrientation: Int?
    let offset: CGPoint
    let zIndex: CGFloat
    let visibility: Int
    let custom: NativeCustomComponent?
    let densityBehavior: Int
    /// The AndroidX class name of the operation that produced this node — `BoxLayout`, `CoreText`,
    /// `FitBoxLayout`. Read by the `FitBox` layout, which is the one class that does not behave like
    /// the box it decodes as; empty for a structural content wrapper.
    let componentKind: String
    /// The children of a scrolled container are laid out against their content, not against the
    /// viewport that clips them, so this is what decides a container's layout space.
    let scrollDirection: NativeSwiftScrollDirection?
    /// What the shared layout engine reads of this node.
    let layout: NativeLayoutNode
    /// The custom visibility animation the component is playing; its parent draws it in its place.
    let visibilityTransition: NativeSwiftVisibilityTransitionSnapshot?
    /// The spec a layout change moves this component by: its own `AnimationSpec` or AndroidX's
    /// default; nil for `AnimationSpec.DISABLED` (AnimationSpec.java:144-146) and for a content
    /// wrapper other than a canvas content, which never moves (Component.java:1283).
    let layoutMotionSpec: NativeSwiftAnimationSpec?
    /// The opacity the component draws at when shown: its graphics layer's alpha.
    var shownOpacity: Float {
      graphicsLayer.map { max(0, min(1, $0.alpha)) } ?? 1
    }

    init(swiftSnapshot snapshot: NativeSwiftNodeSnapshot, densityBehavior: Int) {
      layout = NativeLayoutNode(snapshot: snapshot)
      visibilityTransition = snapshot.visibilityTransition
      let neverMoves =
        snapshot.animationSpecID == Self.disabledAnimationSpecID
        || (snapshot.kind == .content && !snapshot.isCanvasContent)
      layoutMotionSpec = neverMoves ? nil : snapshot.animationSpec ?? .default
      switch snapshot.kind {
      case .root: kind = .root
      case .content: kind = .content
      case .canvas: kind = .canvas
      case .box: kind = .box
      case .row: kind = .row
      case .column: kind = .column
      case .text: kind = .text
      case .image: kind = .image
      case .custom: kind = .custom
      }
      componentID = snapshot.componentID
      componentKind = snapshot.componentKind
      scrollDirection = snapshot.scrollDirection
      commands =
        snapshot.commands.map(NativeDrawCommand.init)
        + (snapshot.text.map { [NativeDrawCommand(text: $0)] } ?? [])
      children = snapshot.children.map {
        NativeNode(swiftSnapshot: $0, densityBehavior: densityBehavior)
      }
      semanticDescriptor = snapshot.semanticDescriptor
      semanticLocalLabels = snapshot.semanticLocalLabels
      semanticClickActionTypes = snapshot.semanticClickActionTypes
      gestureTypes = snapshot.supportedGestures
      widthType = snapshot.widthType
      widthValue = CGFloat(snapshot.widthValue)
      heightType = snapshot.heightType
      heightValue = CGFloat(snapshot.heightValue)
      minimumHeight = CGFloat(snapshot.minimumHeight)
      minimumWidth = CGFloat(snapshot.minimumWidth)
      maximumWidth = snapshot.maximumWidth < 0 ? nil : CGFloat(snapshot.maximumWidth)
      maximumHeight = snapshot.maximumHeight < 0 ? nil : CGFloat(snapshot.maximumHeight)
      padding = UIEdgeInsets(
        top: CGFloat(snapshot.padding.top), left: CGFloat(snapshot.padding.left),
        bottom: CGFloat(snapshot.padding.bottom), right: CGFloat(snapshot.padding.right))
      cornerRadius = CGFloat(snapshot.cornerRadius)
      clipsToBounds = snapshot.clipsToBounds
      graphicsLayer = snapshot.graphicsLayer
      backgroundColor = snapshot.backgroundARGB.map(UIColor.init(remoteComposeARGB:))
      horizontalPositioning = snapshot.horizontalPositioning
      verticalPositioning = snapshot.verticalPositioning
      spacing = CGFloat(snapshot.spacing)
      flowMaximumItems = snapshot.flowMaximumItems
      flowMaximumLines = snapshot.flowMaximumLines
      isCollapsible = snapshot.isCollapsible
      collapsiblePriority = snapshot.collapsiblePriority.map(CGFloat.init)
      collapsiblePriorityOrientation = snapshot.collapsiblePriorityOrientation
      offset = CGPoint(x: CGFloat(snapshot.offsetX), y: CGFloat(snapshot.offsetY))
      zIndex = CGFloat(snapshot.zIndex)
      visibility = snapshot.visibility
      custom = snapshot.custom.map(NativeCustomComponent.init)
      self.densityBehavior = densityBehavior
    }

    var firstText: String? {
      commands.lazy.compactMap(\.text).first ?? children.lazy.compactMap(\.firstText).first
    }

    /// AndroidX `AnimationSpec.DISABLED`'s id (AnimationSpec.java:41).
    private static let disabledAnimationSpecID = 0
  }

  /// The document as it was written. The component views resolve from what they display instead;
  /// see their conformance below.
  extension NativeNode: NativeAccessibilityNode {
    var semanticComponentID: Int { componentID }
    var isSemanticallyVisible: Bool { visibility == NativeSwiftVisibility.visible }
    var semanticChildren: [NativeNode] { children }
  }

  /// The accessibility policy reads each component as it is displayed rather than as the document
  /// wrote it: a container can hide a child the document shows (a collapsed row, a FitBox's other
  /// alternatives), and a FitBox shows an alternative whose own visibility modifier is GONE. A
  /// merging ancestor has to take the displayed children's labels and actions, as AppKit does.
  extension NativeComponentView: @preconcurrency NativeAccessibilityNode {
    var semanticComponentID: Int { node.semanticComponentID }
    var semanticDescriptor: NativeAccessibilityDescriptor? { node.semanticDescriptor }
    var semanticLocalLabels: [String] { node.semanticLocalLabels }
    var semanticClickActionTypes: [NativeSwiftGestureKind] { node.semanticClickActionTypes }
    var isSemanticallyVisible: Bool {
      !isHidden && (node.isSemanticallyVisible || ignoresOwnVisibility)
    }
    var semanticChildren: [NativeComponentView] { componentChildren }
  }

  struct NativeCustomComponent: Equatable {
    let config: String
    let properties: [RemoteComposeNativeCustomProperty]

    init(_ snapshot: NativeSwiftCustomSnapshot) {
      config = snapshot.config
      properties = snapshot.properties.map {
        RemoteComposeNativeCustomProperty(
          id: $0.id, dataType: $0.dataType, floatValue: $0.floatValue,
          integerValue: $0.integerValue, textValue: $0.textValue)
      }
    }
  }

  /// `==` decides whether a `NativeCanvasView` redraws (`NativeRedrawEquality`: NaN-stable floats,
  /// text by code units); a new stored property joins it, as `NativeCanvasRedrawTests` counts.
  struct NativeDrawCommand: Equatable {
    let kind: Int
    let values: [CGFloat]
    let color: UIColor
    let alpha: CGFloat
    let strokeWidth: CGFloat
    let isStroke: Bool
    let strokeCap: NativeSwiftStrokeCap
    let strokeJoin: NativeSwiftStrokeJoin
    let blendMode: NativeSwiftPaintBlendMode
    let textSize: CGFloat
    /// Whether `textSize` is dp-typed and so resolves with the dp-typed geometry scale rather
    /// than the document scale; see `NativeSwiftTextSnapshot.sizeIsDensityTyped`.
    let textSizeIsDensityTyped: Bool
    let textWeight: CGFloat
    let text: String?
    let path: [NativePathElement]
    let pathWinding: NativeSwiftPathWinding
    let gradient: NativeGradient?
    let textStyle: NativeTextStyle
    let image: NativeImageDraw?
    let textureImageID: Int?
    let textureTileModeX: Int
    let textureTileModeY: Int
    let shaderMatrix: [Float]?
    let filterQuality: Int?
    let usesComponentGeometry: Bool
    let offscreenTarget: NativeSwiftOffscreenTargetSnapshot?
    /// The circle a `DrawTextOnCircle` draws on, resolved once per snapshot; nil for other kinds.
    let textOnCircle: NativeSwiftTextOnCircle?

    init(_ snapshot: NativeSwiftDrawCommandSnapshot) {
      kind = snapshot.kind
      values = snapshot.values.map(CGFloat.init)
      color = UIColor(remoteComposeARGB: snapshot.colorARGB)
      alpha = CGFloat(snapshot.alpha)
      strokeWidth = CGFloat(snapshot.strokeWidth)
      isStroke = snapshot.isStroke
      strokeCap = snapshot.strokeCap
      strokeJoin = snapshot.strokeJoin
      blendMode = snapshot.blendMode
      // Only the circle draws its string here; canvas `DrawText` carries none.
      textOnCircle = NativeSwiftTextOnCircle(drawing: snapshot)
      textSize = textOnCircle == nil ? 16 : CGFloat(snapshot.textSize)
      textSizeIsDensityTyped = false
      textWeight = 400
      text = textOnCircle == nil ? nil : snapshot.text
      path = snapshot.path.map {
        NativePathElement(kind: $0.kind, values: $0.values.map(CGFloat.init))
      }
      pathWinding = snapshot.pathWinding
      gradient = snapshot.gradient.map {
        NativeGradient(
          kind: $0.kind,
          colors: $0.colorsARGB.map { UIColor(remoteComposeARGB: $0).cgColor },
          stops: $0.stops.map(CGFloat.init),
          values: $0.values.map(CGFloat.init),
          tileMode: $0.tileMode)
      }
      textStyle = NativeTextStyle.default
      image = snapshot.image.map {
        NativeImageDraw(
          imageID: $0.imageID,
          source: CGRect(
            x: CGFloat($0.sourceLeft), y: CGFloat($0.sourceTop),
            width: CGFloat($0.sourceRight - $0.sourceLeft),
            height: CGFloat($0.sourceBottom - $0.sourceTop)),
          destination: CGRect(
            x: CGFloat($0.destinationLeft), y: CGFloat($0.destinationTop),
            width: CGFloat($0.destinationRight - $0.destinationLeft),
            height: CGFloat($0.destinationBottom - $0.destinationTop)),
          scaleType: $0.scaleType, scaleFactor: CGFloat($0.scaleFactor),
          contentDescription: $0.contentDescription, sourceIsWholeBitmap: $0.sourceIsWholeBitmap)
      }
      textureImageID = snapshot.textureImageID
      textureTileModeX = snapshot.textureTileModeX
      textureTileModeY = snapshot.textureTileModeY
      shaderMatrix = snapshot.shaderMatrix
      filterQuality = snapshot.filterQuality
      usesComponentGeometry = snapshot.usesComponentGeometry
      offscreenTarget = snapshot.offscreenTarget
    }

    init(text snapshot: NativeSwiftTextSnapshot) {
      kind = 17
      values = [0, CGFloat(snapshot.size), -1, -1, 0, 0]
      color = UIColor(remoteComposeARGB: snapshot.colorARGB)
      alpha = 1
      strokeWidth = 1
      isStroke = false
      strokeCap = .butt
      strokeJoin = .miter
      blendMode = .sourceOver
      textSize = CGFloat(snapshot.size)
      textSizeIsDensityTyped = snapshot.sizeIsDensityTyped
      textWeight = CGFloat(snapshot.weight)
      text = snapshot.value
      path = []
      pathWinding = .nonZero
      gradient = nil
      textStyle = NativeTextStyle(swiftSnapshot: snapshot)
      image = nil
      textureImageID = nil
      textureTileModeX = 0
      textureTileModeY = 0
      shaderMatrix = nil
      filterQuality = nil
      usesComponentGeometry = false
      offscreenTarget = nil
      textOnCircle = nil
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
      typealias Redraw = NativeRedrawEquality
      return lhs.kind == rhs.kind && Redraw.same(lhs.values, rhs.values)
        && lhs.color == rhs.color && Redraw.same(lhs.alpha, rhs.alpha)
        && Redraw.same(lhs.strokeWidth, rhs.strokeWidth) && lhs.isStroke == rhs.isStroke
        && lhs.strokeCap == rhs.strokeCap && lhs.strokeJoin == rhs.strokeJoin
        && lhs.blendMode == rhs.blendMode && Redraw.same(lhs.textSize, rhs.textSize)
        && lhs.textSizeIsDensityTyped == rhs.textSizeIsDensityTyped
        && Redraw.same(lhs.textWeight, rhs.textWeight) && Redraw.same(lhs.text, rhs.text)
        && lhs.path == rhs.path && lhs.pathWinding == rhs.pathWinding
        && lhs.gradient == rhs.gradient && lhs.textStyle == rhs.textStyle
        && lhs.image == rhs.image && lhs.textureImageID == rhs.textureImageID
        && lhs.textureTileModeX == rhs.textureTileModeX
        && lhs.textureTileModeY == rhs.textureTileModeY
        && Redraw.same(lhs.shaderMatrix, rhs.shaderMatrix)
        && lhs.filterQuality == rhs.filterQuality
        && lhs.usesComponentGeometry == rhs.usesComponentGeometry
        && lhs.offscreenTarget == rhs.offscreenTarget && lhs.textOnCircle == rhs.textOnCircle
    }

    /// The shader's local matrix as a Core Graphics affine transform, or identity when the paint
    /// never named one.
    var textureTransform: CGAffineTransform {
      NativeTexturePolicy.transform(shaderMatrix)
    }

    /// How Core Graphics should sample this paint's image or texture.
    var interpolationQuality: CGInterpolationQuality {
      NativeTexturePolicy.interpolationQuality(forFilterQuality: filterQuality)
    }
  }

  struct NativeImageDraw: Equatable {
    let imageID: Int
    let source: CGRect
    let destination: CGRect
    let scaleType: Int
    let scaleFactor: CGFloat
    let contentDescription: String?
    /// The source is the whole bitmap at its current size: a component offscreen buffer's, which
    /// its host sized when it drew into it.
    var sourceIsWholeBitmap = false

    /// The source rectangle within `image`.
    func source(in image: CGImage) -> CGRect {
      sourceIsWholeBitmap ? CGRect(x: 0, y: 0, width: image.width, height: image.height) : source
    }
  }

  struct NativeTextStyle: Equatable {
    let fontStyle: Int
    let fontFamilyID: Int
    let fontFamilyName: String?
    let alignment: NativeSwiftTextAlignment
    let overflow: Int
    let maxLines: Int
    let letterSpacing: CGFloat
    let lineHeightAdd: CGFloat
    let lineHeightMultiplier: CGFloat
    let breakStrategy: Int
    let hyphenation: Int
    let isJustified: Bool
    let isUnderlined: Bool
    let isStruckThrough: Bool
    /// `CoreText`'s variation axes and layout features, in the one list the document wrote.
    let fontSettings: [NativeSwiftFontSetting]

    static let `default` = NativeTextStyle(
      swiftSnapshot: NativeSwiftTextSnapshot(
        value: "", colorARGB: 0xff00_0000, size: 16, style: NativeSwiftFontStyle.normal,
        weight: 400, familyID: -1, alignment: .left, overflow: NativeSwiftTextOverflow.clip,
        maximumLines: Int.max))

    init(swiftSnapshot snapshot: NativeSwiftTextSnapshot) {
      fontStyle = snapshot.style
      fontFamilyID = snapshot.familyID
      fontFamilyName = snapshot.familyName
      alignment = snapshot.alignment
      overflow = snapshot.overflow
      maxLines = snapshot.maximumLines
      letterSpacing = 0
      lineHeightAdd = 0
      lineHeightMultiplier = 1
      breakStrategy = 0
      hyphenation = 0
      isJustified = false
      isUnderlined = false
      isStruckThrough = false
      fontSettings = snapshot.fontSettings
    }
  }

  final class NativeDocumentView: UIView {
    private var document: NativeDocument
    private var resources: NativeResourceStore
    private let onClickArea: (Float, Float) -> Void
    /// Called when an in-place update changes the elements the components list to VoiceOver.
    private let onAccessibilityElementsChange: () -> Void
    /// Every click area's element by area id, in wire order, collapsed areas included: the k-th
    /// area with an id keeps the k-th element with that id while it moves, is relabelled or
    /// collapses, so VoiceOver's focus stays on it.
    private var clickAreaElements: [Int: [NativeClickAreaElement]] = [:]
    /// The click-area elements listed to VoiceOver, in order.
    private var listedClickAreaElements: [NativeClickAreaElement] = []
    private let scrollLayoutHandOver: NativeScrollLayoutHandOver
    /// The measurements the current tree was refined from, so a settled layout stops re-resolving.
    private var appliedMeasurements: [Int: NativeSwiftMeasuredSize] = [:]
    /// Whether the current tree shows `appliedMeasurements`: false when their refinement was
    /// refused.
    private var appliedMeasurementsAreShown = true
    private let customComponents: RemoteComposeNativeCustomComponentRegistry
    private let customComponentsRevision: UInt
    private let componentView: NativeComponentView
    /// The host clock layout motion reads: the player's injected clock.
    private let clock: () -> TimeInterval
    private let motionContext = NativeLayoutMotionContext()
    /// AndroidX `RemoteContext.isAnimationEnabled()`: whether a layout change may move a component.
    var layoutAnimationsEnabled: Bool {
      get { motionContext.animationsEnabled }
      set { motionContext.animationsEnabled = newValue }
    }
    /// Whether a component is mid-motion; the player asks for display frames while it is.
    var hasLayoutMotion: Bool { motionContext.hasMotion }
    /// The document's `DrawToBitmap` targets, shared by every canvas in the component tree so a
    /// bitmap id is one target for the whole document, as the core's resource budget counts it.
    private let offscreenTargets: NativeOffscreenTargets
    /// `RC_NATIVE_DUMP_TREE`, read once per process: `environment` rebuilds the whole dictionary on
    /// every access, and `layoutSubviews` runs every frame.
    private static let dumpTreePath = ProcessInfo.processInfo.environment["RC_NATIVE_DUMP_TREE"]
    var contentSizing: RemoteComposeNativePlayerContentSizing {
      didSet {
        guard contentSizing != oldValue else { return }
        setNeedsLayout()
      }
    }
    var fontCompatibility: RemoteComposeAppleFontCompatibility {
      didSet {
        guard fontCompatibility != oldValue else { return }
        componentView.fontCompatibility = fontCompatibility
        setNeedsLayout()
      }
    }

    init(
      document: NativeDocument,
      resources: NativeResourceStore,
      customComponents: RemoteComposeNativeCustomComponentRegistry,
      contentSizing: RemoteComposeNativePlayerContentSizing = .fitDocument,
      fontCompatibility: RemoteComposeAppleFontCompatibility = .standard,
      onGesture: @escaping (Int, NativeSwiftGestureKind, NativeSwiftPointerSample?) -> Void,
      onClickArea: @escaping (Float, Float) -> Void,
      onCustomReturn: @escaping (Int, Int, NativeCustomReturnValue) -> Void,
      onScrollLayout: @escaping (NativeScrollLayoutHandOff) -> Bool,
      onAccessibilityElementsChange: @escaping () -> Void,
      clock: @escaping () -> TimeInterval = { RemoteComposeNativeSystemClock().now() },
      onLayoutMotionStart: @escaping () -> Void = {}
    ) {
      self.document = document
      self.clock = clock
      self.onAccessibilityElementsChange = onAccessibilityElementsChange
      self.resources = resources
      self.customComponents = customComponents
      self.contentSizing = contentSizing
      self.fontCompatibility = fontCompatibility
      self.onClickArea = onClickArea
      scrollLayoutHandOver = NativeScrollLayoutHandOver(deliver: onScrollLayout)
      customComponentsRevision = customComponents.revision
      let offscreenTargets = NativeOffscreenTargets()
      self.offscreenTargets = offscreenTargets
      componentView = NativeComponentView(
        node: document.root,
        images: resources.images,
        fontNames: resources.fontNames,
        offscreenTargets: offscreenTargets,
        customComponents: customComponents,
        motionContext: motionContext,
        onGesture: onGesture,
        onCustomReturn: onCustomReturn)
      motionContext.onMotionStart = onLayoutMotionStart
      componentView.fontCompatibility = fontCompatibility
      super.init(frame: .zero)
      isOpaque = false
      backgroundColor = .clear
      addSubview(componentView)
      let click = UITapGestureRecognizer(target: self, action: #selector(handleClickArea(_:)))
      click.cancelsTouchesInView = false
      addGestureRecognizer(click)
      isAccessibilityElement = false
      publishAccessibilityElements()
      accessibilityIdentifier = "rc-native-document"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("init(coder:) is not supported")
    }

    /// `sessionChanged`: the document comes from a new session, which has no scroll layout yet.
    func update(
      document: NativeDocument,
      resources: NativeResourceStore,
      customComponents: RemoteComposeNativeCustomComponentRegistry,
      sessionChanged: Bool = false
    ) -> Bool {
      guard
        self.customComponents === customComponents,
        customComponentsRevision == customComponents.revision
      else { return false }
      guard componentView.canUpdate(with: document.root) else { return false }
      let outcome = componentView.update(
        node: document.root, images: resources.images, fontNames: resources.fontNames)
      self.document = document
      self.resources = resources
      appliedMeasurements = [:]
      appliedMeasurementsAreShown = true
      if sessionChanged { scrollLayoutHandOver.forget() }
      let listedClickAreasChanged = publishAccessibilityElements()
      if outcome == .updatedElements || listedClickAreasChanged { onAccessibilityElementsChange() }
      setNeedsLayout()
      return true
    }

    @objc private func handleClickArea(_ recognizer: UITapGestureRecognizer) {
      guard recognizer.state == .recognized, !document.clickAreas.isEmpty else { return }
      let point = recognizer.location(in: componentView)
      let x = Float(point.x)
      let y = Float(point.y)
      guard document.clickAreas.contains(where: { $0.contains(x: x, y: y) }) else { return }
      onClickArea(x, y)
    }

    /// The document is the one accessibility container: every semantic element it lists names it as
    /// its container, so VoiceOver and XCUITest walk the same parent chain they enumerate.
    ///
    /// Layout republishes it too, through the component views' refresh, because a container that
    /// hides or restores a child at layout changes which elements are listed.
    /// - Returns: Whether a click-area element was listed or unlisted.
    @discardableResult
    func publishAccessibilityElements() -> Bool {
      let elements = componentView.accessibilityOrder
      for case let element as NativeSemanticElement in elements {
        element.accessibilityContainer = self
      }
      let areas = document.clickAreas
      let paired = Self.pairedElements(for: areas, previous: clickAreaElements) { area in
        let element = NativeClickAreaElement(owner: componentView, area: area) {
          [weak self] area in
          self?.onClickArea((area.left + area.right) / 2, (area.top + area.bottom) / 2)
        }
        element.accessibilityContainer = self
        return element
      }
      for (element, area) in zip(paired, areas) { element.area = area }
      clickAreaElements = Dictionary(grouping: paired, by: \.area.id)
      let listed = zip(areas, paired).filter { area, _ in
        area.right > area.left && area.bottom > area.top
      }.map(\.1)
      let listedChanged = !listed.elementsEqual(listedClickAreaElements, by: ===)
      listedClickAreaElements = listed
      accessibilityElements = elements + listed
      return listedChanged
    }

    /// Pairs each area with the element the same occurrence of its id had in `previous`, or with a
    /// new one from `make`. Reads each previous element at most once, never moving one, so the
    /// cost is linear in the areas however many share an id.
    private static func pairedElements<Elements: RandomAccessCollection>(
      for areas: [NativeSwiftClickAreaSnapshot], previous: [Int: Elements],
      make: (NativeSwiftClickAreaSnapshot) -> Elements.Element
    ) -> [Elements.Element] {
      var occurrences: [Int: Int] = [:]
      return areas.map { area in
        let occurrence = occurrences[area.id, default: 0]
        occurrences[area.id] = occurrence + 1
        guard let elements = previous[area.id], occurrence < elements.count else {
          return make(area)
        }
        return elements[elements.index(elements.startIndex, offsetBy: occurrence)]
      }
    }

    private final class NativeClickAreaElement: UIAccessibilityElement {
      private weak var owner: UIView?
      var area: NativeSwiftClickAreaSnapshot {
        didSet { accessibilityLabel = Self.label(of: area) }
      }
      private let activate: (NativeSwiftClickAreaSnapshot) -> Void

      init(
        owner: UIView, area: NativeSwiftClickAreaSnapshot,
        activate: @escaping (NativeSwiftClickAreaSnapshot) -> Void
      ) {
        self.owner = owner
        self.area = area
        self.activate = activate
        super.init(accessibilityContainer: owner)
        accessibilityLabel = Self.label(of: area)
        accessibilityTraits = .button
      }

      private static func label(of area: NativeSwiftClickAreaSnapshot) -> String {
        area.contentDescription ?? area.metadata ?? "Action"
      }

      override var accessibilityFrame: CGRect {
        get {
          guard let owner, owner.window != nil else { return .zero }
          let frame = CGRect(
            x: CGFloat(area.left), y: CGFloat(area.top),
            width: CGFloat(area.right - area.left), height: CGFloat(area.bottom - area.top))
          return UIAccessibility.convertToScreenCoordinates(frame, in: owner)
        }
        set {}
      }

      override func accessibilityActivate() -> Bool {
        activate(area)
        return true
      }
    }

    func measuredSize(fitting size: CGSize) -> CGSize {
      guard document.size.width > 0, document.size.height > 0 else { return .zero }
      let targetWidth = (size.width.isFinite && size.width > 0) ? size.width : document.size.width
      switch contentSizing {
      case .fitDocument:
        let scale = targetWidth / document.size.width
        let height = ceil(document.size.height * scale)
        if size.height.isFinite, size.height > 0, height > size.height {
          let fitScale = size.height / document.size.height
          return CGSize(width: ceil(document.size.width * fitScale), height: size.height)
        }
        return CGSize(width: targetWidth, height: height)
      case .wrapContent:
        let availableHeight: CGFloat
        if size.height.isFinite, size.height > 0 {
          availableHeight = size.height
        } else {
          availableHeight =
            componentView.fillsParentHeight ? document.size.height : .greatestFiniteMagnitude
        }
        componentView.layoutDensityScale = NativeDensityPolicy.layoutDensityScale(
          androidCompatibility: document.androidCompatibility,
          playbackDensityScale: 1)
        componentView.documentScale = 1
        componentView.layoutDirection =
          effectiveUserInterfaceLayoutDirection == .rightToLeft ? .rightToLeft : .leftToRight
        let contentHeight = componentView.measuredContentHeight(
          in: CGSize(width: targetWidth, height: availableHeight))
        let resolvedHeight = contentHeight > 0 ? contentHeight : document.size.height
        return CGSize(width: targetWidth, height: ceil(resolvedHeight))
      }
    }

    /// Moves every component that is mid-motion to where it is now: one display frame.
    func advanceLayoutMotions() {
      motionContext.advance(componentView, at: clock())
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      // One clock reading for the whole pass, as AndroidX reads `currentTime` once per frame.
      motionContext.now = clock()
      guard document.size.width > 0, document.size.height > 0 else {
        componentView.transform = .identity
        componentView.frame = bounds
        return
      }
      if contentSizing == .wrapContent {
        componentView.transform = .identity
        componentView.layoutDensityScale = NativeDensityPolicy.layoutDensityScale(
          androidCompatibility: document.androidCompatibility,
          playbackDensityScale: 1)
        componentView.documentScale = 1
        componentView.layoutDirection =
          effectiveUserInterfaceLayoutDirection == .rightToLeft ? .rightToLeft : .leftToRight
        componentView.frame = bounds
      } else {
        let root = NativeRootTransform.resolve(
          document: document.size,
          viewport: bounds.size,
          sizing: document.rootSizing,
          mode: document.rootMode,
          alignment: document.rootAlignment)
        componentView.transform = .identity
        componentView.layoutDensityScale = NativeDensityPolicy.layoutDensityScale(
          androidCompatibility: document.androidCompatibility,
          playbackDensityScale: root.scaleX > 0 ? 1 / root.scaleX : 1)
        componentView.bounds = CGRect(origin: .zero, size: document.size)
        componentView.center = CGPoint(
          x: root.translateX + document.size.width * root.scaleX / 2,
          y: root.translateY + document.size.height * root.scaleY / 2)
        componentView.transform = CGAffineTransform(scaleX: root.scaleX, y: root.scaleY)
        componentView.documentScale = 1
        componentView.layoutDirection =
          effectiveUserInterfaceLayoutDirection == .rightToLeft ? .rightToLeft : .leftToRight
      }
      // A scroll's extents exist only once its children are arranged in this pass.
      if document.measuresScrolls { componentView.layoutIfNeeded() }
      refineBoundGeometry()
      if var path = Self.dumpTreePath {
        if !path.hasPrefix("/") {
          let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)
          path = documents.first.map { $0.appendingPathComponent(path).path } ?? path
        }
        var lines: [String] = []
        componentView.dumpTree(depth: 0, into: &lines)
        let text = lines.joined(separator: "\n") + "\n"
        if let existing = FileHandle(forWritingAtPath: path) {
          existing.seekToEndOfFile()
          existing.write(Data(text.utf8))
          try? existing.close()
        } else {
          try? text.write(toFile: path, atomically: true, encoding: .utf8)
        }
      }
    }

    /// Offers the scroll layout again on the next pass, asking for a frame: a layout or frame the
    /// player had queued may have been dropped with the session's pending work.
    func offerScrollLayoutAgain() {
      scrollLayoutHandOver.forget(askingForAFrame: true)
      setNeedsLayout()
    }

    /// Re-resolves the document against the geometry its components were just laid out at.
    ///
    /// A document may bind a component's measured size to a float and derive geometry from it — an
    /// icon scaled by `componentWidth / 24`, say. The core has to resolve that binding before layout
    /// exists, and its estimate cannot match a host that applies density scaling and layout rules
    /// the core does not model. So the first pass draws from an estimate and this corrects it from
    /// the real thing.
    ///
    /// Once per layout, and only while the sizes keep changing. A refinement can change a size —
    /// that is the point — so this would otherwise oscillate; comparing against the sizes the
    /// current tree was built from is what terminates it.
    private func refineBoundGeometry() {
      guard !document.boundComponents.isEmpty, document.sessionCopy != nil else { return }
      var measured: [Int: NativeSwiftMeasuredSize] = [:]
      componentView.collectMeasuredSizes(of: document.boundComponents, into: &measured)
      // Only a settled layout is handed over: an unrefined pass measures the estimate's extents,
      // and handing those over too would make the live session alternate between the two.
      guard measured != appliedMeasurements else {
        scrollLayoutHandOver.offer(measured, isShown: appliedMeasurementsAreShown)
        return
      }
      // A frame laid out to the extents its session held is settled as it is: no refinement.
      guard !document.isResolved(from: measured) else {
        appliedMeasurements = measured
        appliedMeasurementsAreShown = true
        scrollLayoutHandOver.offer(measured, isShown: true)
        return
      }
      guard let refined = document.refined(measuredComponents: measured),
        componentView.canUpdate(with: refined.root)
      else {
        // Remember what was measured even when the refinement is refused, so a document whose
        // refinement cannot be applied is not re-measured on every single layout pass. The live
        // session then sends a frame with the extents, since this one cannot show them.
        appliedMeasurements = measured
        appliedMeasurementsAreShown = false
        scrollLayoutHandOver.offer(measured, isShown: false)
        return
      }
      appliedMeasurements = measured
      appliedMeasurementsAreShown = true
      document = refined
      // Republished, and VoiceOver told, only when an element was created or dropped.
      if componentView.update(
        node: refined.root, images: resources.images, fontNames: resources.fontNames)
        == .updatedElements
      {
        publishAccessibilityElements()
        onAccessibilityElementsChange()
      }
      setNeedsLayout()
    }
  }

  /// One UIView per Remote Compose component, with a deliberately small frame-based implementation
  /// of Box, Row, and Column. Structural content wrappers remain visible in the UIKit hierarchy but
  /// are transparent to layout.
  final class NativeComponentView: UIView, UIGestureRecognizerDelegate,
    @preconcurrency NativeLayoutItem
  {
    private(set) var node: NativeNode
    // The helpers: what the component shows this frame. Rebuilt in place when a frame changes
    // their shape; the view itself lives as long as its component (AndroidX `Component`).
    private var canvasView: NativeCanvasView?
    private var textLabels: [NativeTextLabel] = []
    private var imageViews: [NativeImageView] = []
    private var customView: NativeCustomComponentView?
    private(set) var componentChildren: [NativeComponentView]
    private var semanticElement: NativeSemanticElement?
    /// The document's offscreen targets and resources, for the canvases this view adds while a
    /// child plays a custom visibility animation.
    private let offscreenTargets: NativeOffscreenTargets
    private var images: [Int: UIImage]
    private var fontNames: [Int: String]
    /// Those canvases, by the child each draws in its place.
    private var visibilityOverlays: [ObjectIdentifier: NativeCanvasView] = [:]
    /// The document's clock and animation switch, shared by all its component views.
    let motionContext: NativeLayoutMotionContext
    /// The frame its container's layout last gave it, offset modifier removed; nil before its first
    /// layout and while gone (AndroidX `mLayoutX/Y/Width/Height` and `mFirstLayout`).
    var laidOutFrame: CGRect?
    /// The move to `laidOutFrame` it is playing (AndroidX `mComponentAnimation`); `frame` is what it
    /// shows.
    var layoutMotion: NativeSwiftLayoutMotion?
    /// Set on an exiting child while its parent works out where it would sit if it were still
    /// visible: its layout node then reads as visible.
    private var arrangesAsVisible = false
    /// Set while this component is being drawn into another canvas, which must not draw it again
    /// from inside (`DrawContent`'s own processing guard).
    private var isRenderingContent = false
    /// How deeply components are being drawn into one another's canvases.
    private static var contentRenderDepth = 0
    /// Set by a `FitBox` on its alternatives. The reference ignores an alternative's own visibility
    /// modifier (a document switches alternatives with it), so accessibility reads the box's choice
    /// rather than the modifier's.
    private var ignoresOwnVisibility = false
    // Repeated requests with the same constraint occur while rows and flows first determine
    // natural sizes and then place siblings. The cache deliberately keys only identical
    // constraints; a weighted child's final width remains a separate measurement.
    let layoutCache = NativeLayoutSizeCache()
    private let onGesture: (Int, NativeSwiftGestureKind, NativeSwiftPointerSample?) -> Void
    /// The host's custom components, for a custom view rebuilt when a frame names another config.
    private let customComponents: RemoteComposeNativeCustomComponentRegistry
    private let onCustomReturn: (Int, Int, NativeCustomReturnValue) -> Void
    var documentScale: CGFloat = 1 {
      didSet {
        guard documentScale != oldValue else { return }
        invalidatePreferredSizes()
        canvasView?.documentScale = documentScale
        componentChildren.forEach { $0.documentScale = documentScale }
        setNeedsLayout()
      }
    }
    var layoutDensityScale: CGFloat = 1 {
      didSet {
        guard layoutDensityScale != oldValue else { return }
        invalidatePreferredSizes()
        componentChildren.forEach { $0.layoutDensityScale = layoutDensityScale }
        setNeedsLayout()
      }
    }
    var layoutDirection: NativeLayoutDirection = .leftToRight {
      didSet {
        guard layoutDirection != oldValue else { return }
        invalidatePreferredSizes()
        componentChildren.forEach { $0.layoutDirection = layoutDirection }
        setNeedsLayout()
      }
    }
    var fontCompatibility: RemoteComposeAppleFontCompatibility = .standard {
      didSet {
        guard fontCompatibility != oldValue else { return }
        invalidatePreferredSizes()
        canvasView?.fontCompatibility = fontCompatibility
        textLabels.forEach { $0.fontCompatibility = fontCompatibility }
        componentChildren.forEach { $0.fontCompatibility = fontCompatibility }
        setNeedsLayout()
      }
    }

    init(
      node: NativeNode,
      images: [Int: UIImage],
      fontNames: [Int: String],
      offscreenTargets: NativeOffscreenTargets,
      customComponents: RemoteComposeNativeCustomComponentRegistry,
      motionContext: NativeLayoutMotionContext = NativeLayoutMotionContext(),
      onGesture: @escaping (Int, NativeSwiftGestureKind, NativeSwiftPointerSample?) -> Void,
      onCustomReturn: @escaping (Int, Int, NativeCustomReturnValue) -> Void
    ) {
      self.node = node
      self.motionContext = motionContext
      self.onGesture = onGesture
      self.offscreenTargets = offscreenTargets
      self.images = images
      self.fontNames = fontNames
      self.customComponents = customComponents
      self.onCustomReturn = onCustomReturn
      componentChildren = node.children.map {
        NativeComponentView(
          node: $0, images: images, fontNames: fontNames,
          offscreenTargets: offscreenTargets,
          customComponents: customComponents, motionContext: motionContext, onGesture: onGesture,
          onCustomReturn: onCustomReturn)
      }
      super.init(frame: .zero)
      reconcileHelpers(
        with: Self.localContent(for: node, images: images), rebuildsCustomView: true)
      semanticElement = makeSemanticElement()
      isOpaque = false
      backgroundColor = node.backgroundColor ?? .clear
      isHidden = node.visibility == NativeSwiftVisibility.gone
      alpha = node.visibility == NativeSwiftVisibility.invisible ? 0 : 1
      // A scrolled container's children are laid out against their content, which is larger than the
      // viewport by design, so the viewport has to clip them or the overflow paints outside it.
      // A marquee's content is laid out wider than its box, as a scroll's is, so both clip.
      clipsToBounds =
        node.cornerRadius > 0 || node.clipsToBounds || node.scrollDirection != nil
        || node.layout.marquee
      accessibilityIdentifier = nativeComponentAccessibilityIdentifier(
        componentID: node.componentID)
      componentChildren.forEach(addSubview)
      componentChildren.forEach { $0.layer.zPosition = $0.node.zIndex }
      installGestureRecognizers()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("init(coder:) is not supported")
    }

    private func installGestureRecognizers() {
      var doubleTapRecognizer: UITapGestureRecognizer?
      if node.gestureTypes.contains(.doubleTap) {
        let recognizer = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        recognizer.numberOfTapsRequired = 2
        recognizer.delegate = self
        addGestureRecognizer(recognizer)
        doubleTapRecognizer = recognizer
      }
      if node.gestureTypes.contains(.tap) {
        let recognizer = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        recognizer.delegate = self
        if let doubleTapRecognizer { recognizer.require(toFail: doubleTapRecognizer) }
        addGestureRecognizer(recognizer)
      }
      if node.gestureTypes.contains(.longPress) {
        let recognizer = UILongPressGestureRecognizer(
          target: self, action: #selector(handleLongPress(_:)))
        recognizer.delegate = self
        addGestureRecognizer(recognizer)
      }
      let pointerGestures: Set<NativeSwiftGestureKind> = [.touchDown, .touchUp, .touchCancel]
      if node.gestureTypes.contains(where: pointerGestures.contains) {
        let recognizer = UILongPressGestureRecognizer(
          target: self, action: #selector(handlePointerLifecycle(_:)))
        recognizer.minimumPressDuration = 0
        recognizer.allowableMovement = .greatestFiniteMagnitude
        recognizer.delegate = self
        addGestureRecognizer(recognizer)
      }
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
      guard recognizer.state == .recognized else { return }
      onGesture(node.componentID, .tap, pointerSample(recognizer))
    }

    func gestureRecognizer(
      _ gestureRecognizer: UIGestureRecognizer,
      shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
      true
    }

    @objc private func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
      guard recognizer.state == .began else { return }
      onGesture(node.componentID, .longPress, pointerSample(recognizer))
    }

    @objc private func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
      guard recognizer.state == .recognized else { return }
      onGesture(node.componentID, .doubleTap, pointerSample(recognizer))
    }

    @objc private func handlePointerLifecycle(_ recognizer: UILongPressGestureRecognizer) {
      let sample = pointerSample(recognizer)
      switch recognizer.state {
      case .began:
        if node.gestureTypes.contains(.touchDown) {
          onGesture(node.componentID, .touchDown, sample)
        }
      case .ended:
        if node.gestureTypes.contains(.touchUp) { onGesture(node.componentID, .touchUp, sample) }
      case .cancelled, .failed:
        if node.gestureTypes.contains(.touchCancel) {
          onGesture(node.componentID, .touchCancel, sample)
        }
      default: break
      }
    }

    private func pointerSample(
      _ recognizer: UIGestureRecognizer, velocity: CGPoint = .zero
    ) -> NativeSwiftPointerSample {
      let point = recognizer.location(in: self)
      return NativeSwiftPointerSample(
        x: Float(point.x), y: Float(point.y), velocityX: Float(velocity.x),
        velocityY: Float(velocity.y))
    }

    /// Whether `next` is this view's component with the same descendants, so the whole subtree
    /// updates in place: always within a session, and for new bytes that decode to the same tree.
    func canUpdate(with next: NativeNode) -> Bool {
      node.componentID == next.componentID && node.kind == next.kind
        && node.gestureTypes == next.gestureTypes
        && componentChildren.count == next.children.count
        && zip(componentChildren, next.children).allSatisfy { $0.canUpdate(with: $1) }
    }

    /// What an in-place update did.
    enum UpdateOutcome {
      /// `next` is another tree; nothing changed.
      case refused
      /// Updated; VoiceOver lists the same elements.
      case updated
      /// Updated, creating or dropping an element VoiceOver lists.
      case updatedElements
    }

    /// Updates this subtree in place to `next`.
    ///
    /// Callers check `canUpdate` first; a node it rejects changes nothing (a bug, but not one worth
    /// terminating a release build over).
    @discardableResult
    func update(
      node next: NativeNode, images: [Int: UIImage], fontNames: [Int: String]
    ) -> UpdateOutcome {
      guard canUpdate(with: next) else {
        assertionFailure("update(node:) called with a node canUpdate(with:) rejects")
        return .refused
      }
      let elementsChanged = applyUpdate(node: next, images: images, fontNames: fontNames)
      return elementsChanged ? .updatedElements : .updated
    }

    private func applyUpdate(
      node next: NativeNode, images: [Int: UIImage], fontNames: [Int: String]
    ) -> Bool {
      let customConfigChanged = node.custom?.config != next.custom?.config
      // Layout sets a transform only while a graphics layer turns, scales or moves the view.
      if Self.transforms(node.graphicsLayer), !Self.transforms(next.graphicsLayer) {
        layer.transform = CATransform3DIdentity
      }
      node = next
      self.images = images
      self.fontNames = fontNames
      // A FitBox parent sets this again during its layout, exactly as it does on a fresh view.
      ignoresOwnVisibility = false
      invalidatePreferredSizes()
      var elementsChanged = reconcileHelpers(
        with: Self.localContent(for: next, images: images), rebuildsCustomView: customConfigChanged)
      for (child, childNode) in zip(componentChildren, next.children) {
        if child.applyUpdate(node: childNode, images: images, fontNames: fontNames) {
          elementsChanged = true
        }
        child.layer.zPosition = childNode.zIndex
      }
      // After the children: a merging or unlabeled node resolves its label, role and action from
      // its descendants' views, which now hold the new node.
      if (semanticElement != nil) == (next.semanticDescriptor != nil) {
        configureSemanticElement()
      } else {
        let dropped = semanticElement
        semanticElement = makeSemanticElement()
        elementsChanged =
          elementsChanged || dropped?.isAccessibilityElement == true
          || semanticElement?.isAccessibilityElement == true
      }
      backgroundColor = next.backgroundColor ?? .clear
      isHidden = next.visibility == NativeSwiftVisibility.gone
      if isHidden { forgetLayoutPlacement() }
      alpha = next.visibility == NativeSwiftVisibility.invisible ? 0 : 1
      clipsToBounds =
        next.cornerRadius > 0 || next.clipsToBounds || next.scrollDirection != nil
        || next.layout.marquee
      setNeedsLayout()
      return elementsChanged
    }

    /// Brings the helpers to `local` and the node's custom component. A kind of helper whose count
    /// still fits is updated in place; only a kind whose count changed is rebuilt, and the custom
    /// view when `rebuildsCustomView`.
    /// - Returns: Whether a rebuilt helper was or is an element listed to VoiceOver.
    @discardableResult
    private func reconcileHelpers(with local: LocalContent, rebuildsCustomView: Bool) -> Bool {
      var elementsChanged = false
      var rebuiltHelper = false
      if (canvasView != nil) == !local.drawing.isEmpty {
        canvasView?.update(commands: local.drawing, images: images, fontNames: fontNames)
      } else {
        rebuiltHelper = true
        canvasView?.removeFromSuperview()
        canvasView =
          local.drawing.isEmpty
          ? nil
          : NativeCanvasView(
            commands: local.drawing, images: images, fontNames: fontNames,
            offscreenTargets: offscreenTargets)
        canvasView?.owner = self
        canvasView?.documentScale = documentScale
        canvasView?.fontCompatibility = fontCompatibility
      }
      if textLabels.count == local.text.count {
        for (label, text) in zip(textLabels, local.text) {
          label.update(command: text.command, commandIndex: text.commandIndex, fontNames: fontNames)
        }
      } else {
        elementsChanged = textLabels.contains(where: \.isAccessibilityElement)
        rebuiltHelper = true
        for label in textLabels { label.removeFromSuperview() }
        textLabels = local.text.map {
          NativeTextLabel(
            componentID: node.componentID, commandIndex: $0.commandIndex, command: $0.command,
            fontNames: fontNames)
        }
        for label in textLabels { label.fontCompatibility = fontCompatibility }
        elementsChanged =
          elementsChanged || textLabels.contains(where: \.isAccessibilityElement)
      }
      if imageViews.count == local.images.count {
        for (imageView, item) in zip(imageViews, local.images) {
          imageView.update(
            image: item.image, draw: item.draw, alpha: item.alpha,
            filterQuality: item.filterQuality)
        }
      } else {
        let hadElements = imageViews.contains(where: \.isAccessibilityElement)
        rebuiltHelper = true
        for imageView in imageViews { imageView.removeFromSuperview() }
        imageViews = local.images.map {
          NativeImageView(
            image: $0.image, draw: $0.draw, alpha: $0.alpha, filterQuality: $0.filterQuality)
        }
        elementsChanged =
          elementsChanged || hadElements || imageViews.contains(where: \.isAccessibilityElement)
      }
      if !rebuildsCustomView {
        if let custom = node.custom { customView?.update(custom) }
      } else {
        elementsChanged = elementsChanged || customView != nil
        rebuiltHelper = true
        customView?.removeFromSuperview()
        customView = node.custom.flatMap {
          NativeCustomComponentView(
            snapshot: $0, componentID: node.componentID, registry: customComponents,
            onReturn: onCustomReturn)
        }
        elementsChanged = elementsChanged || customView != nil
      }
      if rebuiltHelper {
        for (index, helper) in helpers.enumerated()
        where index >= subviews.count || subviews[index] !== helper {
          insertSubview(helper, at: index)
        }
      }
      return elementsChanged
    }

    /// The canvas, text labels, image views and custom view, back to front.
    private var helpers: [UIView] {
      [canvasView].compactMap { $0 } + textLabels + imageViews + [customView].compactMap { $0 }
    }

    /// What a node shows through its helpers: a text component's text commands become labels and
    /// an image component's bitmaps image views, and every other command draws on the canvas.
    private typealias LocalContent = (
      drawing: [NativeDrawCommand], text: [(commandIndex: Int, command: NativeDrawCommand)],
      images: [(image: UIImage, draw: NativeImageDraw, alpha: CGFloat, filterQuality: Int?)]
    )

    private static func localContent(
      for node: NativeNode,
      images: [Int: UIImage]
    ) -> LocalContent {
      let promotesText = node.kind == .text
      let promotesImage = node.kind == .image
      let drawing = node.commands.filter {
        !(promotesText && $0.kind == NativeSwiftDrawKind.text)
          && !(promotesImage && $0.kind == NativeSwiftDrawKind.bitmap)
      }
      let text =
        promotesText
        ? node.commands.enumerated().filter { $0.element.kind == NativeSwiftDrawKind.text }
          .map { (commandIndex: $0.offset, command: $0.element) } : []
      let imageItems =
        promotesImage
        ? node.commands.compactMap {
          command -> (UIImage, NativeImageDraw, CGFloat, Int?)? in
          guard command.kind == NativeSwiftDrawKind.bitmap, let draw = command.image,
            let image = images[draw.imageID]
          else { return nil }
          return (image, draw, command.alpha, command.filterQuality)
        } : []
      return (drawing, text, imageItems)
    }

    var accessibilityOrder: [Any] {
      // The *effective* state, not the document's field: a FitBox displays an alternative whose own
      // visibility modifier is GONE, and a displayed button has to be reachable by VoiceOver rather
      // than filtered out by the modifier the box deliberately ignored.
      guard !isHidden, alpha > 0.01 else { return [] }
      let descendants = componentChildren.flatMap(\.accessibilityOrder)
      let local: [Any] =
        textLabels.filter(\.isAccessibilityElement).map { $0 as Any }
        + imageViews.filter(\.isAccessibilityElement).map { $0 as Any }
        + (customView.map { [$0 as Any] } ?? [])
      guard let semanticElement, let descriptor = semanticBehavior?.descriptor else {
        return local + descendants
      }
      let owner = semanticElement.isAccessibilityElement ? [semanticElement] : []
      return descriptor.hidesDescendants ? owner : owner + local + descendants
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
      guard isUserInteractionEnabled, !isHidden, alpha > 0.01 else { return nil }
      let isInside = self.point(inside: point, with: event)
      if clipsToBounds, !isInside { return nil }
      if clipsToBounds, layer.cornerRadius > 0,
        !UIBezierPath(roundedRect: bounds, cornerRadius: layer.cornerRadius).contains(point)
      {
        return nil
      }

      // Core Animation zPosition controls painting, while UIView.hitTest normally only observes
      // subview insertion order. Follow the rendered ordering explicitly so overlapping Remote
      // Compose components activate the same top-most component that the user sees.
      let frontToBack = componentChildren.enumerated().sorted { left, right in
        if left.element.layer.zPosition == right.element.layer.zPosition {
          return left.offset > right.offset
        }
        return left.element.layer.zPosition > right.element.layer.zPosition
      }
      for (_, child) in frontToBack {
        if let hit = child.hitTest(convert(point, to: child), with: event) { return hit }
      }
      if isInside, let customView,
        let hit = customView.hitTest(convert(point, to: customView), with: event)
      {
        return hit
      }
      return isInside && !node.gestureTypes.isEmpty ? self : nil
    }

    /// MODIFIER_GRAPHICS_LAYER's 2D attributes.
    ///
    /// The origin is the part that needed deciding. No document on the catalog sheet carries
    /// `TRANSFORM_ORIGIN`, so the default decides every transform on it, and the declared
    /// `remote-core` default -- 0, the top-left -- is not what any AndroidX lane actually draws for
    /// an absent attribute. The core reports an absent origin as the centre (0.5, 0.5), and
    /// `graphicsLayerTransformOrigin` below carries the derivation and the measurement.
    ///
    /// CALayer applies `transform` about its own anchor point, so the document's origin has to be
    /// folded into the matrix rather than assumed. For a linear part S and an anchor at A, the
    /// transform that behaves as if applied about p is S with a translation of (I - S)(p - A).
    /// Recomputed from `bounds` on every layout pass, so it stays correct through resizes and
    /// never compounds.
    ///
    /// ### The transform origin
    ///
    /// The snapshot carries `TRANSFORM_ORIGIN_X`/`_Y` (ids 5/6) as fractions of the component's
    /// size, the way Compose's `TransformOrigin` reads them, and 0 when the document does not
    /// state one.
    ///
    /// That is `remote-core`'s declared default and what AndroidX's embedded Compose player reads.
    /// This used to centre an absent origin (#155, #153), because writers before androidx-main
    /// `4969cdd96c6` omitted the attribute at `0.5f`. The current writer writes a centre origin
    /// explicitly and omits only `0f`, so the players now follow AndroidX rather than guess.
    private static func graphicsLayerTransformOrigin(
      of graphicsLayer: NativeSwiftGraphicsLayerSnapshot, in size: CGSize
    ) -> CGPoint {
      CGPoint(
        x: CGFloat(graphicsLayer.transformOriginX) * size.width,
        y: CGFloat(graphicsLayer.transformOriginY) * size.height)
    }

    /// Whether `graphicsLayer` gives the view a transform at layout.
    private static func transforms(_ graphicsLayer: NativeSwiftGraphicsLayerSnapshot?) -> Bool {
      graphicsLayer.map { !$0.isIdentity } ?? false
    }

    private func applyGraphicsLayer() {
      guard let graphicsLayer = node.graphicsLayer, !graphicsLayer.isIdentity else {
        layer.allowsGroupOpacity = true
        layer.shouldRasterize = false
        return
      }
      let anchor = CGPoint(
        x: layer.anchorPoint.x * bounds.width, y: layer.anchorPoint.y * bounds.height)
      let linear = CGAffineTransform(
        rotationAngle: CGFloat(graphicsLayer.rotationZ) * .pi / 180
      ).scaledBy(x: CGFloat(graphicsLayer.scaleX), y: CGFloat(graphicsLayer.scaleY))
      let origin = Self.graphicsLayerTransformOrigin(of: graphicsLayer, in: bounds.size)
      let dx = origin.x - anchor.x, dy = origin.y - anchor.y
      let originX = dx - (linear.a * dx + linear.c * dy)
      let originY = dy - (linear.b * dx + linear.d * dy)
      layer.transform = CATransform3DMakeAffineTransform(
        linear.concatenating(
          CGAffineTransform(
            translationX: originX + CGFloat(graphicsLayer.translationX),
            y: originY + CGFloat(graphicsLayer.translationY))))
      if graphicsLayer.alpha != 1, node.visibility != NativeSwiftVisibility.invisible {
        alpha = CGFloat(max(0, min(1, graphicsLayer.alpha)))
      }
      switch graphicsLayer.compositingStrategy {
      case NativeSwiftCompositingStrategy.offscreen:
        layer.allowsGroupOpacity = true
        layer.shouldRasterize = true
        layer.rasterizationScale = max(traitCollection.displayScale, 1)
      case NativeSwiftCompositingStrategy.modulateAlpha:
        layer.allowsGroupOpacity = false
        layer.shouldRasterize = false
      default:
        layer.allowsGroupOpacity = true
        layer.shouldRasterize = false
      }
    }

    /// The laid-out size of each named component, gathered from this subtree.
    /// This view's size, when layout actually gave it one.
    ///
    /// Empty bounds mean layout never sized this view — a structural view is flattened into its
    /// parent's arrangement and never given a frame. Real bounds are trusted whether the view is
    /// structural or not: distrusting them cost twelve exact matches when tried, because plenty of
    /// structural views are sized perfectly well and only the unsized ones need an ancestor's size.
    private var laidOutSize: CGSize? {
      let size = arrangementBounds.size
      return size.width > 0 && size.height > 0 ? size : nil
    }

    /// Prints this subtree's laid-out geometry, for comparing against the reference player's.
    ///
    /// Gated on `RC_NATIVE_DUMP_TREE` because it is a diagnostic, not a feature: the reference
    /// publishes the same information through Compose semantics, and the two dumps side by side are
    /// how a layout divergence gets localised to one component.
    func dumpTree(depth: Int, into lines: inout [String]) {
      let indent = String(repeating: "  ", count: depth)
      let f = frame
      lines.append(
        "\(indent)id=\(node.componentID) \(node.kind) "
          + "pos=(\(Int(f.minX)),\(Int(f.minY))) size=\(Int(f.width))x\(Int(f.height))"
          + " w=\(node.widthType)/\(node.widthValue) h=\(node.heightType)/\(node.heightValue)"
          + " wIn=\(node.minimumWidth)..\(String(describing: node.maximumWidth))"
          + " hIn=\(node.minimumHeight)..\(String(describing: node.maximumHeight))"
          + " structural=\(isStructural)")
      for child in componentChildren { child.dumpTree(depth: depth + 1, into: &lines) }
    }

    /// What the last layout measured of this scroll; nil for a component that does not scroll.
    private var scrollMeasurement: NativeSwiftScrollMeasurement?

    func collectMeasuredSizes(
      of wanted: Set<Int>, into result: inout [Int: NativeSwiftMeasuredSize],
      inherited: CGSize? = nil
    ) {
      if node.visibility == NativeSwiftVisibility.gone, !ignoresOwnVisibility {
        if wanted.contains(node.componentID) {
          result[node.componentID] = NativeSwiftMeasuredSize(width: 0, height: 0)
        }
        return
      }
      if wanted.contains(node.componentID) {
        // A structural view is transparent to layout: its children are flattened into its parent's
        // arrangement and it is never given a frame of its own, so its bounds are not a size. The
        // size such a component *has* is the area it was flattened into, which is the nearest
        // ancestor that layout did size. Reporting its own empty bounds instead resolves the binding
        // to zero, and a scale of zero draws exactly as little as the pre-layout estimate did.
        let measurable = laidOutSize ?? inherited
        if let measurable {
          result[node.componentID] = NativeSwiftMeasuredSize(
            width: Float(measurable.width), height: Float(measurable.height),
            scroll: scrollMeasurement)
        }
      }
      let forChildren = laidOutSize ?? inherited
      for child in componentChildren {
        child.collectMeasuredSizes(of: wanted, into: &result, inherited: forChildren)
      }
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      applyGraphicsLayer()
      layer.cornerRadius = min(
        node.cornerRadius * layoutUnitScale,
        max(min(bounds.width, bounds.height) / 2, 0))
      canvasView?.frame = bounds
      prepareStructuralChildren()
      if isStructural {
        updateStructuralSemanticFrames()
        updateVisibilityTransitions()
        return
      }

      switch node.kind {
      case .text:
        textLabels.forEach {
          $0.layoutInComponent(
            bounds: bounds, documentScale: documentScale,
            layoutDensityScale: layoutDensityScale, layoutDirection: layoutDirection)
        }
      case .image: imageViews.forEach { $0.frame = bounds }
      case .custom: customView?.frame = bounds
      // Rows, columns, flows, boxes, FitBoxes and the root: the shared engine decides, this view
      // only writes the result onto its children.
      default:
        apply(layoutEngine.arrange(self, in: arrangementBounds))
        placeUnplacedExits()
      }
      semanticElement?.frameInOwner = bounds
      updateStructuralSemanticFrames()
      updateVisibilityTransitions()
    }

    // MARK: Custom visibility animations

    /// Gives an exiting child that layout has never placed — a tree built from a snapshot already
    /// mid-exit — the frame it would have had while visible, which is where its space was. Layout
    /// leaves a GONE child where it last placed it, so a child it placed before keeps that frame;
    /// its siblings keep the arrangement in which its space has closed.
    private func placeUnplacedExits() {
      let exits = componentChildren.filter {
        $0.bounds.isEmpty && $0.node.visibilityTransition.map { !$0.isEntering } == true
      }
      guard !exits.isEmpty else { return }
      // Under measure version 5 the engine keeps this container's measurement, and what it
      // commits to each child, across passes: the visible pass must neither reuse the real one nor
      // be kept in its place.
      let compositional = layoutEngine.usesCompositionalMeasure(node.layout)
      let items = [self] + flattenedLayoutItems + exits
      let committed = items.map(\.layoutCache.committed)
      func forgetCompositionalMeasurements() {
        guard compositional else { return }
        layoutCache.removeAll()
        for exit in exits { exit.layoutCache.removeAll() }
      }
      forgetCompositionalMeasurements()
      for child in exits { child.arrangesAsVisible = true }
      defer {
        for child in exits { child.arrangesAsVisible = false }
        forgetCompositionalMeasurements()
        if compositional {
          for (item, key) in zip(items, committed) { item.layoutCache.committed = key }
        }
      }
      let visible = layoutEngine.arrange(self, in: arrangementBounds)
      for placement in visible.placements where exits.contains(where: { $0 === placement.item }) {
        placement.item.frame = placement.frame
      }
    }

    /// Draws each child playing a custom visibility animation through a canvas laid over this view,
    /// in this view's space, in the child's place: the child itself is hidden from the screen and
    /// drawn into that canvas. The child keeps the bounds layout last gave it, which is where an
    /// exiting child's space was. Called after the children are placed, so the function sees the
    /// bounds of this frame.
    private func updateVisibilityTransitions() {
      var playing: Set<ObjectIdentifier> = []
      for child in componentChildren {
        guard let transition = child.node.visibilityTransition else { continue }
        let key = ObjectIdentifier(child)
        playing.insert(key)
        let overlay: NativeCanvasView
        if let existing = visibilityOverlays[key] {
          overlay = existing
        } else {
          overlay = NativeCanvasView(
            commands: [], images: images, fontNames: fontNames, offscreenTargets: offscreenTargets)
          overlay.accessibilityIdentifier = "rc-native-visibility-\(child.node.componentID)"
          visibilityOverlays[key] = overlay
          insertSubview(overlay, aboveSubview: child)
        }
        overlay.frame = bounds
        overlay.documentScale = documentScale
        // The child's own order among its siblings, just above it.
        overlay.layer.zPosition = child.layer.zPosition
        child.isHidden = true
        child.layoutIfNeeded()
        overlay.showVisibilityTransition(
          of: child,
          commands: Self.visibilityCommands(transition, of: child, documentScale: documentScale),
          images: images, fontNames: fontNames)
      }
      for (key, overlay) in visibilityOverlays where !playing.contains(key) {
        overlay.removeFromSuperview()
        visibilityOverlays[key] = nil
      }
    }

    /// What a child's overlay draws this frame: nothing while an `after` enter waits, the child as
    /// it is (nil) while an `after` exit holds or when its side has no function or the function
    /// cannot be evaluated, and otherwise the function's drawing for the child's bounds.
    private static func visibilityCommands(
      _ transition: NativeSwiftVisibilityTransitionSnapshot, of child: NativeComponentView,
      documentScale: CGFloat
    ) -> [NativeDrawCommand]? {
      switch transition.phase {
      case .waiting: return []
      case .holding: return nil
      case .playing:
        guard let function = transition.function else { return nil }
        let frame = child.documentFrame(documentScale: documentScale)
        // A function that cannot be evaluated degrades to the reference's own fallback for a
        // missing one: the component as it is.
        guard
          let commands = try? function.commands(
            x: Float(frame.minX), y: Float(frame.minY), width: Float(frame.width),
            height: Float(frame.height))
        else { return nil }
        return commands.map(NativeDrawCommand.init)
      }
    }

    /// The topmost component view of this document.
    var rootComponentView: NativeComponentView {
      var root = self
      while let parent = root.superview as? NativeComponentView { root = parent }
      return root
    }

    /// The component `id` names in this subtree.
    func descendant(withID id: Int) -> NativeComponentView? {
      if node.componentID == id { return self }
      for child in componentChildren {
        if let found = child.descendant(withID: id) { return found }
      }
      return nil
    }

    /// This component's bounds in its parent, in document units: its untransformed frame, as the
    /// reference's `getX`, `getY`, `getWidth` and `getHeight` read without its graphics layer.
    func documentFrame(documentScale: CGFloat) -> CGRect {
      let scale = documentScale > 0 ? documentScale : 1
      let size = bounds.size
      return CGRect(
        x: (center.x - size.width * layer.anchorPoint.x) / scale,
        y: (center.y - size.height * layer.anchorPoint.y) / scale,
        width: size.width / scale, height: size.height / scale)
    }

    /// Draws this component as it displays — whether or not it is on screen, and at its shown
    /// opacity — into `context`, whose units are document units, with its top-left corner at
    /// `origin`.
    ///
    /// Core Animation renders the layer tree as it stands. The component is shown for exactly the
    /// render, inside a transaction that animates nothing, because a component playing a custom
    /// visibility animation is hidden from the screen and drawn only here. A component already
    /// being drawn into a canvas is not drawn again from inside itself, and nesting stops at the
    /// reference's function depth.
    func renderContent(in context: CGContext, at origin: CGPoint, documentScale: CGFloat) {
      guard !isRenderingContent,
        Self.contentRenderDepth < NativeSwiftFunctionDefine.maximumExecutionDepth
      else { return }
      isRenderingContent = true
      Self.contentRenderDepth += 1
      defer {
        isRenderingContent = false
        Self.contentRenderDepth -= 1
      }
      Self.displayIfNeeded(layer)
      let scale = documentScale > 0 ? documentScale : 1
      context.saveGState()
      context.translateBy(x: origin.x, y: origin.y)
      context.scaleBy(x: 1 / scale, y: 1 / scale)
      context.translateBy(x: -bounds.minX, y: -bounds.minY)
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      let wasHidden = layer.isHidden
      let opacity = layer.opacity
      layer.isHidden = false
      layer.opacity = node.shownOpacity
      layer.render(in: context)
      layer.isHidden = wasHidden
      layer.opacity = opacity
      CATransaction.commit()
      context.restoreGState()
    }

    /// Brings a hidden subtree's drawn content up to date before it is rendered: Core Animation
    /// does not display a hidden layer for the screen.
    private static func displayIfNeeded(_ layer: CALayer) {
      layer.displayIfNeeded()
      layer.sublayers?.forEach(displayIfNeeded)
    }

    // MARK: NativeLayoutItem

    var layoutNode: NativeLayoutNode {
      guard arrangesAsVisible else { return node.layout }
      var layout = node.layout
      layout.visibility = NativeSwiftVisibility.visible
      return layout
    }

    var layoutChildren: [NativeComponentView] { componentChildren }

    /// What this view draws itself, for the engine's text, image and custom measurements.
    func layoutContentSize(fitting available: CGSize) -> CGSize {
      switch node.kind {
      case .text:
        // Measuring only reads the label, so the scale it is measured at is applied first.
        guard let label = textLabels.first else { return .zero }
        label.apply(documentScale: documentScale, layoutDensityScale: layoutDensityScale)
        return label.preferredSize(maximumWidth: available.width)
      case .image:
        return imageViews.first?.image?.size ?? .zero
      case .custom:
        // A registered custom view can change its fitting size independently of the decoded node
        // (asynchronous content and internal state are both normal), which is why the engine never
        // caches a measurement of it or of any ancestor.
        return customView?.sizeThatFits(available) ?? .zero
      default:
        return .zero
      }
    }

    /// Whether any visible laid-out child (looking through structural wrappers) asks to fill the
    /// available vertical space.
    var fillsParentHeight: Bool {
      NativeLayoutEngine.flattenedLayoutItems(of: self).contains { child in
        NativeSwiftDimensionType.isFill(child.layoutNode.heightType)
      }
    }

    /// The vertical extent of visible laid-out content inside `documentSize`, in document space.
    func measuredContentHeight(in documentSize: CGSize) -> CGFloat {
      guard !isStructural else { return 0 }
      switch node.kind {
      case .text, .image, .custom:
        return layoutContentSize(fitting: documentSize).height
      default:
        let arrangement = layoutEngine.arrange(
          self, in: CGRect(origin: .zero, size: documentSize))
        let hiddenIDs = Set(
          arrangement.visibilityChanges.filter(\.isHidden).map { ObjectIdentifier($0.item) })
        let maxY = arrangement.placements.reduce(CGFloat(0)) { current, placement in
          guard !hiddenIDs.contains(ObjectIdentifier(placement.item)) else { return current }
          return max(current, placement.frame.maxY)
        }
        guard maxY > 0 else { return 0 }
        return maxY + node.layout.padding.bottom * layoutUnitScale
      }
    }

    /// The shared layout engine, at this view's scales and direction. It honours the document's
    /// measure version as the AppKit player does: a version 5 document (the default, or a host's
    /// `defaultMeasureVersion`) measures its modifier chains compositionally, and one that declares
    /// version 4 or earlier keeps the layout it had.
    var layoutEngine: NativeLayoutEngine {
      NativeLayoutEngine(
        context: NativeLayoutContext(
          documentScale: documentScale,
          layoutDensityScale: layoutDensityScale,
          layoutUnitScale: layoutUnitScale,
          dimensionConstraintScale: dimensionConstraintScale,
          layoutDirection: layoutDirection,
          honoursMeasureVersion: true))
    }

    /// Writes an arrangement the engine produced for this container onto its children.
    private func apply(_ arrangement: NativeLayoutArrangement<NativeComponentView>) {
      scrollMeasurement = arrangement.scrollMeasurement
      // Semantic elements resolve from the displayed views, so any change layout makes to what is
      // displayed (a collapsed or restored child, a flow's discarded item, a FitBox's choice) is
      // re-resolved here rather than at the next document update.
      var changedItems: [NativeComponentView] = []
      for change in arrangement.visibilityChanges {
        var changed = false
        if change.item.isHidden != change.isHidden {
          change.item.isHidden = change.isHidden
          changed = true
        }
        if change.isHidden { change.item.forgetLayoutPlacement() }
        if change.resetsAlpha { change.item.alpha = 1 }
        if change.isFitBoxAlternative, !change.item.ignoresOwnVisibility {
          change.item.ignoresOwnVisibility = true
          changed = true
        }
        if changed { changedItems.append(change.item) }
      }
      var containerChanged = false
      if let containerIsHidden = arrangement.containerIsHidden, isHidden != containerIsHidden {
        isHidden = containerIsHidden
        containerChanged = true
      }
      let layoutComputesRan = NativeLayoutEngine.runsLayoutComputes(node.layout)
      for placement in arrangement.placements {
        placement.item.place(at: placement.frame, layoutComputesRan: layoutComputesRan)
      }
      guard !changedItems.isEmpty || containerChanged else { return }
      // An arranged item can sit below a structural wrapper, whose own element also resolves from
      // it, so the path from each changed item up to this container is refreshed too.
      var refreshed = Set<ObjectIdentifier>()
      for item in changedItems {
        var view = item.superview
        while let current = view, current !== self {
          if let component = current as? NativeComponentView,
            refreshed.insert(ObjectIdentifier(component)).inserted
          {
            component.configureSemanticElement()
          }
          view = current.superview
        }
      }
      refreshSemanticElements()
    }

    /// Re-resolves every semantic element from here up: a merging ancestor's label, role and
    /// action come from its displayed descendants. The document then republishes the elements it
    /// lists, since what is displayed decides that too.
    func refreshSemanticElements() {
      var view: UIView? = self
      while let current = view {
        if let component = current as? NativeComponentView {
          component.configureSemanticElement()
        } else if let document = current as? NativeDocumentView {
          document.publishAccessibilityElements()
          return
        }
        view = current.superview
      }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
      super.traitCollectionDidChange(previousTraitCollection)
      guard traitCollection != previousTraitCollection else { return }
      invalidatePreferredSizes()
      setNeedsLayout()
    }

    private func invalidatePreferredSizes() {
      layoutCache.removeAll()
    }

    private var isStructural: Bool {
      NativeLayoutEngine.isStructural(node.layout)
    }

    private var flattenedLayoutItems: [NativeComponentView] {
      NativeLayoutEngine.flattenedLayoutItems(of: self)
    }

    private var layoutUnitScale: CGFloat {
      node.densityBehavior == NativeDensityPolicy.dpBehavior ? layoutDensityScale : documentScale
    }

    /// What `widthIn`/`heightIn` bounds are measured in — see `NativeDensityPolicy`.
    private var dimensionConstraintScale: CGFloat {
      NativeDensityPolicy.dimensionConstraintScale(
        densityBehavior: node.densityBehavior,
        layoutDensityScale: layoutDensityScale,
        documentScale: documentScale)
    }

    private func prepareStructuralChildren() {
      componentChildren.forEach { child in
        if child.isStructural {
          child.frame = bounds
          child.prepareStructuralChildren()
        }
      }
    }

    private func updateStructuralSemanticFrames() {
      componentChildren.forEach { $0.updateStructuralSemanticFrames() }
      guard isStructural, let semanticElement else { return }
      let renderedBounds =
        flattenedLayoutItems
        .filter { !$0.isHidden && $0.alpha > 0.01 }
        .map { convert($0.bounds, from: $0) }
        .filter { !$0.isEmpty && !$0.isNull }
        .reduce(CGRect.null) { $0.union($1) }
      let clippedBounds = renderedBounds.intersection(bounds)
      semanticElement.frameInOwner = clippedBounds.isNull ? .zero : clippedBounds
    }

    private func makeSemanticElement() -> NativeSemanticElement? {
      guard let behavior = semanticBehavior else { return nil }
      let element = NativeSemanticElement(
        owner: self, kind: behavior.descriptor.elementKind, componentID: behavior.componentID)
      configure(element, behavior: behavior)
      return element
    }

    private func configureSemanticElement() {
      guard let semanticElement, let behavior = semanticBehavior else { return }
      configure(semanticElement, behavior: behavior)
    }

    /// Writes the semantics this view resolves from what it and its descendants display onto its
    /// element. Activation dispatches the same tap the pointer path does, for this component or,
    /// for a merging node whose action belongs to a descendant, that descendant's.
    private func configure(
      _ element: NativeSemanticElement, behavior: NativeAccessibilityBehavior
    ) {
      let descriptor = behavior.descriptor
      let onGesture = onGesture
      let action: ((Int) -> Void)? =
        behavior.activatesTap ? { componentID in onGesture(componentID, .tap, nil) } : nil
      element.kind = descriptor.elementKind
      element.componentID = behavior.componentID
      element.action = action
      // An image never gated activation on enablement; every control-backed kind did.
      element.requiresEnabledToActivate = descriptor.elementKind != .image
      element.isEnabled = descriptor.isEnabled
      let label = resolvedSemanticLabel
      let traits = Self.accessibilityTraits(for: descriptor)
      element.isAccessibilityElement =
        label != nil || descriptor.stateDescription != nil || !traits.isEmpty || action != nil
      element.accessibilityLabel = label
      element.accessibilityValue = descriptor.stateDescription
      element.accessibilityTraits = traits
      element.accessibilityIdentifier =
        "rc-native-\(String(describing: descriptor.elementKind))-\(node.componentID)"
    }

    private static func accessibilityTraits(
      for descriptor: NativeAccessibilityDescriptor
    ) -> UIAccessibilityTraits {
      var traits: UIAccessibilityTraits
      switch descriptor.elementKind {
      case .button, .checkbox, .toggle, .radioButton, .tab, .dropdownList: traits = .button
      case .image: traits = .image
      case .picker, .carousel, .generic: traits = []
      }
      if descriptor.isClickable { traits.insert(.button) }
      if !descriptor.isEnabled { traits.insert(.notEnabled) }
      return traits
    }
  }

  /// A component's VoiceOver identity: role, label, value and activation, without a view.
  ///
  /// The document owns every pixel and every pointer gesture, so the semantic node is a plain
  /// accessibility element rather than a control overlaid on the component. It announces the
  /// owning component view's area (the structural union for a flattened component), and activation
  /// dispatches the same tap event the pointer path does.
  private final class NativeSemanticElement: UIAccessibilityElement {
    var kind: NativeAccessibilityElementKind
    var componentID: Int
    var action: ((Int) -> Void)?
    var isEnabled = true
    var requiresEnabledToActivate = true
    /// The area this element announces, in `owner`'s coordinate space.
    var frameInOwner: CGRect = .zero
    private weak var owner: UIView?

    init(owner: UIView, kind: NativeAccessibilityElementKind, componentID: Int) {
      self.owner = owner
      self.kind = kind
      self.componentID = componentID
      super.init(accessibilityContainer: owner)
    }

    /// Resolved on every read so transforms, scrolled ancestors and the document's root scale are
    /// always current; a frame cached in container space would go stale when an ancestor moves
    /// without this component being laid out again.
    override var accessibilityFrame: CGRect {
      get {
        guard let owner, owner.window != nil else { return .zero }
        return UIAccessibility.convertToScreenCoordinates(frameInOwner, in: owner)
      }
      set {}
    }

    override var accessibilityValue: String? {
      get {
        // UISwitch reported its on-state ("0": the overlay was never switched on) whenever the
        // document carried no state description of its own.
        if kind == .toggle, super.accessibilityValue == nil { return "0" }
        return super.accessibilityValue
      }
      set { super.accessibilityValue = newValue }
    }

    override var accessibilityTraits: UIAccessibilityTraits {
      get {
        var traits = super.accessibilityTraits
        if kind == .toggle, #available(iOS 17.0, *) { traits.insert(.toggleButton) }
        return traits
      }
      set { super.accessibilityTraits = newValue }
    }

    override func accessibilityActivate() -> Bool {
      guard !requiresEnabledToActivate || isEnabled, let action else { return false }
      action(componentID)
      return true
    }
  }

  final class NativeImageView: UIImageView {
    private var drawCommand: NativeImageDraw
    private var filterQuality: Int?

    init(image: UIImage, draw: NativeImageDraw, alpha: CGFloat, filterQuality: Int?) {
      drawCommand = draw
      self.filterQuality = filterQuality
      super.init(image: image)
      self.alpha = alpha
      clipsToBounds = true
      contentMode = .redraw
      isAccessibilityElement = draw.contentDescription != nil
      accessibilityLabel = draw.contentDescription
      accessibilityIdentifier = "rc-native-image-\(draw.imageID)"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("init(coder:) is not supported")
    }

    func update(
      image: UIImage, draw: NativeImageDraw, alpha: CGFloat, filterQuality: Int?
    ) {
      guard
        self.image !== image || drawCommand != draw || self.alpha != alpha
          || self.filterQuality != filterQuality
      else { return }
      self.image = image
      drawCommand = draw
      self.filterQuality = filterQuality
      self.alpha = alpha
      isAccessibilityElement = draw.contentDescription != nil
      accessibilityLabel = draw.contentDescription
      accessibilityIdentifier = "rc-native-image-\(draw.imageID)"
      setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
      guard let image else { return }
      let source = CGRect(origin: .zero, size: image.size)
      let destination = NativeImageGeometry.destination(
        source: source,
        destination: bounds,
        scaleType: drawCommand.scaleType,
        scaleFactor: drawCommand.scaleFactor)
      UIGraphicsGetCurrentContext()?.interpolationQuality =
        NativeTexturePolicy.interpolationQuality(forFilterQuality: filterQuality)
      image.draw(in: destination)
    }
  }

  enum NativeTextAttributes {
    static func font(
      for command: NativeDrawCommand,
      scale: CGFloat,
      fontNames: [Int: String] = [:],
      scalesForDynamicType: Bool = false,
      fontCompatibility: RemoteComposeAppleFontCompatibility = .standard
    ) -> UIFont {
      let weightValue = command.textWeight
      let normalizedWeight = min(max((weightValue - 400) / 500, -1), 1)
      let size = max(command.textSize * scale, 1)
      let base = UIFont.systemFont(ofSize: size, weight: UIFont.Weight(rawValue: normalizedWeight))
      var descriptor = base.fontDescriptor
      let familyName = command.textStyle.fontFamilyName
      switch familyName?.lowercased() {
      case "serif", "apple:serif", "apple:new york":
        descriptor = descriptor.withDesign(.serif) ?? descriptor
      case "monospace", "apple:monospaced", "apple:sf mono":
        descriptor = descriptor.withDesign(.monospaced) ?? descriptor
      case "apple:rounded", "apple:sf pro rounded":
        descriptor = descriptor.withDesign(.rounded) ?? descriptor
      case "sans-serif", "default", "apple:system", "apple:sf pro", "apple:sf pro text",
        "apple:sf pro display", nil:
        break
      default:
        if let familyName,
          familyName.lowercased().hasPrefix("apple:"),
          let local = localFontDescriptor(
            familyName: String(familyName.dropFirst("apple:".count)), size: size)
        {
          descriptor = weightedDescriptor(local, weight: weightValue, size: size)
        } else if let design = RemoteComposeAppleFontSubstitution.systemDesign(
          for: familyName, compatibility: fontCompatibility)
        {
          switch design {
          case .default: break
          case .rounded: descriptor = descriptor.withDesign(.rounded) ?? descriptor
          case .serif: descriptor = descriptor.withDesign(.serif) ?? descriptor
          case .monospaced: descriptor = descriptor.withDesign(.monospaced) ?? descriptor
          }
        }
      }
      if let postScriptName = fontNames[command.textStyle.fontFamilyID],
        let embedded = UIFont(name: postScriptName, size: size)
      {
        descriptor = weightedDescriptor(
          embedded.fontDescriptor, weight: weightValue, size: size)
      }
      if command.textStyle.fontStyle == NativeSwiftFontStyle.italic {
        descriptor =
          descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(.traitItalic)) ?? descriptor
      }
      // Last, so a `wght` the document sets overrides the run's weight on a variable face.
      descriptor = withFontSettings(descriptor, command.textStyle.fontSettings)
      let resolved = UIFont(descriptor: descriptor, size: size)
      return scalesForDynamicType ? UIFontMetrics.default.scaledFont(for: resolved) : resolved
    }

    /// `descriptor` with the run's variation axes, where the face declares them, and its OpenType
    /// layout features.
    private static func withFontSettings(
      _ descriptor: UIFontDescriptor, _ settings: [NativeSwiftFontSetting]
    ) -> UIFontDescriptor {
      guard !settings.isEmpty else { return descriptor }
      return RemoteComposeFontSettings.descriptor(
        descriptor as CTFontDescriptor,
        applyingAxes: NativeSwiftFontSettings.axes(settings).map {
          (tag: $0.tag, value: CGFloat($0.value))
        },
        features: NativeSwiftFontSettings.features(settings).map { (tag: $0.tag, value: $0.value) }
      ) as UIFontDescriptor
    }

    private enum ResolvedLocalFont {
      case family(String)
      case postScript(String)
      case missing
    }

    private static let localFontCacheLock = NSLock()
    private nonisolated(unsafe) static var localFontCache: [String: ResolvedLocalFont] = [:]

    /// Resolves an installed Apple font by family or PostScript name without falling back.
    private static func localFontDescriptor(
      familyName: String, size: CGFloat
    ) -> UIFontDescriptor? {
      let key = familyName.lowercased()
      localFontCacheLock.lock()
      let cached = localFontCache[key]
      localFontCacheLock.unlock()

      let resolved: ResolvedLocalFont
      if let cached {
        resolved = cached
      } else if let installedFamily = UIFont.familyNames.first(where: {
        $0.caseInsensitiveCompare(familyName) == .orderedSame
      }) {
        resolved = .family(installedFamily)
        localFontCacheLock.lock()
        localFontCache[key] = resolved
        localFontCacheLock.unlock()
      } else if let postScriptName = UIFont.familyNames.lazy.compactMap({ family in
        UIFont.fontNames(forFamilyName: family).first {
          $0.caseInsensitiveCompare(familyName) == .orderedSame
        }
      }).first {
        resolved = .postScript(postScriptName)
        localFontCacheLock.lock()
        localFontCache[key] = resolved
        localFontCacheLock.unlock()
      } else {
        resolved = .missing
        localFontCacheLock.lock()
        localFontCache[key] = resolved
        localFontCacheLock.unlock()
      }

      switch resolved {
      case .family(let name):
        return UIFontDescriptor(fontAttributes: [.family: name])
      case .postScript(let name):
        return UIFont(name: name, size: size)?.fontDescriptor
      case .missing:
        return nil
      }
    }

    /// A resolved face that keeps the run's weight.
    ///
    /// A document carries its weight on the text run, so a family resolved once is asked for several
    /// weights. Replacing the descriptor with the face wholesale discarded the weight, which made
    /// every run render at the face's default. A variable face expresses the weight through its
    /// `wght` axis; a static instance has no axis to set, so the weight is carried as the bold
    /// symbolic trait instead.
    private static func weightedDescriptor(
      _ descriptor: UIFontDescriptor, weight: CGFloat, size: CGFloat
    ) -> UIFontDescriptor {
      if let varied = RemoteComposeFontVariation.descriptor(
        descriptor as CTFontDescriptor, applyingWeight: weight)
      {
        return varied as UIFontDescriptor
      }
      let existing = CTFontSymbolicTraits(rawValue: descriptor.symbolicTraits.rawValue)
      let traits = RemoteComposeFontVariation.symbolicTraits(
        forWeight: weight, existing: existing)
      guard traits.rawValue != existing.rawValue else { return descriptor }
      return descriptor.withSymbolicTraits(
        UIFontDescriptor.SymbolicTraits(rawValue: traits.rawValue)) ?? descriptor
    }

    static func string(
      for command: NativeDrawCommand,
      font: UIFont,
      scale: CGFloat,
      layoutDirection: UIUserInterfaceLayoutDirection,
      keepingColorAlpha: Bool = false
    ) -> NSAttributedString {
      let paragraph = NSMutableParagraphStyle()
      paragraph.alignment = alignment(
        command.textStyle, layoutDirection: layoutDirection)
      paragraph.lineHeightMultiple = max(command.textStyle.lineHeightMultiplier, 0)
      paragraph.lineSpacing = command.textStyle.lineHeightAdd * scale
      paragraph.hyphenationFactor = command.textStyle.hyphenation > 0 ? 1 : 0
      // Foundation's truncating paragraph modes measure the entire value as one line. UIKit owns
      // last-line truncation through UILabel.lineBreakMode; the attributed paragraph must still
      // wrap when Remote Compose permits multiple lines.
      paragraph.lineBreakMode =
        command.textStyle.maxLines > 1
        ? .byWordWrapping : lineBreakMode(command.textStyle.overflow)
      // The paint alpha replaces the colour's unless the context already carries it.
      let color =
        keepingColorAlpha ? command.color : command.color.withAlphaComponent(command.alpha)
      var attributes: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: color,
        .paragraphStyle: paragraph,
        .kern: command.textStyle.letterSpacing * font.pointSize,
      ]
      if command.textStyle.isUnderlined {
        attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
      }
      if command.textStyle.isStruckThrough {
        attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
      }
      if command.isStroke {
        attributes[.strokeColor] = color
        attributes[.strokeWidth] = NativeTextOnCircle.outlineStrokeWidth(
          strokeWidth: command.strokeWidth, pointSize: font.pointSize)
      }
      return NSAttributedString(string: command.text ?? "", attributes: attributes)
    }

    private static func alignment(
      _ style: NativeTextStyle, layoutDirection: UIUserInterfaceLayoutDirection
    ) -> NSTextAlignment {
      switch NativeTextPolicy.alignment(
        value: style.alignment,
        justified: style.isJustified,
        direction: layoutDirection == .rightToLeft ? .rightToLeft : .leftToRight
      ) {
      case .left: return .left
      case .right: return .right
      case .center: return .center
      case .justified: return .justified
      }
    }

    private static func lineBreakMode(_ overflow: Int) -> NSLineBreakMode {
      switch NativeTextPolicy.lineBreak(overflow: overflow) {
      case .clip: return .byClipping
      case .wordWrap: return .byWordWrapping
      case .tail: return .byTruncatingTail
      case .head: return .byTruncatingHead
      case .middle: return .byTruncatingMiddle
      }
    }
  }

  extension UIColor {
    fileprivate convenience init(remoteComposeARGB value: UInt32) {
      self.init(
        red: CGFloat((value >> 16) & 0xff) / 255,
        green: CGFloat((value >> 8) & 0xff) / 255,
        blue: CGFloat(value & 0xff) / 255,
        alpha: CGFloat((value >> 24) & 0xff) / 255)
    }
  }
#endif
