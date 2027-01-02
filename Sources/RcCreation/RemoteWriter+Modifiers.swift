import RcWireOperations

extension RemoteWriter {
  func writeModifiers(_ modifiers: [RemoteModifierElement]) throws(RemoteEncodingError) {
    // One operation for all of them: AndroidX applies each ComponentVisibility's value when its
    // variable changes (ComponentVisibilityOperation.java:131-145 at AndroidX eea249910d72), so
    // the latest would win.
    let visibilities = modifiers.map(RemoteComponentVisibility.visibility(of:))
    var unwrittenVisibility = RemoteComponentVisibility.combining(visibilities.compactMap { $0 })
    var semantics = Semantics()
    for (modifier, modifierVisibility) in zip(modifiers, visibilities) {
      if semantics.absorb(modifier) { continue }
      if case .tap = modifier { semantics.isClickable = true }
      guard modifierVisibility != nil else {
        try write(modifier)
        continue
      }
      if let combined = unwrittenVisibility {
        emit(
          .componentVisibilityOperation(
            ComponentVisibilityOperation(visibilityId: try intID(combined.node))))
      }
      unwrittenVisibility = nil
    }
    if let operation = try semantics.operation(self) { emit(operation) }
  }

  /// A rounded background's colour and corner radius, in pixels.
  struct DrawBehind {
    let color: RemoteColor
    let cornerRadius: Float
  }

  /// A component's drawing behind its children, in AndroidX's `drawWithContent` shape:
  /// `CanvasOperations`, the component's size bound to its `LayoutContent`, each background as a
  /// `DrawRoundRect` over that size, then `DrawContent` where the children are drawn.
  func writeDrawBehind(_ drawBehinds: [DrawBehind], contentID: Int32)
    throws(RemoteEncodingError)
  {
    guard !drawBehinds.isEmpty else { return }
    emit(.canvasOperations(CanvasOperations()))
    let width = RemoteFloat(node: .declared(componentValue(ComponentValue.width, contentID)))
    let height = RemoteFloat(node: .declared(componentValue(ComponentValue.height, contentID)))
    var paint: [Int32]? = nil
    for drawBehind in drawBehinds {
      let words = try paintWords(
        RemoteGraphicsContext.Command(
          shape: .rect(RemoteRect(x: 0, y: 0, width: 0, height: 0)), color: drawBehind.color,
          style: .fill))
      if words != paint {
        emit(.paintData(PaintData(words: words)))
        paint = words
      }
      emit(
        .drawRoundRect(
          DrawRoundRect(
            left: 0, top: 0, right: try floatWord(width), bottom: try floatWord(height),
            radiusX: drawBehind.cornerRadius, radiusY: drawBehind.cornerRadius)))
    }
    emit(.drawContent(DrawContent()))
    emit(.containerEnd(ContainerEnd()))
  }

  /// A width's or a height's type and value; `exact` and `fill` are that operation's own types.
  private func dimension(
    _ length: RemoteModifierElement.Length, exact: Int32, fill: Int32
  ) throws(RemoteEncodingError) -> (type: Int32, value: Float) {
    switch length {
    case .exact(let points): (exact, try pixelWord(points))
    case .fill(let fraction): (fill, try Self.finite(Float(fraction)))
    }
  }

  private func write(_ modifier: RemoteModifierElement) throws(RemoteEncodingError) {
    switch modifier {
    case .frame(let width, let height, _, _):
      if let width {
        let (type, value) = try dimension(
          width, exact: WidthModifierOperation.exact, fill: WidthModifierOperation.fill)
        emit(.widthModifierOperation(WidthModifierOperation(type: type, value: value)))
      }
      if let height {
        let (type, value) = try dimension(
          height, exact: HeightModifierOperation.exact, fill: HeightModifierOperation.fill)
        emit(.heightModifierOperation(HeightModifierOperation(type: type, value: value)))
      }
    case .flexWeight(let weight):
      guard weight > 0, weight.isFinite else {
        throw RemoteEncodingError.invalidFlexWeight(weight)
      }
      // Only a stack's builder accepts a flex-weighted view; elsewhere it is a plain spacer's,
      // which takes what it is offered.
      switch Self.stackAxisIsWidth(parents.last?.kind) {
      case true?:
        emit(
          .widthModifierOperation(
            WidthModifierOperation(type: WidthModifierOperation.weight, value: Float(weight))))
      case false?:
        emit(
          .heightModifierOperation(
            HeightModifierOperation(type: HeightModifierOperation.weight, value: Float(weight))))
      case nil:
        try write(.frame(width: .fill(1), height: .fill(1)))
      }
    case .minimumSize(let width, let height):
      // AndroidX's `widthIn` writes an open maximum as the largest float (`WidthInModifier.kt:34`
      // at eea249910d72), never the schema's -1.
      let openMaximum = Float.greatestFiniteMagnitude
      if let width {
        emit(
          .widthInModifierOperation(
            WidthInModifierOperation(min: try pixelWord(width), max: openMaximum)))
      }
      if let height {
        emit(
          .heightInModifierOperation(
            HeightInModifierOperation(min: try pixelWord(height), max: openMaximum)))
      }
    case .themePadding: preconditionFailure("a theme's padding is resolved where it is written")
    case .padding(let insets):
      emit(
        .paddingModifierOperation(
          PaddingModifierOperation(
            left: try pixelWord(insets.leading), top: try pixelWord(insets.top),
            right: try pixelWord(insets.trailing), bottom: try pixelWord(insets.bottom))))
    case .background(let color, let shape):
      if shape != .rectangle { try write(.clip(shape)) }
      let (flags, colorID, channels) = try colorFields(
        color,
        colorRefFlag: BackgroundModifierOperation.colorRef)
      emit(
        .backgroundModifierOperation(
          BackgroundModifierOperation(
            flags: flags, colorId: colorID, r: channels.red, g: channels.green, b: channels.blue,
            a: channels.alpha, shapeType: BackgroundModifierOperation.rectangle)))
    case .border(let color, let width, let cornerRadius):
      let (flags, colorID, channels) = try colorFields(
        color,
        colorRefFlag: BorderModifierOperation.colorRef)
      emit(
        .borderModifierOperation(
          BorderModifierOperation(
            flags: flags, colorId: colorID, reserve1: BorderModifierOperation.version1,
            borderWidth: try pixels(width), roundedCorner: try pixels(cornerRadius),
            r: channels.red,
            g: channels.green, b: channels.blue, a: channels.alpha,
            // The radius is read only for a rounded rectangle: written as a rectangle, it is
            // ignored.
            shapeType: cornerRadius > 0
              ? BorderModifierOperation.roundedRectangle : BorderModifierOperation.rectangle)))
    case .clip(let shape):
      switch shape {
      case .rectangle:
        emit(.clipRectModifierOperation(ClipRectModifierOperation()))
      case .roundedCorners(let topLeading, let topTrailing, let bottomLeading, let bottomTrailing):
        emit(
          .roundedClipRectModifierOperation(
            RoundedClipRectModifierOperation(
              topStart: try pixels(topLeading), topEnd: try pixels(topTrailing),
              bottomStart: try pixels(bottomLeading), bottomEnd: try pixels(bottomTrailing))))
      }
    case .offset(let x, let y):
      emit(
        .offsetModifierOperation(
          OffsetModifierOperation(x: try pixelWord(x), y: try pixelWord(y))))
    case .zIndex(let value):
      emit(.zIndexModifierOperation(ZIndexModifierOperation(value: try Self.finite(Float(value)))))
    case .visibility, .visibilityVariable, .visibleIf:
      preconditionFailure("visibility modifiers merge into one ComponentVisibility")
    case .tap(let actions, _):
      // Resolve every id first: a declaration never lands inside the click container, but the
      // ids it needs must exist before the actions are emitted.
      let resolved = try actions.map { (action) throws(RemoteEncodingError) -> WireOperation? in
        try self.operation(action)
      }
      emit(.clickModifier(ClickModifier()))
      for case let operation? in resolved { emit(operation) }
      emit(.containerEnd(ContainerEnd()))
    case .scroll(let scroll):
      try writeScroll(scroll)
    case .accessibilityLabel, .accessibilityValue, .accessibilityRole, .accessibilityChildren:
      preconditionFailure("accessibility modifiers merge into one CoreSemantics")
    }
  }

  /// A colour's fields in a background or border modifier: literal channels, or the colour-id
  /// flag (`colorRefFlag`, the operation's own) and the id.
  private func colorFields(_ color: RemoteColor, colorRefFlag: Int32) throws(RemoteEncodingError)
    -> (
      flags: Int32, colorID: Int32,
      channels: (red: Float, green: Float, blue: Float, alpha: Float)
    )
  {
    // A hierarchical style is the foreground it is drawn under: resolved first, so a literal
    // keeps its exact components.
    let color = color.resolved(against: environment.foregroundStyle)
    switch try self.color(color) {
    case .literal:
      guard case .fixed(let value) = color.storage else { preconditionFailure() }
      return (
        0, 0, (Float(value.red), Float(value.green), Float(value.blue), Float(value.clampedOpacity))
      )
    case .id(let id):
      return (colorRefFlag, id, (0, 0, 0, 0))
    }
  }

  /// The accessibility modifiers on one view, merged into the one `CoreSemantics` it carries.
  private struct Semantics {
    var label: RemoteString?
    var value: RemoteString?
    var role: RemoteAccessibilityRole?
    var children: RemoteAccessibilityChildBehavior?
    /// Whether the view also has a tap: semantics written for it say it is clickable.
    var isClickable = false

    /// Takes `modifier` if it is an accessibility one. The outermost of each kind wins, as the
    /// last one applied does in SwiftUI.
    mutating func absorb(_ modifier: RemoteModifierElement) -> Bool {
      switch modifier {
      case .accessibilityLabel(let text): label = label ?? text
      case .accessibilityValue(let text): value = value ?? text
      case .accessibilityRole(let kind): role = role ?? kind
      case .accessibilityChildren(let behavior): children = children ?? behavior
      default: return false
      }
      return true
    }

    func operation(_ writer: RemoteWriter) throws(RemoteEncodingError) -> WireOperation? {
      guard label != nil || value != nil || role != nil || children != nil else { return nil }
      // AndroidX writes 0 for a text it does not set, and "no role" as `ROLE_NONE`.
      let labelID = try label.map { text throws(RemoteEncodingError) in try writer.stringID(text) }
      let valueID = try value.map { text throws(RemoteEncodingError) in try writer.stringID(text) }
      return .coreSemantics(
        CoreSemantics(
          contentDescriptionId: labelID ?? 0,
          role: UInt8(truncatingIfNeeded: role?.wire ?? CoreSemantics.roleNone),
          textId: 0, stateDescriptionId: valueID ?? 0,
          mode: UInt8(truncatingIfNeeded: (children ?? .contain).wire),
          enabled: true, clickable: isClickable))
    }
  }
}
