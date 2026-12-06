import RcCreation

public typealias RemoteAngle = RcCreation.RemoteAngle

/// A shape with geometry defined in the rectangle assigned by layout.
public protocol RemoteShape: RemoteView {
  func path(in rect: RemoteRect) -> RemoteDrawShape
}

extension RemoteShape {
  public var body: some RemoteView {
    FlexibleAuthoringView(
      content: RemoteEnvironmentReader { environment in
        fill(RemoteColor(environment.foregroundStyle))
      })
  }

  public func fill(_ color: RemoteColor) -> some RemoteView {
    FlexibleAuthoringView(
      content: RcCreation.RemoteCanvas { context, size in
        context.fill(path(in: size.bounds), with: color.value)
      })
  }

  public func stroke(_ color: RemoteColor, lineWidth: Double = 1) -> some RemoteView {
    FlexibleAuthoringView(
      content: RcCreation.RemoteCanvas { context, size in
        context.stroke(path(in: size.bounds), with: color.value, lineWidth: lineWidth)
      })
  }
}

public struct RemoteRectangle: RemoteShape {
  public init() {}

  public func path(in rect: RemoteRect) -> RemoteDrawShape { .rect(rect) }
}

extension RemoteShape where Self == RemoteRectangle {
  /// A rectangle that fills its layout bounds.
  public static var rect: RemoteRectangle { RemoteRectangle() }
}

public struct RemoteEllipse: RemoteShape {
  public init() {}

  public func path(in rect: RemoteRect) -> RemoteDrawShape { .ellipse(in: rect) }
}

extension RemoteShape where Self == RemoteEllipse {
  /// An ellipse that fills its layout bounds.
  public static var ellipse: RemoteEllipse { RemoteEllipse() }
}

public struct RemoteCircle: RemoteShape {
  public init() {}

  public func path(in rect: RemoteRect) -> RemoteDrawShape {
    .circle(center: rect.center, radius: RemoteFloat.min(rect.size.width, rect.size.height) / 2)
  }
}

extension RemoteShape where Self == RemoteCircle {
  /// A centered circle with a diameter equal to the shorter layout dimension.
  public static var circle: RemoteCircle { RemoteCircle() }
}
