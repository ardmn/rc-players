/// An outline that fits any rectangle, as SwiftUI's `Shape`: a view that fills it, and that
/// a canvas draws.
///
/// ```swift
/// RemoteCircle().fill(.red).frame(width: 24, height: 24)
/// ```
///
/// A shape takes the space it is offered on any axis its frame does not fix.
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

/// A rectangle with every corner rounded by one radius.
public struct RemoteRoundedRectangle: RemoteShape, Hashable {
  /// In points. A negative radius draws square corners, one too large for a `Float` a capsule.
  public var cornerRadius: Double

  public init(cornerRadius: Double) { self.cornerRadius = cornerRadius }

  public func outline(in rect: RemoteRect) -> RemoteDrawShape {
    if Float(cornerRadius) == .infinity {
      RemoteCapsule().outline(in: rect)
    } else {
      // Not `max(0, cornerRadius)`, which would hide a NaN from the encoder.
      .roundedRect(rect, cornerRadius: cornerRadius < 0 ? 0 : cornerRadius)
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

/// A rectangle whose shorter sides are half circles.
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

  /// The radius of all four corners, if they agree.
  var evenRadius: Double? {
    self == RemoteUnevenRoundedRectangle(cornerRadius: topLeadingRadius) ? topLeadingRadius : nil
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
