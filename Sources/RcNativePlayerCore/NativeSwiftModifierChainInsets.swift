/// The paddings a component's modifier chain writes before its size and each decoration, as
/// AndroidX `LayoutComponent.computeModifierDefinedWidth` and `ComponentModifiers.paint` read them.
///
/// A class, to keep the snapshot small for the recursive resolve's stack.
public final class NativeSwiftModifierChainInsets: Sendable {
  /// The paddings before the first width modifier (left, right) and first height modifier (top,
  /// bottom).
  public let outerPadding: NativeSwiftInsets
  /// The background's inset.
  public let background: NativeSwiftInsets
  /// The border's inset.
  public let border: NativeSwiftInsets
  /// The clip's inset.
  public let clip: NativeSwiftInsets
  /// Whether the background is written before the clip, which AndroidX then paints unclipped.
  public let backgroundPrecedesClip: Bool
  /// Whether the border is written before the clip, which AndroidX then paints unclipped.
  public let borderPrecedesClip: Bool

  /// Shared by every component with no padding, which most are, so they allocate nothing.
  static let empty = NativeSwiftModifierChainInsets()

  init(
    outerPadding: NativeSwiftInsets = NativeSwiftInsets(),
    background: NativeSwiftInsets = NativeSwiftInsets(),
    border: NativeSwiftInsets = NativeSwiftInsets(), clip: NativeSwiftInsets = NativeSwiftInsets(),
    backgroundPrecedesClip: Bool = false, borderPrecedesClip: Bool = false
  ) {
    self.outerPadding = outerPadding
    self.background = background
    self.border = border
    self.clip = clip
    self.backgroundPrecedesClip = backgroundPrecedesClip
    self.borderPrecedesClip = borderPrecedesClip
  }
}
