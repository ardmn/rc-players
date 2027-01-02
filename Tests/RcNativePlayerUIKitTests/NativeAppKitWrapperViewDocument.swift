#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import Foundation
  import RcNativePlayerTestDocuments

  @testable import RcNativePlayerCore

  enum WrapperVariables {
    static let firstVisibility = 700
    static let offsetX = 702
    static let stateIndex = 703
    static let scrollPosition = 704
    static let scrollMaximum = 705
    static let scrollNotchMaximum = 706
    static let width = 707
    static let measureBounds = NativeSwiftIDRegion.array + 1
    static let measuredValue = 708
    static let padding = 709
    /// Red.
    static let backgroundColor = 710
    static let radius = 711
    static let drawStart = 712

    /// 1 once the click of `componentID` has run.
    static func pressed(_ componentID: Int) -> Int { firstPressed + componentID }
    private static let firstPressed = 800
  }

  enum WrapperTexts {
    static let labelID = 40
    static let inputID = 41
    static let configID = 42
    static let keyID = 43
    static let key = "name"
    static let label = "Word"
    static let typed = "ab"
  }

  enum WrapperBitmap {
    static let imageID = 45
    static let side = 1
    /// A 1×1 half transparent green PNG.
    static let png =
      Data(
        base64Encoded:
          "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="
      ) ?? Data()
  }

  enum WrapperColor: Int, CaseIterable {
    case red = 0xFFFF_0000
    case green = 0xFF00_FF00
    case blue = 0xFF00_00FF
    case gray = 0xFF80_8080

    var channels: [Float] {
      let redGreenBlueShifts = [16, 8, 0]  // lint-ok: R13 the channel offsets of 0xAARRGGBB
      let channelMask = 0xFF  // lint-ok: R13 one 8-bit channel
      return redGreenBlueShifts.map { Float((rawValue >> $0) & channelMask) / Float(channelMask) }
    }
  }

  enum ClickWrite {
    case integer(variable: Int, newValue: Int)
    case float(variable: Int, newValue: Float)
  }

  /// The presses AndroidX sends down the tree by one rule (`Component.java:1610`, `:1678`, `:1734`).
  enum PressKind: CaseIterable {
    case tap, longPress, doubleTap
  }

  enum WrapperModifier {
    case size(width: Float, height: Float)
    case boundWidth(variable: Int, height: Float)
    case padding(Float)
    case offset(x: Float, y: Float)
    case boundOffsetX(variable: Int)
    case background(WrapperColor)
    case visibility(variable: Int)
    case click(action: Int, write: ClickWrite? = nil, kind: PressKind = .tap)
    case zIndex(Float)
    case semantics(mode: Int, clickable: Bool = false)
    case marquee(velocity: Float, spacing: Float = 0, initialDelayMillis: Float = 0)
    case draw(side: Float)
    /// Draws from the time in `variable` on.
    case drawFrom(variable: Int, side: Float)
    case layoutCompute
    case clipRect
    case horizontalScroll
    /// An operation of the aligning box documents, `NativeAppKitAligningBoxWire`.
    case operation(BoxOperation)
    /// Names `WrapperVariables.scrollPosition`, but stands still: see `draggedVerticalScroll`.
    case verticalScroll
    /// A vertical scroll a drag moves, which stands at `position`: AndroidX scrolls no other kind
    /// (`ScrollModifierOperation.java:164-171`).
    case draggedVerticalScroll(position: Float)
    case roundedClip(radius: Float)
    /// The same variable radius at every corner.
    case boundRoundedClip(variable: Int)
    /// The radii in wire order: top left, top right, bottom left, bottom right.
    case cornerClip(radii: [Float])
    case unevenPadding(left: Float, top: Float, right: Float, bottom: Float)
    /// The same variable padding on every edge.
    case boundPadding(variable: Int)
    case requiredWidth(Float)
    case requiredHeight(Float)
    /// As large as the parent lets it be.
    case fill
    /// The color variable `colorID`.
    case backgroundByID(colorID: Int)
    /// A green rectangle.
    case border(width: Float)
  }

  enum WrapperKind {
    case box, row, column, flow, collapsibleRow, collapsibleColumn, fitBox, state
    /// A row with the same gap before, between and after its children.
    case evenlySpacedRow
    /// A box whose children lie in its bottom right corner.
    case cornerBox
    case alignedBox(BoxAlignment)
    case text, image, textInput
    /// A component of the host that no player knows.
    case unknownCustom
    case canvas(draws: Bool)
  }

  /// A named component, or the `LayoutContent` wrapper around some of its parent's children.
  ///
  /// AndroidX 81a15b38f0c7 gives its children to the component and drops its modifiers
  /// (`LayoutComponent.java:371-375`, `:508-510`; `Component.java:2687-2701`).
  indirect enum WrapperItem {
    case node(WrapperKind, componentID: Int, [WrapperModifier] = [], [WrapperItem] = [])
    case content(wrapperID: Int, [WrapperModifier] = [], [WrapperItem])

    /// The same tree with a padding of 0 on every bare wrapper, which therefore keeps its view.
    /// AndroidX plays both alike, since it drops a wrapper's modifiers.
    var withEveryWrapperKept: WrapperItem {
      switch self {
      case .node(let kind, let componentID, let modifiers, let items):
        .node(kind, componentID: componentID, modifiers, items.map(\.withEveryWrapperKept))
      case .content(let wrapperID, let modifiers, let items):
        .content(
          wrapperID: wrapperID, modifiers.isEmpty ? [.padding(0)] : modifiers,
          items.map(\.withEveryWrapperKept))
      }
    }

    var componentIDs: [Int] {
      switch self {
      case .node(_, let componentID, _, let items): [componentID] + items.flatMap(\.componentIDs)
      case .content(_, _, let items): items.flatMap(\.componentIDs)
      }
    }

    var wrapperIDs: [Int] {
      switch self {
      case .node(_, _, _, let items): items.flatMap(\.wrapperIDs)
      case .content(let wrapperID, _, let items): [wrapperID] + items.flatMap(\.wrapperIDs)
      }
    }
  }

  struct WrapperDocument {
    static let side = 120
    private static let initialBoundWidth: Float = 40

    var items: [WrapperItem]
    var rootModifiers: [WrapperModifier] = []
    var measureVersion = NativeSwiftMeasureVersion.compositional
    var integers = [
      WrapperVariables.firstVisibility: NativeSwiftVisibility.visible,
      WrapperVariables.stateIndex: 0,
    ]
    var floats: [Int: Float] = [
      WrapperVariables.offsetX: 0, WrapperVariables.width: initialBoundWidth,
    ]
    /// A component whose measured width the document reads.
    var measuredID: Int?
    /// What it reads of that component, a `NativeTestWire.ComponentValueType`.
    var measuredValueType = NativeTestWire.ComponentValueType.width
    /// Whether that value stands before the component, and not inside it.
    var isMeasuredInAdvance = false
    /// What the text components show.
    var label = WrapperTexts.label
    /// The density a document in dp is written at; nil for one in pixels.
    var dpDensity: Float?

    var withEveryWrapperKept: WrapperDocument {
      var document = self
      document.items = items.map(\.withEveryWrapperKept)
      return document
    }

    var componentIDs: [Int] { items.flatMap(\.componentIDs) }
    var wrapperIDs: [Int] { items.flatMap(\.wrapperIDs) }
  }
#endif
