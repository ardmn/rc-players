import RcCreation

public typealias RemoteColorValue = RcCreation.RemoteColorValue

/// A color resolved while the document plays. As a view, it fills the area offered by layout.
public struct RemoteColor: RemoteView {
  let value: RcCreation.RemoteColor

  init(_ value: RcCreation.RemoteColor) { self.value = value }

  public init(red: Double, green: Double, blue: Double, opacity: Double = 1) {
    value = .fixed(RemoteColorValue(red: red, green: green, blue: blue, opacity: opacity))
  }

  public init(_ variable: RemoteVariable<RemoteColorValue>) { value = .variable(variable) }

  public static func hex(_ rgb: UInt32, opacity: Double = 1) -> RemoteColor {
    RemoteColor(.hex(rgb, opacity: opacity))
  }

  public static func adaptive(light: RemoteColorValue, dark: RemoteColorValue) -> RemoteColor {
    RemoteColor(.adaptive(light: light, dark: dark))
  }

  public func opacity(_ opacity: Double) -> RemoteColor {
    let factor = opacity.isNaN ? 0 : Swift.max(0, Swift.min(1, opacity))
    return RemoteColor(value.multiplyingOpacity(factor))
  }

  public var body: some RemoteView { FlexibleAuthoringView(content: value) }

  public static let black = RemoteColor(.black)
  public static let white = RemoteColor(.white)
  public static let clear = RemoteColor(.clear)
  public static let gray = RemoteColor(.gray)
  public static let red = RemoteColor(.red)
  public static let orange = RemoteColor(.orange)
  public static let yellow = RemoteColor(.yellow)
  public static let green = RemoteColor(.green)
  public static let blue = RemoteColor(.blue)
  public static let purple = RemoteColor(.purple)
  public static let primary = RemoteColor(.primary)
  public static let secondary = RemoteColor(.secondary)
  public static let tertiary = RemoteColor(.tertiary)
  public static let quaternary = RemoteColor(.quaternary)
}

/// A PNG that travels with the document.
public struct RemoteImage: RemoteView {
  private let image: RcCreation.RemoteImage
  private let isResizable: Bool

  public init(png: [UInt8], pixelWidth: Int, pixelHeight: Int) {
    self.init(
      RcCreation.RemoteImage(png: png, pixelWidth: pixelWidth, pixelHeight: pixelHeight),
      isResizable: false)
  }

  private init(_ image: RcCreation.RemoteImage, isResizable: Bool) {
    self.image = image
    self.isResizable = isResizable
  }

  /// Resizes the image to the proposed width and height.
  public func resizable() -> RemoteImage {
    guard !isResizable else { return self }
    return RemoteImage(image.aspectRatio(contentMode: .stretch), isResizable: true)
  }

  public func scaledToFit() -> RemoteImage { aspectRatio(contentMode: .fit) }

  public func scaledToFill() -> RemoteImage { aspectRatio(contentMode: .fill) }

  /// Selects how the bitmap scales within the image's layout bounds.
  public func aspectRatio(contentMode: RemoteContentMode) -> RemoteImage {
    RemoteImage(image.aspectRatio(contentMode: contentMode), isResizable: isResizable)
  }

  public var body: some RemoteView {
    if isResizable {
      FlexibleAuthoringView(
        content: image.frame(maxWidth: .infinity, maxHeight: .infinity))
    } else {
      AuthoredView(body: image)
    }
  }
}

extension RemoteGraphicsContext {
  @_disfavoredOverload
  public mutating func fill(_ shape: RemoteDrawShape, with color: RemoteColor) {
    fill(shape, with: color.value)
  }

  @_disfavoredOverload
  public mutating func stroke(
    _ shape: RemoteDrawShape, with color: RemoteColor, lineWidth: Double = 1
  ) {
    stroke(shape, with: color.value, lineWidth: lineWidth)
  }
}
