import RcWireOperations

/// A literal colour: sRGB components, each 0 to 1, and an opacity, which is made 0 to 1 and can
/// leave that range through ``opacity(_:)``.
///
/// A literal's value is known while the document is written; a colour that is only known as it
/// plays is a ``RemoteColor``.
public struct RemoteColorValue: Hashable, Sendable, RemoteVariableValue {
  public var remoteHostValue: RemoteHostValue { .color(UInt32(bitPattern: argb)) }

  public let red: Double
  public let green: Double
  public let blue: Double
  /// The product of every factor, which can leave 0...1: SwiftUI clamps only what it draws.
  public private(set) var opacity: Double

  /// A colour from sRGB components; each is clamped to 0...1, and a NaN reads as 0.
  public init(red: Double, green: Double, blue: Double, opacity: Double = 1) {
    func clamp(_ value: Double) -> Double { value.isNaN ? 0 : Swift.min(Swift.max(value, 0), 1) }
    self.red = clamp(red)
    self.green = clamp(green)
    self.blue = clamp(blue)
    self.opacity = clamp(opacity)
  }

  /// A colour from a `0xRRGGBB` value.
  public static func hex(_ rgb: UInt32, opacity: Double = 1) -> RemoteColorValue {
    func channel(_ shift: UInt32) -> Double { Double((rgb >> shift) & 0xFF) / 255 }
    return RemoteColorValue(red: channel(16), green: channel(8), blue: channel(0), opacity: opacity)
  }

  /// This colour with its opacity multiplied by `factor`, as SwiftUI's `opacity(_:)`.
  public func opacity(_ factor: Double) -> RemoteColorValue {
    var faded = self
    faded.opacity = Self.opacity(opacity, times: factor)
    return faded
  }

  /// The product of an opacity and a factor, with a NaN product as 0: the wire reads a NaN as an id.
  fileprivate static func opacity(_ opacity: Double, times factor: Double) -> Double {
    let product = opacity * factor
    return product.isNaN ? 0 : product
  }

  /// This colour with the part of its opacity above 1 moved into its channels.
  fileprivate var strengthened: RemoteColorValue {
    guard opacity > 1 else { return self }
    return RemoteColorValue(red: red * opacity, green: green * opacity, blue: blue * opacity)
  }

  /// The opacity as it is drawn, in 0...1.
  var clampedOpacity: Double { min(max(opacity, 0), 1) }

  /// The packed `0xAARRGGBB` word the wire carries.
  var argb: Int32 {
    // Colour components are clamped when the value is made.
    // In Float, as AndroidX's `Utils.toARGB` and the wire's float channels.
    func channel(_ value: Double, _ shift: UInt32) -> UInt32 {
      UInt32(Float(value) * 255 + 0.5) << shift  // lint-ok: a byte's top level
    }
    return Int32(
      bitPattern: channel(clampedOpacity, 24) | channel(red, 16) | channel(green, 8)
        | channel(blue, 0))
  }

  public static let black = RemoteColorValue(red: 0, green: 0, blue: 0)
  public static let white = RemoteColorValue(red: 1, green: 1, blue: 1)
  public static let clear = RemoteColorValue(red: 0, green: 0, blue: 0, opacity: 0)
  // Apple's system colours' light values; ``RemoteColor``'s named colours are the light/dark pairs.
  public static let gray = RemoteColorValue.hex(0x8E8E93)
  public static let red = RemoteColorValue.hex(0xFF3B30)
  public static let orange = RemoteColorValue.hex(0xFF9500)
  public static let yellow = RemoteColorValue.hex(0xFFCC00)
  public static let green = RemoteColorValue.hex(0x34C759)
  public static let blue = RemoteColorValue.hex(0x007AFF)
  public static let purple = RemoteColorValue.hex(0xAF52DE)
}

/// A colour a view draws with: a literal, a light/dark pair the player picks between, or a
/// ``RemoteVariable`` the host writes.
///
/// Used as a view, a colour fills the space it is offered, as a SwiftUI `Color` does:
///
/// ```swift
/// RemoteZStack(alignment: .leading) {
///   RemoteColor.adaptive(light: .hex(0xDADCE0), dark: .hex(0x3A3A3C))
///   RemoteColor.hex(0x3D5AFE).frame(width: progress * 328)
/// }
/// .frame(maxWidth: .infinity, height: 8)
/// ```
public struct RemoteColor: Hashable, Sendable {
  enum Storage: Hashable, Sendable {
    case fixed(RemoteColorValue)
    case adaptive(light: RemoteColorValue, dark: RemoteColorValue)
    case variable(RemoteVariable<RemoteColorValue>)
    /// A variable's colour with its opacity multiplied by a factor, which the player applies.
    case variableWithOpacity(RemoteVariable<RemoteColorValue>, Double)
    case hierarchical(AuthoredLevel)
    /// A level with more than two opacities, the later ones in order. A case of its own, so that
    /// the usual level has no array to copy.
    case hierarchicalInSteps(AuthoredLevel, laterOpacities: [Double])
    case labelLevel(LabelLevel)
  }

  /// A level as an author writes it, not yet resolved against a foreground.
  struct AuthoredLevel: Hashable, Sendable {
    let level: Level
    /// The first opacity applied, or nil: levels inside a faded level count from it even if its
    /// opacities cancel out.
    var opacity: Double?
    /// The second one, 1 for none. Not multiplied into the first: rounded in another order, the
    /// product can draw another alpha.
    var secondOpacity = 1.0
    /// The part of a set colour that the level and its opacities make.
    var share: Double

    func faded(by factor: Double) -> Storage {
      var faded = sharing(factor)
      if opacity == nil {
        faded.opacity = factor
      } else if secondOpacity == 1 {
        faded.secondOpacity = factor
      } else {
        return .hierarchicalInSteps(faded, laterOpacities: [factor])
      }
      return .hierarchical(faded)
    }

    /// This level with only its part of a set colour faded.
    func sharing(_ factor: Double) -> AuthoredLevel {
      var level = self
      level.share = RemoteColorValue.opacity(share, times: factor)
      return level
    }
  }

  /// A level resolved where no colour is set.
  struct LabelLevel: Hashable, Sendable {
    /// What the levels inside this one are counted from.
    var base = 0
    var level = Level.primary
    var opacity = 1.0
    /// The part of a set colour that the levels and opacities up to here make.
    var share = 1.0

    /// Which of the label colours this is, counted down from the label itself.
    /// Nothing is fainter than the last.
    var rank: Int { min(base + level.rawValue, RemoteColor.labelGreys.count - 1) }

    /// A faded level is a colour of its own, so the levels inside it count from it.
    func faded(by factor: Double) -> LabelLevel {
      LabelLevel(
        base: rank, opacity: RemoteColor.levelOpacity(opacity, times: factor),
        share: RemoteColorValue.opacity(share, times: factor))
    }
  }

  /// SwiftUI's hierarchical levels, in order from the foreground itself.
  package enum Level: Int, Sendable {
    case primary, secondary, tertiary, quaternary

    /// The share of a set colour this level draws.
    var share: Double {
      switch self {
      case .primary: 1
      case .secondary: 0.6
      case .tertiary: 0.3
      case .quaternary: 0.18
      }
    }

    /// The colour of this level where no colour is set around it.
    package var labelColor: RemoteColor {
      let grey = RemoteColor.labelGrey(at: rawValue, opacity: 1)
      return .adaptive(light: grey.light, dark: grey.dark)
    }
  }

  /// UIColor's four label colours, and the fainter one SwiftUI draws below them, measured on the
  /// iPhone (iOS 27.2).
  fileprivate static let labelGreys: [AppearancePair] = {
    let opacities = [(0.6, 0.6), (0.3, 0.3), (0.18, 0.16), (0.086, 0.078)]
    return [(light: .black, dark: .white)]
      + opacities.map { light, dark in
        (light: .hex(0x3C3C43, opacity: light), dark: .hex(0xEBEBF5, opacity: dark))
      }
  }()

  typealias AppearancePair = (light: RemoteColorValue, dark: RemoteColorValue)

  /// The label colour `rank` levels below the label itself, faded. Nothing is fainter than the last.
  private static func labelGrey(at rank: Int, opacity: Double) -> AppearancePair {
    let whole = labelGreys[rank]
    return opacity == 1
      ? whole : (light: whole.light.opacity(opacity), dark: whole.dark.opacity(opacity))
  }

  /// What `level` is painted in as a part of `drawing`.
  static func paint(_ level: LabelLevel, in drawing: RemoteCanvas.Drawing) -> AppearancePair {
    switch drawing {
    case .component: return labelGrey(at: level.rank, opacity: level.opacity)
    case .canvas:
      let grey = labelGrey(at: level.rank, opacity: level.opacity)
      return (light: grey.light.strengthened, dark: grey.dark.strengthened)
    case .gauge:
      return (
        light: RemoteColorValue.black.opacity(level.share),
        dark: RemoteColorValue.white.opacity(level.share)
      )
    }
  }

  let storage: Storage

  public init(_ value: RemoteColorValue) { storage = .fixed(value) }

  private init(_ level: Level) {
    storage = .hierarchical(AuthoredLevel(level: level, share: level.share))
  }

  /// The variable's live value.
  public init(_ variable: RemoteVariable<RemoteColorValue>) { storage = .variable(variable) }

  /// A literal colour.
  public static func fixed(_ value: RemoteColorValue) -> RemoteColor { RemoteColor(value) }

  /// `light` in a light appearance and `dark` in a dark one, written as a `ColorTheme` the player
  /// resolves against the host's appearance.
  public static func adaptive(light: RemoteColorValue, dark: RemoteColorValue) -> RemoteColor {
    RemoteColor(storage: .adaptive(light: light, dark: dark))
  }

  /// The host's value for `variable`.
  public static func variable(_ variable: RemoteVariable<RemoteColorValue>) -> RemoteColor {
    RemoteColor(variable)
  }

  /// A literal colour from a `0xRRGGBB` value.
  public static func hex(_ rgb: UInt32, opacity: Double = 1) -> RemoteColor {
    RemoteColor(.hex(rgb, opacity: opacity))
  }

  init(storage: Storage) { self.storage = storage }

  /// This colour with its opacity multiplied by `factor`, as SwiftUI's `opacity(_:)`: a
  /// variable's on the player, as its value is only known there.
  public func opacity(_ factor: Double) -> RemoteColor {
    // A NaN draws nothing, and a colour that kept one would not equal itself.
    let factor = factor.isNaN ? 0 : factor
    return switch storage {
    case .fixed(let literal): RemoteColor(literal.opacity(factor))
    case .adaptive(let light, let dark):
      .adaptive(light: light.opacity(factor), dark: dark.opacity(factor))
    case .variable(let variable):
      RemoteColor(
        storage: .variableWithOpacity(variable, RemoteColorValue.opacity(1, times: factor)))
    case .variableWithOpacity(let variable, let opacity):
      RemoteColor(
        storage: .variableWithOpacity(variable, RemoteColorValue.opacity(opacity, times: factor)))
    case .hierarchical where factor == 1, .hierarchicalInSteps where factor == 1,
      .labelLevel where factor == 1:
      self
    case .hierarchical(let level): RemoteColor(storage: level.faded(by: factor))
    case .hierarchicalInSteps(let level, let laterOpacities):
      RemoteColor(
        storage: .hierarchicalInSteps(
          level.sharing(factor), laterOpacities: laterOpacities + [factor]))
    case .labelLevel(let level): RemoteColor(storage: .labelLevel(level.faded(by: factor)))
    }
  }

  /// Multiplied in Float, as SwiftUI does: a product too large for one is infinite, and that times
  /// a factor too small for one is nothing.
  private static func levelOpacity(_ opacity: Double, times factor: Double) -> Double {
    let product = Float(opacity) * Float(factor)
    return product.isNaN ? 0 : Double(product)
  }

  /// This colour drawn under `foreground`: a level becomes its share of a colour, or a level of
  /// the label colours where no colour is set; any other colour is itself.
  func resolved(against foreground: @autoclosure () -> RemoteColor) -> RemoteColor {
    let authored: AuthoredLevel
    let laterOpacities: [Double]
    switch storage {
    case .hierarchical(let level): (authored, laterOpacities) = (level, [])
    case .hierarchicalInSteps(let level, let opacities):
      (authored, laterOpacities) = (level, opacities)
    case .fixed, .adaptive, .variable, .variableWithOpacity, .labelLevel: return self
    }
    let foreground = foreground()
    guard case .labelLevel(let outer) = foreground.storage else {
      return foreground.opacity(authored.share)
    }

    var resolved = LabelLevel(
      base: outer.base, level: authored.level, opacity: outer.opacity,
      share: RemoteColorValue.opacity(outer.share, times: authored.share))
    if let opacity = authored.opacity {
      resolved.base = resolved.rank
      resolved.level = .primary
      resolved.opacity = Self.levelOpacity(
        Self.levelOpacity(outer.opacity, times: opacity), times: authored.secondOpacity)
      for later in laterOpacities {
        resolved.opacity = Self.levelOpacity(resolved.opacity, times: later)
      }
    }
    return RemoteColor(storage: .labelLevel(resolved))
  }

  public static let black = RemoteColor(.black)
  public static let white = RemoteColor(.white)
  public static let clear = RemoteColor(.clear)
  // Apple's system colours, each the light/dark pair the Human Interface Guidelines give, as
  // SwiftUI's named colours are. `RemoteColorValue`'s literals are the light values.
  public static let gray = adaptive(light: .hex(0x8E8E93), dark: .hex(0x8E8E93))
  public static let red = adaptive(light: .hex(0xFF3B30), dark: .hex(0xFF453A))
  public static let orange = adaptive(light: .hex(0xFF9500), dark: .hex(0xFF9F0A))
  public static let yellow = adaptive(light: .hex(0xFFCC00), dark: .hex(0xFFD60A))
  public static let green = adaptive(light: .hex(0x34C759), dark: .hex(0x30D158))
  public static let blue = adaptive(light: .hex(0x007AFF), dark: .hex(0x0A84FF))
  public static let purple = adaptive(light: .hex(0xAF52DE), dark: .hex(0xBF5AF2))

  // The hierarchical styles, as SwiftUI's `HierarchicalShapeStyle`. Under a set colour they are
  // that colour dimmed: `.secondary` inside `.foregroundStyle(.red)` is red at 60%. Where no
  // colour is set they are the label colours.

  /// The foreground style itself.
  public static let primary = RemoteColor(.primary)
  /// Secondary text and symbols.
  public static let secondary = RemoteColor(.secondary)
  /// Fainter than `secondary`.
  public static let tertiary = RemoteColor(.tertiary)
  /// Fainter than `tertiary`.
  public static let quaternary = RemoteColor(.quaternary)
}

extension RemoteColor: RemoteView, RemotePrimitive {
  public typealias Body = Never

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    try writer.writeFillingBox(background: self)
  }
}
