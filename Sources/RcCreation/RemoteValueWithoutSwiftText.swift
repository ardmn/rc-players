/// A value of an RcCreation type: the player computes or draws it, so Swift's description of it
/// is not its text, and interpolating it into a ``RemoteString`` fails to encode.
public protocol RemoteValueWithoutSwiftText {}

/// `nil` too, so the check does not depend on what the optional holds.
extension Optional: RemoteValueWithoutSwiftText where Wrapped: RemoteValueWithoutSwiftText {}

// The public types that ``RemoteStackContent`` and ``RemoteBindingValue`` do not already mark.
extension RemoteAccessibilityChildBehavior: RemoteValueWithoutSwiftText {}
extension RemoteAccessibilityRole: RemoteValueWithoutSwiftText {}
extension RemoteAction: RemoteValueWithoutSwiftText {}
extension RemoteAlignment: RemoteValueWithoutSwiftText {}
extension RemoteAxis: RemoteValueWithoutSwiftText {}
extension RemoteBinding: RemoteValueWithoutSwiftText {}
extension RemoteButtonRole: RemoteValueWithoutSwiftText {}
extension RemoteButtonStyleConfiguration: RemoteValueWithoutSwiftText {}
extension RemoteCanvasSize: RemoteValueWithoutSwiftText {}
extension RemoteColorValue: RemoteValueWithoutSwiftText {}
extension RemoteContentMode: RemoteValueWithoutSwiftText {}
extension RemoteControlSize: RemoteValueWithoutSwiftText {}
extension RemoteDocument: RemoteValueWithoutSwiftText {}
extension RemoteDrawShape: RemoteValueWithoutSwiftText {}
extension RemoteEdgeInsets: RemoteValueWithoutSwiftText {}
extension RemoteEdgeSet: RemoteValueWithoutSwiftText {}
extension RemoteEncodingError: RemoteValueWithoutSwiftText {}
extension RemoteEnvironmentValues: RemoteValueWithoutSwiftText {}
extension RemoteFont: RemoteValueWithoutSwiftText {}
extension RemoteFontWeight: RemoteValueWithoutSwiftText {}
extension RemoteGraphicsContext: RemoteValueWithoutSwiftText {}
extension RemoteHorizontalAlignment: RemoteValueWithoutSwiftText {}
extension RemoteHorizontalDistribution: RemoteValueWithoutSwiftText {}
extension RemoteHostValue: RemoteValueWithoutSwiftText {}
extension RemoteLineCap: RemoteValueWithoutSwiftText {}
extension RemoteLineJoin: RemoteValueWithoutSwiftText {}
extension RemoteMaxLength: RemoteValueWithoutSwiftText {}
extension RemotePath: RemoteValueWithoutSwiftText {}
extension RemotePlainButtonStyle: RemoteValueWithoutSwiftText {}
extension RemotePoint: RemoteValueWithoutSwiftText {}
extension RemoteRect: RemoteValueWithoutSwiftText {}
extension RemoteScrollPosition: RemoteValueWithoutSwiftText {}
extension RemoteShape: RemoteValueWithoutSwiftText {}
extension RemoteSize: RemoteValueWithoutSwiftText {}
extension RemoteSetterText: RemoteValueWithoutSwiftText {}
extension RemoteSetterText.StringInterpolation: RemoteValueWithoutSwiftText {}
extension RemoteSystemValue: RemoteValueWithoutSwiftText {}
extension RemoteTextAlignment: RemoteValueWithoutSwiftText {}
extension RemoteTruncationMode: RemoteValueWithoutSwiftText {}
extension RemoteVariable: RemoteValueWithoutSwiftText {}
extension RemoteVerticalAlignment: RemoteValueWithoutSwiftText {}
extension RemoteVerticalDistribution: RemoteValueWithoutSwiftText {}
extension RemoteViewBuilder: RemoteValueWithoutSwiftText {}
extension RemoteVisibility: RemoteValueWithoutSwiftText {}
extension RemoteString.StringInterpolation: RemoteValueWithoutSwiftText {}
