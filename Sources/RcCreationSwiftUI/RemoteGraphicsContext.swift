import Foundation
import RcCreation

/// The drawing state for a canvas. A copy can change its transform or clip independently while
/// recording into the same canvas.
public struct RemoteGraphicsContext: Sendable {
  private var context: RcCreation.RemoteGraphicsContext

  init(_ context: RcCreation.RemoteGraphicsContext) { self.context = context }

  public mutating func translateBy(x: RemoteFloat, y: RemoteFloat) {
    context.translateBy(x: x, y: y)
  }

  @_disfavoredOverload
  public mutating func translateBy(x: CGFloat, y: CGFloat) {
    context.translateBy(x: x, y: y)
  }

  public mutating func scaleBy(x: RemoteFloat, y: RemoteFloat) {
    context.scaleBy(x: x, y: y)
  }

  @_disfavoredOverload
  public mutating func scaleBy(x: CGFloat, y: CGFloat) {
    context.scaleBy(x: x, y: y)
  }

  public mutating func rotate(by angle: RemoteAngle) { context.rotate(by: angle) }

  public mutating func clip(to path: RemotePath) { context.clip(to: path) }

  /// A solid paint used to fill or stroke a path.
  public struct Shading: Sendable {
    fileprivate let color: RemoteColor

    public static func color(_ color: RemoteColor) -> Self { Self(color: color) }
  }

  public func fill(_ path: RemotePath, with shading: Shading) {
    fill(.path(path), with: shading.color.value)
  }

  public func stroke(_ path: RemotePath, with shading: Shading, lineWidth: CGFloat = 1) {
    guard lineWidth.isFinite, lineWidth > 0 else { return }
    stroke(.path(path), with: shading.color.value, lineWidth: Double(lineWidth))
  }

  @_disfavoredOverload
  public func fill(_ shape: RemoteDrawShape, with color: RemoteColor) {
    fill(shape, with: color.value)
  }

  public func fill(_ shape: RemoteDrawShape, with color: RcCreation.RemoteColor) {
    context.recordSharedFill(shape, color: color)
  }

  @_disfavoredOverload
  public func stroke(_ shape: RemoteDrawShape, with color: RemoteColor, lineWidth: Double = 1) {
    stroke(shape, with: color.value, lineWidth: lineWidth)
  }

  public func stroke(
    _ shape: RemoteDrawShape, with color: RcCreation.RemoteColor, lineWidth: Double = 1,
    lineCap: RemoteLineCap = .butt, lineJoin: RemoteLineJoin = .miter
  ) {
    context.recordSharedStroke(
      shape, color: color, lineWidth: lineWidth, lineCap: lineCap, lineJoin: lineJoin)
  }
}
