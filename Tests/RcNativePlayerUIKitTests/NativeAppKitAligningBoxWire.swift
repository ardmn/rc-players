#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore

  /// Where a box puts its children, as `BoxLayout.java:221-242` reads it.
  struct BoxAlignment: Hashable, CustomTestStringConvertible {
    enum Side: CaseIterable {
      case start, center, end
    }

    struct Horizontal: Hashable {
      let side: Side
      var position: Int {
        switch side {
        case .start: NativeSwiftPositioning.start
        case .center: NativeSwiftPositioning.center
        case .end: NativeSwiftPositioning.end
        }
      }
    }

    struct Vertical: Hashable {
      let side: Side
      var position: Int {
        switch side {
        case .start: NativeSwiftPositioning.top
        case .center: NativeSwiftPositioning.center
        case .end: NativeSwiftPositioning.bottom
        }
      }
    }

    let horizontal: Horizontal
    let vertical: Vertical

    init(_ horizontal: Side, _ vertical: Side) {
      self.horizontal = Horizontal(side: horizontal)
      self.vertical = Vertical(side: vertical)
    }

    static let center = BoxAlignment(.center, .center)
    static let bottomEnd = BoxAlignment(.end, .end)
    static let all = Side.allCases.flatMap { horizontal in
      Side.allCases.map { BoxAlignment(horizontal, $0) }
    }

    var testDescription: String { "\(horizontal.side) \(vertical.side)" }
  }

  struct BoxInsets: Equatable {
    var left: Float = 0
    var top: Float = 0
    var right: Float = 0
    var bottom: Float = 0
  }

  /// The operations these documents need beside those of `WrapperModifier`, each written as the
  /// `apply` of its AndroidX class at 81a15b38f0c7 does.
  enum BoxOperation {
    case fillWidth, fillHeight
    case fillWidthShare(Float)
    case weightWidth, weightHeight
    case height(Float)
    case limits(minimum: Float, maximum: Float)
    case insets(BoxInsets)
    /// The same variable at the left and at the top.
    case boundInsets(variable: Int)
    /// The same variable along both axes.
    case boundOffset(variable: Int)
    case border, roundedClip, opaqueLayer, animationSpec
    case touchDown, touchUp, touchCancel
    case collapsiblePriority
  }

  extension NativeTestWire {
    private func dimension(_ opcode: Int, _ type: Int) {
      let wholeShare: Float = 1
      u8(opcode).int(type).float(wholeShare)
    }

    func write(_ operation: BoxOperation) {
      let thin: Float = 2
      switch operation {
      case .fillWidth: dimension(Op.modifierWidth, NativeSwiftDimensionType.fill)
      case .fillWidthShare(let share):
        u8(Op.modifierWidth).int(NativeSwiftDimensionType.fill).float(share)
      case .fillHeight: dimension(Op.modifierHeight, NativeSwiftDimensionType.fill)
      case .weightWidth: dimension(Op.modifierWidth, NativeSwiftDimensionType.weight)
      case .weightHeight: dimension(Op.modifierHeight, NativeSwiftDimensionType.weight)
      case .height(let points):
        u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(points)
      case .limits(let minimum, let maximum):
        u8(Op.modifierWidthIn).float(minimum).float(maximum)
        u8(Op.modifierHeightIn).float(minimum).float(maximum)
      case .insets(let insets):
        u8(Op.modifierPadding).float(insets.left).float(insets.top).float(insets.right)
          .float(insets.bottom)
      case .boundInsets(let variable):
        let inset = NativeTestWire.reference(variable)
        u8(Op.modifierPadding).int(inset).int(inset).float(0).float(0)
      case .boundOffset(let variable):
        let offset = NativeTestWire.reference(variable)
        u8(Op.modifierOffset).int(offset).int(offset)
      case .border: modifier(.border(width: thin, .blue, shape: .rectangle))
      case .roundedClip: modifier(.roundedClip(radius: thin))
      case .opaqueLayer:
        let (attributeCount, floatType, typeShift) = (1, 1, 10)  // lint-ok: R13 packed as AndroidX
        let opaque: Float = 1
        u8(Op.modifierGraphicsLayer).int(attributeCount)
          .int(NativeSwiftGraphicsLayerAttribute.alpha | floatType << typeShift).float(opaque)
      case .animationSpec:
        let (animationID, milliseconds) = (1, Float(1))
        let easing = Int(NativeSwiftFloatEasingType.cubicLinear.rawValue)
        u8(Op.animationSpec).int(animationID).float(milliseconds).int(easing).float(milliseconds)
          .int(easing).int(NativeSwiftLayoutAnimation.fadeIn).int(
            NativeSwiftLayoutAnimation.fadeOut)
      case .touchDown: touch(Op.modifierTouchDown)
      case .touchUp: touch(Op.modifierTouchUp)
      case .touchCancel: touch(Op.modifierTouchCancel)
      case .collapsiblePriority:
        let (horizontal, priority) = (0, Float(1))
        u8(Op.modifierCollapsiblePriority).int(horizontal).float(priority)
      }
    }

    private func touch(_ opcode: Int) {
      u8(opcode).u8(Op.hostAction).int(WrapperScene.wrapper)
      end()
    }
  }
#endif
