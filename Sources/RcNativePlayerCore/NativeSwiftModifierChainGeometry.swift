/// Where a component's modifier chain puts its size, decorations and clips, as AndroidX
/// `LayoutComponent.computeModifierDefinedWidth` and `ComponentModifiers.paint` read them. A
/// class, to keep the snapshot small for the recursive resolve's stack.
public final class NativeSwiftModifierChainGeometry: Sendable {
  /// The paddings before the first width modifier (left, right) and first height modifier (top,
  /// bottom).
  public let outerPadding: NativeSwiftInsets
  /// The background's inset.
  public let background: NativeSwiftInsets
  /// The border's inset.
  public let border: NativeSwiftInsets
  /// Every clip modifier in chain order; AndroidX applies each, so they intersect.
  public let clips: [NativeSwiftModifierClip]

  /// Shared by every component with no padding and no clip, which most are, so they allocate
  /// nothing.
  static let empty = NativeSwiftModifierChainGeometry()

  init(
    outerPadding: NativeSwiftInsets = NativeSwiftInsets(),
    background: NativeSwiftInsets = NativeSwiftInsets(),
    border: NativeSwiftInsets = NativeSwiftInsets(), clips: [NativeSwiftModifierClip] = []
  ) {
    self.outerPadding = outerPadding
    self.background = background
    self.border = border
    self.clips = clips
  }
}

/// One clip modifier: AndroidX `ClipRectModifierOperation` or `RoundedClipRectModifierOperation`,
/// at the bounds the paddings before it leave.
public struct NativeSwiftModifierClip: Sendable, Equatable {
  /// The paddings written before the clip.
  public let inset: NativeSwiftInsets
  /// The largest corner radius as written; 0 for a clip rect.
  public var cornerRadius: Float { cornerRadii.max() ?? 0 }
  /// Radii in wire order: top left, top right, bottom left, bottom right.
  @_spi(RemoteComposeController) public let cornerRadii: [Float]
  @_spi(RemoteComposeController) public var hasUniformCorners: Bool {
    guard let first = cornerRadii.first else { return true }
    return cornerRadii.dropFirst().allSatisfy { $0 == first }
  }
  /// Whether this is a rounded clip, whatever its corners; false for a clip rect.
  public let isRounded: Bool
  /// Whether the background is written before the clip, which AndroidX then paints unclipped.
  public let backgroundPrecedes: Bool
  /// Whether the border is written before the clip, which AndroidX then paints unclipped.
  public let borderPrecedes: Bool

  init(
    inset: NativeSwiftInsets = NativeSwiftInsets(), cornerRadius: Float = 0,
    isRounded: Bool = false, backgroundPrecedes: Bool = false, borderPrecedes: Bool = false
  ) {
    self.init(
      inset: inset,
      cornerRadii: isRounded || cornerRadius != 0 ? Array(repeating: cornerRadius, count: 4) : [],
      isRounded: isRounded, backgroundPrecedes: backgroundPrecedes, borderPrecedes: borderPrecedes)
  }

  init(
    inset: NativeSwiftInsets, cornerRadii: [Float], isRounded: Bool,
    backgroundPrecedes: Bool, borderPrecedes: Bool
  ) {
    self.inset = inset
    self.cornerRadii = cornerRadii
    self.isRounded = isRounded
    self.backgroundPrecedes = backgroundPrecedes
    self.borderPrecedes = borderPrecedes
  }
}
