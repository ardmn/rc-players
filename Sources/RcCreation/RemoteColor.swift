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
    /// The foreground style, its opacity multiplied by a factor: a hierarchical style, resolved
    /// against the foreground the view is drawn under. The level it was made from stays known,
    /// whatever the factor.
    case hierarchical(Double, Level)
  }

  /// SwiftUI's hierarchical levels, the strongest first.
  package enum Level: Int, Hashable, Sendable {
    case primary, secondary, tertiary, quaternary

    /// How much of the foreground the level is.
    var share: Double {
      switch self {
      case .primary: 1
      case .secondary: 0.6
      case .tertiary: 0.3
      case .quaternary: 0.18
      }
    }

    /// `other` counted down from this level; nothing is weaker than the last.
    func lowered(by other: Level) -> Level {
      Level(rawValue: rawValue + other.rawValue) ?? .quaternary
    }
  }

  let storage: Storage

  public init(_ value: RemoteColorValue) { storage = .fixed(value) }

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

  private init(_ level: Level) { storage = .hierarchical(level.share, level) }

  /// This colour with its opacity multiplied by `factor`, as SwiftUI's `opacity(_:)`: a
  /// variable's on the player, as its value is only known there.
  public func opacity(_ factor: Double) -> RemoteColor {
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
    case .hierarchical(let opacity, let level):
      RemoteColor(
        storage: .hierarchical(
          RemoteColorValue.opacity(opacity, times: factor), level))
    }
  }

  /// Whether this is the foreground style or a level of it.
  package var isLevel: Bool {
    guard case .hierarchical = storage else { return false }
    return true
  }

  /// This colour drawn under `foreground`: a hierarchical style becomes the foreground at its
  /// opacity; any other colour is itself. A hierarchical foreground is taken from the label colour.
  package func resolved(against foreground: RemoteColor) -> RemoteColor {
    guard case .hierarchical(let opacity, _) = storage else { return self }
    let base: RemoteColor =
      if case .hierarchical = foreground.storage {
        foreground.resolved(against: .label)
      } else {
        foreground
      }
    return base.opacity(opacity)
  }

  /// This colour with an opacity of its own for each appearance. A variable's value is only known
  /// on the player, so it takes the light one in both.
  package func opacity(light: Double, dark: Double) -> RemoteColor {
    guard light != dark else { return opacity(light) }

    return switch storage {
    case .fixed(let color):
      .adaptive(light: color.opacity(light), dark: color.opacity(dark))
    case .adaptive(let lightColor, let darkColor):
      .adaptive(light: lightColor.opacity(light), dark: darkColor.opacity(dark))
    case .variable, .variableWithOpacity, .hierarchical: opacity(light)
    }
  }

  /// Whether this is a level weaker than the colour it is drawn in: `.secondary`, not `.primary`.
  package var isWeakerLevel: Bool {
    if case .hierarchical(_, let level) = storage { level != .primary } else { false }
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

  /// The foreground before any is set: black in a light appearance, white in a dark one.
  static let label = adaptive(light: .black, dark: .white)

  // The hierarchical styles, as SwiftUI's `HierarchicalShapeStyle`: the foreground the view is
  // drawn under, dimmed by level at Apple's label opacities. `.foregroundStyle(.secondary)` inside
  // `.foregroundStyle(.red)` is red at 60%; inside an accessory widget's white, white at 60%.

  /// The foreground style itself.
  public static let primary = RemoteColor(.primary)
  /// The foreground at 60%: secondary text and symbols.
  public static let secondary = RemoteColor(.secondary)
  /// The foreground at 30%.
  public static let tertiary = RemoteColor(.tertiary)
  /// The foreground at 18%.
  public static let quaternary = RemoteColor(.quaternary)
}

extension RemoteColor: RemoteView, RemotePrimitive {
  public typealias Body = Never

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    try writer.writeFillingBox(background: self)
  }
}
