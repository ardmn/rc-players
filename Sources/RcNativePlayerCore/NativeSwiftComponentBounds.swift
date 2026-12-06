import Foundation

/// Where a component sits in its parent and how big it is, as layout placed it, before any offset
/// modifier: AndroidX applies offsets when painting, not when laying out.
@_spi(LayoutAnimation) public struct NativeSwiftComponentBounds: Equatable, Sendable {
  /// Distance from the parent's left edge to the component's left edge.
  public var x: Float
  /// Distance from the parent's top edge to the component's top edge.
  public var y: Float
  /// The component's width.
  public var width: Float
  /// The component's height.
  public var height: Float

  public init(x: Float, y: Float, width: Float, height: Float) {
    self.x = x
    self.y = y
    self.width = width
    self.height = height
  }

  /// Whether every edge is finite: only finite bounds can be animated or compared.
  var isFinite: Bool { x.isFinite && y.isFinite && width.isFinite && height.isFinite }

  /// The bounds `progress` of the way from `origin` to `target`, edge by edge.
  static func interpolated(
    from origin: NativeSwiftComponentBounds, to target: NativeSwiftComponentBounds, progress: Float
  ) -> NativeSwiftComponentBounds {
    // AndroidX's own mix (AnimateMeasure.java getX/getWidth, androidx-main eea249910d72), so the
    // oracles match to the float; `start + (end - start) * progress` rounds differently.
    func mix(_ start: Float, _ end: Float) -> Float { start * (1 - progress) + end * progress }
    return NativeSwiftComponentBounds(
      x: mix(origin.x, target.x), y: mix(origin.y, target.y),
      width: mix(origin.width, target.width), height: mix(origin.height, target.height))
  }
}

/// One component as its container's layout placed it on a frame: the bounds animator's input.
@_spi(LayoutAnimation) public struct NativeSwiftLaidOutComponent: Equatable, Sendable {
  public let componentID: Int
  public let bounds: NativeSwiftComponentBounds
  /// Whether its container made it gone or collapsed on this frame: hidden bounds never animate.
  public let isHidden: Bool
  /// The component's animation spec id and spec; a nil spec means the default one.
  public let animationSpecID: Int?
  public let animationSpec: NativeSwiftAnimationSpec?
  /// False when its last LayoutCompute turns animation off: AndroidX
  /// `ComponentMeasure.getAllowsAnimation`.
  public let allowsAnimation: Bool

  public init(
    componentID: Int, bounds: NativeSwiftComponentBounds, isHidden: Bool, animationSpecID: Int?,
    animationSpec: NativeSwiftAnimationSpec?, allowsAnimation: Bool = true
  ) {
    self.componentID = componentID
    self.bounds = bounds
    self.isHidden = isHidden
    self.animationSpecID = animationSpecID
    self.animationSpec = animationSpec
    self.allowsAnimation = allowsAnimation
  }
}

extension NativeSwiftAnimationSpec {
  /// AndroidX `AnimationSpec.DISABLED` (AnimationSpec.java:41): its components never animate.
  static let disabledID = 0
}
