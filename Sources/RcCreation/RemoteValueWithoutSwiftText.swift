/// A value of an RcCreation type: the player computes or draws it, so Swift's description of it
/// is not its text, and interpolating it into a ``RemoteString`` fails to encode.
public protocol RemoteValueWithoutSwiftText {}

/// `nil` too, so the check does not depend on what the optional holds.
extension Optional: RemoteValueWithoutSwiftText where Wrapped: RemoteValueWithoutSwiftText {}

// Every public type of the module; `everyPublicTypeHasNoSwiftText` fails when one is missing.
extension AnyRemoteView: RemoteValueWithoutSwiftText {}
extension EmptyRemoteView: RemoteValueWithoutSwiftText {}
extension RemoteAccessibilityChildBehavior: RemoteValueWithoutSwiftText {}
extension RemoteAccessibilityRole: RemoteValueWithoutSwiftText {}
extension RemoteAction: RemoteValueWithoutSwiftText {}
extension RemoteAlignment: RemoteValueWithoutSwiftText {}
extension RemoteAxis: RemoteValueWithoutSwiftText {}
extension RemoteBinding: RemoteValueWithoutSwiftText {}
extension RemoteBool: RemoteValueWithoutSwiftText {}
extension RemoteButton: RemoteValueWithoutSwiftText {}
extension RemoteButtonRole: RemoteValueWithoutSwiftText {}
extension RemoteButtonStyleConfiguration: RemoteValueWithoutSwiftText {}
extension RemoteCanvas: RemoteValueWithoutSwiftText {}
extension RemoteCanvasSize: RemoteValueWithoutSwiftText {}
extension RemoteColor: RemoteValueWithoutSwiftText {}
extension RemoteColorValue: RemoteValueWithoutSwiftText {}
extension RemoteConditionalContent: RemoteValueWithoutSwiftText {}
extension RemoteContentMode: RemoteValueWithoutSwiftText {}
extension RemoteControlSize: RemoteValueWithoutSwiftText {}
extension RemoteDocument: RemoteValueWithoutSwiftText {}
extension RemoteDrawShape: RemoteValueWithoutSwiftText {}
extension RemoteEdgeInsets: RemoteValueWithoutSwiftText {}
extension RemoteEdgeSet: RemoteValueWithoutSwiftText {}
extension RemoteEncodingError: RemoteValueWithoutSwiftText {}
extension RemoteEnvironmentContent: RemoteValueWithoutSwiftText {}
extension RemoteEnvironmentReader: RemoteValueWithoutSwiftText {}
extension RemoteEnvironmentValues: RemoteValueWithoutSwiftText {}
extension RemoteFlexWeightedContent: RemoteValueWithoutSwiftText {}
extension RemoteFloat: RemoteValueWithoutSwiftText {}
extension RemoteFont: RemoteValueWithoutSwiftText {}
extension RemoteFontWeight: RemoteValueWithoutSwiftText {}
extension RemoteForEach: RemoteValueWithoutSwiftText {}
extension RemoteGraphicsContext: RemoteValueWithoutSwiftText {}
extension RemoteHStack: RemoteValueWithoutSwiftText {}
extension RemoteHorizontalAlignment: RemoteValueWithoutSwiftText {}
extension RemoteHorizontalDistribution: RemoteValueWithoutSwiftText {}
extension RemoteHostValue: RemoteValueWithoutSwiftText {}
extension RemoteIf: RemoteValueWithoutSwiftText {}
extension RemoteImage: RemoteValueWithoutSwiftText {}
extension RemoteInt: RemoteValueWithoutSwiftText {}
extension RemoteLineCap: RemoteValueWithoutSwiftText {}
extension RemoteLineJoin: RemoteValueWithoutSwiftText {}
extension RemoteMaxLength: RemoteValueWithoutSwiftText {}
extension RemoteModifiedByViewModifier: RemoteValueWithoutSwiftText {}
extension RemoteModifiedContent: RemoteValueWithoutSwiftText {}
extension RemotePath: RemoteValueWithoutSwiftText {}
extension RemotePlainButtonStyle: RemoteValueWithoutSwiftText {}
extension RemotePoint: RemoteValueWithoutSwiftText {}
extension RemoteRect: RemoteValueWithoutSwiftText {}
extension RemoteScrollPosition: RemoteValueWithoutSwiftText {}
extension RemoteScrollView: RemoteValueWithoutSwiftText {}
extension RemoteShape: RemoteValueWithoutSwiftText {}
extension RemoteSize: RemoteValueWithoutSwiftText {}
extension RemoteSpacer: RemoteValueWithoutSwiftText {}
extension RemoteString: RemoteValueWithoutSwiftText {}
extension RemoteSwitch: RemoteValueWithoutSwiftText {}
extension RemoteSystemValue: RemoteValueWithoutSwiftText {}
extension RemoteText: RemoteValueWithoutSwiftText {}
extension RemoteTextAlignment: RemoteValueWithoutSwiftText {}
extension RemoteTruncationMode: RemoteValueWithoutSwiftText {}
extension RemoteTupleView: RemoteValueWithoutSwiftText {}
extension RemoteVStack: RemoteValueWithoutSwiftText {}
extension RemoteVariable: RemoteValueWithoutSwiftText {}
extension RemoteVerticalAlignment: RemoteValueWithoutSwiftText {}
extension RemoteVerticalDistribution: RemoteValueWithoutSwiftText {}
extension RemoteViewBuilder: RemoteValueWithoutSwiftText {}
extension RemoteViewModifierContent: RemoteValueWithoutSwiftText {}
extension RemoteVisibility: RemoteValueWithoutSwiftText {}
extension RemoteZStack: RemoteValueWithoutSwiftText {}
