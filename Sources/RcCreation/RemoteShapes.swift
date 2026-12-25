/// An outline that fits any rectangle, as SwiftUI's `Shape`: a view that fills it, and that a
/// canvas draws. It takes the space it is offered on any axis its frame does not fix.
public protocol RemoteShape: RemoteView {
  /// The outline inside `rect`, whose size is live: it follows the view as it resizes.
  func outline(in rect: RemoteRect) -> RemoteDrawShape
}

extension RemoteShape {
  /// The shape, filled with `color`: the foreground style unless given.
  public func fill(_ color: RemoteColor = .primary) -> some RemoteView {
    RemoteCanvas { context, size in context.fill(outline(in: size.bounds), with: color) }
  }

  public var body: some RemoteView { fill() }
}

/// The whole rectangle.
public struct RemoteRectangle: RemoteShape, Hashable {
  public init() {}

  public func outline(in rect: RemoteRect) -> RemoteDrawShape { .rect(rect) }
}

/// A rectangle with every corner rounded by one radius. The corners are circular arcs, where
/// SwiftUI's default style is continuous.
public struct RemoteRoundedRectangle: RemoteShape, Hashable {
  /// In points. Below 0 the corners are square; a radius longer than half the shorter side makes
  /// them a capsule's.
  public var cornerRadius: Double

  /// A longer radius is written as the shorter of it and half the side, as the players refuse
  /// 1 000 000 pixels (NativeExecutionLimits.swift, `maximumCoordinateMagnitude`).
  static let longestPlainRadius = 1e3
  /// Longer than any view, for an infinite radius to be written as.
  static let longerThanAnyView = 1e9

  public init(cornerRadius: Double) { self.cornerRadius = cornerRadius }

  public func outline(in rect: RemoteRect) -> RemoteDrawShape {
    if cornerRadius > Self.longestPlainRadius {
      RemoteDrawShape(
        kind: .roundedRect(
          rect,
          cornerRadius: .min(
            rect.halfShortSide, RemoteFloat(min(cornerRadius, Self.longerThanAnyView)))))
    } else {
      // `max` keeps a NaN in this order, for the encoder to refuse.
      .roundedRect(rect, cornerRadius: max(cornerRadius, 0))
    }
  }
}

/// The largest circle that fits, centred.
public struct RemoteCircle: RemoteShape, Hashable {
  public init() {}

  public func outline(in rect: RemoteRect) -> RemoteDrawShape {
    .circle(center: rect.center, radius: rect.halfShortSide)
  }
}

/// A rectangle whose shorter sides are half circles: circular arcs, where SwiftUI's default style
/// is continuous.
public struct RemoteCapsule: RemoteShape, Hashable {
  public init() {}

  public func outline(in rect: RemoteRect) -> RemoteDrawShape {
    RemoteDrawShape(kind: .roundedRect(rect, cornerRadius: rect.halfShortSide))
  }
}

extension RemoteRect {
  fileprivate var halfShortSide: RemoteFloat { .min(size.width, size.height) / 2 }
}

/// A rectangle with each corner rounded by its own radius, in points. It clips a view or its
/// background but is not a ``RemoteShape``: no draw operation takes four radii.
public struct RemoteUnevenRoundedRectangle: Hashable, Sendable {
  public var topLeadingRadius: Double
  public var bottomLeadingRadius: Double
  public var bottomTrailingRadius: Double
  public var topTrailingRadius: Double

  public init(
    topLeadingRadius: Double = 0, bottomLeadingRadius: Double = 0,
    bottomTrailingRadius: Double = 0, topTrailingRadius: Double = 0
  ) {
    self.topLeadingRadius = topLeadingRadius
    self.bottomLeadingRadius = bottomLeadingRadius
    self.bottomTrailingRadius = bottomTrailingRadius
    self.topTrailingRadius = topTrailingRadius
  }

  init(cornerRadius: Double) {
    self.init(
      topLeadingRadius: cornerRadius, bottomLeadingRadius: cornerRadius,
      bottomTrailingRadius: cornerRadius, topTrailingRadius: cornerRadius)
  }

  /// Just within the players' limit of 1 000 000 pixels, which rounding could pass
  /// (NativeExecutionLimits.swift, `maximumCoordinateMagnitude`).
  static let largestPixelRadius = 999_999.0

  /// The corners as the document writes them, in points: none below 0, and all scaled by one factor
  /// so that none passes `largestPixelRadius`, as AndroidX keeps their proportions. A NaN stays, to
  /// be refused.
  func writtenCorners(displayScale: Float) -> RemoteUnevenRoundedRectangle {
    let radii = [
      \Self.topLeadingRadius, \.bottomLeadingRadius, \.bottomTrailingRadius, \.topTrailingRadius,
    ]
    var corners = self
    for radius in radii where !corners[keyPath: radius].isNaN {
      // An infinity would leave no factor.
      corners[keyPath: radius] = min(
        max(corners[keyPath: radius], 0), Double.greatestFiniteMagnitude)
    }
    let largest = radii.map { corners[keyPath: $0] }.max() ?? 0
    let factor = min(1, Self.largestPixelRadius / Double(displayScale) / largest)
    for radius in radii { corners[keyPath: radius] *= factor }
    return corners
  }

  /// The written radius of all four corners, if they agree.
  func evenRadius(displayScale: Float) -> Double? {
    let corners = writtenCorners(displayScale: displayScale)
    let first = RemoteUnevenRoundedRectangle(cornerRadius: corners.topLeadingRadius)
    return corners == first ? corners.topLeadingRadius : nil
  }
}

/// What the wire can clip a component to.
enum RemoteClip: Hashable, Sendable {
  case rectangle
  case corners(RemoteUnevenRoundedRectangle)
}

extension RemoteShape where Self == RemoteRectangle {
  public static var rectangle: RemoteRectangle { RemoteRectangle() }
}

extension RemoteShape where Self == RemoteRoundedRectangle {
  public static func roundedRectangle(cornerRadius: Double) -> RemoteRoundedRectangle {
    RemoteRoundedRectangle(cornerRadius: cornerRadius)
  }
}

extension RemoteUnevenRoundedRectangle {
  public static func roundedCorners(
    topLeading: Double, topTrailing: Double, bottomLeading: Double, bottomTrailing: Double
  ) -> RemoteUnevenRoundedRectangle {
    RemoteUnevenRoundedRectangle(
      topLeadingRadius: topLeading, bottomLeadingRadius: bottomLeading,
      bottomTrailingRadius: bottomTrailing, topTrailingRadius: topTrailing)
  }
}
